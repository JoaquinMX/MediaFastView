import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../duplicates/domain/entities/image_lookup_source.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../domain/entities/similar_media_history_snapshot.dart';
import '../../domain/entities/similar_media_issue.dart';
import '../../domain/entities/similar_media_match.dart';
import '../../domain/entities/similar_media_mode.dart';
import '../../domain/entities/similar_media_query.dart';
import '../../domain/entities/similar_media_source.dart';

/// Atomic, bounded, profile-scoped history for similar-media searches.
class SimilarMediaHistoryStore {
  SimilarMediaHistoryStore({
    Directory? rootDirectory,
    Future<Directory> Function()? directoryResolver,
  }) : _rootDirectory = rootDirectory,
       _directoryResolver = directoryResolver ?? getApplicationSupportDirectory;

  final Directory? _rootDirectory;
  final Future<Directory> Function() _directoryResolver;
  final Map<String, List<SimilarMediaHistorySnapshot>> _memory =
      <String, List<SimilarMediaHistorySnapshot>>{};
  final Set<String> _loaded = <String>{};
  final Map<String, SimilarMediaMode> _lastModes = <String, SimilarMediaMode>{};
  // Last mode confirmed on disk per profile. Comparing only the in-memory
  // mode would suppress a retry after a failed persistence, so unchanged
  // writes are skipped only when the persisted value already matches.
  final Map<String, SimilarMediaMode?> _persistedModes =
      <String, SimilarMediaMode?>{};
  // Filesystem path of the last confirmed history file per profile, so the
  // suppression skip below revalidates with one cheap stat instead of
  // re-resolving the support directory (which counts as storage IO).
  final Map<String, String> _confirmedHistoryPaths = <String, String>{};
  // Length and mtime recorded at the same flush (or load) time as the path
  // above. Existence alone cannot confirm the persisted mode: a replaced or
  // truncated file keeps the same name, so the skip requires both to match
  // and any mismatch forces one re-flush.
  final Map<String, int> _confirmedHistoryLengths = <String, int>{};
  final Map<String, int> _confirmedHistoryMtimes = <String, int>{};
  final Map<String, Future<void>> _operations = <String, Future<void>>{};
  final Map<String, int> _generations = <String, int>{};
  final Set<String> _deletedProfiles = <String>{};
  final Map<String, String> _storageWarnings = <String, String>{};

  String? get storageWarning => _storageWarnings.values.firstOrNull;
  String? warningFor(String profileId) => _storageWarnings[profileId];
  int generationFor(String profileId) => _generations[profileId] ?? 0;

  Future<List<SimilarMediaHistorySnapshot>> load(String profileId) {
    return _synchronized(profileId, () async {
      if (_deletedProfiles.contains(profileId)) {
        return const <SimilarMediaHistorySnapshot>[];
      }
      await _loadProfile(profileId);
      return List<SimilarMediaHistorySnapshot>.unmodifiable(
        _memory[profileId] ?? const <SimilarMediaHistorySnapshot>[],
      );
    });
  }

  Future<SimilarMediaMode?> loadLastMode(String profileId) {
    return _synchronized(profileId, () async {
      if (_deletedProfiles.contains(profileId)) {
        return null;
      }
      await _loadProfile(profileId);
      return _lastModes[profileId];
    });
  }

