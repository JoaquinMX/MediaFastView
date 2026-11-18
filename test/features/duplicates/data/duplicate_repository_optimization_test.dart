import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/dismissed_group_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/perceptual_hash_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/repositories/duplicate_repository_impl.dart';
import 'package:media_fast_view/features/duplicates/data/services/duplicate_clusterer.dart';
import 'package:media_fast_view/features/duplicates/data/services/perceptual_hasher.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_candidate.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_group.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_scan_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_sensitivity.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_query.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_source.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_update.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/keeper_strategy.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/perceptual_hash.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';

import '../duplicate_test_helpers.dart';

class _FakeMediaRepository implements MediaRepository {
  _FakeMediaRepository(this.media);

  List<MediaEntity> media;

  @override
  Future<List<MediaEntity>> getAllMedia() async => media;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _FakeHashDataSource implements PerceptualHashDataSource {
  _FakeHashDataSource(this.store);

  final Map<String, PerceptualHash> store;

  @override
  Future<Map<String, PerceptualHash>> getByMediaIds(
    Iterable<String> mediaIds,
  ) async {
    return <String, PerceptualHash>{
      for (final id in mediaIds)
        if (store.containsKey(id)) id: store[id]!,
    };
  }

  @override
  Future<void> putAll(List<PerceptualHash> hashes) async {
    store.addAll({for (final hash in hashes) hash.mediaId: hash});
  }
}

class _FakeDismissedDataSource implements DismissedGroupDataSource {
  final Set<String> signatures = <String>{};

  @override
  Future<Set<String>> getSignatures() async => signatures;

  @override
  Future<void> add(String signature) async {
    signatures.add(signature);
  }
}

/// Dismissal backend with the P3 scoped capability. The full-table read is
/// unimplemented on purpose: any call to it proves the repository failed to
/// use the scoped path.
class _ScopedDismissedDataSource
    implements DismissedGroupDataSource, DismissedGroupLookupDataSource {
  final Set<String> signatures = <String>{};
  final List<Set<String>> requestedBatches = <Set<String>>[];

  @override
  Future<Set<String>> getSignatures() async {
    throw StateError('scoped repository must not hydrate the dismissal table');
  }

  @override
  Future<void> add(String signature) async {
    signatures.add(signature);
  }

  @override
  Future<Set<String>> getMatchingSignatures(
    Iterable<String> signatures,
  ) async {
    final requested = signatures.toSet();
    requestedBatches.add(requested);
    return requested.intersection(this.signatures);
  }
}

class _CountingClusterer extends DuplicateClusterer {
  int calls = 0;

  @override
  List<List<DuplicateCandidate>> cluster(
    List<DuplicateCandidate> candidates,
    int threshold,
  ) {
    calls++;
    return super.cluster(candidates, threshold);
  }
}

/// Hasher with deterministic synthetic fingerprints for cancellation tests.
/// Real-decode parity (hash values for real files) is covered by the
/// PerceptualHasher engine fixtures in perceptual_hasher_test; here only the
/// persistence/cancellation plumbing matters.
class _FixedHasher extends PerceptualHasher {
  int calls = 0;

  @override
  Future<ImageHashResult?> hashFile(String path) async {
    calls++;
    await Future<void>.delayed(Duration.zero);
    return ImageHashResult(hash: path.hashCode, width: 64, height: 64);
  }
}

/// Hash store that aborts the scan from inside the first persistence write,
/// so the cancellation lands mid-persistence rather than before the scan.
class _CancellingHashDataSource implements PerceptualHashDataSource {
  _CancellingHashDataSource(this.store, this.cancellation);

  final Map<String, PerceptualHash> store;
  final DuplicateScanCancellation cancellation;
  int puts = 0;

  @override
  Future<Map<String, PerceptualHash>> getByMediaIds(
    Iterable<String> mediaIds,
  ) async {
    return <String, PerceptualHash>{
      for (final id in mediaIds)
        if (store.containsKey(id)) id: store[id]!,
    };
  }

