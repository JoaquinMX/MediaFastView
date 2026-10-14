import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_source.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/similar_media/data/services/similar_media_history_store.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_history_snapshot.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_mode.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_query.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_source.dart';

void main() {
  test(
    'last mode persists even when history snapshots are not reused',
    () async {
      final root = await Directory.systemTemp.createTemp('similar-history-');
      addTearDown(() => root.delete(recursive: true));
      final store = SimilarMediaHistoryStore(rootDirectory: root);

      await store.saveLastMode('profile-a', SimilarMediaMode.subject);
      expect(await store.loadLastMode('profile-a'), SimilarMediaMode.subject);

      final reopened = SimilarMediaHistoryStore(rootDirectory: root);
      expect(
        await reopened.loadLastMode('profile-a'),
        SimilarMediaMode.subject,
      );
      expect(await reopened.load('profile-b'), isEmpty);
    },
  );

  test(
    'profile deletion blocks delayed history and clear allows reuse',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'similar-history-delete-',
      );
      addTearDown(() => root.delete(recursive: true));
      final store = SimilarMediaHistoryStore(rootDirectory: root);
      await store.deleteProfile('profile-a');
      await store.save(_snapshot('profile-a'));
      expect(await store.load('profile-a'), isEmpty);

      await store.clear('profile-a');
      await store.save(_snapshot('profile-a'));
      expect(await store.load('profile-a'), hasLength(1));
    },
  );

  test(
    'saving a snapshot does not overwrite the independently chosen mode',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'similar-history-mode-',
      );
      addTearDown(() => root.delete(recursive: true));
      final store = SimilarMediaHistoryStore(rootDirectory: root);

      await store.saveLastMode('profile-a', SimilarMediaMode.subject);
      await store.save(_snapshot('profile-a'));

      expect(await store.loadLastMode('profile-a'), SimilarMediaMode.subject);
    },
  );

  test('history storage failures expose a profile warning', () async {
    final store = SimilarMediaHistoryStore(
      directoryResolver: () async => throw StateError('history unavailable'),
    );

    expect(await store.load('profile-a'), isEmpty);
    expect(store.warningFor('profile-a'), contains('history unavailable'));
  });
}

SimilarMediaHistorySnapshot _snapshot(String profileId) {
  final source = ImageLookupSource(
    path: '/source.jpg',
    name: 'source.jpg',
    size: 1,
    lastModified: DateTime.utc(2026),
    mediaType: MediaType.image,
  );
  return SimilarMediaHistorySnapshot(
    id: 'snapshot-1',
    profileId: profileId,
    createdAt: DateTime.utc(2026),
    query: SimilarMediaQuery(
      source: SimilarMediaSource(media: source),
      mode: SimilarMediaMode.visual,
    ),
    matches: const [],
    issues: const [],
  );
}
