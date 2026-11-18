import 'dart:ffi';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/data/catalog/isar_library_media_catalog.dart';
import 'package:media_fast_view/features/collections/data/isar/collection_records.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collection_projection_repository.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

const int _rowCount = 100000;
const int _pageSize = 256;
const String _corePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/'
    'isar_flutter_libs/macos/libisar.dylib';
const bool _runBenchmark = bool.fromEnvironment(
  'RUN_COLLECTIONS_100K_BENCHMARK',
);

void main() {
  final bool canRun = Platform.isMacOS && File(_corePath).existsSync();

  setUpAll(() async {
    if (!canRun || !_runBenchmark) {
      return;
    }
    await Isar.initializeIsarCore(
      libraries: <Abi, String>{
        Abi.macosArm64: File(_corePath).absolute.path,
        Abi.macosX64: File(_corePath).absolute.path,
      },
    );
  });

  test(
    'real Isar catalog, references, projections, and viewer window at 100k',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-catalog-100k-',
      );
      final IsarDatabase database = IsarDatabase(
        schemas: isarCollectionSchemas,
        name: 'collections_bench_${DateTime.now().microsecondsSinceEpoch}',
        directoryResolver: () async => directory,
      );
      await database.open();
      addTearDown(() async {
        await database.close();
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });
      final Isar isar = database.instance;
      final DateTime stamp = DateTime.utc(2026, 1, 1);

      await isar.writeTxn(() async {
        await isar.collection<DirectoryCollection>().putAll(
          <DirectoryCollection>[
            DirectoryCollection(
              directoryId: 'bench-root',
              path: '/bench-library',
              name: 'bench-library',
              tagIds: const <String>[],
              profileIds: const <String>['bench-profile'],
              lastModified: stamp,
            ),
            DirectoryCollection(
              directoryId: 'bench-nested-root',
              path: '/bench-library/nested',
              name: 'nested',
              tagIds: const <String>[],
              profileIds: const <String>['bench-profile'],
              lastModified: stamp,
            ),
          ],
        );
        await isar.collection<CollectionRecord>().put(
          CollectionRecord(
            collectionId: 'bench-viewer-person',
            profileId: 'bench-profile',
            kind: CollectionKind.person,
            name: 'Benchmark person',
            createdAt: stamp,
            updatedAt: stamp,
          ),
        );
      });

      for (var start = 0; start < _rowCount; start += 1000) {
        final int end = (start + 1000).clamp(0, _rowCount);
        await isar.writeTxn(() async {
          await isar.collection<MediaCollection>().putAll(<MediaCollection>[
            for (var index = start; index < end; index += 1)
              _media(index, stamp),
          ]);
          await isar.collection<CollectionAssetRecord>().putAll(
            <CollectionAssetRecord>[
              for (var index = start; index < end; index += 1)
                _asset(index, stamp),
            ],
          );
          await isar.collection<CollectionMemberRecord>().putAll(
            <CollectionMemberRecord>[
              for (var index = start; index < end; index += 1) _member(index),
            ],
          );
          await isar.collection<CollectionProjectionRecord>().putAll(
            <CollectionProjectionRecord>[
              for (var index = start; index < end; index += 1)
                _projection(index, stamp),
            ],
          );
        });
      }

      final IsarLibraryMediaCatalog catalog = IsarLibraryMediaCatalog(database);
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );

      final int startingRss = ProcessInfo.currentRss;
      final int startingPeakRss = ProcessInfo.maxRss;
      final Stopwatch scanWatch = Stopwatch()..start();
      var catalogCount = 0;
      LibraryCatalogCursor? catalogCursor;
      while (true) {
        final LibraryMediaPage page = await catalog.pageVisibleMedia(
          profileId: 'bench-profile',
          rootDirectoryIds: const <String>['bench-root', 'bench-nested-root'],
          after: catalogCursor,
          limit: _pageSize,
        );
        catalogCount += page.assets.length;
        if (!page.hasMore || page.nextCursor == null) {
          break;
        }
        catalogCursor = page.nextCursor;
      }
      scanWatch.stop();
      expect(catalogCount, _rowCount);

      final Stopwatch resolveWatch = Stopwatch()..start();
      var resolvedCount = 0;
      for (var start = 0; start < _rowCount; start += _pageSize) {
        final int end = (start + _pageSize).clamp(0, _rowCount);
        final Map<String, LibraryCatalogAsset>
        resolved = await catalog.resolveMediaIds(
          profileId: 'bench-profile',
          rootDirectoryIds: const <String>['bench-root', 'bench-nested-root'],
          mediaIds: <String>[
            for (var index = start; index < end; index += 1) _mediaId(index),
          ],
        );
        resolvedCount += resolved.length;
      }
      resolveWatch.stop();
      expect(resolvedCount, _rowCount);

      final Stopwatch pathResolveWatch = Stopwatch()..start();
      catalog.resetQueryCounts();
      var pathResolvedCount = 0;
      var pathRequests = 0;
      for (var start = 0; start < _rowCount; start += _pageSize) {
        final int end = (start + _pageSize).clamp(0, _rowCount);
        final Map<String, LibraryCatalogAsset> resolved = await catalog
            .resolvePaths(
              profileId: 'bench-profile',
              rootDirectoryIds: const <String>[
                'bench-root',
                'bench-nested-root',
              ],
              paths: <String>[
                for (var index = start; index < end; index += 1) _path(index),
              ],
            );
        pathResolvedCount += resolved.length;
        pathRequests += 1;
      }
      pathResolveWatch.stop();
      // ignore: avoid_print
      print(
        'COLLECTIONS_100K_PATH_RESOLVE '
        'rows=$_rowCount requests=$pathRequests '
        'pathResolveMs=${pathResolveWatch.elapsedMilliseconds} '
        'mediaBatchReads=${catalog.bulkMediaReads} '
        'perPathReads=${catalog.singleMediaReads}',
      );
      expect(pathResolvedCount, _rowCount);
      expect(pathRequests, 391);
      expect(catalog.bulkMediaReads, lessThanOrEqualTo(391));
      expect(catalog.singleMediaReads, 0);

      final Stopwatch referenceWatch = Stopwatch()..start();
      var referenceCount = 0;
      CollectionAssetRefCursor? refCursor;
      while (true) {
        final page = await repository.pageAssetRefs(
          after: refCursor,
          limit: _pageSize,
        );
        referenceCount += page.references.length;
        if (!page.hasMore || page.nextCursor == null) {
          break;
        }
        refCursor = page.nextCursor;
      }
      referenceWatch.stop();
      expect(referenceCount, _rowCount);

      final Stopwatch projectionWatch = Stopwatch()..start();
      var projectionCount = 0;
      String? projectionCursor;
      while (true) {
        final page = await repository.pageSubjectProjections(
          profileId: 'bench-profile',
          afterProjectionId: projectionCursor,
          limit: _pageSize,
        );
        projectionCount += page.length;
        if (page.length < _pageSize) {
          break;
        }
        projectionCursor = _subjectProjectionId(page.last);
      }
      projectionWatch.stop();
      expect(projectionCount, _rowCount);

      final Stopwatch viewerWatch = Stopwatch()..start();
      final CollectionMemberWindow viewer = await repository.getMemberWindow(
        profileId: 'bench-profile',
        collectionId: 'bench-viewer-person',
        anchorAssetId: _assetId(50000),
        before: 100,
        after: 100,
      );
      viewerWatch.stop();

      final int endingRss = ProcessInfo.currentRss;
      final int endingPeakRss = ProcessInfo.maxRss;
      final Map<String, String> machine = await _machineInfo();
      // This single line is copied into docs/collections_catalog_benchmark.md.
      // ignore: avoid_print
      print(
        'COLLECTIONS_100K_BENCHMARK '
        'rows=$_rowCount pageSize=$_pageSize '
        'catalogMs=${scanWatch.elapsedMilliseconds} '
        'batchedResolveMs=${resolveWatch.elapsedMilliseconds} '
        'assetRefPagesMs=${referenceWatch.elapsedMilliseconds} '
        'projectionReconcileMs=${projectionWatch.elapsedMilliseconds} '
        'viewerWindowMs=${viewerWatch.elapsedMilliseconds} '
        'viewerMembers=${viewer.members.length} '
        'viewerEarlier=${viewer.hasEarlier} viewerLater=${viewer.hasLater} '
        'startRssBytes=$startingRss endRssBytes=$endingRss '
        'processPeakRssBytes=${endingPeakRss > startingPeakRss ? endingPeakRss : startingPeakRss} '
        'machine=$machine',
      );
      expect(viewer.hasEarlier, isTrue);
      expect(viewer.hasLater, isTrue);
      expect(viewer.members, hasLength(201));
      expect(viewer.anchorIndex, 100);
      await catalog.dispose();
    },
    skip: !_runBenchmark
        ? 'Set RUN_COLLECTIONS_100K_BENCHMARK=true to run the large real-Isar benchmark.'
        : canRun
        ? false
        : 'Requires the bundled macOS Isar core.',
    timeout: const Timeout(Duration(minutes: 10)),
  );
}

