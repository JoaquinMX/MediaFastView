import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/similar_media/data/services/similar_media_cache_store.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_descriptor.dart';
import 'package:path/path.dart' as p;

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
    'volatile failure suppression stays bounded while retaining recent entries',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'similar-volatile-bound-',
      );
      addTearDown(() => root.delete(recursive: true));
      final occupied = File('${root.path}/occupied');
      await occupied.writeAsString('Not a directory.');
      const maximumEntries = 2;
      final store = SimilarMediaCacheStore(
        rootDirectory: Directory(occupied.path),
        maximumEntries: maximumEntries,
      );
      const limit = maximumEntries * 4;
      const total = limit + 4;
      for (var index = 0; index < total; index++) {
        await store.writeFailure(
          profileId: 'travel',
          failure: SimilarMediaCachedFailure(
            path: '/volatile$index.mp4',
            fingerprint: 'v1',
            recipe: 'recipe1',
            message: 'Cannot open video.',
            attemptedAt: DateTime.utc(2026, 10, 5),
          ),
        );
      }
      // The oldest insertions are evicted so memory cannot grow per file.
      for (var index = 0; index < total - limit; index++) {
        expect(
          await store.readFailure(
            profileId: 'travel',
            path: '/volatile$index.mp4',
            fingerprint: 'v1',
            recipe: 'recipe1',
          ),
          isNull,
          reason: 'Volatile entry $index should have been evicted.',
        );
      }
      // Recent failures still suppress retries for the session.
      for (var index = total - limit; index < total; index++) {
        expect(
          await store.readFailure(
            profileId: 'travel',
            path: '/volatile$index.mp4',
            fingerprint: 'v1',
            recipe: 'recipe1',
          ),
          isNotNull,
          reason: 'Recent volatile entry $index must still suppress.',
        );
      }
    },
  );

  test(
    'oversized records are rejected without poisoning the prior entry',
    () async {
      final root = await Directory.systemTemp.createTemp('similar-oversized-');
      addTearDown(() => root.delete(recursive: true));
      final store = SimilarMediaCacheStore(rootDirectory: root);
      await store.writeDescription(
        profileId: 'travel',
        description: _description(path: '/video.mp4', bytes: [1, 2, 3]),
      );
      // Built in-memory: no multi-MB media files are written to disk. The
      // base64 expansion pushes the encoded record past the 8MiB guard.
      final huge = Uint8List(7 * 1024 * 1024);
      await store.writeDescription(
        profileId: 'travel',
        description: SimilarMediaCachedDescription(
          path: '/huge.mp4',
          fingerprint: 'v1',
          recipe: 'recipe1',
          descriptor: SimilarMediaDescriptor(
            recipe: 'recipe1',
            visualDescriptors: [huge],
            subjects: const {'coast': 0.8},
          ),
        ),
      );
      // Rejection is signaled without throwing: the record never reaches
      // disk and a storage warning is recorded.
      expect(store.warningFor('travel'), contains('exceeds its limit'));
      final prior = await store.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
      );
      expect(prior, isNotNull);
      expect(prior!.descriptor.visualDescriptors.single, [1, 2, 3]);
      // The rejected record never reaches disk.
      final reopened = SimilarMediaCacheStore(rootDirectory: root);
      expect(
        await reopened.readDescription(
          profileId: 'travel',
          path: '/huge.mp4',
          fingerprint: 'v1',
          recipe: 'recipe1',
        ),
        isNull,
      );
      expect(
        await reopened.readDescription(
          profileId: 'travel',
          path: '/video.mp4',
          fingerprint: 'v1',
          recipe: 'recipe1',
        ),
        isNotNull,
      );
      // The store is not poisoned: the rejected key accepts a later write.
      await reopened.writeDescription(
        profileId: 'travel',
        description: _description(path: '/huge.mp4', bytes: [4, 5]),
      );
      final recovered = await reopened.readDescription(
        profileId: 'travel',
        path: '/huge.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
      );
      expect(recovered!.descriptor.visualDescriptors.single, [4, 5]);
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

  test(
    'warm resident reads survive disk deletion without re-decoding',
    () async {
      final root = await Directory.systemTemp.createTemp('similar-warm-');
      addTearDown(() => root.delete(recursive: true));
      final store = SimilarMediaCacheStore(rootDirectory: root);
      await store.writeDescription(
        profileId: 'travel',
        description: _description(path: '/warm.mp4', bytes: [1, 2, 3, 4]),
      );
      final first = await store.readDescription(
        profileId: 'travel',
        path: '/warm.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
      );
      expect(first, isNotNull);
      expect(first!.descriptor.visualDescriptors.single, [1, 2, 3, 4]);
      expect(first.descriptor.subjects['coast'], 0.8);
      await _deleteDiskJsonFiles(root);
      final second = await store.readDescription(
        profileId: 'travel',
        path: '/warm.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
      );
      expect(second, isNotNull);
      expect(second!.descriptor.visualDescriptors.single, [1, 2, 3, 4]);
      expect(second.descriptor.subjects['coast'], 0.8);
      // Defensive copies: repeated warm hits are equal but never identical,
      // so callers cannot poison the canonical bytes.
      expect(identical(first, second), isFalse);
      expect(
        identical(
          first.descriptor.visualDescriptors.single,
          second.descriptor.visualDescriptors.single,
        ),
        isFalse,
      );
      final cold = SimilarMediaCacheStore(rootDirectory: root);
      expect(
        await cold.readDescription(
          profileId: 'travel',
          path: '/warm.mp4',
          fingerprint: 'v1',
          recipe: 'recipe1',
        ),
        isNull,
      );
    },
  );

  test('caller byte mutation cannot poison later resident reads', () async {
    final root = await Directory.systemTemp.createTemp('similar-bytes-');
    addTearDown(() => root.delete(recursive: true));
    final store = SimilarMediaCacheStore(rootDirectory: root);
    final mutable = Uint8List.fromList([1, 2, 3]);
    await store.writeDescription(
      profileId: 'travel',
      description: SimilarMediaCachedDescription(
        path: '/video.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
        descriptor: SimilarMediaDescriptor(
          recipe: 'recipe1',
          visualDescriptors: [mutable],
          subjects: const {'coast': 0.8},
        ),
      ),
    );
    mutable[0] = 99;
    mutable[1] = 99;
    final first = await store.readDescription(
      profileId: 'travel',
      path: '/video.mp4',
      fingerprint: 'v1',
      recipe: 'recipe1',
    );
    expect(first!.descriptor.visualDescriptors.single, [1, 2, 3]);
    first.descriptor.visualDescriptors.single[0] = 77;
    first.descriptor.visualDescriptors.single[1] = 77;
    final second = await store.readDescription(
      profileId: 'travel',
      path: '/video.mp4',
      fingerprint: 'v1',
      recipe: 'recipe1',
    );
    expect(second!.descriptor.visualDescriptors.single, [1, 2, 3]);
  });

  test('latest outcome replaces the previous resident entry', () async {
    final root = await Directory.systemTemp.createTemp('similar-replace-');
    addTearDown(() => root.delete(recursive: true));
    final store = SimilarMediaCacheStore(rootDirectory: root);
    await store.writeFailure(profileId: 'travel', failure: _failure());
    expect(
      await store.readFailure(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
      ),
      isNotNull,
    );
    await store.writeDescription(
      profileId: 'travel',
      description: _description(path: '/video.mp4', bytes: [5, 6]),
    );
    expect(
      await store.readFailure(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
      ),
      isNull,
    );
    final described = await store.readDescription(
      profileId: 'travel',
      path: '/video.mp4',
      fingerprint: 'v1',
    );
    expect(described!.descriptor.visualDescriptors.single, [5, 6]);
    await store.writeFailure(profileId: 'travel', failure: _failure());
    expect(
      await store.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
      ),
      isNull,
    );
    expect(
      await store.readFailure(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
      ),
      isNotNull,
    );
  });

  test('fingerprint and recipe changes invalidate resident entries', () async {
    final root = await Directory.systemTemp.createTemp('similar-match-');
    addTearDown(() => root.delete(recursive: true));
    final store = SimilarMediaCacheStore(rootDirectory: root);
    await store.writeDescription(
      profileId: 'travel',
      description: _description(path: '/video.mp4', bytes: [7]),
    );
    expect(
      await store.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
      ),
      isNotNull,
    );
    expect(
      await store.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v2',
        recipe: 'recipe1',
      ),
      isNull,
    );
    expect(
      await store.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
        recipe: 'recipe2',
      ),
      isNull,
    );
    // A null recipe query matches any stored recipe.
    expect(
      await store.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
      ),
      isNotNull,
    );
    await store.writeFailure(profileId: 'travel', failure: _failure());
    expect(
      await store.readFailure(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
        recipe: 'recipe2',
      ),
      isNull,
    );
    expect(
      await store.readFailure(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'other',
      ),
      isNull,
    );
  });

  test('timestamp and profile isolate resident entries', () async {
    final root = await Directory.systemTemp.createTemp('similar-isolate-');
    addTearDown(() => root.delete(recursive: true));
    final store = SimilarMediaCacheStore(rootDirectory: root);
    await store.writeDescription(
      profileId: 'travel',
      description: SimilarMediaCachedDescription(
        path: '/video.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
        timestampMs: 100,
        descriptor: SimilarMediaDescriptor(
          recipe: 'recipe1',
          visualDescriptors: [
            Uint8List.fromList([9]),
          ],
          subjects: const {'coast': 0.8},
          timestampMs: 100,
        ),
      ),
    );
    expect(
      await store.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
        timestampMs: 100,
      ),
      isNotNull,
    );
    expect(
      await store.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
        timestampMs: 200,
      ),
      isNull,
    );
    expect(
      await store.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
      ),
      isNull,
    );
    expect(
      await store.readDescription(
        profileId: 'other-profile',
        path: '/video.mp4',
        fingerprint: 'v1',
        timestampMs: 100,
      ),
      isNull,
    );
  });

  test('corrupted records recover on the next write', () async {
    final root = await Directory.systemTemp.createTemp('similar-corrupt-');
    addTearDown(() => root.delete(recursive: true));
    final store = SimilarMediaCacheStore(rootDirectory: root);
    await store.writeDescription(
      profileId: 'travel',
      description: _description(path: '/video.mp4', bytes: [1]),
    );
    await _corruptFirstJsonFile(root);
    final cold = SimilarMediaCacheStore(rootDirectory: root);
    expect(
      await cold.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
      ),
      isNull,
    );
    expect(cold.warningFor('travel'), isNotNull);
    await cold.writeDescription(
      profileId: 'travel',
      description: _description(path: '/video.mp4', bytes: [2]),
    );
    final recovered = await cold.readDescription(
      profileId: 'travel',
      path: '/video.mp4',
      fingerprint: 'v1',
    );
    expect(recovered!.descriptor.visualDescriptors.single, [2]);
    final reopened = SimilarMediaCacheStore(rootDirectory: root);
    expect(
      (await reopened.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
      ))!.descriptor.visualDescriptors.single,
      [2],
    );
  });

  test(
    'working set stays bounded while disk retains evicted entries',
    () async {
      final root = await Directory.systemTemp.createTemp('similar-lru-');
      addTearDown(() => root.delete(recursive: true));
      const maximumEntries = 2;
      final store = SimilarMediaCacheStore(
        rootDirectory: root,
        maximumEntries: maximumEntries,
      );
      for (var index = 0; index < 4; index++) {
        await store.writeDescription(
          profileId: 'travel',
          description: _description(
            path: '/photos/$index.jpg',
            fingerprint: 'version-$index',
            bytes: [index, 1],
          ),
        );
      }
      // Evict from memory by removing every disk record: only the bounded
      // resident working set can still answer.
      await _deleteDiskJsonFiles(root);
      var residentHits = 0;
      for (var index = 0; index < 4; index++) {
        final cached = await store.readDescription(
          profileId: 'travel',
          path: '/photos/$index.jpg',
          fingerprint: 'version-$index',
        );
        if (cached != null) {
          residentHits++;
          expect(cached.descriptor.visualDescriptors.single.first, index);
        }
      }
      expect(residentHits, maximumEntries);
      // A fresh store with intact disk still serves every evicted entry.
      final intactRoot = await Directory.systemTemp.createTemp(
        'similar-lru-2-',
      );
      addTearDown(() => intactRoot.delete(recursive: true));
      final intact = SimilarMediaCacheStore(
        rootDirectory: intactRoot,
        maximumEntries: maximumEntries,
      );
      for (var index = 0; index < 4; index++) {
        await intact.writeDescription(
          profileId: 'travel',
          description: _description(
            path: '/photos/$index.jpg',
            fingerprint: 'version-$index',
            bytes: [index, 1],
          ),
        );
      }
      final reopened = SimilarMediaCacheStore(
        rootDirectory: intactRoot,
        maximumEntries: maximumEntries,
      );
      for (var index = 0; index < 4; index++) {
        expect(
          await reopened.readDescription(
            profileId: 'travel',
            path: '/photos/$index.jpg',
            fingerprint: 'version-$index',
          ),
          isNotNull,
          reason: 'Disk entry $index must survive working-set eviction.',
        );
      }
    },
  );

  test(
    'over-long failure strings are bounded in resident and disk copies',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'similar-failure-bounds-',
      );
      addTearDown(() => root.delete(recursive: true));
      final store = SimilarMediaCacheStore(rootDirectory: root);
      final longMessage = 'm' * 2500;
      final longDomain = 'd' * 300;
      final longDetails = 'x' * 9000;
      await store.writeFailure(
        profileId: 'travel',
        failure: SimilarMediaCachedFailure(
          path: '/video.mp4',
          fingerprint: 'v1',
          recipe: 'recipe1',
          message: longMessage,
          attemptedAt: DateTime.utc(2026, 10, 5),
          nativeErrorDomain: longDomain,
          nativeErrorCode: 1,
          diagnosticDetails: longDetails,
        ),
      );
      final resident = await store.readFailure(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
      );
      expect(resident, isNotNull);
      expect(resident!.message, hasLength(2000));
      expect(resident.message, longMessage.substring(0, 2000));
      expect(resident.nativeErrorDomain, hasLength(200));
      expect(resident.nativeErrorDomain, longDomain.substring(0, 200));
      expect(resident.diagnosticDetails, hasLength(8000));
      expect(resident.diagnosticDetails, longDetails.substring(0, 8000));
      final reopened = SimilarMediaCacheStore(rootDirectory: root);
      final fromDisk = await reopened.readFailure(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
      );
      expect(fromDisk, isNotNull);
      expect(fromDisk!.message, hasLength(2000));
      expect(fromDisk.nativeErrorDomain, hasLength(200));
      expect(fromDisk.diagnosticDetails, hasLength(8000));
    },
  );

  test(
    'hand-edited over-long failure fields are bounded on the read path',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'similar-failure-read-bounds-',
      );
      addTearDown(() => root.delete(recursive: true));
      final store = SimilarMediaCacheStore(rootDirectory: root);
      await store.writeFailure(profileId: 'travel', failure: _failure());
      // Simulate a hand-edited/corrupt record: rewrite the persisted row
      // with unbounded native strings (staying under the 8MiB record guard
      // so the read path accepts and must bound it).
      final file = await _singleJsonFile(root);
      final row = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final longDomain = 'd' * 5000;
      final longDetails = 'x' * 70000;
      row['nativeErrorDomain'] = longDomain;
      row['diagnosticDetails'] = longDetails;
      await file.writeAsString(jsonEncode(row), flush: true);

      final reopened = SimilarMediaCacheStore(rootDirectory: root);
      final fromDisk = await reopened.readFailure(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
      );
      expect(fromDisk, isNotNull);
      expect(fromDisk!.nativeErrorDomain, hasLength(200));
      expect(fromDisk.nativeErrorDomain, longDomain.substring(0, 200));
      expect(fromDisk.diagnosticDetails, hasLength(8000));
      expect(fromDisk.diagnosticDetails, longDetails.substring(0, 8000));
      // The canonical resident entry is bounded too: a second public read
      // served from memory observes the same bounds.
      final resident = await reopened.readFailure(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
      );
      expect(resident, isNotNull);
      expect(resident!.nativeErrorDomain, hasLength(200));
      expect(resident.nativeErrorDomain, longDomain.substring(0, 200));
      expect(resident.diagnosticDetails, hasLength(8000));
      expect(resident.diagnosticDetails, longDetails.substring(0, 8000));
    },
  );

  test('clear and delete invalidate resident descriptions', () async {
    final root = await Directory.systemTemp.createTemp('similar-clear-2-');
    addTearDown(() => root.delete(recursive: true));
    final store = SimilarMediaCacheStore(rootDirectory: root);
    await store.writeDescription(
      profileId: 'travel',
      description: _description(path: '/video.mp4', bytes: [3]),
    );
    expect(
      await store.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
      ),
      isNotNull,
    );
    await store.clearProfile('travel');
    expect(
      await store.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
      ),
      isNull,
    );
    await store.writeDescription(
      profileId: 'travel',
      description: _description(path: '/video.mp4', bytes: [4]),
    );
    expect(
      await store.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
      ),
      isNotNull,
    );
    await store.deleteProfile('travel');
    expect(
      await store.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
      ),
      isNull,
    );
    final reopened = SimilarMediaCacheStore(rootDirectory: root);
    expect(
      await reopened.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
      ),
      isNull,
    );
  });

  test(
    'typed validation rejects invalid descriptors without serialization',
    () async {
      final root = await Directory.systemTemp.createTemp('similar-validate-');
      addTearDown(() => root.delete(recursive: true));
      var encodeCalls = 0;
      final store = SimilarMediaCacheStore(
        rootDirectory: root,
        encodeForTest: (row) async {
          encodeCalls++;
          return jsonEncode(row);
        },
      );

      Future<void> expectRejected(
        SimilarMediaDescriptor descriptor,
        String reason,
      ) async {
        await expectLater(
          store.writeDescription(
            profileId: 'travel',
            description: SimilarMediaCachedDescription(
              path: '/video.mp4',
              fingerprint: 'v1',
              recipe: 'recipe1',
              descriptor: descriptor,
            ),
          ),
          throwsFormatException,
          reason: reason,
        );
      }

      SimilarMediaDescriptor descriptor({
        required List<Uint8List> visual,
        Map<String, double> subjects = const {'coast': 0.8},
        List<int?>? frameTimestampsMs,
        List<Map<String, double>>? frameSubjects,
        int? durationMs,
      }) => SimilarMediaDescriptor(
        recipe: 'recipe1',
        visualDescriptors: visual,
        subjects: subjects,
        frameTimestampsMs: frameTimestampsMs,
        frameSubjects: frameSubjects,
        durationMs: durationMs,
      );

      Uint8List bytes(List<int> values) => Uint8List.fromList(values);

      // Empty and excessive descriptor lists.
      await expectRejected(
        descriptor(visual: const []),
        'empty descriptor list must be rejected',
      );
      await expectRejected(
        descriptor(visual: List.generate(13, (_) => bytes([1]))),
        'more than 12 descriptors must be rejected',
      );
      // Inconsistent frame lengths.
      await expectRejected(
        descriptor(
          visual: [
            bytes([1]),
          ],
          frameTimestampsMs: const [1, 2],
        ),
        'frame timestamp length mismatch must be rejected',
      );
      await expectRejected(
        descriptor(
          visual: [
            bytes([1]),
          ],
          frameSubjects: const [
            {'coast': 0.5},
            {'coast': 0.5},
          ],
        ),
        'frame subject length mismatch must be rejected',
      );
      // Empty descriptor bytes.
      await expectRejected(
        descriptor(visual: [Uint8List(0)]),
        'empty descriptor bytes must be rejected',
      );
      // Negative frame timestamps.
      await expectRejected(
        descriptor(
          visual: [
            bytes([1]),
            bytes([2]),
          ],
          frameTimestampsMs: const [10, -3],
        ),
        'negative frame timestamps must be rejected',
      );
      // Invalid confidences in subjects and frame subjects.
      for (final confidence in [-0.1, 1.5, double.nan, double.infinity]) {
        await expectRejected(
          descriptor(
            visual: [
              bytes([1]),
            ],
            subjects: {'coast': confidence},
          ),
          'subject confidence $confidence must be rejected',
        );
        await expectRejected(
          descriptor(
            visual: [
              bytes([1]),
            ],
            frameSubjects: [
              {'coast': confidence},
            ],
          ),
          'frame subject confidence $confidence must be rejected',
        );
      }
      // Invalid durations.
      await expectRejected(
        descriptor(
          visual: [
            bytes([1]),
          ],
          durationMs: 0,
        ),
        'zero duration must be rejected',
      );
      await expectRejected(
        descriptor(
          visual: [
            bytes([1]),
          ],
          durationMs: -5,
        ),
        'negative duration must be rejected',
      );

      // The counting encode wrapper proves the rejection path performs no
      // serialization: validation throws before any row is built or encoded.
      expect(encodeCalls, 0);

      // Boundary values are still accepted: 12 descriptors, confidences at
      // 0.0/1.0, null timestamps, and a null duration.
      await store.writeDescription(
        profileId: 'travel',
        description: SimilarMediaCachedDescription(
          path: '/boundary.mp4',
          fingerprint: 'v1',
          recipe: 'recipe1',
          descriptor: descriptor(
            visual: List.generate(12, (_) => bytes([7])),
            subjects: const {'low': 0.0, 'high': 1.0},
          ),
        ),
      );
      final accepted = await store.readDescription(
        profileId: 'travel',
        path: '/boundary.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
      );
      expect(accepted, isNotNull);
      expect(accepted!.descriptor.visualDescriptors, hasLength(12));
      // The hook is actually wired: the one accepted write encoded exactly
      // once, so the zero above is a real guard rather than a dead counter.
      expect(encodeCalls, 1);

      // Rejections never poison later writes for the same key.
      await store.writeDescription(
        profileId: 'travel',
        description: _description(path: '/video.mp4', bytes: [9]),
      );
      expect(
        (await store.readDescription(
          profileId: 'travel',
          path: '/video.mp4',
          fingerprint: 'v1',
        ))!.descriptor.visualDescriptors.single,
        [9],
      );
    },
  );

  test(
    'caller descriptor byte mutation cannot poison warm or reopened reads',
    () async {
      final root = await Directory.systemTemp.createTemp('similar-own-');
      addTearDown(() => root.delete(recursive: true));
      final store = SimilarMediaCacheStore(rootDirectory: root);
      final description = _description(path: '/video.mp4', bytes: [1, 2, 3]);
      await store.writeDescription(
        profileId: 'travel',
        description: description,
      );
      // Mutate the caller's descriptor bytes after the write completes.
      description.descriptor.visualDescriptors.single[0] = 99;
      description.descriptor.visualDescriptors.single[1] = 88;
      // The warm resident entry retains the original bytes.
      final warm = await store.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
      );
      expect(warm, isNotNull);
      expect(warm!.descriptor.visualDescriptors.single, [1, 2, 3]);
      // The reopened disk entry retains the original bytes.
      final reopened = SimilarMediaCacheStore(rootDirectory: root);
      final cold = await reopened.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
      );
      expect(cold, isNotNull);
      expect(cold!.descriptor.visualDescriptors.single, [1, 2, 3]);
      // Mutating returned read bytes cannot poison later resident reads.
      warm.descriptor.visualDescriptors.single[0] = 77;
      final again = await store.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
      );
      expect(again!.descriptor.visualDescriptors.single, [1, 2, 3]);
    },
  );

  test(
    'caller subject-map mutation cannot poison later resident reads',
    () async {
      final root = await Directory.systemTemp.createTemp('similar-subjects-');
      addTearDown(() => root.delete(recursive: true));
      final store = SimilarMediaCacheStore(rootDirectory: root);
      // Mutable caller-owned maps: the shared descriptor constructor copies
      // the outer subjects map and every inner frameSubjects map into
      // unmodifiable views, so post-write mutation must not leak inward. If
      // the clone aliased the caller's maps, the warm read below would
      // observe the poisoned values.
      final subjects = <String, double>{'coast': 0.8};
      final frameSubjects = <Map<String, double>>[
        <String, double>{'coast': 0.5},
      ];
      await store.writeDescription(
        profileId: 'travel',
        description: SimilarMediaCachedDescription(
          path: '/video.mp4',
          fingerprint: 'v1',
          recipe: 'recipe1',
          descriptor: SimilarMediaDescriptor(
            recipe: 'recipe1',
            visualDescriptors: [
              Uint8List.fromList([1]),
            ],
            subjects: subjects,
            frameSubjects: frameSubjects,
          ),
        ),
      );
      subjects['coast'] = 0.1;
      subjects['intruder'] = 0.9;
      frameSubjects.single['coast'] = 0.1;
      frameSubjects.single['intruder'] = 0.9;
      final warm = await store.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
      );
      expect(warm, isNotNull);
      expect(warm!.descriptor.subjects, {'coast': 0.8});
      expect(warm.descriptor.frameSubjects, [
        {'coast': 0.5},
      ]);
    },
  );

  test('warm reads hand out independent subject-map copies', () async {
    final root = await Directory.systemTemp.createTemp('similar-maps-');
    addTearDown(() => root.delete(recursive: true));
    final store = SimilarMediaCacheStore(rootDirectory: root);
    await store.writeDescription(
      profileId: 'travel',
      description: SimilarMediaCachedDescription(
        path: '/video.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
        descriptor: SimilarMediaDescriptor(
          recipe: 'recipe1',
          visualDescriptors: [
            Uint8List.fromList([1]),
          ],
          subjects: const {'coast': 0.8},
          frameSubjects: const [
            {'coast': 0.5},
          ],
        ),
      ),
    );
    final first = await store.readDescription(
      profileId: 'travel',
      path: '/video.mp4',
      fingerprint: 'v1',
      recipe: 'recipe1',
    );
    final second = await store.readDescription(
      profileId: 'travel',
      path: '/video.mp4',
      fingerprint: 'v1',
      recipe: 'recipe1',
    );
    expect(first, isNotNull);
    expect(second, isNotNull);
    // Equal content, independent objects: no map is shared with the
    // canonical entry or between reads. If the read clone aliased the
    // canonical maps, these identities would collapse.
    expect(second!.descriptor.subjects, first!.descriptor.subjects);
    expect(
      identical(second.descriptor.subjects, first.descriptor.subjects),
      isFalse,
    );
    expect(second.descriptor.frameSubjects, first.descriptor.frameSubjects);
    expect(
      identical(
        second.descriptor.frameSubjects.single,
        first.descriptor.frameSubjects.single,
      ),
      isFalse,
    );
    // The handed-out views are unmodifiable, so read callers cannot poison
    // the working set even by attempting a write.
    expect(
      () => first.descriptor.subjects['coast'] = 0.1,
      throwsUnsupportedError,
    );
    expect(
      () => first.descriptor.frameSubjects.single['coast'] = 0.1,
      throwsUnsupportedError,
    );
    final third = await store.readDescription(
      profileId: 'travel',
      path: '/video.mp4',
      fingerprint: 'v1',
      recipe: 'recipe1',
    );
    expect(third!.descriptor.subjects, {'coast': 0.8});
    expect(third.descriptor.frameSubjects, [
      {'coast': 0.5},
    ]);
  });

  test('normalized path aliases share one version-1 record file', () async {
    final root = await Directory.systemTemp.createTemp('similar-alias-');
    addTearDown(() => root.delete(recursive: true));
    final store = SimilarMediaCacheStore(rootDirectory: root);
    await store.writeDescription(
      profileId: 'travel',
      description: _description(path: '/photos/../video.mp4', bytes: [4, 5]),
    );
    // Warm reads resolve aliases through the shared normalized identity.
    final warm = await store.readDescription(
      profileId: 'travel',
      path: '/./video.mp4',
      fingerprint: 'v1',
      recipe: 'recipe1',
    );
    expect(warm, isNotNull);
    expect(warm!.descriptor.visualDescriptors.single, [4, 5]);
    // Reopened reads resolve the same disk record through another alias.
    final reopened = SimilarMediaCacheStore(rootDirectory: root);
    final cold = await reopened.readDescription(
      profileId: 'travel',
      path: '/video.mp4',
      fingerprint: 'v1',
      recipe: 'recipe1',
    );
    expect(cold, isNotNull);
    expect(cold!.descriptor.visualDescriptors.single, [4, 5]);
    // Exactly one record file exists, named with the legacy version-1
    // scheme: sha256(profile) directory and sha256([normalized, ts]) file.
    final normalized = p.normalize(p.absolute('/video.mp4'));
    final expectedSelection = sha256
        .convert(utf8.encode(jsonEncode([normalized, null])))
        .toString();
    final expectedProfile = sha256.convert(utf8.encode('travel')).toString();
    final files = <File>[];
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is File && entity.path.endsWith('.json')) {
        files.add(entity);
      }
    }
    expect(files, hasLength(1));
    expect(p.basenameWithoutExtension(files.single.path), expectedSelection);
    expect(p.basename(p.dirname(files.single.path)), expectedProfile);
  });

  test(
    'write validation and disk-read validation accept the same corpus',
    () async {
      // Differential parity pin: [_isValidDescription] (write set) and the
      // disk-read validator (read set) share no mechanical link, so this
      // corpus asserts they accept/reject the same descriptors behaviorally.
      // Each entry is offered to writeDescription and, independently, as a
      // hand-crafted version-1 record written straight to disk and read back;
      // no @visibleForTesting exposure is used on either side.
      Uint8List corpusBytes(List<int> values) => Uint8List.fromList(values);
      SimilarMediaDescriptor corpusDescriptor({
        required List<Uint8List> visual,
        Map<String, double> subjects = const {'coast': 0.8},
        List<int?>? frameTimestampsMs,
        List<Map<String, double>>? frameSubjects,
        int? durationMs,
        String recipe = 'recipe1',
      }) => SimilarMediaDescriptor(
        recipe: recipe,
        visualDescriptors: visual,
        subjects: subjects,
        frameTimestampsMs: frameTimestampsMs,
        frameSubjects: frameSubjects,
        durationMs: durationMs,
      );

      final corpus =
          <
            ({
              String name,
              SimilarMediaDescriptor Function() build,
              bool nanJson,
            })
          >[
            (
              name: 'valid minimal',
              build: () => corpusDescriptor(
                visual: [
                  corpusBytes([1]),
                ],
              ),
              nanJson: false,
            ),
            (
              name: 'valid boundary',
              build: () => corpusDescriptor(
                visual: List.generate(12, (_) => corpusBytes([7])),
                subjects: const {'low': 0.0, 'high': 1.0},
              ),
              nanJson: false,
            ),
            (
              name: 'empty visual list',
              build: () => corpusDescriptor(visual: const []),
              nanJson: false,
            ),
            (
              name: 'thirteen visuals',
              build: () => corpusDescriptor(
                visual: List.generate(13, (_) => corpusBytes([1])),
              ),
              nanJson: false,
            ),
            (
              name: 'timestamp length mismatch',
              build: () => corpusDescriptor(
                visual: [
                  corpusBytes([1]),
                ],
                frameTimestampsMs: const [1, 2],
              ),
              nanJson: false,
            ),
            (
              name: 'frame-subject length mismatch',
              build: () => corpusDescriptor(
                visual: [
                  corpusBytes([1]),
                ],
                frameSubjects: const [
                  {'coast': 0.5},
                  {'coast': 0.5},
                ],
              ),
              nanJson: false,
            ),
            (
              name: 'empty descriptor bytes',
              build: () => corpusDescriptor(visual: [Uint8List(0)]),
              nanJson: false,
            ),
            (
              name: 'negative frame timestamp',
              build: () => corpusDescriptor(
                visual: [
                  corpusBytes([1]),
                  corpusBytes([2]),
                ],
                frameTimestampsMs: const [10, -3],
              ),
              nanJson: false,
            ),
            (
              name: 'subject confidence above one',
              build: () => corpusDescriptor(
                visual: [
                  corpusBytes([1]),
                ],
                subjects: const {'coast': 1.5},
              ),
              nanJson: false,
            ),
            (
              name: 'subject confidence NaN',
              build: () => corpusDescriptor(
                visual: [
                  corpusBytes([1]),
                ],
                subjects: const {'coast': double.nan},
              ),
              nanJson: true,
            ),
            (
              name: 'frame-subject confidence negative',
              build: () => corpusDescriptor(
                visual: [
                  corpusBytes([1]),
                ],
                frameSubjects: const [
                  {'coast': -0.2},
                ],
              ),
              nanJson: false,
            ),
            (
              name: 'zero duration',
              build: () => corpusDescriptor(
                visual: [
                  corpusBytes([1]),
                ],
                durationMs: 0,
              ),
              nanJson: false,
            ),
            (
              name: 'negative duration',
              build: () => corpusDescriptor(
                visual: [
                  corpusBytes([1]),
                ],
                durationMs: -3,
              ),
              nanJson: false,
            ),
            (
              // The write path normalizes the stored descriptor to the outer
              // recipe (reproducing the old JSON round-trip, where the reader
              // rebuilds descriptor.recipe from row['recipe']), so the mismatch
              // is accepted and reads back normalized.
              name: 'mismatched outer and descriptor recipes',
              build: () => corpusDescriptor(
                visual: [
                  corpusBytes([1]),
                ],
                recipe: 'recipe2',
              ),
              nanJson: false,
            ),
          ];

      Future<bool> writeAccepts(
        SimilarMediaDescriptor descriptor,
        String path,
      ) async {
        final writeRoot = await Directory.systemTemp.createTemp(
          'similar-parity-write-',
        );
        addTearDown(() => writeRoot.delete(recursive: true));
        final store = SimilarMediaCacheStore(rootDirectory: writeRoot);
        try {
          await store.writeDescription(
            profileId: 'travel',
            description: SimilarMediaCachedDescription(
              path: path,
              fingerprint: 'v1',
              recipe: 'recipe1',
              descriptor: descriptor,
            ),
          );
          return true;
        } on FormatException {
          return false;
        }
      }

      // Mirrors the persisted version-1 description row field for field; the
      // record is written straight to its digest-derived file without going
      // through the store, so the read path is exercised independently.
      Future<bool> readAccepts(
        SimilarMediaDescriptor descriptor,
        String path, {
        required bool nanJson,
      }) async {
        final readRoot = await Directory.systemTemp.createTemp(
          'similar-parity-read-',
        );
        addTearDown(() => readRoot.delete(recursive: true));
        final normalized = p.normalize(p.absolute(path));
        final profileDigest = sha256.convert(utf8.encode('travel')).toString();
        final selectionDigest = sha256
            .convert(utf8.encode(jsonEncode([normalized, null])))
            .toString();
        final file = File(
          p.join(
            readRoot.path,
            'similar_media',
            profileDigest,
            '$selectionDigest.json',
          ),
        );
        await file.parent.create(recursive: true);
        var encoded = jsonEncode(<String, dynamic>{
          'version': 1,
          'kind': 'description',
          'path': normalized,
          'fingerprint': 'v1',
          'recipe': 'recipe1',
          'timestampMs': null,
          'durationMs': descriptor.durationMs,
          'visualDescriptors': descriptor.visualDescriptors
              .map(base64Encode)
              .toList(),
          'frameTimestampsMs': descriptor.frameTimestampsMs,
          'frameSubjects': descriptor.frameSubjects,
          'subjects': nanJson
              ? <String, double>{'coast': 0.5}
              : descriptor.subjects,
        });
        if (nanJson) {
          // JSON cannot represent NaN: a corrupted record carries a bare NaN
          // token, which the read path must reject (decode failure -> null).
          // The placeholder encodes 0.5 (in range), so non-finiteness is the
          // only possible reject reason for this row.
          encoded = encoded.replaceFirst('"coast":0.5', '"coast":NaN');
        }
        await file.writeAsString(encoded, flush: true);
        final probe = SimilarMediaCacheStore(rootDirectory: readRoot);
        final hit = await probe.readDescription(
          profileId: 'travel',
          path: path,
          fingerprint: 'v1',
          recipe: 'recipe1',
        );
        return hit != null;
      }

      for (var index = 0; index < corpus.length; index++) {
        final entry = corpus[index];
        final path = '/corpus-$index.mp4';
        final descriptor = entry.build();
        final wrote = await writeAccepts(descriptor, path);
        if (entry.name.startsWith('valid')) {
          expect(wrote, isTrue, reason: '${entry.name} must be accepted.');
        }
        final read = await readAccepts(
          descriptor,
          path,
          nanJson: entry.nanJson,
        );
        if (entry.name == 'mismatched outer and descriptor recipes') {
          // Write normalizes the stored descriptor to the outer recipe
          // (old round-trip result), so both sides accept and the read-back
          // descriptor.recipe equals the outer recipe.
          expect(wrote, isTrue, reason: 'mismatched recipes must normalize.');
          expect(read, isTrue, reason: 'rebuilt record stays consistent.');
          final normalizeRoot = await Directory.systemTemp.createTemp(
            'similar-parity-normalize-',
          );
          addTearDown(() => normalizeRoot.delete(recursive: true));
          final normalizeStore = SimilarMediaCacheStore(
            rootDirectory: normalizeRoot,
          );
          await normalizeStore.writeDescription(
            profileId: 'travel',
            description: SimilarMediaCachedDescription(
              path: path,
              fingerprint: 'v1',
              recipe: 'recipe1',
              descriptor: descriptor,
            ),
          );
          final normalized = await normalizeStore.readDescription(
            profileId: 'travel',
            path: path,
            fingerprint: 'v1',
            recipe: 'recipe1',
          );
          expect(normalized, isNotNull);
          expect(normalized!.recipe, 'recipe1');
          expect(normalized.descriptor.recipe, 'recipe1');
          continue;
        }
        expect(
          read,
          wrote,
          reason: 'parity for ${entry.name}: write=$wrote read=$read',
        );
      }
    },
  );

  test(
    'store-path clone contract rides the shared constructor copy both ways',
    () async {
      // Pins the load-bearing shared-constructor contract end to end:
      // MediaAnalysisDescription
      // (lib/features/media_analysis/domain/entities/media_analysis_description.dart)
      // copies visualDescriptors via Uint8List.fromList, subjects via
      // Map.unmodifiable, and every inner frameSubjects map via
      // Map.unmodifiable(entry). The store performs no second deep copy, so
      // if that constructor ever aliases caller maps or drops an
      // unmodifiable view, this test fails loudly.
      final root = await Directory.systemTemp.createTemp(
        'similar-clone-contract-',
      );
      addTearDown(() => root.delete(recursive: true));
      final store = SimilarMediaCacheStore(rootDirectory: root);
      final subjects = <String, double>{'coast': 0.8};
      final frameSubjects = <Map<String, double>>[
        <String, double>{'coast': 0.5},
      ];
      await store.writeDescription(
        profileId: 'travel',
        description: SimilarMediaCachedDescription(
          path: '/video.mp4',
          fingerprint: 'v1',
          recipe: 'recipe1',
          descriptor: SimilarMediaDescriptor(
            recipe: 'recipe1',
            visualDescriptors: [
              Uint8List.fromList([1]),
            ],
            subjects: subjects,
            frameSubjects: frameSubjects,
          ),
        ),
      );
      // Write side: mutating the caller-held maps after the write completes
      // must not leak into the canonical resident entry.
      subjects['coast'] = 0.1;
      subjects['intruder'] = 0.9;
      frameSubjects.single['coast'] = 0.1;
      frameSubjects.single['intruder'] = 0.9;
      final warm = await store.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
      );
      expect(warm, isNotNull);
      expect(warm!.descriptor.subjects, {'coast': 0.8});
      expect(warm.descriptor.frameSubjects, [
        {'coast': 0.5},
      ]);
      // Read side: the handed-out maps are the constructor's unmodifiable
      // views, so mutation attempts throw and the next read is unaffected.
      // If the constructor ever aliased mutable maps, these would succeed
      // and poison the working set instead of throwing.
      expect(
        () => warm.descriptor.subjects['coast'] = 0.1,
        throwsUnsupportedError,
      );
      expect(
        () => warm.descriptor.frameSubjects.single['coast'] = 0.1,
        throwsUnsupportedError,
      );
      final again = await store.readDescription(
        profileId: 'travel',
        path: '/video.mp4',
        fingerprint: 'v1',
        recipe: 'recipe1',
      );
      expect(again, isNotNull);
      expect(again!.descriptor.subjects, {'coast': 0.8});
      expect(again.descriptor.frameSubjects, [
        {'coast': 0.5},
      ]);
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

SimilarMediaCachedDescription _description({
  required String path,
  required List<int> bytes,
  String fingerprint = 'v1',
  String recipe = 'recipe1',
  int? timestampMs,
}) => SimilarMediaCachedDescription(
  path: path,
  fingerprint: fingerprint,
  recipe: recipe,
  timestampMs: timestampMs,
  descriptor: SimilarMediaDescriptor(
    recipe: recipe,
    visualDescriptors: [Uint8List.fromList(bytes)],
    subjects: const {'coast': 0.8},
    timestampMs: timestampMs,
  ),
);

Future<void> _deleteDiskJsonFiles(Directory root) async {
  await for (final entity in root.list(recursive: true, followLinks: false)) {
    if (entity is File && entity.path.endsWith('.json')) {
      await entity.delete();
    }
  }
}

Future<void> _corruptFirstJsonFile(Directory root) async {
  await for (final entity in root.list(recursive: true, followLinks: false)) {
    if (entity is File && entity.path.endsWith('.json')) {
      await entity.writeAsString('{corrupted', flush: true);
      return;
    }
  }
  throw StateError('Expected a cache record to corrupt.');
}

Future<File> _singleJsonFile(Directory root) async {
  await for (final entity in root.list(recursive: true, followLinks: false)) {
    if (entity is File && entity.path.endsWith('.json')) {
      return entity;
    }
  }
  throw StateError('Expected a cache record to edit.');
}
