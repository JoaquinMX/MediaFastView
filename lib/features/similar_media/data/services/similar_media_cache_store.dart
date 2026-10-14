import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/entities/similar_media_descriptor.dart';

/// A cached native description, keyed by profile, file fingerprint, recipe,
/// and optional requested video frame.
class SimilarMediaCachedDescription {
  const SimilarMediaCachedDescription({
    required this.path,
    required this.fingerprint,
    required this.recipe,
    required this.descriptor,
    this.timestampMs,
  });

  final String path;
  final String fingerprint;
  final String recipe;
  final int? timestampMs;
  final SimilarMediaDescriptor descriptor;
}

/// A cached native failure. A failed entry is retried only when explicitly
/// requested, so an unreadable file does not repeatedly delay a whole search.
class SimilarMediaCachedFailure {
  const SimilarMediaCachedFailure({
    required this.path,
    required this.fingerprint,
    required this.message,
    required this.attemptedAt,
    this.recipe,
    this.timestampMs,
    this.stage,
    this.nativeErrorDomain,
    this.nativeErrorCode,
    this.diagnosticDetails,
  });

  final String path;
  final String fingerprint;
  final String? recipe;
  final int? timestampMs;
  final String message;
  final DateTime attemptedAt;
  final String? stage;
  final String? nativeErrorDomain;
  final int? nativeErrorCode;
  final String? diagnosticDetails;
}

/// Keeps one latest completed outcome per file selection on disk.
///
/// Only the in-memory working set is bounded. Eviction must not make a large
/// library repeat native analysis or forget an unchanged preparation failure.
class SimilarMediaCacheStore {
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
  final LinkedHashMap<String, Map<String, dynamic>> _memory = LinkedHashMap();
  final Map<String, Map<String, dynamic>> _volatileFailures = {};
  final Map<String, Future<void>> _operations = {};
  final Map<String, int> _generations = {};
  final Set<String> _deletedProfiles = {};
  final Map<String, String> _warnings = {};

  String? get storageWarning => _warnings.values.firstOrNull;
  String? warningFor(String profileId) => _warnings[profileId];
  int generationFor(String profileId) => _generations[profileId] ?? 0;

  Future<SimilarMediaCachedDescription?> readDescription({
    required String profileId,
    required String path,
    required String fingerprint,
    int? timestampMs,
    String? recipe,
  }) => _synchronized(profileId, () async {
    final row = await _read(profileId, path, timestampMs);
    if (!_matches(row, fingerprint, recipe) || row!['kind'] != 'description') {
      return null;
    }
    return _descriptionFromJson(row);
  });

  Future<SimilarMediaCachedFailure?> readFailure({
    required String profileId,
    required String path,
    required String fingerprint,
    int? timestampMs,
    String? recipe,
  }) => _synchronized(profileId, () async {
    final row = await _read(profileId, path, timestampMs);
    if (!_matches(row, fingerprint, recipe) || row!['kind'] != 'failure') {
      return null;
    }
    return _failureFromJson(row);
  });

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
      final row = _descriptionToJson(description);
      if (_descriptionFromJson(row) == null) {
        throw const FormatException('Incomplete similarity descriptor.');
      }
      await _commit(profileId, row, generation, isStillValid);
    });
  }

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
      await _commit(
        profileId,
        _failureToJson(failure),
        generation,
        isStillValid,
      );
    });
  }

  Future<void> removeFailure({
    required String profileId,
    required String path,
    required String fingerprint,
    int? timestampMs,
  }) => _synchronized(profileId, () async {
    final row = await _read(profileId, path, timestampMs);
    if (row?['kind'] != 'failure' || row?['fingerprint'] != fingerprint) {
      return;
    }
    final key = _key(profileId, path, timestampMs);
    _memory.remove(key);
    _volatileFailures.remove(key);
    try {
      final file = await _fileFor(profileId, path, timestampMs);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (error) {
      _warn(profileId, 'Could not remove the cached failure: $error');
    }
  });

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

  Future<Map<String, dynamic>?> _read(
    String profileId,
    String path,
    int? timestampMs,
  ) async {
    if (_deletedProfiles.contains(profileId)) {
      return null;
    }
    final key = _key(profileId, path, timestampMs);
    final cached = _volatileFailures[key] ?? _memory.remove(key);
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
      _remember(key, decoded);
      return decoded;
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
    int generation,
    bool Function()? isStillValid,
  ) async {
    bool valid() => _valid(profileId, generation, isStillValid);
    if (!valid()) {
      return;
    }
    final path = row['path'] as String;
    final timestamp = row['timestampMs'] as int?;
    final key = _key(profileId, path, timestamp);
    File? temporary;
    try {
      final file = await _fileFor(profileId, path, timestamp);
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
      _remember(key, row);
    } catch (error) {
      if (valid()) {
        _remember(key, row);
        if (row['kind'] == 'failure') {
          _volatileFailures[key] = row;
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

  void _remember(String key, Map<String, dynamic> row) {
    _memory.remove(key);
    _memory[key] = row;
    while (_memory.length > maximumEntries) {
      _memory.remove(_memory.keys.first);
    }
  }

  bool _matches(
    Map<String, dynamic>? row,
    String fingerprint,
    String? recipe,
  ) =>
      row != null &&
      row['fingerprint'] == fingerprint &&
      (recipe == null || row['recipe'] == recipe);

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

Map<String, dynamic> _descriptionToJson(SimilarMediaCachedDescription value) =>
    {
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
    return SimilarMediaCachedFailure(
      path: row['path'] as String,
      fingerprint: row['fingerprint'] as String,
      recipe: row['recipe'] as String?,
      timestampMs: row['timestampMs'] as int?,
      message: _bounded(row['message'] as String, 2000),
      attemptedAt: DateTime.parse(row['at'] as String),
      stage: row['stage'] as String?,
      nativeErrorDomain: row['nativeErrorDomain'] as String?,
      nativeErrorCode: row['nativeErrorCode'] as int?,
      diagnosticDetails: row['diagnosticDetails'] as String?,
    );
  } catch (_) {
    return null;
  }
}

/// Builds a cache fingerprint from file metadata and the requested source
/// frame. The frame selection is part of identity so a full video and a
/// current-frame query cannot reuse one another's descriptors.
String similarMediaFingerprint({
  required int size,
  required DateTime lastModified,
  int? timestampMs,
}) => '$size:${lastModified.microsecondsSinceEpoch}:${timestampMs ?? 'all'}';
