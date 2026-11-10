import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../media_analysis/domain/entities/media_analysis_cache_entry.dart';
import '../../../media_analysis/domain/repositories/media_analysis_cache.dart';
import '../../domain/entities/similar_media_descriptor.dart';

/// Similar Media's compatibility names for shared cache entries.
typedef SimilarMediaCachedDescription = MediaAnalysisCachedDescription;
typedef SimilarMediaCachedFailure = MediaAnalysisCachedFailure;

/// Keeps one latest completed outcome per file selection on disk.
///
/// Only the in-memory working set is bounded. Eviction must not make a large
/// library repeat native analysis or forget an unchanged preparation failure.
class SimilarMediaCacheStore implements MediaAnalysisCache {
  SimilarMediaCacheStore({
    Directory? rootDirectory,
    Future<Directory> Function()? directoryResolver,
    this.maximumEntries = 32,
  }) : assert(maximumEntries > 0),
       _rootDirectory = rootDirectory,
       _directoryResolver = directoryResolver ?? getApplicationSupportDirectory;

  static const int _maximumRecordBytes = 8 * 1024 * 1024;
  final Directory? _rootDirectory;
  final Future<Directory> Function() _directoryResolver;
  final int maximumEntries;

  /// Single bounded working set of validated typed outcomes. Resident reads
  /// clone the canonical entry so callers never observe or mutate shared
  /// bytes and no repeated base64 decoding or subject-map rebuild is needed.
  final LinkedHashMap<String, Object> _memory = LinkedHashMap();

  /// Session-only failures whose disk commit failed. Bounded LRU (a multiple
  /// of [maximumEntries]) so a persistent storage outage on a large library
  /// cannot grow memory per examined file. Eviction is safe: committed
  /// failures live on disk and an evicted suppression entry costs one retry.
  /// The cap is intentionally global across profiles: keys are
  /// sha256-isolated per profile, so cross-profile eviction only costs one
  /// retry of an uncommitted failure.
  final LinkedHashMap<String, SimilarMediaCachedFailure> _volatileFailures =
      LinkedHashMap();
  final Map<String, Future<void>> _operations = {};
  final Map<String, int> _generations = {};
  final Set<String> _deletedProfiles = {};
  final Map<String, String> _warnings = {};

  @override
  String? get storageWarning => _warnings.values.firstOrNull;
  String? warningFor(String profileId) => _warnings[profileId];
  int generationFor(String profileId) => _generations[profileId] ?? 0;

  @override
  Future<SimilarMediaCachedDescription?> readDescription({
    required String profileId,
    required String path,
    required String fingerprint,
    int? timestampMs,
    String? recipe,
  }) => _synchronized(profileId, () async {
    final outcome = await _read(profileId, path, timestampMs);
    if (outcome is! SimilarMediaCachedDescription) {
      return null;
    }
    if (outcome.fingerprint != fingerprint ||
        (recipe != null && outcome.recipe != recipe)) {
      return null;
    }
    return _cloneDescription(outcome);
  });

  @override
  Future<SimilarMediaCachedFailure?> readFailure({
    required String profileId,
    required String path,
    required String fingerprint,
    int? timestampMs,
    String? recipe,
  }) => _synchronized(profileId, () async {
    final outcome = await _read(profileId, path, timestampMs);
    if (outcome is! SimilarMediaCachedFailure) {
      return null;
    }
    if (outcome.fingerprint != fingerprint ||
        (recipe != null && outcome.recipe != recipe)) {
      return null;
    }
    return _cloneFailure(outcome);
  });

  @override
  Future<void> writeDescription({
    required String profileId,
    required SimilarMediaCachedDescription description,
    int? expectedGeneration,
    bool Function()? isStillValid,
  }) {
    final generation = expectedGeneration ?? generationFor(profileId);
    return _synchronized(profileId, () async {
      if (!_valid(profileId, generation, isStillValid)) {
        return;
      }
      final canonical = _cloneDescription(description);
      final row = _descriptionToJson(canonical);
      if (_descriptionFromJson(row) == null) {
        throw const FormatException('Incomplete similarity descriptor.');
      }
      await _commit(profileId, row, canonical, generation, isStillValid);
    });
  }

  @override
  Future<void> writeFailure({
    required String profileId,
    required SimilarMediaCachedFailure failure,
    int? expectedGeneration,
    bool Function()? isStillValid,
  }) {
    final generation = expectedGeneration ?? generationFor(profileId);
    return _synchronized(profileId, () async {
      if (!_valid(profileId, generation, isStillValid)) {
        return;
      }
      final canonical = _cloneFailure(failure);
      await _commit(
        profileId,
        _failureToJson(canonical),
        canonical,
        generation,
        isStillValid,
      );
    });
  }