String _mediaId(int index) => 'bench-media-${index.toString().padLeft(6, '0')}';

String _assetId(int index) => 'bench-asset-${index.toString().padLeft(6, '0')}';

String _path(int index) => index.isEven
    ? '/bench-library/photo-${index.toString().padLeft(6, '0')}.jpg'
    : '/bench-library/nested/photo-${index.toString().padLeft(6, '0')}.jpg';

MediaCollection _media(int index, DateTime stamp) {
  final String path = _path(index);
  return MediaCollection(
    mediaId: _mediaId(index),
    path: path,
    name: path.split('/').last,
    type: MediaType.image,
    size: 1024,
    lastModified: stamp,
    tagIds: const <String>[],
    directoryId: index.isEven ? 'bench-root' : 'bench-nested-root',
  );
}

CollectionAssetRecord _asset(int index, DateTime stamp) =>
    CollectionAssetRecord(
      assetId: _assetId(index),
      profileId: 'bench-profile',
      mediaId: _mediaId(index),
      path: _path(index),
      name: _path(index).split('/').last,
      revision: '1024_${stamp.millisecondsSinceEpoch}',
      type: MediaType.image,
      size: 1024,
      lastModified: stamp,
      directoryId: index.isEven ? 'bench-root' : 'bench-nested-root',
      tagIds: const <String>[],
      availability: CollectionAssetAvailability.available,
      lastObservedAt: stamp,
    );