  @override
  Future<void> putAll(List<PerceptualHash> hashes) async {
    puts++;
    store.addAll({for (final hash in hashes) hash.mediaId: hash});
    // The user aborts while the write is in flight: the write completes
    // (partial work is banked) but nothing further may publish.
    cancellation.cancel();
  }
}

PerceptualHash _hashFor(
  MediaEntity media,
  int hash, {
  int width = 100,
  int height = 100,
}) {
  return PerceptualHash(
    mediaId: media.id,
    hash: hash,
    width: width,
    height: height,
    fingerprint: visualPerceptualFingerprint(
      mediaType: media.type,
      size: media.size,
      lastModified: media.lastModified,
    ),
  );
}

ImageLookupQuery _query(String path, int hash, {MediaType type = MediaType.image}) {
  return ImageLookupQuery(
    source: ImageLookupSource(
      path: path,
      name: path.split('/').last,
      size: 100,
      lastModified: DateTime(2024),
      mediaType: type,
    ),
    hash: hash,
    width: 800,
    height: 600,
  );
}

/// Independent oracle: brute-force scan with no repository or index code.
List<({String id, int distance})> _expectedMatches({
  required int queryHash,
  required MediaType queryType,
  required int threshold,
  required List<MediaEntity> library,
  required Map<String, PerceptualHash> store,
}) {
  final matches = <({String id, String path, int distance})>[];
  for (final media in library) {
    if (media.type != queryType) {
      continue;
    }
    final stored = store[media.id];
    if (stored == null ||
        stored.fingerprint !=
            visualPerceptualFingerprint(
              mediaType: media.type,
              size: media.size,
              lastModified: media.lastModified,
            )) {
      continue;
    }
    final distance = hammingDistance(queryHash, stored.hash);
    if (distance <= threshold) {
      matches.add((id: media.id, path: media.path, distance: distance));
    }
  }
  matches.sort((a, b) {
    final byDistance = a.distance.compareTo(b.distance);
    if (byDistance != 0) {
      return byDistance;
    }
    return a.path.compareTo(b.path);
  });
  return [for (final m in matches) (id: m.id, distance: m.distance)];
}

void main() {
  group('DuplicateRepositoryImpl indexed rematch', () {
    test(
      'indexed rematch preserves every candidate and distance ordering',
      () async {
        final library = <MediaEntity>[
          buildMedia('a-exact'),
          buildMedia('a-near-1'),
          buildMedia('a-near-2'),
          buildMedia('a-far'),
          buildMedia('v-exact', type: MediaType.video),
          buildMedia('v-near', type: MediaType.video),
        ];
        final store = <String, PerceptualHash>{
          library[0].id: _hashFor(library[0], 0),
          library[1].id: _hashFor(library[1], 1),
          library[2].id: _hashFor(library[2], 2),
          library[3].id: _hashFor(library[3], 0xFFFF),
          library[4].id: _hashFor(library[4], 0),
          library[5].id: _hashFor(library[5], 3),
        };
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(library),
          hashDataSource: _FakeHashDataSource(store),
          dismissedDataSource: _FakeDismissedDataSource(),
        );
        final queries = <ImageLookupQuery>[
          _query('/q-image.jpg', 0),
          _query('/q-video.mov', 0, type: MediaType.video),
        ];

        for (final sensitivity in DuplicateSensitivity.values) {
          final progress = <ImageLookupProgress>[];
          final updates = <ImageLookupUpdate>[];
          final batch = await repository.rematchImageQueries(
            queries: queries,
            sensitivity: sensitivity,
            onProgress: progress.add,
            onUpdate: updates.add,
          );

          expect(batch.results, hasLength(queries.length));
          for (var i = 0; i < queries.length; i++) {
            final expected = _expectedMatches(
              queryHash: queries[i].hash,
              queryType: queries[i].source.mediaType,
              threshold: sensitivity.threshold,
              library: library,
              store: store,
            );
            final actual = batch.results[i].matches;
            expect(
              [for (final m in actual) m.candidate.id],
              [for (final e in expected) e.id],
              reason: 'ids ${sensitivity.name} query $i',
            );
            expect(
              [for (final m in actual) m.distance],
              [for (final e in expected) e.distance],
              reason: 'distances ${sensitivity.name} query $i',
            );
          }
          expect(batch.searchedLibraryImages, library.length);
          // Terminal-only progress: one opening event and one closing pair.
          expect(progress, hasLength(2));
          expect(progress.first.processed, 0);
          expect(progress.first.total, queries.length);
          expect(progress.last.processed, queries.length);
          expect(progress.last.total, queries.length);
          expect(updates, hasLength(1));
          expect(updates.single.results, hasLength(queries.length));
        }
      },
    );

    test(
      'indexed rematch matches brute force past the tree crossover',
      () async {
        const candidateCount = 5000;
        var state = 0x123456789ABCDEF;
        int nextHash() {
          state = (state * 0x5851F42D4C957F2D + 0x14057B7EF767814F) &
              0x7FFFFFFFFFFFFFFF;
          state = (state * 0x5851F42D4C957F2D + 0x14057B7EF767814F) &
              0x7FFFFFFFFFFFFFFF;
          return state;
        }

        final library = <MediaEntity>[
          for (var i = 0; i < candidateCount; i++)
            buildMedia('bulk-$i', size: 1000 + i),
        ];
        final store = <String, PerceptualHash>{
          for (final media in library) media.id: _hashFor(media, nextHash()),
        };
        // Plant exact duplicates the tree must return in full.
        store[library[7].id] = _hashFor(library[7], 0x0F0F);
        store[library[77].id] = _hashFor(library[77], 0x0F0F);
        store[library[777].id] = _hashFor(library[777], 0x0F0F);
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(library),
          hashDataSource: _FakeHashDataSource(store),
          dismissedDataSource: _FakeDismissedDataSource(),
        );
        final queries = <ImageLookupQuery>[
          _query('/q0.jpg', 0x0F0F),
          _query('/q1.jpg', nextHash()),
          _query('/q2.jpg', nextHash()),
        ];

        for (final sensitivity in DuplicateSensitivity.values) {
          final batch = await repository.rematchImageQueries(
            queries: queries,
            sensitivity: sensitivity,
          );
          for (var i = 0; i < queries.length; i++) {
            final expected = _expectedMatches(
              queryHash: queries[i].hash,
              queryType: MediaType.image,
              threshold: sensitivity.threshold,
              library: library,
              store: store,
            );
            expect(
              [for (final m in batch.results[i].matches) m.candidate.id],
              [for (final e in expected) e.id],
              reason: 'ids ${sensitivity.name} query $i',
            );
            expect(
              [for (final m in batch.results[i].matches) m.distance],
              [for (final e in expected) e.distance],
              reason: 'distances ${sensitivity.name} query $i',
            );
          }
          expect(batch.searchedLibraryImages, candidateCount);
        }
      },
      timeout: const Timeout(Duration(minutes: 5)),
    );

    test('rematch excludes stale hashes and incompatible media types',
        () async {
      final currentImage = buildMedia('current-image');
      final staleImage = buildMedia('stale-image');
      final currentVideo = buildMedia('current-video', type: MediaType.video);
      final library = <MediaEntity>[currentImage, staleImage, currentVideo];
      // The stale image and the video share the image query's hash: the
      // stale row must be dropped and the video must not leak across types.
      final store = <String, PerceptualHash>{
        currentImage.id: _hashFor(currentImage, 7),
        staleImage.id: _hashFor(
          staleImage,
          0,
        ).copyWith(fingerprint: 'outdated'),
        currentVideo.id: _hashFor(currentVideo, 0),
      };
      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository(library),
        hashDataSource: _FakeHashDataSource(store),
        dismissedDataSource: _FakeDismissedDataSource(),
      );

      final imageBatch = await repository.rematchImageQueries(
        queries: <ImageLookupQuery>[_query('/q.jpg', 0)],
        sensitivity: DuplicateSensitivity.strict,
      );
      expect(
        imageBatch.results.single.matches.map((m) => m.candidate.id),
        isNot(contains(currentVideo.id)),
        reason: 'video miniature must not match an image query',
      );
      expect(
        imageBatch.results.single.matches.map((m) => m.candidate.id),
        isNot(contains(staleImage.id)),
        reason: 'stale fingerprints stay invisible',
      );

      final videoBatch = await repository.rematchImageQueries(
        queries: <ImageLookupQuery>[
          _query('/q.mov', 0, type: MediaType.video),
        ],
        sensitivity: DuplicateSensitivity.strict,
      );
      expect(
        videoBatch.results.single.matches.map((m) => m.candidate.id),
        <String>[currentVideo.id],
      );
      expect(videoBatch.searchedLibraryImages, 1);
    });