  /// Clears app-owned analysis and invalidates writes already in flight.
  Future<void> clearProfile(String profileId) {
    _generations[profileId] = generationFor(profileId) + 1;
    return _synchronized(profileId, () async {
      final prefix = '${_digest(profileId)}/';
      _memory.removeWhere((key, _) => key.startsWith(prefix));
      _volatileFailures.removeWhere((key, _) => key.startsWith(prefix));
      try {
        final directory = await _profileDirectory(profileId);
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
        _warnings.remove(profileId);
      } catch (error) {
        _warn(profileId, 'Could not clear similar-media analysis: $error');
      }
    });
  }

  /// Prevents deleted profiles from being repopulated by delayed callbacks.
  Future<void> deleteProfile(String profileId) {
    _deletedProfiles.add(profileId);
    return clearProfile(profileId);
  }

  Future<Object?> _read(
    String profileId,
    String path,
    int? timestampMs,
  ) async {
    if (_deletedProfiles.contains(profileId)) {
      return null;
    }
    final key = _key(profileId, path, timestampMs);
    final volatileHit = _volatileFailures.remove(key);
    if (volatileHit != null) {
      _volatileFailures[key] = volatileHit;
      _enforceVolatileFailureBound();
      _remember(key, volatileHit);
      return volatileHit;
    }
    final cached = _memory.remove(key);
    if (cached != null) {
      _remember(key, cached);
      return cached;
    }
    try {
      final file = await _fileFor(profileId, path, timestampMs);
      if (!await file.exists()) {
        return null;
      }
      if (await file.length() > _maximumRecordBytes) {
        throw const FormatException(
          'Similarity cache record exceeds its limit.',
        );
      }
      final contents = await file.readAsString();
      final decoded = await _decodeCacheRecord(contents);
      if (decoded is! Map<String, dynamic> ||
          decoded['path'] != p.normalize(p.absolute(path)) ||
          decoded['timestampMs'] != timestampMs ||
          decoded['version'] != 1) {
        throw const FormatException('Invalid similarity cache identity.');
      }
      final Object? outcome = switch (decoded['kind']) {
        'description' => _descriptionFromJson(decoded),
        'failure' => _failureFromJson(decoded),
        _ => null,
      };
      if (outcome == null) {
        return null;
      }
      _remember(key, outcome);
      return outcome;
    } catch (error) {
      _warn(
        profileId,
        'Could not read cached analysis; it will be rebuilt: $error',
      );
      return null;
    }
  }

  Future<void> _commit(
    String profileId,
    Map<String, dynamic> row,
    Object outcome,
    int generation,
    bool Function()? isStillValid,
  ) async {
    bool valid() => _valid(profileId, generation, isStillValid);
    if (!valid()) {
      return;
    }
    final String outcomePath;
    final int? outcomeTimestamp;
    if (outcome is SimilarMediaCachedDescription) {
      outcomePath = outcome.path;
      outcomeTimestamp = outcome.timestampMs;
    } else if (outcome is SimilarMediaCachedFailure) {
      outcomePath = outcome.path;
      outcomeTimestamp = outcome.timestampMs;
    } else {
      return;
    }
    final key = _key(profileId, outcomePath, outcomeTimestamp);
    File? temporary;
    try {
      final file = await _fileFor(profileId, outcomePath, outcomeTimestamp);
      final contents = await _encodeCacheRecord(row);
      if (contents.length > _maximumRecordBytes) {
        throw const FormatException(
          'Similarity cache record exceeds its limit.',
        );
      }
      await file.parent.create(recursive: true);
      if (!valid()) {
        return;
      }
      final previous =
          await file.exists() && await file.length() <= _maximumRecordBytes
          ? await file.readAsBytes()
          : null;
      temporary = File('${file.path}.tmp');
      await temporary.writeAsString(contents, flush: true);
      if (!valid()) {
        return;
      }
      await temporary.rename(file.path);
      if (!valid()) {
        // The asynchronous rename may finish after cancellation. Restore the
        // preceding outcome while the per-profile queue excludes newer writes.
        if (previous == null) {
          await file.delete();
        } else {
          await temporary.writeAsBytes(previous, flush: true);
          await temporary.rename(file.path);
        }
        return;
      }
      _volatileFailures.remove(key);
      _remember(key, outcome);
    } catch (error) {
      if (valid()) {
        _remember(key, outcome);
        if (outcome is SimilarMediaCachedFailure) {
          _rememberVolatileFailure(key, outcome);
        } else {
          _volatileFailures.remove(key);
        }
        _warn(
          profileId,
          'Could not save analysis. Reuse and failure suppression '
          'may not survive restart: $error',
        );
      }
    } finally {
      if (temporary != null) {
        try {
          if (await temporary.exists()) {
            await temporary.delete();
          }
        } catch (_) {
          // A stale staging file is never read as a completed record.
        }
      }
    }
  }

