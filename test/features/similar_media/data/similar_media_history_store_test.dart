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

  test(
    'unchanged last mode skips redundant writes but retries after failure',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'similar-history-suppress-',
      );
      addTearDown(() => root.delete(recursive: true));
      var failPersistence = true;
      var resolutions = 0;
      final store = SimilarMediaHistoryStore(
        directoryResolver: () async {
          resolutions++;
          if (failPersistence) {
            throw StateError('history unavailable');
          }
          return root;
        },
      );

      await store.saveLastMode('profile-a', SimilarMediaMode.subject);
      expect(await store.loadLastMode('profile-a'), SimilarMediaMode.subject);
      expect(store.warningFor('profile-a'), isNotNull);
      final afterFailure = resolutions;
      // A failed persistence must not be suppressed: retrying the same mode
      // still attempts the write.
      await store.saveLastMode('profile-a', SimilarMediaMode.subject);
      expect(resolutions, greaterThan(afterFailure));
      // The retry succeeds once storage recovers and clears the warning.
      failPersistence = false;
      await store.saveLastMode('profile-a', SimilarMediaMode.subject);
      expect(store.warningFor('profile-a'), isNull);
      // An unchanged, already-persisted mode performs no further IO.
      final afterPersist = resolutions;
      await store.saveLastMode('profile-a', SimilarMediaMode.subject);
      expect(resolutions, afterPersist);
      // A changed mode always persists.
      await store.saveLastMode('profile-a', SimilarMediaMode.visual);
      expect(resolutions, greaterThan(afterPersist));
      final reopened = SimilarMediaHistoryStore(rootDirectory: root);
      expect(await reopened.loadLastMode('profile-a'), SimilarMediaMode.visual);
    },
  );

  test(
    'same-mode saveLastMode retries a snapshot flush lost to a failed save',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'similar-history-snapshot-retry-',
      );
      addTearDown(() => root.delete(recursive: true));
      var failPersistence = false;
      var resolutions = 0;
      final store = SimilarMediaHistoryStore(
        directoryResolver: () async {
          resolutions++;
          if (failPersistence) {
            throw StateError('history unavailable');
          }
          return root;
        },
      );

      await store.saveLastMode('profile-a', SimilarMediaMode.subject);
      expect(store.warningFor('profile-a'), isNull);

      // The snapshot reaches memory but its flush fails, leaving the
      // previous history file on disk with the same persisted mode.
      failPersistence = true;
      await store.save(_snapshot('profile-a'));
      expect(store.warningFor('profile-a'), isNotNull);

      // Storage recovers, but the mode is unchanged: without payload
      // dirtiness tracking this call would hit the exists-check fast path
      // and the memory-only snapshot would be lost on restart.
      failPersistence = false;
      await store.saveLastMode('profile-a', SimilarMediaMode.subject);

      final reopened = SimilarMediaHistoryStore(rootDirectory: root);
      expect(await reopened.load('profile-a'), hasLength(1));
      expect(
        await reopened.loadLastMode('profile-a'),
        SimilarMediaMode.subject,
      );
      // The retry persisted, so a further unchanged save skips IO again.
      final afterRetry = resolutions;
      await store.saveLastMode('profile-a', SimilarMediaMode.subject);
      expect(resolutions, afterRetry);
    },
  );

  test(
    'same-mode saveLastMode re-flushes after external content replacement',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'similar-history-replace-',
      );
      addTearDown(() => root.delete(recursive: true));
      final store = SimilarMediaHistoryStore(rootDirectory: root);
      await store.saveLastMode('profile-a', SimilarMediaMode.subject);

      final file = await _historyFile(root);
      // Externally replace the history file with different content under the
      // same name: existence alone would treat it as persisted, so the
      // length/mtime check must force one re-flush instead of skipping.
      await file.writeAsString(
        '{"version":1,"lastMode":"visual","snapshots":[]}',
        flush: true,
      );
      await store.saveLastMode('profile-a', SimilarMediaMode.subject);

      final reopened = SimilarMediaHistoryStore(rootDirectory: root);
      expect(
        await reopened.loadLastMode('profile-a'),
        SimilarMediaMode.subject,
      );
      // The deletion case still re-flushes instead of skipping.
      await file.delete();
      await store.saveLastMode('profile-a', SimilarMediaMode.subject);
      final afterDelete = SimilarMediaHistoryStore(rootDirectory: root);
      expect(
        await afterDelete.loadLastMode('profile-a'),
        SimilarMediaMode.subject,
      );
    },
  );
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

Future<File> _historyFile(Directory root) async {
  await for (final entity in root.list(recursive: true, followLinks: false)) {
    if (entity is File && entity.path.endsWith('.json')) {
      return entity;
    }
  }
  throw StateError('Expected a history file.');
}