  Future<void> saveLastMode(String profileId, SimilarMediaMode mode) {
    return _synchronized(profileId, () async {
      if (_deletedProfiles.contains(profileId)) {
        return;
      }
      await _loadProfile(profileId);
      if (_lastModes[profileId] == mode &&
          _persistedModes[profileId] == mode) {
        // Already persisted: skip the redundant disk write. A failed
        // persistence leaves _persistedModes stale, so the retry below still
        // flushes instead of being suppressed. The file may also have been
        // removed or replaced externally after a successful persist, so one
        // cheap stat on the last confirmed path re-validates the length and
        // mtime recorded at flush time before skipping; a missing path, a
        // length/mtime mismatch, or a never-confirmed path falls through to
        // one re-flush.
        final confirmed = _confirmedHistoryPaths[profileId];
        if (confirmed != null) {
          try {
            final stat = await File(confirmed).stat();
            if (stat.type != FileSystemEntityType.notFound &&
                stat.size == _confirmedHistoryLengths[profileId] &&
                stat.modified.microsecondsSinceEpoch ==
                    _confirmedHistoryMtimes[profileId]) {
              return;
            }
          } on FileSystemException {
            // A confirmation-stat failure (EACCES/EIO/ENOTDIR) falls through
            // to the normal _flush below so failure semantics (warn +
            // invalidate) match every other persistence failure instead of
            // escaping the save call.
          }
        }
      }
      _lastModes[profileId] = mode;
      await _flush(profileId, _memory[profileId] ?? const []);
    });
  }

  Future<void> save(
    SimilarMediaHistorySnapshot snapshot, {
    int limit = 20,
    int? expectedGeneration,
    bool Function()? isStillValid,
  }) {
    return _synchronized(snapshot.profileId, () async {
      if (_deletedProfiles.contains(snapshot.profileId)) {
        return;
      }
      if (!_isValid(snapshot.profileId, expectedGeneration, isStillValid)) {
        return;
      }
      await _loadProfile(snapshot.profileId);
      final values = <SimilarMediaHistorySnapshot>[
        snapshot,
        ...?_memory[snapshot.profileId],
      ];
      final deduplicated =
          <String, SimilarMediaHistorySnapshot>{
            for (final value in values) value.id: value,
          }.values.toList()..sort(
            (first, second) => second.createdAt.compareTo(first.createdAt),
          );
      if (deduplicated.length > limit) {
        deduplicated.removeRange(limit, deduplicated.length);
      }
      if (!_isValid(snapshot.profileId, expectedGeneration, isStillValid)) {
        return;
      }
      _memory[snapshot.profileId] = deduplicated;
      await _flush(snapshot.profileId, deduplicated);
    });
  }

  Future<void> clear(String profileId) {
    _deletedProfiles.remove(profileId);
    _generations[profileId] = generationFor(profileId) + 1;
    return _synchronized(profileId, () async {
      _memory[profileId] = <SimilarMediaHistorySnapshot>[];
      _lastModes.remove(profileId);
      _persistedModes[profileId] = null;
      _confirmedHistoryPaths.remove(profileId);
      _confirmedHistoryLengths.remove(profileId);
      _confirmedHistoryMtimes.remove(profileId);
      _loaded.add(profileId);
      try {
        final file = await _fileFor(profileId);
        if (await file.exists()) {
          await file.delete();
        }
        _storageWarnings.remove(profileId);
      } catch (error) {
        _warn(profileId, 'Could not clear similar-media history: $error');
      }
    });
  }

  /// Permanently removes a profile's history and blocks delayed writes.
  Future<void> deleteProfile(String profileId) {
    _deletedProfiles.add(profileId);
    return clearWithoutReviving(profileId);
  }

  Future<void> clearWithoutReviving(String profileId) {
    _generations[profileId] = generationFor(profileId) + 1;
    return _synchronized(profileId, () async {
      _memory[profileId] = <SimilarMediaHistorySnapshot>[];
      _lastModes.remove(profileId);
      _persistedModes[profileId] = null;
      _confirmedHistoryPaths.remove(profileId);
      _confirmedHistoryLengths.remove(profileId);
      _confirmedHistoryMtimes.remove(profileId);
      _loaded.add(profileId);
      try {
        final file = await _fileFor(profileId);
        if (await file.exists()) {
          await file.delete();
        }
        _storageWarnings.remove(profileId);
      } catch (error) {
        _warn(profileId, 'Could not delete similar-media history: $error');
      }
    });
  }