  void _remember(String key, Object outcome) {
    _memory.remove(key);
    _memory[key] = outcome;
    while (_memory.length > maximumEntries) {
      _memory.remove(_memory.keys.first);
    }
  }

  int get _volatileFailureLimit => maximumEntries * 4;

  void _rememberVolatileFailure(
    String key,
    SimilarMediaCachedFailure failure,
  ) {
    _volatileFailures.remove(key);
    _volatileFailures[key] = failure;
    _enforceVolatileFailureBound();
  }

  void _enforceVolatileFailureBound() {
    while (_volatileFailures.length > _volatileFailureLimit) {
      _volatileFailures.remove(_volatileFailures.keys.first);
    }
  }

  bool _valid(
    String profileId,
    int generation,
    bool Function()? isStillValid,
  ) =>
      !_deletedProfiles.contains(profileId) &&
      generationFor(profileId) == generation &&
      (isStillValid == null || isStillValid());

  Future<Directory> _profileDirectory(String profileId) async {
    final root = _rootDirectory ?? await _directoryResolver();
    return Directory(p.join(root.path, 'similar_media', _digest(profileId)));
  }

  Future<File> _fileFor(
    String profileId,
    String path,
    int? timestampMs,
  ) async => File(
    p.join(
      (await _profileDirectory(profileId)).path,
      '${_selectionKey(path, timestampMs)}.json',
    ),
  );

  String _selectionKey(String path, int? timestampMs) =>
      _digest(jsonEncode([p.normalize(p.absolute(path)), timestampMs]));
  String _key(String profileId, String path, int? timestampMs) =>
      '${_digest(profileId)}/${_selectionKey(path, timestampMs)}';
  String _digest(String value) => sha256.convert(utf8.encode(value)).toString();

  Future<T> _synchronized<T>(
    String profileId,
    Future<T> Function() action,
  ) async {
    final previous = _operations[profileId] ?? Future<void>.value();
    final operation = previous.then((_) => action());
    final marker = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    _operations[profileId] = marker;
    try {
      return await operation;
    } finally {
      if (identical(_operations[profileId], marker)) {
        _operations.remove(profileId);
      }
    }
  }

  void _warn(String profileId, String message) {
    _warnings[profileId] = _bounded(message, 2000);
  }
}

String _bounded(String value, int limit) =>
    value.length <= limit ? value : value.substring(0, limit);

// Separate entry points keep repository callbacks and synchronization futures
// out of the closure graph sent to the worker isolate.
Future<String> _encodeCacheRecord(Map<String, dynamic> row) =>
    Isolate.run(() => jsonEncode(row));

Future<dynamic> _decodeCacheRecord(String contents) =>
    Isolate.run(() => jsonDecode(contents));

/// Defensive copy with a normalized path. The canonical bytes stay private:
/// callers can neither poison the working set through write arguments nor
/// through bytes returned from reads.
SimilarMediaCachedDescription _cloneDescription(
  SimilarMediaCachedDescription value,
) {
  return SimilarMediaCachedDescription(
    path: p.normalize(p.absolute(value.path)),
    fingerprint: value.fingerprint,
    recipe: value.recipe,
    timestampMs: value.timestampMs,
    descriptor: SimilarMediaDescriptor(
      recipe: value.descriptor.recipe,
      visualDescriptors: value.descriptor.visualDescriptors
          .map(Uint8List.fromList)
          .toList(),
      subjects: Map<String, double>.of(value.descriptor.subjects),
      frameTimestampsMs: List<int?>.of(value.descriptor.frameTimestampsMs),
      frameSubjects: value.descriptor.frameSubjects
          .map(Map<String, double>.of)
          .toList(),
      timestampMs: value.descriptor.timestampMs,
      durationMs: value.descriptor.durationMs,
    ),
  );
}

SimilarMediaCachedFailure _cloneFailure(SimilarMediaCachedFailure value) {
  return SimilarMediaCachedFailure(
    path: p.normalize(p.absolute(value.path)),
    fingerprint: value.fingerprint,
    recipe: value.recipe,
    timestampMs: value.timestampMs,
    // Bounded like the persisted form so resident failures cannot retain
    // arbitrarily long native strings for the session.
    message: _bounded(value.message, 2000),
    attemptedAt: value.attemptedAt,
    stage: value.stage,
    nativeErrorDomain: value.nativeErrorDomain == null
        ? null
        : _bounded(value.nativeErrorDomain!, 200),
    nativeErrorCode: value.nativeErrorCode,
    diagnosticDetails: value.diagnosticDetails == null
        ? null
        : _bounded(value.diagnosticDetails!, 8000),
  );
}

