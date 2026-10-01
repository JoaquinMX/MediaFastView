import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/data/services/preparation_failure_store.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_preparation_failure.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

MediaEntity _video(String id) => MediaEntity(
  id: id,
  path: '/videos/$id.mp4',
  name: '$id.mp4',
  directoryId: 'directory',
  type: MediaType.video,
  size: 100,
  lastModified: DateTime(2024),
  tagIds: const <String>[],
  bookmarkData: null,
);

VideoPreparationFailure _failure(String id, {DateTime? attemptedAt}) {
  final video = _video(id);
  return VideoPreparationFailure(
    mediaId: video.id,
    path: video.path,
    name: video.name,
    pipeline: VideoPreparationPipeline.mediaMatches,
    stage: VideoPreparationStage.opening,
    sourceFingerprint: 'fingerprint-$id',
    attemptedAt: attemptedAt ?? DateTime(2024),
    explanation: 'Could not open the video.',
  );
}

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('preparation-failures-');
  });

  tearDown(() async {
    if (await root.exists()) {
      await root.delete(recursive: true);
    }
  });

  test('persists records with profile isolation and reloads them', () async {
    final first = PreparationFailureStore(rootDirectory: root);
    await first.saveFailure(profileId: 'profile/one', failure: _failure('one'));
    await first.saveFailure(profileId: 'profile_two', failure: _failure('two'));

    final reloaded = PreparationFailureStore(rootDirectory: root);
    expect(
      (await reloaded.getFailures(profileId: 'profile/one')).single.mediaId,
      'one',
    );
    expect(
      (await reloaded.getFailures(profileId: 'profile_two')).single.mediaId,
      'two',
    );
    expect(await reloaded.getFailures(profileId: 'missing'), isEmpty);
  });

  test('retains more than 2000 records across restart', () async {
    final records = <Map<String, dynamic>>[
      for (var index = 0; index < 2025; index++)
        _failure(
          '$index',
          attemptedAt: DateTime(2024).add(Duration(seconds: index)),
        ).toJson(),
    ];
    final encodedProfileId = base64Url
        .encode(utf8.encode('profile'))
        .replaceAll('=', '');
    await File('${root.path}/$encodedProfileId.json').writeAsString(
      jsonEncode(<String, dynamic>{'version': 1, 'failures': records}),
    );

    final store = PreparationFailureStore(rootDirectory: root);
    expect(await store.getFailures(profileId: 'profile'), hasLength(2025));
    await store.saveFailure(
      profileId: 'profile',
      failure: _failure('new', attemptedAt: DateTime(2025)),
    );

    final reloaded = PreparationFailureStore(rootDirectory: root);
    final persisted = await reloaded.getFailures(profileId: 'profile');
    expect(persisted, hasLength(2026));
    expect(persisted.first.mediaId, 'new');
  });

  test('does not let a stale write recreate cleared diagnostics', () async {
    final store = PreparationFailureStore(rootDirectory: root);
    final generation = store.generationFor('profile');
    await store.clearProfile('profile');
    await store.saveFailure(
      profileId: 'profile',
      failure: _failure('stale'),
      expectedGeneration: generation,
    );

    expect(await store.getFailures(profileId: 'profile'), isEmpty);
  });

  test('retains an in-memory diagnostic when file storage fails', () async {
    final store = PreparationFailureStore(
      directoryResolver: () async => throw const FileSystemException('offline'),
    );
    await store.saveFailure(profileId: 'profile', failure: _failure('memory'));

    expect(
      (await store.getFailures(profileId: 'profile')).single.mediaId,
      'memory',
    );
    expect(store.storageWarning, contains('offline'));
  });

  test(
    'queued invalid save preserves the prior record after cancellation',
    () async {
      final prior = _failure('video');
      final diagnosticsRoot = Directory('${root.path}/preparation_failures');
      final seed = PreparationFailureStore(rootDirectory: diagnosticsRoot);
      await seed.saveFailure(profileId: 'profile', failure: prior);

      final directoryReady = Completer<Directory>();
      final store = PreparationFailureStore(
        directoryResolver: () => directoryReady.future,
      );
      final replacement = _failure('video', attemptedAt: DateTime(2025));
      var valid = true;
      final pending = store.saveFailure(
        profileId: 'profile',
        failure: replacement,
        isStillValid: () => valid,
      );
      await Future<void>.delayed(Duration.zero);
      valid = false;
      directoryReady.complete(root);
      await pending;

      expect(
        (await store.getFailure(
          profileId: 'profile',
          mediaId: 'video',
          pipeline: VideoPreparationPipeline.mediaMatches,
        ))!.attemptedAt,
        prior.attemptedAt,
      );
      final reloaded = PreparationFailureStore(rootDirectory: diagnosticsRoot);
      expect(
        (await reloaded.getFailure(
          profileId: 'profile',
          mediaId: 'video',
          pipeline: VideoPreparationPipeline.mediaMatches,
        ))!.attemptedAt,
        prior.attemptedAt,
      );
    },
  );

  test(
    'queued invalid save preserves the prior record after supersession',
    () async {
      final prior = _failure('video');
      final diagnosticsRoot = Directory('${root.path}/preparation_failures');
      final seed = PreparationFailureStore(rootDirectory: diagnosticsRoot);
      await seed.saveFailure(profileId: 'profile', failure: prior);

      final directoryReady = Completer<Directory>();
      final store = PreparationFailureStore(
        directoryResolver: () => directoryReady.future,
      );
      var current = true;
      final pending = store.saveFailure(
        profileId: 'profile',
        failure: _failure('video', attemptedAt: DateTime(2025)),
        isStillValid: () => current,
      );
      await Future<void>.delayed(Duration.zero);
      current = false;
      directoryReady.complete(root);
      await pending;

      final reloaded = PreparationFailureStore(rootDirectory: diagnosticsRoot);
      expect(
        (await reloaded.getFailure(
          profileId: 'profile',
          mediaId: 'video',
          pipeline: VideoPreparationPipeline.mediaMatches,
        ))!.attemptedAt,
        prior.attemptedAt,
      );
    },
  );
}