    test('cancelled matching suppresses later results', () async {
      final library = <MediaEntity>[
        for (var i = 0; i < 12; i++) buildMedia('media-$i'),
      ];
      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository(library),
        hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{
          for (final media in library) media.id: _hashFor(media, 0),
        }),
        dismissedDataSource: _FakeDismissedDataSource(),
      );
      final queries = <ImageLookupQuery>[
        for (var i = 0; i < 6; i++) _query('/q$i.jpg', 0),
      ];

      // Pre-cancelled: nothing is searched and nothing is published.
      final preCancelled = DuplicateScanCancellation()..cancel();
      final preProgress = <ImageLookupProgress>[];
      final preUpdates = <ImageLookupUpdate>[];
      final preBatch = await repository.rematchImageQueries(
        queries: queries,
        sensitivity: DuplicateSensitivity.loose,
        cancellation: preCancelled,
        onProgress: preProgress.add,
        onUpdate: preUpdates.add,
      );
      expect(preBatch.results, isEmpty);
      expect(preProgress, hasLength(1));
      expect(preProgress.single.processed, 0);
      expect(preUpdates, isEmpty);

      // Cancelled from the opening event: later results are suppressed too.
      final cancellation = DuplicateScanCancellation();
      final progress = <ImageLookupProgress>[];
      final updates = <ImageLookupUpdate>[];
      final batch = await repository.rematchImageQueries(
        queries: queries,
        sensitivity: DuplicateSensitivity.loose,
        cancellation: cancellation,
        onProgress: (event) {
          progress.add(event);
          cancellation.cancel();
        },
        onUpdate: updates.add,
      );
      expect(batch.results, isEmpty);
      expect(progress, hasLength(1));
      expect(updates, isEmpty);
    });

    test('cancel during persistence suppresses later results', () async {
      final library = <MediaEntity>[
        for (var i = 0; i < 20; i++) buildMedia('persist-$i'),
      ];
      final cancellation = DuplicateScanCancellation();
      final store = <String, PerceptualHash>{};
      final dataSource = _CancellingHashDataSource(store, cancellation);
      final hasher = _FixedHasher();
      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository(library),
        hashDataSource: dataSource,
        dismissedDataSource: _FakeDismissedDataSource(),
        hasher: hasher,
      );

      final events = await repository
          .hashLibraryIncremental(cancellation: cancellation)
          .toList();

      // The abort landed mid-persistence, not before the scan: at least one
      // write completed and its partial work stays banked.
      expect(dataSource.puts, greaterThanOrEqualTo(1));
      expect(store, isNotEmpty);
      // The stream terminates cancelled, never complete, and publishes no
      // further progress after the cancel point.
      expect(events, isNotEmpty);
      expect(events.last.isCancelled, isTrue);
      expect(events.any((event) => event.isComplete), isFalse);
      expect(
        events.where((event) => !event.isCancelled),
        isEmpty,
        reason: 'no later results publish after a mid-persistence abort',
      );
      // The scan stopped early: most of the library was never decoded.
      expect(hasher.calls, lessThan(library.length));
    });
  });

  group('DuplicateRepositoryImpl group reuse', () {
    test(
      'group reuse observes changed hashes membership and dismissals',
      () async {
        MediaEntity media(String id) => buildMedia(id, size: 1000);
        final library = <MediaEntity>[
          media('a1'),
          media('a2'),
          media('b1'),
          media('b2'),
        ];
        final store = <String, PerceptualHash>{
          library[0].id: _hashFor(library[0], 0),
          library[1].id: _hashFor(library[1], 1),
          library[2].id: _hashFor(library[2], 0xFF00FF00),
          library[3].id: _hashFor(library[3], 0xFF00FF01),
        };
        final dismissed = _ScopedDismissedDataSource();
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(library),
          hashDataSource: _FakeHashDataSource(store),
          dismissedDataSource: dismissed,
        );

        List<List<String>> membershipOf(
          List<DuplicateGroup> groups,
        ) => [
          for (final group in groups)
            <String>[for (final c in group.candidates) c.id]..sort(),
        ];

        // Baseline: two groups, scoped dismissal read only.
        final first = await repository.loadGroups(
          sensitivity: DuplicateSensitivity.loose,
          keeperStrategy: KeeperStrategy.highestResolution,
        );
        expect(membershipOf(first), hasLength(2));
        expect(dismissed.requestedBatches, hasLength(1));
        expect(
          dismissed.requestedBatches.single,
          hasLength(2),
          reason: 'only clustered signatures are resolved, never the table',
        );

        // Same data, fresh candidate objects, new keeper strategy: the raw
        // clusters are reused, groups are rebuilt with fresh objects.
        final freshLibrary = <MediaEntity>[
          media('a1'),
          media('a2'),
          media('b1'),
          media('b2'),
        ];
        final secondMedia = _FakeMediaRepository(freshLibrary);
        final reusingRepository = DuplicateRepositoryImpl(
          mediaRepository: secondMedia,
          hashDataSource: _FakeHashDataSource(store),
          dismissedDataSource: dismissed,
        );
        // Prime the second instance, then regroup with another strategy.
        await reusingRepository.loadGroups(
          sensitivity: DuplicateSensitivity.loose,
          keeperStrategy: KeeperStrategy.highestResolution,
        );
        final regrouped = await reusingRepository.loadGroups(
          sensitivity: DuplicateSensitivity.loose,
          keeperStrategy: KeeperStrategy.largestFile,
        );
        expect(membershipOf(regrouped), membershipOf(first));
        for (final group in regrouped) {
          for (final candidate in group.candidates) {
            expect(
              freshLibrary.any(
                (media) => identical(media, candidate.media),
              ),
              isTrue,
              reason: 'reuse remaps onto fresh candidates, not stale objects',
            );
          }
        }

        // Dismissing a group filters it on the next load without touching
        // the members of the survivor.
        final dismissedSignature = (first.first.signature == 'a1|a2')
            ? first.first.signature
            : first.last.signature;
        await repository.dismissGroup(dismissedSignature);
        final afterDismiss = await repository.loadGroups(
          sensitivity: DuplicateSensitivity.loose,
          keeperStrategy: KeeperStrategy.highestResolution,
        );
        expect(afterDismiss, hasLength(1));
        expect(
          dismissed.requestedBatches.last,
          unorderedEquals(<String>['a1|a2', 'b1|b2']),
          reason: 'the scoped read resolves exactly the clustered signatures',
        );
        expect(
          afterDismiss.single.signature,
          isNot(dismissedSignature),
        );

        // Changing a hash reshapes membership on the next load.
        store[library[1].id] = _hashFor(library[1], 0x0F0F0F0F);
        final afterChange = await repository.loadGroups(
          sensitivity: DuplicateSensitivity.loose,
          keeperStrategy: KeeperStrategy.highestResolution,
        );
        expect(
          membershipOf(afterChange).any((ids) => ids.contains('a2')),
          isFalse,
        );
      },
    );

    test('injected clusterers keep their existing behavior', () async {
      final library = <MediaEntity>[
        buildMedia('c1'),
        buildMedia('c2'),
        buildMedia('c3'),
      ];
      final store = <String, PerceptualHash>{
        for (final media in library) media.id: _hashFor(media, 0),
      };
      final clusterer = _CountingClusterer();
      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository(library),
        hashDataSource: _FakeHashDataSource(store),
        dismissedDataSource: _FakeDismissedDataSource(),
        clusterer: clusterer,
      );

      final first = await repository.loadGroups(
        sensitivity: DuplicateSensitivity.strict,
        keeperStrategy: KeeperStrategy.highestResolution,
      );
      final second = await repository.loadGroups(
        sensitivity: DuplicateSensitivity.strict,
        keeperStrategy: KeeperStrategy.highestResolution,
      );
      // No result caching in front of a custom clusterer: every load calls
      // through, and both loads agree.
      expect(clusterer.calls, 2);
      expect(
        [for (final g in second) g.signature],
        [for (final g in first) g.signature],
      );
      expect(first.single.copyCount, 3);
    });
  });

  group('P3 scan plumbing', () {
    List<List<String>> membershipOf(List<DuplicateGroup> groups) => [
      for (final group in groups)
        <String>[for (final c in group.candidates) c.id]..sort(),
    ];

    test('sensitivity round trip keeps all three thresholds correct', () async {
      MediaEntity media(String id) => buildMedia(id, size: 1000);
      // a-pair distance 1 (groups at every threshold); b-pair distance 10
      // (strict 4 and balanced 8 miss, loose 12 hits). Bases are far apart
      // so the pairs never merge with each other.
      final library = <MediaEntity>[
        media('a1'),
        media('a2'),
        media('b1'),
        media('b2'),
      ];
      final store = <String, PerceptualHash>{
        library[0].id: _hashFor(library[0], 0x00000000),
        library[1].id: _hashFor(library[1], 0x00000001),
        library[2].id: _hashFor(library[2], 0xFFFF0000),
        library[3].id: _hashFor(library[3], 0xFFFF0000 ^ 0x3FF),
      };
      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository(library),
        hashDataSource: _FakeHashDataSource(store),
        dismissedDataSource: _FakeDismissedDataSource(),
      );

      final strict = await repository.loadGroups(
        sensitivity: DuplicateSensitivity.strict,
        keeperStrategy: KeeperStrategy.highestResolution,
      );
      final balanced = await repository.loadGroups(
        sensitivity: DuplicateSensitivity.balanced,
        keeperStrategy: KeeperStrategy.highestResolution,
      );
      final loose = await repository.loadGroups(
        sensitivity: DuplicateSensitivity.loose,
        keeperStrategy: KeeperStrategy.highestResolution,
      );
      // Round trip back to the first threshold: a bounded single-snapshot
      // cache must still answer correctly instead of aliasing the last
      // threshold's result.
      final strictAgain = await repository.loadGroups(
        sensitivity: DuplicateSensitivity.strict,
        keeperStrategy: KeeperStrategy.highestResolution,
      );

      expect(membershipOf(strict), hasLength(1));
      expect(membershipOf(balanced), hasLength(1));
      expect(membershipOf(loose), hasLength(2));
      expect(membershipOf(strictAgain), membershipOf(strict));
      expect(membershipOf(loose).toSet(), hasLength(2));
    });

    test('order and metadata changes reshape membership exactly', () async {
      MediaEntity media(String id) => buildMedia(id, size: 1000);
      final library = <MediaEntity>[media('a1'), media('a2'), media('b1')];
      final store = <String, PerceptualHash>{
        library[0].id: _hashFor(library[0], 0),
        library[1].id: _hashFor(library[1], 1),
        library[2].id: _hashFor(library[2], 0xFFFF),
      };
      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository(library),
        hashDataSource: _FakeHashDataSource(store),
        dismissedDataSource: _FakeDismissedDataSource(),
      );
      final baseline = await repository.loadGroups(
        sensitivity: DuplicateSensitivity.strict,
        keeperStrategy: KeeperStrategy.highestResolution,
      );
      expect(membershipOf(baseline), hasLength(1));

      // Reversed input order: same membership sets, no stale index reuse.
      final reversed = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository(library.reversed.toList()),
        hashDataSource: _FakeHashDataSource(store),
        dismissedDataSource: _FakeDismissedDataSource(),
      );
      final reversedGroups = await reversed.loadGroups(
        sensitivity: DuplicateSensitivity.strict,
        keeperStrategy: KeeperStrategy.highestResolution,
      );
      expect(membershipOf(reversedGroups), membershipOf(baseline));

      // Metadata-only change without a hash refresh makes the row stale, so
      // the group dissolves on the next load.
      final changed = library[1].copyWith(size: library[1].size + 1);
      final changedLibrary = <MediaEntity>[library[0], changed, library[2]];
      final changedRepository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository(changedLibrary),
        hashDataSource: _FakeHashDataSource(store),
        dismissedDataSource: _FakeDismissedDataSource(),
      );
      final afterMetadata = await changedRepository.loadGroups(
        sensitivity: DuplicateSensitivity.strict,
        keeperStrategy: KeeperStrategy.highestResolution,
      );
      expect(afterMetadata, isEmpty);
    });

    test('overlapping loads agree and remap onto fresh objects', () async {
      MediaEntity media(String id) => buildMedia(id, size: 1000);
      final library = <MediaEntity>[
        media('a1'),
        media('a2'),
        media('b1'),
        media('b2'),
      ];
      final store = <String, PerceptualHash>{
        library[0].id: _hashFor(library[0], 0),
        library[1].id: _hashFor(library[1], 1),
        library[2].id: _hashFor(library[2], 0xFF00FF00),
        library[3].id: _hashFor(library[3], 0xFF00FF01),
      };
      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository(library),
        hashDataSource: _FakeHashDataSource(store),
        dismissedDataSource: _FakeDismissedDataSource(),
      );
      final results = await Future.wait([
        repository.loadGroups(
          sensitivity: DuplicateSensitivity.strict,
          keeperStrategy: KeeperStrategy.highestResolution,
        ),
        repository.loadGroups(
          sensitivity: DuplicateSensitivity.balanced,
          keeperStrategy: KeeperStrategy.largestFile,
        ),
        repository.loadGroups(
          sensitivity: DuplicateSensitivity.loose,
          keeperStrategy: KeeperStrategy.newest,
        ),
      ]);
      for (final groups in results) {
        expect(membershipOf(groups), hasLength(2));
        for (final group in groups) {
          for (final candidate in group.candidates) {
            expect(
              library.any((media) => identical(media, candidate.media)),
              isTrue,
            );
          }
        }
      }
      // A dismissal applied after the overlap still filters every threshold.
      await repository.dismissGroup(results.first.first.signature);
      final afterDismiss = await repository.loadGroups(
        sensitivity: DuplicateSensitivity.loose,
        keeperStrategy: KeeperStrategy.highestResolution,
      );
      expect(afterDismiss, hasLength(1));
    });

    test('corrupt and undecodable inputs are skipped, not fatal', () async {
      final good = buildMedia('good');
      final corrupt = buildMedia('corrupt');
      final missing = buildMedia('missing');
      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository([good, corrupt, missing]),
        hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{
          good.id: _hashFor(good, 0),
          // Stale fingerprint: treated as undecodable and skipped.
          corrupt.id: _hashFor(
            corrupt,
            0,
          ).copyWith(fingerprint: 'stale-source'),
        }),
        dismissedDataSource: _FakeDismissedDataSource(),
      );
      final groups = await repository.loadGroups(
        sensitivity: DuplicateSensitivity.strict,
        keeperStrategy: KeeperStrategy.highestResolution,
      );
      expect(groups, isEmpty);

      final singleton = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository([good]),
        hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{
          good.id: _hashFor(good, 0),
        }),
        dismissedDataSource: _FakeDismissedDataSource(),
      );
      expect(
        await singleton.loadGroups(
          sensitivity: DuplicateSensitivity.strict,
          keeperStrategy: KeeperStrategy.highestResolution,
        ),
        isEmpty,
      );
      final empty = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository(const []),
        hashDataSource: _FakeHashDataSource(const {}),
        dismissedDataSource: _FakeDismissedDataSource(),
      );
      expect(
        await empty.loadGroups(
          sensitivity: DuplicateSensitivity.strict,
          keeperStrategy: KeeperStrategy.highestResolution,
        ),
        isEmpty,
      );
    });
  });
}