Map<String, dynamic> _descriptionToJson(SimilarMediaCachedDescription value) => {
  'version': 1,
  'kind': 'description',
  'path': p.normalize(p.absolute(value.path)),
  'fingerprint': value.fingerprint,
  'recipe': value.recipe,
  'timestampMs': value.timestampMs,
  'durationMs': value.descriptor.durationMs,
  'visualDescriptors': value.descriptor.visualDescriptors
      .map(base64Encode)
      .toList(),
  'frameTimestampsMs': value.descriptor.frameTimestampsMs,
  'frameSubjects': value.descriptor.frameSubjects,
  'subjects': value.descriptor.subjects,
};

SimilarMediaCachedDescription? _descriptionFromJson(Map<String, dynamic> row) {
  try {
    final rawDescriptors = row['visualDescriptors'] as List;
    final timestamps = (row['frameTimestampsMs'] as List).cast<int?>();
    final rawFrameSubjects = row['frameSubjects'] as List;
    if (rawDescriptors.isEmpty ||
        rawDescriptors.length > 12 ||
        timestamps.length != rawDescriptors.length ||
        rawFrameSubjects.length != rawDescriptors.length ||
        timestamps.any((time) => time != null && time < 0)) {
      return null;
    }
    final descriptors = rawDescriptors
        .map((value) => base64Decode(value as String))
        .toList();
    if (descriptors.any((value) => value.isEmpty)) {
      return null;
    }
    Map<String, double> subjectsFromJson(Object? value) {
      final raw = value as Map;
      final subjects = <String, double>{};
      for (final entry in raw.entries) {
        final confidence = (entry.value as num).toDouble();
        if (!confidence.isFinite || confidence < 0 || confidence > 1) {
          throw const FormatException('Invalid subject confidence.');
        }
        subjects[entry.key as String] = confidence;
      }
      return subjects;
    }

    final durationMs = row['durationMs'] as int?;
    if (durationMs != null && durationMs <= 0) {
      return null;
    }
    return SimilarMediaCachedDescription(
      path: row['path'] as String,
      fingerprint: row['fingerprint'] as String,
      recipe: row['recipe'] as String,
      timestampMs: row['timestampMs'] as int?,
      descriptor: SimilarMediaDescriptor(
        recipe: row['recipe'] as String,
        visualDescriptors: descriptors,
        subjects: subjectsFromJson(row['subjects']),
        frameTimestampsMs: timestamps,
        frameSubjects: rawFrameSubjects.map(subjectsFromJson).toList(),
        timestampMs: row['timestampMs'] as int?,
        durationMs: durationMs,
      ),
    );
  } catch (_) {
    return null;
  }
}

Map<String, dynamic> _failureToJson(SimilarMediaCachedFailure value) => {
  'version': 1,
  'kind': 'failure',
  'path': p.normalize(p.absolute(value.path)),
  'fingerprint': value.fingerprint,
  'recipe': value.recipe,
  'timestampMs': value.timestampMs,
  'message': _bounded(value.message, 2000),
  'at': value.attemptedAt.toIso8601String(),
  'stage': value.stage,
  'nativeErrorDomain': value.nativeErrorDomain == null
      ? null
      : _bounded(value.nativeErrorDomain!, 200),
  'nativeErrorCode': value.nativeErrorCode,
  'diagnosticDetails': value.diagnosticDetails == null
      ? null
      : _bounded(value.diagnosticDetails!, 8000),
};

SimilarMediaCachedFailure? _failureFromJson(Map<String, dynamic> row) {
  try {
    // Route through the same bounds as the write path so a hand-edited or
    // corrupt record (up to 8MiB) cannot retain large strings in the
    // canonical resident entry for the session.
    return _cloneFailure(
      SimilarMediaCachedFailure(
        path: row['path'] as String,
        fingerprint: row['fingerprint'] as String,
        recipe: row['recipe'] as String?,
        timestampMs: row['timestampMs'] as int?,
        message: row['message'] as String,
        attemptedAt: DateTime.parse(row['at'] as String),
        stage: row['stage'] as String?,
        nativeErrorDomain: row['nativeErrorDomain'] as String?,
        nativeErrorCode: row['nativeErrorCode'] as int?,
        diagnosticDetails: row['diagnosticDetails'] as String?,
      ),
    );
  } catch (_) {
    return null;
  }
}
