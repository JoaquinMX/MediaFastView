import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_request.dart';

typedef CacheDirectoryResolver = Future<Directory> Function();

/// A content-addressed, bounded cache for encoded thumbnail files.
class ThumbnailDiskCache {
  ThumbnailDiskCache({
    CacheDirectoryResolver? directoryResolver,
    this.maximumBytes = defaultMaximumBytes,
  }) : _directoryResolver =
           directoryResolver ?? _defaultApplicationCacheDirectory;

  static const int defaultMaximumBytes = 1024 * 1024 * 1024;
  static const int _algorithmVersion = 1;
  static const int _trimWriteInterval = 100;

  /// Candidate temporary names tried per write before giving up. Indexed so
  /// a collision (or a pre-planted path) moves on to the next name instead
  /// of ever following the existing file.
  static const int _tempCreateAttempts = 4;

  final CacheDirectoryResolver _directoryResolver;
  final int maximumBytes;
  int _writesSinceTrim = 0;
  Future<void>? _trimFuture;

  /// Set while a trim cycle is running and at least one joiner (or writer)
  /// asked for another pass. The runner performs a single follow-up scan
  /// covering every joiner instead of one full scan per caller.
  bool _trimFollowUpRequested = false;
  Directory? _cachedDirectory;

  /// Diagnostics only (no user-visible behavior): how many trim scans ran
  /// and how many trim deletions/scans failed. Lets tests assert coalescing
  /// and best-effort enforcement without changing runtime behavior.
  int _trimScanCount = 0;
  int _trimFailures = 0;

  int get trimScanCount => _trimScanCount;
  int get trimFailures => _trimFailures;

  /// Temporary files with in-flight writes. Trim must never delete these;
  /// entries are added before the first await that can expose them.
  final Set<String> _activeTemporaryPaths = <String>{};

  String keyFor(ThumbnailRequest request) {
    final fingerprint = <Object>[
      _algorithmVersion,
      p.normalize(request.path),
      request.mediaType.name,
      request.sourceSize,
      request.sourceLastModified.microsecondsSinceEpoch,
      request.thumbnailSize.maxPixelSize,
      if (request.videoPositionFraction != null) request.videoPositionFraction!,
    ].join('\u0000');
    return sha256.convert(utf8.encode(fingerprint)).toString();
  }

  // Async (not expression) delegation: a synchronous throw from keyFor
  // surfaces as a failed future, exactly like the pre-refactor body.
  Future<File?> read(ThumbnailRequest request) async =>
      readForKey(keyFor(request));

