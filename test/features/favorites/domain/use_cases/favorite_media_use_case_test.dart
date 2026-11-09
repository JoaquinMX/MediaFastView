import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/utils/batch_update_result.dart';
import 'package:media_fast_view/features/favorites/domain/use_cases/favorite_media_use_case.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_media_counts.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/media_library/domain/use_cases/get_media_use_case.dart';

MediaEntity _media(String id) {
  return MediaEntity(
    id: id,
    path: '/library/$id.jpg',
    name: '$id.jpg',
    type: MediaType.image,
    size: 10,
    lastModified: DateTime(2025),
    tagIds: const <String>[],
    directoryId: 'dir',
  );
}

/// Stateful fake standing in for the persistence boundary.
///
/// Records read/upsert call counts and can delay, fail, or track
/// concurrency of single-id lookups.
class FakeMediaRepository implements MediaRepository {
  FakeMediaRepository({
    List<MediaEntity>? cached,
    Map<String, MediaEntity>? byId,
  }) : cache = <MediaEntity>[...?cached],
       byId = <String, MediaEntity>{...?byId};

  List<MediaEntity> cache;
  final Map<String, MediaEntity> byId;

  int getAllMediaCalls = 0;
  int getMediaByIdCalls = 0;
  int upsertCalls = 0;
  final List<List<MediaEntity>> upsertedBatches = <List<MediaEntity>>[];

  bool failGetAll = false;
  final Set<String> failIds = <String>{};
  Duration lookupDelay = Duration.zero;
  int activeLookups = 0;
  int maxActiveLookups = 0;

  @override
  Future<List<MediaEntity>> getAllMedia() async {
    getAllMediaCalls++;
    if (failGetAll) {
      throw Exception('getAllMedia boom');
    }
    return List<MediaEntity>.of(cache);
  }

  @override
  Future<MediaEntity?> getMediaById(String id) async {
    getMediaByIdCalls++;
    activeLookups++;
    maxActiveLookups = max(maxActiveLookups, activeLookups);
    try {
      if (lookupDelay != Duration.zero) {
        await Future<void>.delayed(lookupDelay);
      }
      if (failIds.contains(id)) {
        throw Exception('lookup boom for $id');
      }
      return byId[id];
    } finally {
      activeLookups--;
    }
  }

  @override
  Future<void> upsertMedia(List<MediaEntity> media) async {
    upsertCalls++;
    upsertedBatches.add(List<MediaEntity>.of(media));
    final merged = <String, MediaEntity>{for (final m in cache) m.id: m};
    for (final m in media) {
      merged[m.id] = m;
    }
    cache = merged.values.toList();
  }

