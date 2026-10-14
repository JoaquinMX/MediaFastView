import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/similar_media/data/services/similar_media_cache_store.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_descriptor.dart';

void main() {
  test(
    'unavailable storage keeps session failures beyond memory limit',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'similar-unavailable-',
      );
      addTearDown(() => root.delete(recursive: true));
      final occupied = File('${root.path}/occupied');
      await occupied.writeAsString('Not a directory.');
      final store = SimilarMediaCacheStore(
        rootDirectory: Directory(occupied.path),
        maximumEntries: 1,
      );
      for (var index = 0; index < 3; index++) {
        await store.writeFailure(
          profileId: 'travel',
          failure: SimilarMediaCachedFailure(
            path: '/video$index.mp4',
            fingerprint: 'v1',
            recipe: 'recipe1',
            message: 'Cannot open video.',
            attemptedAt: DateTime.utc(2026, 10, 5),
          ),
        );
      }
      expect(store.warningFor('travel'), contains('may not survive restart'));
      expect(store.warningFor('another-profile'), isNull);
      for (var index = 0; index < 3; index++) {
        expect(
          await store.readFailure(
            profileId: 'travel',
            path: '/video$index.mp4',
            fingerprint: 'v1',
            recipe: 'recipe1',
          ),
          isNotNull,
        );
      }
    },
  );

  test(
    'incomplete descriptions are rejected without poisoning later writes',
    () async {
      final root = await Directory.systemTemp.createTemp('similar-incomplete-');
      addTearDown(() => root.delete(recursive: true));
      final store = SimilarMediaCacheStore(rootDirectory: root);
      await expectLater(
        store.writeDescription(
          profileId: 'travel',
          description: SimilarMediaCachedDescription(
            path: '/video.mp4',
            fingerprint: 'v1',
            recipe: 'recipe1',
            descriptor: SimilarMediaDescriptor(
              recipe: 'recipe1',
              visualDescriptors: const [],
              subjects: const {'coast': 0.8},
            ),
          ),
        ),
        throwsFormatException,
      );
      await store.writeFailure(profileId: 'travel', failure: _failure());
      expect(
        await store.readFailure(
          profileId: 'travel',
          path: '/video.mp4',
          fingerprint: 'v1',
        ),
        isNotNull,
      );
      expect(
        await store.readDescription(
          profileId: 'travel',
          path: '/video.mp4',
          fingerprint: 'v1',
        ),
        isNull,
      );
    },
  );

  test(
    'cancellation during storage resolution cannot record a failure',
    () async {
      final root = await Directory.systemTemp.createTemp('similar-cancel-');
      addTearDown(() => root.delete(recursive: true));
      final resolving = Completer<void>();
      final release = Completer<Directory>();
      var valid = true;
      final store = SimilarMediaCacheStore(
        directoryResolver: () {
          resolving.complete();
          return release.future;
        },
      );
      final writing = store.writeFailure(
        profileId: 'travel',
        failure: _failure(),
        isStillValid: () => valid,
      );
      await resolving.future;
      valid = false;
      release.complete(root);
      await writing;
      final reopened = SimilarMediaCacheStore(rootDirectory: root);
      expect(
        await reopened.readFailure(
          profileId: 'travel',
          path: '/video.mp4',
          fingerprint: 'v1',
        ),
        isNull,
      );
    },
  );

  test(
    'clearing invalidates pending writes and deleting blocks delayed ones',
    () async {
      final root = await Directory.systemTemp.createTemp('similar-clear-');
      addTearDown(() => root.delete(recursive: true));
      final resolving = Completer<void>();
      final release = Completer<Directory>();
      final store = SimilarMediaCacheStore(
        directoryResolver: () {
          if (!resolving.isCompleted) {
            resolving.complete();
          }
          return release.future;
        },
      );
      final writing = store.writeFailure(
        profileId: 'travel',
        failure: _failure(),
      );
      await resolving.future;
      final clearing = store.clearProfile('travel');
      release.complete(root);
      await writing;
      await clearing;
      expect(
        await store.readFailure(
          profileId: 'travel',
          path: '/video.mp4',
          fingerprint: 'v1',
        ),
        isNull,
      );
      await store.writeFailure(profileId: 'travel', failure: _failure());
      expect(
        await store.readFailure(
          profileId: 'travel',
          path: '/video.mp4',
          fingerprint: 'v1',
        ),
        isNotNull,
      );
      await store.deleteProfile('travel');
      await store.writeFailure(profileId: 'travel', failure: _failure());
      final reopened = SimilarMediaCacheStore(rootDirectory: root);
      expect(
        await reopened.readFailure(
          profileId: 'travel',
          path: '/video.mp4',
          fingerprint: 'v1',
        ),
        isNull,
      );
    },
  );

  test(
    'success replaces failure while recipe and source changes invalidate it',
    () async {
      final root = await Directory.systemTemp.createTemp('similar-recovery-');
      addTearDown(() => root.delete(recursive: true));
      final store = SimilarMediaCacheStore(rootDirectory: root);
      await store.writeFailure(profileId: 'travel', failure: _failure());
      final reopened = SimilarMediaCacheStore(rootDirectory: root);
      final failure = await reopened.readFailure(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
      );
      expect(failure!.nativeErrorDomain, 'AVFoundationErrorDomain');
      expect(failure.nativeErrorCode, -11829);
      expect(failure.diagnosticDetails, contains('-12848'));
      expect(
        await reopened.readFailure(
          profileId: 'travel',
          path: '/video.mp4',
          fingerprint: 'v2',
          recipe: 'recipe1',
        ),
        isNull,
      );
      expect(
        await reopened.readFailure(
          profileId: 'travel',
          path: '/video.mp4',
          fingerprint: 'v1',
          recipe: 'recipe2',
        ),
        isNull,
      );
      await reopened.writeDescription(
        profileId: 'travel',
        description: SimilarMediaCachedDescription(
          path: '/video.mp4',
          fingerprint: 'v1',
          recipe: 'recipe1',
          descriptor: SimilarMediaDescriptor(
            recipe: 'recipe1',
            visualDescriptors: [
              Uint8List.fromList([1, 2, 3]),
            ],
            subjects: const {'coast': 0.8},
            durationMs: 10000,
            frameTimestampsMs: const [4200],
          ),
        ),
      );
      final recovered = SimilarMediaCacheStore(rootDirectory: root);
      expect(
        await recovered.readFailure(
          profileId: 'travel',
          path: '/video.mp4',
          fingerprint: 'v1',
        ),
        isNull,
      );
      final descriptor = await recovered.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
      );
      expect(descriptor!.descriptor.durationMs, 10000);
      expect(descriptor.descriptor.frameTimestampsMs, [4200]);
      expect(
        await recovered.readDescription(
          profileId: 'travel',
          path: '/video.mp4',
          fingerprint: 'v1',
          timestampMs: 4200,
        ),
        isNull,
      );
    },
  );

  test('disk descriptions survive eviction from the memory cache', () async {
    final root = await Directory.systemTemp.createTemp('similar-cache-');
    addTearDown(() => root.delete(recursive: true));
    final store = SimilarMediaCacheStore(
      rootDirectory: root,
      maximumEntries: 2,
    );
    for (var index = 0; index < 4; index++) {
      await store.writeDescription(
        profileId: 'travel',
        description: SimilarMediaCachedDescription(
          path: '/photos/$index.jpg',
          fingerprint: 'version-$index',
          recipe: 'test-recipe',
          descriptor: SimilarMediaDescriptor(
            recipe: 'test-recipe',
            visualDescriptors: <Uint8List>[
              Uint8List.fromList(<int>[index, 1]),
            ],
            subjects: const <String, double>{'coast': 0.8},
          ),
        ),
      );
    }
    final reopened = SimilarMediaCacheStore(
      rootDirectory: root,
      maximumEntries: 2,
    );
    for (var index = 0; index < 4; index++) {
      final cached = await reopened.readDescription(
        profileId: 'travel',
        path: '/photos/$index.jpg',
        fingerprint: 'version-$index',
        recipe: 'test-recipe',
      );
      expect(
        cached,
        isNotNull,
        reason: 'Disk entry $index must remain reusable.',
      );
      expect(cached!.descriptor.subjects['coast'], 0.8);
    }
  });

  test(
    'failure suppression survives more entries than the memory limit',
    () async {
      final root = await Directory.systemTemp.createTemp('similar-failures-');
      addTearDown(() => root.delete(recursive: true));
      final store = SimilarMediaCacheStore(
        rootDirectory: root,
        maximumEntries: 2,
      );
      final attempted = DateTime.utc(2026, 10, 4);
      for (var index = 0; index < 4; index++) {
        await store.writeFailure(
          profileId: 'travel',
          failure: SimilarMediaCachedFailure(
            path: '/videos/$index.mp4',
            fingerprint: 'version-$index',
            recipe: 'test-recipe',
            message: 'AVFoundation could not open this container.',
            attemptedAt: attempted,
          ),
        );
      }
      expect(store.storageWarning, isNull);
      final reopened = SimilarMediaCacheStore(
        rootDirectory: root,
        maximumEntries: 2,
      );
      for (var index = 0; index < 4; index++) {
        final failure = await reopened.readFailure(
          profileId: 'travel',
          path: '/videos/$index.mp4',
          fingerprint: 'version-$index',
          recipe: 'test-recipe',
        );
        expect(
          failure,
          isNotNull,
          reason: 'Failure $index must remain suppressed.',
        );
        expect(failure!.attemptedAt, attempted);
      }
      expect(
        await reopened.readFailure(
          profileId: 'another-profile',
          path: '/videos/0.mp4',
          fingerprint: 'version-0',
          recipe: 'test-recipe',
        ),
        isNull,
      );
    },
  );
}

SimilarMediaCachedFailure _failure() => SimilarMediaCachedFailure(
  path: '/video.mp4',
  fingerprint: 'v1',
  recipe: 'recipe1',
  message: 'Cannot open video.',
  attemptedAt: DateTime.utc(2026, 10, 5),
  stage: 'opening',
  nativeErrorDomain: 'AVFoundationErrorDomain',
  nativeErrorCode: -11829,
  diagnosticDetails: 'Underlying error: -12848',
);
