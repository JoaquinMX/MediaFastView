import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_source.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/similar_media/data/services/similar_media_history_store.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_history_snapshot.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_issue.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_match.dart';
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

  test(
    'confirmation stat failure falls through to flush with a warning',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'similar-history-stat-',
      );
      addTearDown(() => root.delete(recursive: true));
      final store = SimilarMediaHistoryStore(rootDirectory: root);
      await store.saveLastMode('profile-a', SimilarMediaMode.subject);
      expect(store.warningFor('profile-a'), isNull);

      // Replace the confirmed history directory with a regular file so the
      // skip-path confirmation stat on the last confirmed path throws
      // ENOTDIR (FileSystemException) instead of returning a status.
      final file = await _historyFile(root);
      final parent = file.parent;
      await parent.delete(recursive: true);
      await File(parent.path).writeAsString('Not a directory.');

      // Must not throw: the stat failure falls through to the normal _flush
      // path, which also fails here and publishes a storage warning — the
      // same degradation as any other persistence failure.
      await store.saveLastMode('profile-a', SimilarMediaMode.subject);
      expect(store.warningFor('profile-a'), isNotNull);
    },
  );

  test(
    'unknown on-disk lastMode token is normalized instead of skipped',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'similar-history-unknown-',
      );
      addTearDown(() => root.delete(recursive: true));
      final digest = sha256.convert(utf8.encode('profile-a')).toString();
      final file = File(
        '${root.path}/similar_media/history_$digest.json',
      );
      await file.parent.create(recursive: true);
      await file.writeAsString(
        jsonEncode(<String, dynamic>{
          'version': 1,
          'lastMode': 'mystery',
          'snapshots': <dynamic>[],
        }),
        flush: true,
      );

      final store = SimilarMediaHistoryStore(rootDirectory: root);
      // Unknown tokens still coerce for callers.
      expect(await store.loadLastMode('profile-a'), SimilarMediaMode.visual);
      await store.saveLastMode('profile-a', SimilarMediaMode.visual);

      // The stale token must be rewritten, not skipped: a fresh read sees a
      // clean visual token.
      final rewritten =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      expect(rewritten['lastMode'], SimilarMediaMode.visual.name);
      final reopened = SimilarMediaHistoryStore(rootDirectory: root);
      expect(
        await reopened.loadLastMode('profile-a'),
        SimilarMediaMode.visual,
      );
    },
  );

  test(
    'over-limit history records are ignored with a warning and rewritten on next save',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'similar-history-overlimit-',
      );
      addTearDown(() => root.delete(recursive: true));
      final store = SimilarMediaHistoryStore(rootDirectory: root);
      await store.save(_snapshot('profile-a'));

      // Replace the valid record with a valid-but-over-limit one: one
      // snapshot whose issue payload pushes the file past the load gate.
      final file = await _historyFile(root);
      final record =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final first = Map<String, dynamic>.from(
        (record['snapshots'] as List).first as Map,
      );
      first['issues'] = <dynamic>[
        <String, dynamic>{
          'kind': 'nativeFailure',
          'message': 'x' * (33 * 1024 * 1024),
        },
      ];
      record['snapshots'] = <dynamic>[first];
      await file.writeAsString(jsonEncode(record), flush: true);
      expect(await file.length(), greaterThan(32 * 1024 * 1024));

      // The oversized record is ignored (not thrown, not loaded): the load
      // degrades exactly like the cache store with a profile warning.
      final fresh = SimilarMediaHistoryStore(rootDirectory: root);
      expect(await fresh.load('profile-a'), isEmpty);
      expect(fresh.warningFor('profile-a'), contains('exceeds its limit'));

      // The next atomic flush rewrites a valid record and clears the warning.
      await fresh.save(_snapshot('profile-a'));
      expect(fresh.warningFor('profile-a'), isNull);
      final reopened = SimilarMediaHistoryStore(rootDirectory: root);
      final loaded = await reopened.load('profile-a');
      expect(loaded, hasLength(1));
      expect(loaded.single.id, 'snapshot-1');
    },
  );

  test(
    'a full twenty-snapshot maximum-field record loads below the size gate',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'similar-history-max-',
      );
      addTearDown(() => root.delete(recursive: true));
      final store = SimilarMediaHistoryStore(rootDirectory: root);
      for (var index = 0; index < 20; index++) {
        await store.save(_largeSnapshot('profile-a', index));
      }
      expect(await store.load('profile-a'), hasLength(20));

      // The legitimate maximum stays comfortably below the load gate, so the
      // size check cannot reject real records: 32 MiB mirrors the store bound.
      final file = await _historyFile(root);
      expect(await file.length(), lessThan(32 * 1024 * 1024));

      final reopened = SimilarMediaHistoryStore(rootDirectory: root);
      expect(await reopened.load('profile-a'), hasLength(20));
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

SimilarMediaHistorySnapshot _largeSnapshot(String profileId, int index) {
  final source = ImageLookupSource(
    path: '/source-$index.jpg',
    name: 'source-$index.jpg',
    size: 1,
    lastModified: DateTime.utc(2026),
    mediaType: MediaType.image,
    // Security-scoped bookmark payloads vary into multi-KB: the dominant
    // variable-length field of a legitimate record.
    bookmarkData: 'b' * 8192,
  );
  return SimilarMediaHistorySnapshot(
    id: 'snapshot-$index',
    profileId: profileId,
    createdAt: DateTime.utc(2026, 1, 1).add(Duration(seconds: index)),
    query: SimilarMediaQuery(
      source: SimilarMediaSource(media: source),
      mode: SimilarMediaMode.visual,
    ),
    matches: <SimilarMediaMatch>[
      for (var matchIndex = 0; matchIndex < 10; matchIndex++)
        SimilarMediaMatch(
          media: MediaEntity(
            id: 'match-$index-$matchIndex',
            path: '/match-$index-$matchIndex.jpg',
            name: 'match-$index-$matchIndex.jpg',
            type: MediaType.image,
            size: 2,
            lastModified: DateTime.utc(2026),
            tagIds: const <String>[],
            directoryId: 'library',
            bookmarkData: 'm' * 2048,
          ),
          distance: 0.1,
          sharedSubjects: const <String>['coast', 'sunset'],
        ),
    ],
    issues: <SimilarMediaIssue>[
      for (var issueIndex = 0; issueIndex < 5; issueIndex++)
        SimilarMediaIssue(
          kind: SimilarMediaIssueKind.nativeFailure,
          message: 'Candidate $issueIndex failed.',
          mediaId: 'issue-$index-$issueIndex',
          mediaPath: '/issue-$index-$issueIndex.jpg',
          diagnosticDetails: 'x' * 4096,
        ),
    ],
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
