import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/application/collection_selection.dart';
import 'package:media_fast_view/features/collections/data/catalog/isar_library_media_catalog.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

const String _isarCorePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/'
    'isar_flutter_libs/macos/libisar.dylib';

void main() {
  final bool canRun = Platform.isMacOS && File(_isarCorePath).existsSync();

  setUpAll(() async {
    if (!canRun) {
      return;
    }
    await Isar.initializeIsarCore(
      libraries: <Abi, String>{
        Abi.macosArm64: File(_isarCorePath).absolute.path,
        Abi.macosX64: File(_isarCorePath).absolute.path,
      },
    );
  });

  test(
    'real catalog pages save large overlapping-root selections through Isar',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-paged-selection-integration-',
      );
      final Directory stageRoot = Directory('${directory.path}/staging');
      final IsarDatabase database = IsarDatabase(
        schemas: isarCollectionSchemas,
        name: 'collections_paged_${DateTime.now().microsecondsSinceEpoch}',
        directoryResolver: () async => directory,
      );
      await database.open();
      final Isar isar = database.instance;
      final DateTime modifiedAt = DateTime.utc(2026, 10, 15, 12);
      const int count = 700;

      await isar.writeTxn(() async {
        await isar.collection<DirectoryCollection>().put(
          DirectoryCollection(
            directoryId: 'root-a',
            path: '/library',
            name: 'Library',
            tagIds: <String>[],
            profileIds: <String>['profile-a'],
            lastModified: modifiedAt,
          ),
        );
        await isar.collection<DirectoryCollection>().put(
          DirectoryCollection(
            directoryId: 'root-b',
            path: '/library/shared',
            name: 'Shared child',
            tagIds: <String>[],
            profileIds: <String>['profile-b'],
            lastModified: modifiedAt,
          ),
        );
        await isar.collection<MediaCollection>().putAll(
          List<MediaCollection>.generate(count + 1, (index) {
            final bool outsideVisibleRoot = index == count;
            final String suffix = index == 350 ? 'mp4' : 'jpg';
            final String path = outsideVisibleRoot
                ? '/library/outside.jpg'
                : '/library/shared/file-$index.$suffix';
            return MediaCollection(
              mediaId: outsideVisibleRoot
                  ? 'integration-media-outside'
                  : 'integration-media-$index',
              path: path,
              name: path.split('/').last,
              type: !outsideVisibleRoot && index == 350
                  ? MediaType.video
                  : MediaType.image,
              size: 2048 + index,
              lastModified: modifiedAt,
              tagIds: <String>[],
              // All files were indexed through profile A's parent root.
              directoryId: 'root-a',
            );
          }),
        );
      });

      final IsarLibraryMediaCatalog catalog = IsarLibraryMediaCatalog(database);
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      CollectionSelectionSnapshot? snapshot;
      addTearDown(() async {
        await snapshot?.dispose();
        await catalog.dispose();
        await database.close();
        await directory.delete(recursive: true);
      });

      snapshot =
          await CollectionSelectionResolver(
                catalog,
                temporaryDirectoryProvider: () async => stageRoot,
              )
              .resolveForSave(
                profileId: 'profile-b',
                items: <CollectionSelectionItem>[
                  for (var index = 0; index < count; index += 1)
                    CollectionSelectionItem(
                      _media(
                        '/library/shared/file-$index.${index == 350 ? 'mp4' : 'jpg'}',
                        index == 350 ? MediaType.video : MediaType.image,
                        modifiedAt,
                        2048 + index,
                      ),
                      timestampMs: index == 350 ? 18700 : null,
                    ),
                  CollectionSelectionItem(
                    _media(
                      '/library/outside.jpg',
                      MediaType.image,
                      modifiedAt,
                      3072,
                    ),
                  ),
                  CollectionSelectionItem(
                    _media(
                      '/temporary/query.jpg',
                      MediaType.image,
                      modifiedAt,
                      1,
                    ),
                  ),
                ],
                source: 'Integration library',
                partialResults: true,
                displayedResults: true,
                resultLimit: 900,
              )
              .timeout(const Duration(seconds: 15));

      expect(snapshot.assetCount, count);
      expect(snapshot.excludedCount, 2);
      expect(snapshot.assets, hasLength(4));
      expect(
        snapshot.provenance,
        'Integration library · Saved from partial results',
      );
      final pageSizes = <int>[];
      Stream<ManualCollectionSavePage> observedPages() async* {
        await for (final page in snapshot!.assetPages()) {
          pageSizes.add(page.assets.length);
          yield page;
        }
      }

      final CollectionEntity saved = await repository
          .saveManualCollectionPages(
            profileId: 'profile-b',
            name: 'Integration snapshot',
            pages: observedPages(),
            expectedAssetCount: count,
            provenance: snapshot.provenance,
            isSnapshotCurrent: () => snapshot!.isSnapshotCurrent,
          )
          .timeout(const Duration(seconds: 15));

      expect(pageSizes, <int>[256, 256, 188]);
      final CollectionSummaryPage summaries = await repository.pageCollections(
        profileId: 'profile-b',
        kind: CollectionKind.manual,
      );
      expect(summaries.collections.single.collection.id, saved.id);
      expect(summaries.collections.single.memberCount, count);

      CollectionMember? videoMember;
      String? cursor;
      do {
        final CollectionMemberPage memberPage = await repository.getMembers(
          profileId: 'profile-b',
          collectionId: saved.id,
          afterAssetId: cursor,
          limit: 100,
        );
        for (final member in memberPage.members) {
          if (member.asset.path == '/library/shared/file-350.mp4') {
            videoMember = member;
            break;
          }
        }
        cursor = memberPage.nextCursor;
      } while (videoMember == null && cursor != null);

      expect(videoMember, isNotNull);
      expect(
        videoMember!.contributions.single.provenance,
        contains('"source":"Integration library · Saved from partial results"'),
      );
      expect(
        videoMember.contributions.single.provenance,
        contains('"videoTimestampMs":18700'),
      );

      await snapshot.dispose();
      expect(
        await Directory(
          '${stageRoot.path}/collection_save_snapshots',
        ).list().toList(),
        isEmpty,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );
}

MediaEntity _media(
  String path,
  MediaType type,
  DateTime lastModified,
  int size,
) => MediaEntity(
  id: path,
  path: path,
  name: path.split('/').last,
  type: type,
  size: size,
  lastModified: lastModified,
  tagIds: const <String>[],
  directoryId: 'root-a',
);