  @override
  Future<List<MediaEntity>> getMediaForDirectoryPath(
    String directoryPath, {
    String? bookmarkData,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<List<MediaEntity>> getMediaForDirectory(String directoryId) {
    throw UnimplementedError();
  }

  @override
  Future<Map<String, DirectoryMediaCounts>> getDirectoryMediaCounts() {
    throw UnimplementedError();
  }

  @override
  Future<List<MediaEntity>> filterMediaByTagsForDirectory(
    List<String> tagIds,
    String directoryPath, {
    String? bookmarkData,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<List<MediaEntity>> filterMediaByTags(List<String> tagIds) {
    throw UnimplementedError();
  }

  @override
  Future<void> updateMediaTags(String mediaId, List<String> tagIds) {
    throw UnimplementedError();
  }

  @override
  Future<BatchUpdateResult> updateMediaTagsBatch(
    Map<String, List<String>> mediaTags,
  ) {
    throw UnimplementedError();
  }

  @override
  Future<void> removeMediaForDirectory(String directoryId) {
    throw UnimplementedError();
  }

  @override
  Future<void> removeMediaNotInDirectories(List<String> directoryIds) {
    throw UnimplementedError();
  }

  @override
  Future<int> pruneMissingMedia() {
    throw UnimplementedError();
  }

  @override
  Future<int> rescanLibrary({void Function(int done, int total)? onProgress}) {
    throw UnimplementedError();
  }

  @override
  Future<void> clearAllMedia() {
    throw UnimplementedError();
  }
}

void main() {
  late FakeMediaRepository mediaRepository;
  late FavoriteMediaUseCase useCase;

  setUp(() {
    mediaRepository = FakeMediaRepository();
    useCase = FavoriteMediaUseCase(
      mediaRepository,
      GetMediaUseCase(mediaRepository),
    );
  });

  group('resolveMediaForFavorites', () {
    test('empty input performs no reads', () async {
      final result = await useCase.resolveMediaForFavorites(const <String>[]);

      expect(result, isEmpty);
      expect(mediaRepository.getAllMediaCalls, 0);
      expect(mediaRepository.getMediaByIdCalls, 0);
    });

    test(
      'serves every hit from one bulk snapshot without per-id scans',
      () async {
        mediaRepository.cache = [_media('a'), _media('b'), _media('c')];

        final result = await useCase.resolveMediaForFavorites(<String>[
          'c',
          'a',
          'b',
        ]);

        expect(result.map((m) => m.id).toList(), <String>['c', 'a', 'b']);
        expect(mediaRepository.getAllMediaCalls, 1);
        expect(mediaRepository.getMediaByIdCalls, 0);
      },
    );

    test('reconstructs requested order across cache hits and misses', () async {
      mediaRepository.cache = [_media('m1'), _media('m2')];
      mediaRepository.byId['x1'] = _media('x1');

      final result = await useCase.resolveMediaForFavorites(<String>[
        'm1',
        'x1',
        'm2',
        'x-missing',
      ]);

      // x-missing cannot be resolved and is skipped; the rest follow the
      // requested order instead of hits-first.
      expect(result.map((m) => m.id).toList(), <String>['m1', 'x1', 'm2']);
      expect(mediaRepository.getAllMediaCalls, 1);
      expect(mediaRepository.getMediaByIdCalls, 2);
    });

    test(
      'dedupes ids so a repeated miss triggers one fallback lookup',
      () async {
        mediaRepository.byId['x'] = _media('x');

        final result = await useCase.resolveMediaForFavorites(<String>[
          'x',
          'x',
          'x',
        ]);

        expect(result.map((m) => m.id).toList(), <String>['x']);
        expect(mediaRepository.getAllMediaCalls, 1);
        expect(mediaRepository.getMediaByIdCalls, 1);
      },
    );

    test('dedupes cache hits in the returned list', () async {
      mediaRepository.cache = [_media('a'), _media('b')];

      final result = await useCase.resolveMediaForFavorites(<String>[
        'a',
        'b',
        'a',
      ]);

      expect(result.map((m) => m.id).toList(), <String>['a', 'b']);
      expect(mediaRepository.getMediaByIdCalls, 0);
    });

    test('skips unresolvable ids without failing the batch', () async {
      mediaRepository.cache = [_media('a')];

      final result = await useCase.resolveMediaForFavorites(<String>[
        'a',
        'ghost',
      ]);

      expect(result.map((m) => m.id).toList(), <String>['a']);
    });

    test('repository errors propagate to the caller', () async {
      mediaRepository.byId['bad'] = _media('bad');
      mediaRepository.failIds.add('bad');

      await expectLater(
        useCase.resolveMediaForFavorites(<String>['bad']),
        throwsException,
      );
    });

    test('bounds fallback concurrency', () async {
      for (var i = 0; i < 20; i++) {
        mediaRepository.byId['m$i'] = _media('m$i');
      }
      mediaRepository.lookupDelay = const Duration(milliseconds: 10);

      final ids = <String>[for (var i = 0; i < 20; i++) 'm$i'];
      final result = await useCase.resolveMediaForFavorites(ids);

      expect(result.map((m) => m.id).toList(), ids);
      expect(mediaRepository.getAllMediaCalls, 1);
      expect(mediaRepository.getMediaByIdCalls, 20);
      expect(
        mediaRepository.maxActiveLookups,
        lessThanOrEqualTo(FavoriteMediaUseCase.resolveMissingConcurrency),
      );
    });
  });

  group('persistMediaBatch', () {
    test('persists additions with a single upsert', () async {
      await useCase.persistMediaBatch([_media('a'), _media('b'), _media('c')]);

      expect(mediaRepository.upsertCalls, 1);
      expect(
        mediaRepository.upsertedBatches.single.map((m) => m.id).toList(),
        <String>['a', 'b', 'c'],
      );
      expect(mediaRepository.cache.map((m) => m.id).toSet(), <String>{
        'a',
        'b',
        'c',
      });
    });

    test('empty batch performs no upsert', () async {
      await useCase.persistMediaBatch(const <MediaEntity>[]);

      expect(mediaRepository.upsertCalls, 0);
    });

    test('persistMedia delegates to a single upsert', () async {
      await useCase.persistMedia(_media('solo'));

      expect(mediaRepository.upsertCalls, 1);
      expect(
        mediaRepository.upsertedBatches.single.map((m) => m.id).toList(),
        <String>['solo'],
      );
    });
  });
}