CollectionMemberRecord _member(int index) => CollectionMemberRecord(
  memberId: 'bench-viewer-person:${_assetId(index)}',
  profileId: 'bench-profile',
  collectionId: 'bench-viewer-person',
  assetId: _assetId(index),
  contributionCount: 1,
  availability: CollectionAssetAvailability.available,
);

CollectionProjectionRecord _projection(int index, DateTime stamp) =>
    CollectionProjectionRecord(
      projectionId: _subjectProjectionIdParts(
        'bench-profile',
        _assetId(index),
        '1024_${stamp.millisecondsSinceEpoch}',
        'benchmark-recipe-v1',
      ),
      profileId: 'bench-profile',
      kind: CollectionProjectionKind.subjectClassification,
      key: 'bench-key-$index',
      recipe: 'benchmark-recipe-v1',
      payload:
          '{"labels":[{"label":"person","confidence":0.91},'
          '{"label":"outdoor","confidence":0.77}],'
          '"frames":[{"timestampMs":0,"labels":'
          '[{"label":"person","confidence":0.55}]}]}',
      updatedAt: stamp,
      assetId: _assetId(index),
      mediaId: _mediaId(index),
      revision: '1024_${stamp.millisecondsSinceEpoch}',
    );

String _subjectProjectionId(SubjectClassificationProjection projection) =>
    _subjectProjectionIdParts(
      projection.profileId,
      projection.assetId,
      projection.revision,
      projection.recipe,
    );

String _subjectProjectionIdParts(
  String profileId,
  String assetId,
  String revision,
  String recipe,
) => sha256
    .convert(
      utf8.encode('$profileId\u0000$assetId\u0000$revision\u0000$recipe'),
    )
    .toString();

Future<Map<String, String>> _machineInfo() async {
  final Map<String, String> info = <String, String>{
    'platform': Platform.operatingSystem,
    'processors': '${Platform.numberOfProcessors}',
  };
  for (final String key in <String>[
    'hw.model',
    'hw.memsize',
    'machdep.cpu.brand_string',
  ]) {
    final ProcessResult result = await Process.run('sysctl', <String>[
      '-n',
      key,
    ]);
    if (result.exitCode == 0) {
      info[key] = (result.stdout as String).trim();
    }
  }
  return info;
}
