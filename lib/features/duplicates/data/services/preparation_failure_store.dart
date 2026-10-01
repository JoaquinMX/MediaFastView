import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/entities/video_preparation_failure.dart';

/// Profile-scoped persistence for the latest video preparation failure.
///
/// This store deliberately lives beside Isar rather than inside it. A database
/// write outage must not erase the diagnostic that explains a failed video.
/// Writes are atomic and all free-form text is bounded by the domain record.
/// When the support directory is unavailable, the current process retains a
/// memory fallback and exposes [storageWarning] to the progress/report UI.
class PreparationFailureStore {
  PreparationFailureStore({
    Directory? rootDirectory,
    Future<Directory> Function()? directoryResolver,
  }) : _rootDirectory = rootDirectory,
       _directoryResolver = directoryResolver ?? getApplicationSupportDirectory;

  final Directory? _rootDirectory;
  final Future<Directory> Function() _directoryResolver;
  final Map<String, Map<String, VideoPreparationFailure>> _memory =
      <String, Map<String, VideoPreparationFailure>>{};
  final Set<String> _loadedProfiles = <String>{};
  final Map<String, Future<void>> _profileOperations = <String, Future<void>>{};
  final Map<String, int> _profileGenerations = <String, int>{};
  String? _storageWarning;

  /// The current write generation for [profileId].
  ///
  /// A caller captures this before starting asynchronous preparation work and
  /// passes it back to mutations. Clearing or deleting a profile advances the
  /// generation immediately, so work that completes later cannot recreate a
  /// diagnostic record.
  int generationFor(String profileId) => _profileGenerations[profileId] ?? 0;

  /// A warning explaining why diagnostics may not survive a restart.
  String? get storageWarning => _storageWarning;

  /// Returns records for [profileId], optionally limited to one pipeline.
  Future<List<VideoPreparationFailure>> getFailures({
    required String profileId,
    VideoPreparationPipeline? pipeline,
  }) async {
    return _synchronized(profileId, () async {
      await _loadProfile(profileId);
      final records =
          _memory[profileId]?.values ?? const <VideoPreparationFailure>[];
      final filtered = pipeline == null
          ? records
          : records.where((record) => record.pipeline == pipeline);
      final result = filtered.toList(growable: false)
        ..sort(
          (first, second) => second.attemptedAt.compareTo(first.attemptedAt),
        );
      return result;
    });
  }

  /// Reads the latest record for one video and pipeline.
  Future<VideoPreparationFailure?> getFailure({
    required String profileId,
    required String mediaId,
    required VideoPreparationPipeline pipeline,
  }) async {
    return _synchronized(profileId, () async {
      await _loadProfile(profileId);
      return _memory[profileId]?['$mediaId|${pipeline.name}'];
    });
  }

  /// Stores the latest bounded record for its video and pipeline.
  Future<void> saveFailure({
    required String profileId,
    required VideoPreparationFailure failure,
    int? expectedGeneration,
    bool Function()? isStillValid,
  }) async {
    await _synchronized(profileId, () async {
      if (!_isCurrentGeneration(profileId, expectedGeneration)) {
        return;
      }
      await _loadProfile(profileId);
      if (!_isCurrentGeneration(profileId, expectedGeneration)) {
        return;
      }
      if (isStillValid != null && !isStillValid()) {
        return;
      }
      final records = <String, VideoPreparationFailure>{
        ...?_memory[profileId],
        failure.key: failure,
      };
      final result = await _flushProfile(
        profileId,
        records: records,
        isStillValid: isStillValid,
        expectedGeneration: expectedGeneration,
      );
      if (result == _FailureStoreWriteResult.invalid) {
        return;
      }
      if (result == _FailureStoreWriteResult.failed &&
          (!_isCurrentGeneration(profileId, expectedGeneration) ||
              (isStillValid != null && !isStillValid()))) {
        return;
      }
      // The atomic rename is the commit boundary. A committed staged record is
      // mirrored in memory even if cancellation arrives immediately after it;
      // only a write that failed before commit uses the validity check below.
      _memory[profileId] = records;
    });
  }