  Future<void> _loadProfile(String profileId) async {
    if (_loaded.contains(profileId)) {
      return;
    }
    _loaded.add(profileId);
    final values = <SimilarMediaHistorySnapshot>[];
    // Tracks an unrecognised on-disk lastMode token: the in-memory mode still
    // coerces to visual for callers, but the persisted record must NOT be
    // treated as confirmed, or a later saveLastMode(visual) would skip
    // forever and leave the stale token on disk.
    var unknownLastModeToken = false;
    try {
      final file = await _fileFor(profileId);
      _confirmedHistoryPaths[profileId] = file.path;
      if (await file.exists()) {
        final stat = await file.stat();
        if (stat.size > _maximumHistoryRecordBytes) {
          throw const FormatException(
            'Similar-media history record exceeds its limit.',
          );
        }
        _confirmedHistoryLengths[profileId] = stat.size;
        _confirmedHistoryMtimes[profileId] =
            stat.modified.microsecondsSinceEpoch;
        final decoded = await _decodeHistoryJson(await file.readAsString());
        final rawSnapshots = decoded is Map ? decoded['snapshots'] : decoded;
        if (decoded is Map && decoded['lastMode'] is String) {
          final token = decoded['lastMode'] as String;
          final known = SimilarMediaMode.values.any(
            (mode) => mode.name == token,
          );
          unknownLastModeToken = !known;
          _lastModes[profileId] = SimilarMediaMode.values.firstWhere(
            (mode) => mode.name == token,
            orElse: () => SimilarMediaMode.visual,
          );
        }
        if (rawSnapshots is List) {
          for (final raw in rawSnapshots) {
            if (raw is Map) {
              final snapshot = _fromJson(Map<String, dynamic>.from(raw));
              if (snapshot != null && snapshot.profileId == profileId) {
                values.add(snapshot);
              }
            }
          }
        }
      }
    } catch (error) {
      _warn(profileId, 'Could not load similar-media history: $error');
    }
    values.sort((first, second) => second.createdAt.compareTo(first.createdAt));
    _memory[profileId] = values;
    // An unrecognised token coerces in memory but is never treated as
    // persisted, so the next saveLastMode(visual) rewrites/normalizes the
    // record instead of skipping on the coerced value.
    _persistedModes[profileId] =
        unknownLastModeToken ? null : _lastModes[profileId];
  }

  Future<void> _flush(
    String profileId,
    List<SimilarMediaHistorySnapshot> values,
  ) async {
    try {
      final file = await _fileFor(profileId);
      await file.parent.create(recursive: true);
      final temp = File('${file.path}.tmp');
      final encoded = await _encodeHistoryJson(
        <String, dynamic>{
          'version': 1,
          'lastMode': _lastModes[profileId]?.name,
          'snapshots': values.map(_toJson).toList(growable: false),
        },
        _historyPayloadBytes(values),
      );
      await temp.writeAsString(encoded, flush: true);
      await temp.rename(file.path);
      // The path and mode are confirmed by the successful atomic rename
      // above; only the length/mtime fast-path confirmation below may still
      // fail. A stat failure here must not produce a spurious persistence
      // warning or invalidate the persisted mode: it drops only the
      // confirmation so the next unchanged save does at most one re-flush.
      _confirmedHistoryPaths[profileId] = file.path;
      _persistedModes[profileId] = _lastModes[profileId];
      _storageWarnings.remove(profileId);
      try {
        final stat = await file.stat();
        _confirmedHistoryLengths[profileId] = stat.size;
        _confirmedHistoryMtimes[profileId] =
            stat.modified.microsecondsSinceEpoch;
      } catch (_) {
        _confirmedHistoryLengths.remove(profileId);
        _confirmedHistoryMtimes.remove(profileId);
      }
    } catch (error) {
      // A failed flush may leave snapshots memory-only while the on-disk
      // file (and its mode) is unchanged: invalidate the persisted-mode
      // record so a later saveLastMode with the unchanged mode retries the
      // flush instead of hitting the stat fast path. Only the
      // failure path invalidates, so the hot-path skip still avoids
      // redundant writes and a successful retry re-arms it exactly once.
      _persistedModes[profileId] = null;
      _confirmedHistoryPaths.remove(profileId);
      _confirmedHistoryLengths.remove(profileId);
      _confirmedHistoryMtimes.remove(profileId);
      _warn(profileId, 'Could not persist similar-media history: $error');
    }
  }