  /// Reads the entry for a precomputed [keyFor] result. Takes the key
  /// alone (no request) so a caller cannot pass a key that belongs to a
  /// different request; [read] remains the request-based entry point.
  Future<File?> readForKey(String key) async {
    final file = await _fileForKey(key);
    try {
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file || stat.size <= 0) {
        if (stat.type == FileSystemEntityType.file) {
          await file.delete();
        }
        return null;
      }

      final now = DateTime.now();
      if (now.difference(stat.modified) > const Duration(days: 1)) {
        await file.setLastModified(now);
      }
      return file;
    } on FileSystemException {
      return null;
    }
  }

  // Empty payloads are rejected before hashing, preserving the base
  // precedence (empty check first, key second). Async delegation keeps the
  // failed-future contract for a synchronous keyFor throw, as with [read].
  Future<File> write(ThumbnailRequest request, List<int> bytes) async {
    if (bytes.isEmpty) {
      throw const FileSystemException('Cannot cache an empty thumbnail');
    }
    return writeForKey(keyFor(request), bytes);
  }

  /// Persists [bytes] under a precomputed [keyFor] result. Takes the key
  /// alone (no request) so a caller cannot persist under a mismatched key;
  /// [write] remains the request-based entry point. Lets the coordinator
  /// hash once per load and reuse the key from lookup through persistence
  /// instead of hashing again on write.
  Future<File> writeForKey(String key, List<int> bytes) async {
    if (bytes.isEmpty) {
      throw const FileSystemException('Cannot cache an empty thumbnail');
    }

    final target = await _fileForKey(key);
    await target.parent.create(recursive: true);

    // Stage the bytes in an exclusively-created temporary file and write
    // through the handle from that same creation, so a pre-planted file or
    // symlink at a candidate path fails instead of being followed.
    // Candidate names carry the process id and a retry index; on collision
    // the next indexed name is tried.
    File? temporary;
    FileSystemException? collision;
    for (
      var attempt = 0;
      attempt < _tempCreateAttempts && temporary == null;
      attempt++
    ) {
      final candidate = File(
        p.join(target.parent.path, '.$key.$pid.$attempt.tmp'),
      );
      // Protect the temporary file before the first await that can let a
      // concurrent trim observe it; always released in the finally below.
      _activeTemporaryPaths.add(candidate.path);
      RandomAccessFile handle;
      try {
        // Synchronous, back-to-back syscalls: no await may land between the
        // exclusive creation and the open, so a racing replacement of the
        // just-created path cannot slip in.
        candidate.createSync(exclusive: true);
        handle = candidate.openSync(mode: FileMode.write);
      } on FileSystemException catch (error) {
        // The candidate already exists (possibly a pre-planted symlink or
        // a racing writer). Never follow it; retry under the next name.
        _activeTemporaryPaths.remove(candidate.path);
        collision = error;
        continue;
      }
      try {
        await handle.writeFrom(bytes);
        await handle.flush();
        temporary = candidate;
      } catch (_) {
        try {
          await candidate.delete();
        } on FileSystemException {
          // Best-effort cleanup of the abandoned temporary file.
        }
        _activeTemporaryPaths.remove(candidate.path);
        rethrow;
      } finally {
        try {
          await handle.close();
        } on FileSystemException {
          // Best-effort close; the write outcome above stands.
        }
        if (temporary == null) {
          _activeTemporaryPaths.remove(candidate.path);
        }
      }
    }

    final staged = temporary;
    if (staged == null) {
      throw collision ??
          const FileSystemException('Cannot stage the thumbnail bytes');
    }
    try {
      if (await target.exists()) {
        await staged.delete();
      } else {
        try {
          await staged.rename(target.path);
        } on FileSystemException {
          // A concurrent clear may have removed the storage directory
          // between creation and rename. Recreate it and retry once; if the
          // target appeared meanwhile, drop the temporary instead.
          await target.parent.create(recursive: true);
          if (await target.exists()) {
            await staged.delete();
          } else {
            await staged.rename(target.path);
          }
        }
      }
    } catch (_) {
      if (await staged.exists()) {
        try {
          await staged.delete();
        } on FileSystemException {
          // Best-effort cleanup of the abandoned temporary file.
        }
      }
      rethrow;
    } finally {
      _activeTemporaryPaths.remove(staged.path);
    }

    _writesSinceTrim += 1;
    _scheduleTrimIfNeeded();
    return target;
  }

  Future<void> invalidate(ThumbnailRequest request) async {
    final file = await _fileForKey(keyFor(request));
    if (await file.exists()) {
      await file.delete();
    }
  }

  /// Shared chunk size for stat fan-out in [sizeInBytes] and [_trimEntries].
  static const int _sizeStatConcurrency = 32;

  /// Stats [files] in bounded-concurrency chunks. A file that disappears
  /// mid-scan yields a null stat so each caller applies its own
  /// best-effort policy (skip for trim, count zero for size).
  static Future<List<({File file, FileStat? stat})>> _statInChunks(
    List<File> files,
  ) async {
    final out = <({File file, FileStat? stat})>[];
    for (var i = 0; i < files.length; i += _sizeStatConcurrency) {
      final chunk = files.sublist(
        i,
        min(i + _sizeStatConcurrency, files.length),
      );
      final stats = await Future.wait(
        chunk.map((file) async {
          try {
            return (file: file, stat: await file.stat() as FileStat?);
          } on FileSystemException {
            // A concurrent clear or trim may remove a file between listing
            // and stat; the caller decides how the gap counts.
            return (file: file, stat: null);
          }
        }),
      );
      out.addAll(stats);
    }
    return out;
  }

  Future<int> sizeInBytes() async {
    final directory = await _cacheDirectory();
    if (!await directory.exists()) {
      return 0;
    }

    // The listing stays a cheap sequential stream while the per-file
    // latency-bound stats overlap in bounded chunks — a bounded-latency
    // improvement (listing still dominates on local disks), not a
    // throughput claim. A rolling buffer keeps memory at O(chunk) instead
    // of materializing every candidate path.
    var total = 0;
    var buffer = <File>[];
    Future<void> flush() async {
      if (buffer.isEmpty) {
        return;
      }
      final stats = await ThumbnailDiskCache._statInChunks(buffer);
      buffer = <File>[];
      for (final entry in stats) {
        total += entry.stat?.size ?? 0;
      }
    }

    await for (final entity in directory.list(recursive: true)) {
      if (entity is File && !entity.path.endsWith('.tmp')) {
        buffer.add(entity);
        if (buffer.length >= _sizeStatConcurrency) {
          await flush();
        }
      }
    }
    await flush();
    return total;
  }

  Future<void> clear() async {
    final directory = await _cacheDirectory();
    // Drop the memo before deleting: the resolver may now point at a moved
    // cache root, and later reads/writes/trims must re-resolve instead of
    // stranding themselves on the deleted root.
    _cachedDirectory = null;
    if (!await directory.exists()) {
      return;
    }
    try {
      await directory.delete(recursive: true);
    } on FileSystemException {
      // A concurrent clear or trim may have removed the directory first;
      // succeed when the storage is already gone.
      if (await directory.exists()) {
        rethrow;
      }
    }
  }

  /// Trims the cache, joining an in-flight trim cycle first. Concurrent
  /// callers share the running cycle, which performs a single follow-up
  /// scan covering every joiner instead of one full scan per caller.
  Future<void> trim() {
    final ongoing = _trimFuture;
    if (ongoing != null) {
      _trimFollowUpRequested = true;
      return ongoing;
    }
    final future = _runTrimCycle();
    _trimFuture = future;
    // Observe completion for slot bookkeeping without creating an unhandled
    // error: callers awaiting the returned future still see failures.
    future.then((_) {}, onError: (_) {}).whenComplete(() {
      if (identical(_trimFuture, future)) {
        _trimFuture = null;
      }
    });
    return future;
  }

  /// Runs one scan, then a single follow-up scan when joiners (or writers)
  /// arrived mid-scan. A failed scan is retried only when a follow-up was
  /// requested; otherwise the error propagates to the awaiting callers.
  Future<void> _runTrimCycle() async {
    do {
      _trimFollowUpRequested = false;
      try {
        await _trimEntries();
      } catch (_) {
        if (!_trimFollowUpRequested) {
          rethrow;
        }
        // A joiner arrived while the scan failed; fall through to the
        // follow-up below, whose outcome decides what callers observe.
      }
    } while (_trimFollowUpRequested);
  }

  Future<void> _trimEntries() async {
    _trimScanCount += 1;
    final directory = await _cacheDirectory();
    if (!await directory.exists()) {
      return;
    }

    // Stat with the same bounded-concurrency fan-out as sizeInBytes instead
    // of paying one serial stat per file on every scan. A rolling buffer
    // feeds each chunk straight into the entry list, so no second full-size
    // list exists beside it; abandoned temporaries are still reaped inline
    // during the streaming listing.
    final entries = <({File file, int size, DateTime modified})>[];
    var total = 0;
    var buffer = <File>[];
    Future<void> flush() async {
      if (buffer.isEmpty) {
        return;
      }
      final stats = await _statInChunks(buffer);
      buffer = <File>[];
      for (final candidate in stats) {
        final stat = candidate.stat;
        if (stat == null) {
          // Ignore entries that disappear during the scan.
          continue;
        }
        entries.add((
          file: candidate.file,
          size: stat.size,
          modified: stat.modified,
        ));
        total += stat.size;
      }
    }

    await for (final entity in directory.list(recursive: true)) {
      if (entity is! File) {
        continue;
      }
      if (entity.path.endsWith('.tmp')) {
        if (_activeTemporaryPaths.contains(entity.path)) {
          // An in-flight write owns this file; leave it alone.
          continue;
        }
        try {
          await entity.delete();
        } on FileSystemException {
          // Best-effort cleanup of abandoned temporary files.
        }
        continue;
      }
      buffer.add(entity);
      if (buffer.length >= _sizeStatConcurrency) {
        await flush();
      }
    }
    await flush();

    if (total <= maximumBytes) {
      return;
    }

    entries.sort((left, right) => left.modified.compareTo(right.modified));
    final targetBytes = (maximumBytes * 0.9).floor();
    for (final entry in entries) {
      if (total <= targetBytes) {
        break;
      }
      try {
        await entry.file.delete();
        total -= entry.size;
      } on FileSystemException {
        // Record the failure and continue trimming other entries. Quota
        // enforcement past this point is best-effort: a persistently
        // undeletable file keeps the cache over quota until deletion
        // succeeds, which trimFailures surfaces for diagnostics.
        _trimFailures += 1;
      }
    }
  }

  Future<File> _fileForKey(String key) async {
    final directory = await _cacheDirectory();
    return File(p.join(directory.path, key.substring(0, 2), '$key.jpg'));
  }

  Future<Directory> _cacheDirectory() async {
    final cached = _cachedDirectory;
    if (cached != null) {
      return cached;
    }
    // Only successful resolutions are cached; a throwing resolver is retried
    // on the next call.
    final root = await _directoryResolver();
    final directory = Directory(
      p.join(root.path, 'thumbnails', 'v$_algorithmVersion'),
    );
    _cachedDirectory = directory;
    return directory;
  }

  void _scheduleTrimIfNeeded() {
    if (_writesSinceTrim < _trimWriteInterval || _trimFuture != null) {
      // A running trim keeps the counter intact so writes that land while it
      // scans still count toward the next trim.
      return;
    }
    _writesSinceTrim = 0;
    // _runScheduledTrim never throws, so the tracked future completes
    // normally and the whenComplete callback cannot produce an unhandled
    // error.
    final future = _runScheduledTrim();
    _trimFuture = future;
    future.whenComplete(() {
      if (identical(_trimFuture, future)) {
        _trimFuture = null;
      }
      // Writes that arrived while trimming were not in its scan; if they
      // already crossed the threshold, schedule a follow-up immediately so
      // quota enforcement stays prompt. Enforcement remains best-effort:
      // a failing scan or undeletable files (see trimFailures) only defer
      // it until a later trim succeeds.
      _scheduleTrimIfNeeded();
    });
  }

  static Future<Directory> _defaultApplicationCacheDirectory() {
    return getApplicationCacheDirectory();
  }

  Future<void> _runScheduledTrim() async {
    try {
      // Call the scan directly: going through trim() here would join the
      // slot this scheduler is about to occupy (self-await).
      await _trimEntries();
    } catch (_) {
      // Cache eviction is best-effort; foreground generation must continue if
      // the cache directory is temporarily unavailable. Record the failure
      // so a persistently failing scan is visible via trimFailures instead
      // of being silently lost.
      _trimFailures += 1;
    }
  }
}