  /// Removes a record after successful preparation.
  Future<void> removeFailure({
    required String profileId,
    required String mediaId,
    required VideoPreparationPipeline pipeline,
    int? expectedGeneration,
  }) async {
    await _synchronized(profileId, () async {
      if (!_isCurrentGeneration(profileId, expectedGeneration)) {
        return;
      }
      await _loadProfile(profileId);
      if (!_isCurrentGeneration(profileId, expectedGeneration)) {
        return;
      }
      final removed = _memory[profileId]?.remove('$mediaId|${pipeline.name}');
      if (removed != null) {
        await _flushProfile(profileId);
      }
    });
  }

  /// Deletes every diagnostic belonging to [profileId].
  Future<void> clearProfile(String profileId) async {
    _profileGenerations[profileId] = generationFor(profileId) + 1;
    await _synchronized(profileId, () async {
      await _loadProfile(profileId);
      _memory.remove(profileId);
      _loadedProfiles.add(profileId);
      try {
        final file = await _fileFor(profileId);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (error) {
        _warn('Could not remove preparation diagnostics: $error');
      }
    });
  }

  /// Deletes diagnostics for one pipeline and advances its write generation.
  Future<void> clearPipeline(
    String profileId,
    VideoPreparationPipeline pipeline,
  ) async {
    _profileGenerations[profileId] = generationFor(profileId) + 1;
    await _synchronized(profileId, () async {
      await _loadProfile(profileId);
      final records = _memory[profileId];
      if (records == null || records.isEmpty) {
        return;
      }
      final before = records.length;
      records.removeWhere((key, record) => record.pipeline == pipeline);
      if (records.length != before) {
        await _flushProfile(profileId);
      }
    });
  }

  /// Deletes one pipeline's diagnostics for every profile on disk.
  ///
  /// Maximum-precision indexes are shared by profiles, so clearing that index
  /// must not leave stale suppression records attached to an inactive profile.
  Future<void> clearPipelineForAllProfiles(
    VideoPreparationPipeline pipeline,
  ) async {
    final profiles = <String>{..._loadedProfiles};
    profiles.addAll(await _storedProfileIds());
    await Future.wait(
      profiles.map((profileId) => clearPipeline(profileId, pipeline)),
    );
  }

  /// Removes records for videos no longer in the profile or whose source
  /// fingerprint has changed. The next preparation can then try them again.
  Future<void> prune({
    required String profileId,
    required Iterable<({String id, String fingerprint})> currentVideos,
    Set<VideoPreparationPipeline>? pipelines,
    int? expectedGeneration,
  }) async {
    await _synchronized(profileId, () async {
      if (!_isCurrentGeneration(profileId, expectedGeneration)) {
        return;
      }
      await _loadProfile(profileId);
      if (!_isCurrentGeneration(profileId, expectedGeneration)) {
        return;
      }
      final current = <String, String>{
        for (final video in currentVideos) video.id: video.fingerprint,
      };
      final records = _memory[profileId];
      if (records == null || records.isEmpty) {
        return;
      }
      final before = records.length;
      records.removeWhere((key, record) {
        if (pipelines != null && !pipelines.contains(record.pipeline)) {
          return false;
        }
        return current[record.mediaId] != record.sourceFingerprint;
      });
      if (records.length != before) {
        await _flushProfile(profileId);
      }
    });
  }

  /// Convenience alias used by profile lifecycle code.
  Future<void> deleteProfile(String profileId) => clearProfile(profileId);

  Future<void> _loadProfile(String profileId) async {
    if (_loadedProfiles.contains(profileId)) {
      return;
    }
    _loadedProfiles.add(profileId);
    try {
      final file = await _fileFor(profileId);
      if (!await file.exists()) {
        return;
      }
      final decoded = jsonDecode(await file.readAsString());
      final rawRecords = decoded is Map ? decoded['failures'] : decoded;
      if (rawRecords is! List) {
        return;
      }
      final records = <String, VideoPreparationFailure>{};
      for (final raw in rawRecords) {
        final record = VideoPreparationFailure.fromJson(raw);
        if (record != null) {
          records[record.key] = record;
        }
      }
      _memory[profileId] = records;
    } catch (error) {
      _warn('Could not load preparation diagnostics: $error');
    }
  }

  Future<_FailureStoreWriteResult> _flushProfile(
    String profileId, {
    Map<String, VideoPreparationFailure>? records,
    bool Function()? isStillValid,
    int? expectedGeneration,
  }) async {
    final valuesByKey =
        records ??
        _memory[profileId] ??
        const <String, VideoPreparationFailure>{};
    try {
      final file = await _fileFor(profileId);
      await file.parent.create(recursive: true);
      final temp = File('${file.path}.tmp');
      final values = valuesByKey.values.toList(growable: false)
        ..sort(
          (first, second) => second.attemptedAt.compareTo(first.attemptedAt),
        );
      await temp.writeAsString(
        jsonEncode(<String, dynamic>{
          'version': 1,
          'failures': values.map((record) => record.toJson()).toList(),
        }),
        flush: true,
      );
      if (!_isCurrentGeneration(profileId, expectedGeneration) ||
          (isStillValid != null && !isStillValid())) {
        try {
          if (await temp.exists()) {
            await temp.delete();
          }
        } catch (_) {
          // The abandoned temporary file cannot affect the committed record.
        }
        return _FailureStoreWriteResult.invalid;
      }
      await temp.rename(file.path);
      return _FailureStoreWriteResult.committed;
    } catch (error) {
      // The memory map is deliberately retained so a report remains useful in
      // this session, even though this warning means restart persistence failed.
      _warn('Could not save preparation diagnostics: $error');
      return _FailureStoreWriteResult.failed;
    }
  }

  bool _isCurrentGeneration(String profileId, int? expectedGeneration) {
    return expectedGeneration == null ||
        expectedGeneration == generationFor(profileId);
  }

  Future<File> _fileFor(String profileId) async {
    final root =
        _rootDirectory ??
        Directory(
          p.join((await _directoryResolver()).path, 'preparation_failures'),
        );
    // Base64 URL encoding is reversible and prevents distinct profile ids such
    // as `a/b` and `a_b` from sharing one diagnostic file.
    final encodedProfileId = base64Url
        .encode(utf8.encode(profileId))
        .replaceAll('=', '');
    return File(p.join(root.path, '$encodedProfileId.json'));
  }

  Future<Set<String>> _storedProfileIds() async {
    try {
      final root =
          _rootDirectory ??
          Directory(
            p.join((await _directoryResolver()).path, 'preparation_failures'),
          );
      if (!await root.exists()) {
        return <String>{};
      }
      final profiles = <String>{};
      await for (final entity in root.list()) {
        if (entity is! File || !entity.path.endsWith('.json')) {
          continue;
        }
        final encoded = p.basenameWithoutExtension(entity.path);
        final padded = encoded.padRight((encoded.length + 3) ~/ 4 * 4, '=');
        try {
          profiles.add(utf8.decode(base64Url.decode(padded)));
        } on FormatException {
          // Ignore files that do not belong to this store.
        }
      }
      return profiles;
    } catch (error) {
      _warn('Could not enumerate preparation diagnostics: $error');
      return <String>{};
    }
  }

  Future<T> _synchronized<T>(
    String profileId,
    Future<T> Function() action,
  ) async {
    final previous = _profileOperations[profileId] ?? Future<void>.value();
    final operation = previous.catchError((_) {}).then((_) => action());
    final marker = operation.then<void>((_) {});
    _profileOperations[profileId] = marker;
    try {
      return await operation;
    } finally {
      if (identical(_profileOperations[profileId], marker)) {
        _profileOperations.remove(profileId);
      }
    }
  }

  void _warn(String message) {
    _storageWarning = message.length <= VideoPreparationFailure.maxTextLength
        ? message
        : message.substring(0, VideoPreparationFailure.maxTextLength);
  }
}

enum _FailureStoreWriteResult { committed, invalid, failed }