  Future<File> _fileFor(String profileId) async {
    final directory = _rootDirectory ?? await _directoryResolver();
    final digest = sha256.convert(utf8.encode(profileId)).toString();
    return File(
      p.join(directory.path, 'similar_media', 'history_$digest.json'),
    );
  }

  Future<T> _synchronized<T>(String profileId, Future<T> Function() action) {
    final previous = _operations[profileId] ?? Future<void>.value();
    final operation = previous.then<T>(
      (_) => action(),
      onError: (Object _, StackTrace __) => action(),
    );
    _operations[profileId] = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return operation;
  }

  bool _isValid(
    String profileId,
    int? expectedGeneration,
    bool Function()? isStillValid,
  ) {
    return (expectedGeneration == null ||
            generationFor(profileId) == expectedGeneration) &&
        (isStillValid == null || isStillValid());
  }

  Map<String, dynamic> _toJson(SimilarMediaHistorySnapshot snapshot) {
    return <String, dynamic>{
      'id': snapshot.id,
      'profileId': snapshot.profileId,
      'createdAt': snapshot.createdAt.toIso8601String(),
      'query': <String, dynamic>{
        'mode': snapshot.query.mode.name,
        'resultLimit': snapshot.query.resultLimit,
        'mediaTypes': snapshot.query.mediaTypes
            .map((type) => type.name)
            .toList(),
        'source': <String, dynamic>{
          'timestampMs': snapshot.query.source.timestampMs,
          'media': _sourceToJson(snapshot.query.source.media),
        },
      },
      'matches': snapshot.matches.map(_matchToJson).toList(growable: false),
      'issues': snapshot.issues.map(_issueToJson).toList(growable: false),
      'processed': snapshot.processed,
      'total': snapshot.total,
      'isComplete': snapshot.isComplete,
      'isCancelled': snapshot.isCancelled,
    };
  }

