import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:uuid/uuid.dart';
import 'package:media_fast_view/features/thumbnails/data/native_thumbnail_generator.dart';
import 'package:media_fast_view/features/thumbnails/data/thumbnail_disk_cache.dart';
import 'package:media_fast_view/features/thumbnails/data/thumbnail_progress.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_request.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_result.dart';

enum ThumbnailPriority { visible, background }

/// Cooperative cancellation shared by providers and batch operations.
class ThumbnailCancellationToken {
  bool _isCancelled = false;
  final Set<VoidCallback> _listeners = <VoidCallback>{};

  bool get isCancelled => _isCancelled;

  VoidCallback addListener(VoidCallback listener) {
    if (_isCancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  void cancel() {
    if (_isCancelled) {
      return;
    }
    _isCancelled = true;
    final listeners = List<VoidCallback>.from(_listeners);
    _listeners.clear();
    for (final listener in listeners) {
      listener();
    }
  }
}

typedef VoidCallback = void Function();

/// Deduplicates requests and schedules native generation without allowing a
/// background batch to occupy all available decoder capacity.
class ThumbnailCoordinator {
  ThumbnailCoordinator({
    required ThumbnailGenerator generator,
    required ThumbnailDiskCache cache,
    Uuid uuid = const Uuid(),
    this.maximumConcurrent = 2,
    this.maximumBackgroundConcurrent = 1,
    this.diskLookupTimeout,
  }) : _generator = generator,
       _cache = cache,
       _uuid = uuid;

  final ThumbnailGenerator _generator;
  final ThumbnailDiskCache _cache;
  final Uuid _uuid;
  final int maximumConcurrent;
  final int maximumBackgroundConcurrent;

  /// Opt-in bound for a shared disk lookup. When non-null, a never-settling
  /// cache read fails (and releases its key) after this duration so later
  /// loads retry instead of wedging on the stale entry forever.
  ///
  /// Defaults to null (no timeout): `Future.timeout` arms a zone Timer
  /// immediately, which pollutes FakeAsync zones for downstream widget-test
  /// consumers with in-flight lookups. `dispose()` always clears
  /// `_inflightDiskReads` as the always-on wedge protection; pass an explicit
  /// timeout only when the caller needs a time bound as well.
  final Duration? diskLookupTimeout;

  // FIFO scheduling queues. ListQueue gives O(1) head dequeue while
  // draining; a grid that queues hundreds of tiles used to pay an O(n)
  // memmove per dispatch with List.removeAt(0). Only dequeue, the hot
  // path, became O(1): promotion and cancellation removals stay O(n) per
  // job, so a scroll burst cancelling n queued tiles still costs O(n^2)
  // in the worst case.
  final ListQueue<_ThumbnailJob> _visibleQueue = ListQueue<_ThumbnailJob>();
  final ListQueue<_ThumbnailJob> _backgroundQueue =
      ListQueue<_ThumbnailJob>();
  final Map<String, _ThumbnailJob> _jobs = <String, _ThumbnailJob>{};
  final Map<String, Future<File?>> _inflightDiskReads =
      <String, Future<File?>>{};
  int _activeCount = 0;
  int _activeBackgroundCount = 0;
  bool _isDisposed = false;

  Future<ThumbnailResult> load(
    ThumbnailRequest request, {
    ThumbnailPriority priority = ThumbnailPriority.visible,
    ThumbnailCancellationToken? cancellationToken,
  }) {
    return _load(
      request,
      priority: priority,
      cancellationToken: cancellationToken,
    );
  }

  /// Loads a thumbnail and forwards native opening/decoding events.
  Future<ThumbnailResult> loadWithProgress(
    ThumbnailRequest request, {
    ThumbnailPriority priority = ThumbnailPriority.visible,
    ThumbnailCancellationToken? cancellationToken,
    required ThumbnailPreparationProgressCallback onProgress,
  }) {
    return _load(
      request,
      priority: priority,
      cancellationToken: cancellationToken,
      onProgress: onProgress,
    );
  }

  Future<ThumbnailResult> _load(
    ThumbnailRequest request, {
    required ThumbnailPriority priority,
    ThumbnailCancellationToken? cancellationToken,
    ThumbnailPreparationProgressCallback? onProgress,
  }) async {
    if (!request.isSupported) {
      throw UnsupportedError(
        'Thumbnails are not supported for ${request.mediaType.name}',
      );
    }
    if (_isDisposed || cancellationToken?.isCancelled == true) {
      throw const ThumbnailCancelledException();
    }

    // One content hash per load: it feeds both the shared disk lookup and
    // the job-dedup key below. The base computed it up to four times per
    // disk miss (lookup, read, enqueue, write); one remains, because the
    // job-dedup key needs it.
    final cacheKey = _cache.keyFor(request);
    if (request.diskCacheEnabled) {
      final cached = await _sharedDiskLookup(cacheKey);
      if (_isDisposed || cancellationToken?.isCancelled == true) {
        throw const ThumbnailCancelledException();
      }
      if (cached != null) {
        return ThumbnailResult(
          payload: FileThumbnailPayload(cached.path),
          isCacheHit: true,
        );
      }
    }

    return _enqueue(
      request,
      cacheKey: cacheKey,
      priority: priority,
      cancellationToken: cancellationToken,
      onProgress: onProgress,
    );
  }

  /// Shares one disk read between concurrent equivalent loads. Each caller
  /// awaits the same future, so a cache hit resolves for everyone without
  /// creating a generation job (and without consuming a decoder slot), while
  /// per-subscriber cancellation still applies after the await. Takes the
  /// key alone so a caller cannot pass a key that belongs to a different
  /// request. When [diskLookupTimeout] is non-null the shared lookup is
  /// bounded by it: on timeout the key is dropped so a wedged read cannot
  /// pin the key forever and later loads retry. When null (the default) no
  /// zone Timer is armed.
  Future<File?> _sharedDiskLookup(String cacheKey) {
    final lookupKey = 'disk:$cacheKey';
    final ongoing = _inflightDiskReads[lookupKey];
    if (ongoing != null) {
      return ongoing;
    }
    final Future<File?> read = _cache.readForKey(cacheKey);
    final Duration? bound = diskLookupTimeout;
    late final Future<File?> lookup;
    if (bound == null) {
      lookup = read;
    } else {
      lookup = read.timeout(
        bound,
        onTimeout: () {
          if (identical(_inflightDiskReads[lookupKey], lookup)) {
            _inflightDiskReads.remove(lookupKey);
          }
          throw TimeoutException(
            'Thumbnail disk lookup timed out',
            bound,
          );
        },
      );
    }
    _inflightDiskReads[lookupKey] = lookup;
    // Detach cleanup from the shared future so a throwing lookup does not
    // surface as an unhandled error here; every awaiting caller still
    // observes the original result through [lookup].
    unawaited(
      lookup.then((_) {
        if (identical(_inflightDiskReads[lookupKey], lookup)) {
          _inflightDiskReads.remove(lookupKey);
        }
      }, onError: (_) {
        if (identical(_inflightDiskReads[lookupKey], lookup)) {
          _inflightDiskReads.remove(lookupKey);
        }
      }),
    );
    return lookup;
  }

  Future<ThumbnailResult> _enqueue(
    ThumbnailRequest request, {
    required String cacheKey,
    required ThumbnailPriority priority,
    ThumbnailCancellationToken? cancellationToken,
    ThumbnailPreparationProgressCallback? onProgress,
  }) {
    final jobKey = '${request.diskCacheEnabled ? 'disk' : 'memory'}:$cacheKey';
    var job = _jobs[jobKey];
    if (job == null) {
      job = _ThumbnailJob(
        key: jobKey,
        requestId: _uuid.v4(),
        request: request,
        cacheKey: cacheKey,
        priority: priority,
      );
      _jobs[jobKey] = job;
      _queue(job);
    } else if (priority == ThumbnailPriority.visible &&
        job.priority == ThumbnailPriority.background &&
        !job.isRunning) {
      _backgroundQueue.remove(job);
      job.priority = ThumbnailPriority.visible;
      _visibleQueue.add(job);
    }
    if (job.request.bookmarkData == null &&
        request.bookmarkData != null &&
        !job.isRunning) {
      job.request = request;
    }

    final subscriber = _ThumbnailSubscriber(cancellationToken, onProgress);
    job.subscribers.add(subscriber);
    subscriber.removeCancellationListener = cancellationToken?.addListener(() {
      _cancelSubscriber(job!, subscriber);
    });
    if (job.isRunning && onProgress != null && job.latestProgress != null) {
      _sendProgress(subscriber, job.latestProgress!);
    }
    _drain();
    return subscriber.completer.future;
  }

  void _queue(_ThumbnailJob job) {
    switch (job.priority) {
      case ThumbnailPriority.visible:
        _visibleQueue.add(job);
      case ThumbnailPriority.background:
        _backgroundQueue.add(job);
    }
  }

  void _cancelSubscriber(_ThumbnailJob job, _ThumbnailSubscriber subscriber) {
    if (!subscriber.completer.isCompleted) {
      subscriber.completer.completeError(const ThumbnailCancelledException());
    }
    subscriber.removeCancellationListener?.call();
    job.subscribers.remove(subscriber);
    if (job.subscribers.isNotEmpty) {
      return;
    }

    if (job.isRunning) {
      // A new subscriber must not attach to native work that has already been
      // cancelled. The running job releases its slot when native code replies,
      // while an equivalent new request can be queued independently.
      _jobs.remove(job.key);
      unawaited(_generator.cancel(job.requestId));
      return;
    }

    // A queued job always sits in the queue matching its priority:
    // promotion moves it between queues and updates the field together.
    // Removing from that queue alone avoids a second O(n) scan per cancel.
    switch (job.priority) {
      case ThumbnailPriority.visible:
        _visibleQueue.remove(job);
      case ThumbnailPriority.background:
        _backgroundQueue.remove(job);
    }
    _jobs.remove(job.key);
    _drain();
  }

  void _drain() {
    if (_isDisposed) {
      return;
    }

    while (_activeCount < maximumConcurrent) {
      final _ThumbnailJob? job;
      if (_visibleQueue.isNotEmpty) {
        job = _visibleQueue.removeFirst();
      } else if (_backgroundQueue.isNotEmpty &&
          _activeBackgroundCount < maximumBackgroundConcurrent) {
        job = _backgroundQueue.removeFirst();
      } else {
        break;
      }

      if (job.subscribers.isEmpty) {
        _jobs.remove(job.key);
        continue;
      }
      _start(job);
    }
  }

  void _start(_ThumbnailJob job) {
    job.isRunning = true;
    _activeCount += 1;
    if (job.priority == ThumbnailPriority.background) {
      _activeBackgroundCount += 1;
    }
    unawaited(_run(job));
  }

  Future<void> _run(_ThumbnailJob job) async {
    try {
      final progressGenerator =
          _generator is ThumbnailGeneratorPreparationProgressSource
          ? _generator as ThumbnailGeneratorPreparationProgressSource
          : null;
      // Start the progress-capable native operation whenever it is available.
      // A subscriber can join after this job starts, so choosing the legacy
      // operation based on the subscribers present here would leave that
      // subscriber without the real in-flight stage events.
      final native = progressGenerator != null
          ? await progressGenerator.generateWithProgress(
              job.request,
              requestId: job.requestId,
              onProgress: (progress) => _notifyProgress(job, progress),
            )
          : await _generator.generate(job.request, requestId: job.requestId);
      late final ThumbnailPayload payload;
      if (job.request.diskCacheEnabled) {
        try {
          final file = await _cache.writeForKey(job.cacheKey, native.bytes);
          payload = FileThumbnailPayload(file.path);
        } catch (_) {
          payload = MemoryThumbnailPayload(native.bytes);
        }
      } else {
        payload = MemoryThumbnailPayload(native.bytes);
      }
      _complete(job, ThumbnailResult(payload: payload, isCacheHit: false));
    } catch (error, stackTrace) {
      _completeError(job, error, stackTrace);
    } finally {
      _activeCount -= 1;
      if (job.priority == ThumbnailPriority.background) {
        _activeBackgroundCount -= 1;
      }
      if (identical(_jobs[job.key], job)) {
        _jobs.remove(job.key);
      }
      _drain();
    }
  }

  void _notifyProgress(
    _ThumbnailJob job,
    ThumbnailPreparationProgress progress,
  ) {
    job.latestProgress = progress;
    for (final subscriber in List<_ThumbnailSubscriber>.from(job.subscribers)) {
      _sendProgress(subscriber, progress);
    }
  }

  void _sendProgress(
    _ThumbnailSubscriber subscriber,
    ThumbnailPreparationProgress progress,
  ) {
    final onProgress = subscriber.onProgress;
    if (onProgress == null) {
      return;
    }
    try {
      onProgress(progress);
    } catch (_) {
      // Progress reporting must not interrupt thumbnail generation.
    }
  }

  void _complete(_ThumbnailJob job, ThumbnailResult result) {
    for (final subscriber in List<_ThumbnailSubscriber>.from(job.subscribers)) {
      subscriber.removeCancellationListener?.call();
      if (!subscriber.completer.isCompleted) {
        subscriber.completer.complete(result);
      }
    }
    job.subscribers.clear();
  }

  void _completeError(_ThumbnailJob job, Object error, StackTrace stackTrace) {
    for (final subscriber in List<_ThumbnailSubscriber>.from(job.subscribers)) {
      subscriber.removeCancellationListener?.call();
      if (!subscriber.completer.isCompleted) {
        subscriber.completer.completeError(error, stackTrace);
      }
    }
    job.subscribers.clear();
  }

  Future<void> dispose() async {
    if (_isDisposed) {
      return;
    }
    _isDisposed = true;
    // Drop shared lookups: a never-settling read must not wedge its key
    // forever. Callers already holding the shared future still observe its
    // own outcome (including the opt-in lookup timeout when one is
    // configured); later loads re-resolve.
    _inflightDiskReads.clear();
    final jobs = List<_ThumbnailJob>.from(_jobs.values);
    _visibleQueue.clear();
    _backgroundQueue.clear();
    for (final job in jobs) {
      for (final subscriber in job.subscribers) {
        subscriber.removeCancellationListener?.call();
        if (!subscriber.completer.isCompleted) {
          subscriber.completer.completeError(
            const ThumbnailCancelledException(),
          );
        }
      }
      job.subscribers.clear();
      if (job.isRunning) {
        await _generator.cancel(job.requestId);
      }
    }
    _jobs.clear();
  }
}

class _ThumbnailJob {
  _ThumbnailJob({
    required this.key,
    required this.requestId,
    required this.request,
    required this.cacheKey,
    required this.priority,
  });

  final String key;
  final String requestId;
  ThumbnailRequest request;
  /// Content hash computed once at load time; reused by the disk read
  /// and the write so neither re-hashes the request. Only valid because
  /// bookmarkData (the one field _enqueue may swap post-hoc) is not part
  /// of the keyFor fingerprint; adding any swapped field to the
  /// fingerprint must recompute this key.
  final String cacheKey;
  ThumbnailPriority priority;
  bool isRunning = false;
  ThumbnailPreparationProgress? latestProgress;
  final Set<_ThumbnailSubscriber> subscribers = <_ThumbnailSubscriber>{};
}

class _ThumbnailSubscriber {
  _ThumbnailSubscriber(this.cancellationToken, this.onProgress);

  final ThumbnailCancellationToken? cancellationToken;
  final ThumbnailPreparationProgressCallback? onProgress;
  final Completer<ThumbnailResult> completer = Completer<ThumbnailResult>();
  VoidCallback? removeCancellationListener;
}