  SimilarMediaHistorySnapshot? _fromJson(Map<String, dynamic> json) {
    try {
      final rawQuery = Map<String, dynamic>.from(json['query'] as Map);
      final rawSource = Map<String, dynamic>.from(rawQuery['source'] as Map);
      final sourceMedia = _sourceFromJson(
        Map<String, dynamic>.from(rawSource['media'] as Map),
      );
      final types =
          (rawQuery['mediaTypes'] as List?)
              ?.whereType<String>()
              .map(
                (name) => MediaType.values.firstWhere(
                  (type) => type.name == name,
                  orElse: () => MediaType.image,
                ),
              )
              .toSet() ??
          <MediaType>{MediaType.image, MediaType.video};
      return SimilarMediaHistorySnapshot(
        id: json['id'] as String,
        profileId: json['profileId'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String),
        query: SimilarMediaQuery(
          source: SimilarMediaSource(
            media: sourceMedia,
            timestampMs: rawSource['timestampMs'] as int?,
          ),
          mode: SimilarMediaMode.values.firstWhere(
            (mode) => mode.name == rawQuery['mode'],
            orElse: () => SimilarMediaMode.visual,
          ),
          resultLimit: rawQuery['resultLimit'] as int? ?? 100,
          mediaTypes: types,
        ),
        matches: (json['matches'] as List? ?? const <dynamic>[])
            .whereType<Map>()
            .map((raw) => _matchFromJson(Map<String, dynamic>.from(raw)))
            .whereType<SimilarMediaMatch>()
            .toList(growable: false),
        issues: (json['issues'] as List? ?? const <dynamic>[])
            .whereType<Map>()
            .map((raw) => _issueFromJson(Map<String, dynamic>.from(raw)))
            .whereType<SimilarMediaIssue>()
            .toList(growable: false),
        processed: json['processed'] as int? ?? 0,
        total: json['total'] as int? ?? 0,
        isComplete: json['isComplete'] as bool? ?? true,
        isCancelled: json['isCancelled'] as bool? ?? false,
      );
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> _sourceToJson(ImageLookupSource source) {
    return <String, dynamic>{
      'path': source.path,
      'name': source.name,
      'size': source.size,
      'lastModified': source.lastModified.toIso8601String(),
      'mediaType': source.mediaType.name,
      'bookmarkData': source.bookmarkData,
      'originalUrl': source.originalUrl,
      'cachedAssetId': source.cachedAssetId,
    };
  }

  ImageLookupSource _sourceFromJson(Map<String, dynamic> json) {
    return ImageLookupSource(
      path: json['path'] as String,
      name: json['name'] as String,
      size: json['size'] as int,
      lastModified: DateTime.parse(json['lastModified'] as String),
      mediaType: MediaType.values.firstWhere(
        (type) => type.name == json['mediaType'],
        orElse: () => MediaType.image,
      ),
      bookmarkData: json['bookmarkData'] as String?,
      originalUrl: json['originalUrl'] as String?,
      cachedAssetId: json['cachedAssetId'] as String?,
    );
  }

  Map<String, dynamic> _matchToJson(SimilarMediaMatch match) {
    return <String, dynamic>{
      'media': <String, dynamic>{
        'id': match.media.id,
        'path': match.media.path,
        'name': match.media.name,
        'type': match.media.type.name,
        'size': match.media.size,
        'lastModified': match.media.lastModified.toIso8601String(),
        'tagIds': match.media.tagIds,
        'directoryId': match.media.directoryId,
        'bookmarkData': match.media.bookmarkData,
      },
      'distance': match.distance,
      'score': match.score,
      'sourceTimestampMs': match.sourceTimestampMs,
      'candidateTimestampMs': match.candidateTimestampMs,
      'sourceDurationMs': match.sourceDurationMs,
      'candidateDurationMs': match.candidateDurationMs,
      'sharedSubjects': match.sharedSubjects,
    };
  }

  SimilarMediaMatch? _matchFromJson(Map<String, dynamic> json) {
    try {
      final media = Map<String, dynamic>.from(json['media'] as Map);
      return SimilarMediaMatch(
        media: MediaEntity(
          id: media['id'] as String,
          path: media['path'] as String,
          name: media['name'] as String,
          type: MediaType.values.firstWhere(
            (type) => type.name == media['type'],
            orElse: () => MediaType.image,
          ),
          size: media['size'] as int,
          lastModified: DateTime.parse(media['lastModified'] as String),
          tagIds: (media['tagIds'] as List? ?? const <dynamic>[])
              .whereType<String>()
              .toList(growable: false),
          directoryId: media['directoryId'] as String,
          bookmarkData: media['bookmarkData'] as String?,
        ),
        distance: (json['distance'] as num).toDouble(),
        score: (json['score'] as num?)?.toDouble(),
        sourceTimestampMs: json['sourceTimestampMs'] as int?,
        candidateTimestampMs: json['candidateTimestampMs'] as int?,
        sourceDurationMs: json['sourceDurationMs'] as int?,
        candidateDurationMs: json['candidateDurationMs'] as int?,
        sharedSubjects: (json['sharedSubjects'] as List? ?? const <dynamic>[])
            .whereType<String>()
            .toList(growable: false),
      );
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> _issueToJson(SimilarMediaIssue issue) =>
      <String, dynamic>{
        'kind': issue.kind.name,
        'message': issue.message,
        'mediaId': issue.mediaId,
        'mediaPath': issue.mediaPath,
        'wasPreviouslySuppressed': issue.wasPreviouslySuppressed,
        'isNew': issue.isNew,
        'retryable': issue.retryable,
        'createdAt': issue.createdAt?.toIso8601String(),
        'stage': issue.stage,
        'nativeErrorDomain': issue.nativeErrorDomain,
        'nativeErrorCode': issue.nativeErrorCode,
        'diagnosticDetails': issue.diagnosticDetails,
      };

  SimilarMediaIssue? _issueFromJson(Map<String, dynamic> json) {
    final message = json['message'];
    if (message is! String) {
      return null;
    }
    return SimilarMediaIssue(
      kind: SimilarMediaIssueKind.values.firstWhere(
        (kind) => kind.name == json['kind'],
        orElse: () => SimilarMediaIssueKind.nativeFailure,
      ),
      message: message,
      mediaId: json['mediaId'] as String?,
      mediaPath: json['mediaPath'] as String?,
      wasPreviouslySuppressed:
          json['wasPreviouslySuppressed'] as bool? ?? false,
      isNew: json['isNew'] as bool? ?? false,
      retryable: json['retryable'] as bool? ?? true,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
      stage: json['stage'] as String?,
      nativeErrorDomain: json['nativeErrorDomain'] as String?,
      nativeErrorCode: json['nativeErrorCode'] as int?,
      diagnosticDetails: json['diagnosticDetails'] as String?,
    );
  }

  void _warn(String profileId, String message) {
    _storageWarnings[profileId] = _boundedHistoryWarning(message);
  }
}

String _boundedHistoryWarning(String value) =>
    value.length <= 2000 ? value : value.substring(0, 2000);

// Upper bound for one history record on load. The legitimate payload is at
// most 20 snapshots of matches/issues whose variable-length strings stay in
// the KB range (bookmark payloads, diagnostics), so 32 MiB is comfortably
// above it. The check runs on the file length before readAsString, mirroring
// the cache store analogue: an externally replaced or corrupt record is
// ignored with a profile warning and the next atomic _flush rewrites it.
const int _maximumHistoryRecordBytes = 32 * 1024 * 1024;

// Small histories encode inline: measurements show Isolate.run adds
// ~70-190us of fixed overhead while direct jsonEncode of such payloads costs
// <100us. The byte estimate below sums the variable-length strings
// (paths, names, security-scoped bookmark payloads, diagnostics) without an
// extra serialization pass: bookmark payloads alone vary into multi-KB, so a
// pure snapshot/match/issue count would ignore the dominant bytes.
// The 64KiB threshold matches the cache-store isolate analogue; larger
// histories stay off the main isolate.
const int _historyInlineByteThreshold = 64 * 1024;

int _historyPayloadBytes(List<SimilarMediaHistorySnapshot> values) {
  var total = 0;
  for (final snapshot in values) {
    final source = snapshot.query.source.media;
    total +=
        source.path.length +
        source.name.length +
        (source.bookmarkData?.length ?? 0) +
        (source.originalUrl?.length ?? 0) +
        (source.cachedAssetId?.length ?? 0);
    for (final match in snapshot.matches) {
      total +=
          match.media.id.length +
          match.media.path.length +
          match.media.name.length +
          match.media.directoryId.length +
          (match.media.bookmarkData?.length ?? 0);
      for (final subject in match.sharedSubjects) {
        total += subject.length;
      }
    }
    for (final issue in snapshot.issues) {
      total +=
          issue.message.length +
          (issue.mediaId?.length ?? 0) +
          (issue.mediaPath?.length ?? 0) +
          (issue.diagnosticDetails?.length ?? 0);
    }
  }
  return total;
}

Future<String> _encodeHistoryJson(
  Map<String, dynamic> value,
  int payloadBytes,
) async {
  if (payloadBytes < _historyInlineByteThreshold) {
    return jsonEncode(value);
  }
  return Isolate.run(() => jsonEncode(value));
}

Future<dynamic> _decodeHistoryJson(String value) async {
  if (value.length < _historyInlineByteThreshold) {
    return jsonDecode(value);
  }
  return Isolate.run(() => jsonDecode(value));
}
