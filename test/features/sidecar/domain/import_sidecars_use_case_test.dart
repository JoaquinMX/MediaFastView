import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/services/logging_service.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_item_type.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/tag_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/tag_repository.dart';
import 'package:media_fast_view/features/sidecar/data/sidecar_file_service.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_backup.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_file_entry.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_file_stat.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_folder_data.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_manifest.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_read_report.dart';
import 'package:media_fast_view/features/sidecar/domain/repositories/sidecar_repository.dart';
import 'package:media_fast_view/features/sidecar/domain/use_cases/import_sidecars_use_case.dart';
import 'package:media_fast_view/features/tagging/domain/use_cases/assign_tag_use_case.dart';
import 'package:media_fast_view/features/tagging/domain/use_cases/create_tag_use_case.dart';
import 'package:media_fast_view/shared/utils/directory_id_utils.dart';
import 'package:media_fast_view/shared/utils/media_id_utils.dart';

import '../sidecar_fakes.dart';

void main() {
  test(
    'merges tags by name, unions assignments, and re-links by live id',
    () async {
      const rootPath = '/lib';
      final rootId = generateDirectoryId(rootPath);
      final root = DirectoryEntity(
        id: rootId,
        path: rootPath,
        name: 'lib',
        thumbnailPath: null,
        tagIds: const <String>[],
        lastModified: DateTime(2020),
        bookmarkData: 'bm',
      );

      // 'Family' already exists in the profile; the manifest references it as
      // 'family' (different case) and must reuse it, not create a duplicate.
      final familyTag = TagEntity(
        id: 't-existing',
        name: 'Family',
        color: 0xFFFF0000,
        createdAt: DateTime(2020),
      );

      // IMG1 is already cached with the Family tag; the import must union 'Travel'
      // onto it rather than replace it.
      final img1Id = generateMediaIdFromMetadata(
        size: 100,
        lastModified: DateTime.fromMillisecondsSinceEpoch(1000),
        fileName: 'IMG1.jpg',
      );
      final existingImg1 = MediaEntity(
        id: img1Id,
        path: '/lib/a/IMG1.jpg',
        name: 'IMG1.jpg',
        type: MediaType.image,
        size: 100,
        lastModified: DateTime.fromMillisecondsSinceEpoch(1000),
        tagIds: const <String>['t-existing'],
        directoryId: generateDirectoryId('/lib/a'),
      );

      final folderA = SidecarFolderData(
        folderPath: '/lib/a',
        manifest: SidecarManifest(
          generatedAt: DateTime(2026),
          tags: const <String, SidecarTagDef>{
            'family': SidecarTagDef(color: 0xFFFF0000),
            'Travel': SidecarTagDef(color: 0xFF0000FF),
          },
          files: const <String, SidecarFileEntry>{
            'IMG1.jpg': SidecarFileEntry(
              size: 100,
              mtimeMs: 1000,
              tags: <String>['family', 'Travel'],
              favorite: true,
            ),
            'GONE.jpg': SidecarFileEntry(
              size: 5,
              mtimeMs: 5,
              tags: <String>['family'],
            ),
          },
        ),
        liveStats: const <String, SidecarFileStat>{
          'IMG1.jpg': SidecarFileStat(size: 100, mtimeMs: 1000),
        },
        missingFileNames: const <String>{'GONE.jpg'},
      );

      final rootFolder = SidecarFolderData(
        folderPath: rootPath,
        manifest: SidecarManifest(
          generatedAt: DateTime(2026),
          folderTags: const <String>['family'],
          folderFavorite: true,
          tags: const <String, SidecarTagDef>{
            'family': SidecarTagDef(color: 0xFFFF0000),
          },
        ),
        liveStats: const <String, SidecarFileStat>{},
        missingFileNames: const <String>{},
      );
      final backup = SidecarBackup(
        generatedAt: DateTime(2026),
        roots: <SidecarBackupRoot>[
          SidecarBackupRoot(
            originalPath: '/old/library',
            name: 'library',
            manifestsByRelativeFolder: <String, SidecarManifest>{
              'a': folderA.manifest,
              '.': rootFolder.manifest,
            },
          ),
        ],
      );

      final mediaRepository = FakeMediaRepository(<MediaEntity>[existingImg1]);
      final directoryRepository = FakeDirectoryRepository(<DirectoryEntity>[
        root,
      ]);
      final favoritesRepository = FakeFavoritesRepository();
      final tagRepository = FakeTagRepository(<TagEntity>[familyTag]);
      final sidecarRepository = FakeSidecarRepository(
        readData: <String, List<SidecarFolderData>>{
          rootId: <SidecarFolderData>[folderA, rootFolder],
        },
      );

      final useCase = ImportSidecarsUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: favoritesRepository,
        tagRepository: tagRepository,
        createTagUseCase: CreateTagUseCase(
          tagRepository,
          generateId: () => 'tag-travel',
        ),
        assignTagUseCase: AssignTagUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
        sidecarRepository: sidecarRepository,
        mediaTypeResolver: (_) => MediaType.image,
      );

      final result = await useCase(
        backup: backup,
        rootMappings: <String, String?>{'/old/library': rootId},
      );

      // Re-link: one media upserted, keyed by the id recomputed from live stat.
      expect(mediaRepository.upserted, hasLength(1));
      final upserted = mediaRepository.upserted.single;
      expect(upserted.id, img1Id);
      // Union: existing Family tag preserved, new Travel tag added.
      expect(upserted.tagIds.toSet(), <String>{'t-existing', 'tag-travel'});

      expect(result.filesLinked, 1);
      expect(result.filesNotFound, 1); // GONE.jpg
      expect(result.tagsCreated, 1); // Travel only; 'family' matched existing
      expect(result.manifestsRead, 2);

      // Favorites: IMG1 (media) and the folder itself (directory).
      expect(result.favoritesApplied, 2);
      final favoriteTypes = favoritesRepository.added
          .map((f) => f.itemType)
          .toList();
      expect(
        favoriteTypes,
        containsAll(<FavoriteItemType>[
          FavoriteItemType.media,
          FavoriteItemType.directory,
        ]),
      );
      expect(
        favoritesRepository.added.map((f) => f.itemId),
        containsAll(<String>[img1Id, rootId]),
      );

      // Folder-level tags applied to the tracked root by re-derived id.
      expect(directoryRepository.updatedTags[rootId], <String>['t-existing']);
    },
  );

  test('returns an empty result when no manifests are found', () async {
    final root = DirectoryEntity(
      id: generateDirectoryId('/lib'),
      path: '/lib',
      name: 'lib',
      thumbnailPath: null,
      tagIds: const <String>[],
      lastModified: DateTime(2020),
      bookmarkData: 'bm',
    );
    final tagRepository = FakeTagRepository();
    final directoryRepository = FakeDirectoryRepository(<DirectoryEntity>[
      root,
    ]);

    final useCase = ImportSidecarsUseCase(
      directoryRepository: directoryRepository,
      mediaRepository: FakeMediaRepository(),
      favoritesRepository: FakeFavoritesRepository(),
      tagRepository: tagRepository,
      createTagUseCase: CreateTagUseCase(tagRepository),
      assignTagUseCase: AssignTagUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: FakeMediaRepository(),
      ),
      sidecarRepository: FakeSidecarRepository(),
      mediaTypeResolver: (_) => MediaType.image,
    );

    final backup = SidecarBackup(
      generatedAt: DateTime(2026),
      roots: const <SidecarBackupRoot>[
        SidecarBackupRoot(
          originalPath: '/lib',
          name: 'lib',
          manifestsByRelativeFolder: <String, SidecarManifest>{},
        ),
      ],
    );
    final result = await useCase(
      backup: backup,
      rootMappings: <String, String?>{'/lib': root.id},
    );

    expect(result.manifestsRead, 0);
    expect(result.filesLinked, 0);
    expect(result.foundNothing, isTrue);
  });

  test('prepares exact mappings and leaves moved roots for the user', () async {
    final currentRoot = DirectoryEntity(
      id: 'current',
      path: '/current/photos',
      name: 'photos',
      thumbnailPath: null,
      tagIds: const <String>[],
      lastModified: DateTime(2020),
    );
    final directoryRepository = FakeDirectoryRepository(<DirectoryEntity>[
      currentRoot,
    ]);
    final tagRepository = FakeTagRepository();
    final mediaRepository = FakeMediaRepository();
    final useCase = ImportSidecarsUseCase(
      directoryRepository: directoryRepository,
      mediaRepository: mediaRepository,
      favoritesRepository: FakeFavoritesRepository(),
      tagRepository: tagRepository,
      createTagUseCase: CreateTagUseCase(tagRepository),
      assignTagUseCase: AssignTagUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
      ),
      sidecarRepository: FakeSidecarRepository(),
    );
    final backup = SidecarBackup(
      generatedAt: DateTime(2026),
      roots: const <SidecarBackupRoot>[
        SidecarBackupRoot(
          originalPath: '/current/photos',
          name: 'photos',
          manifestsByRelativeFolder: <String, SidecarManifest>{},
        ),
        SidecarBackupRoot(
          originalPath: '/old/videos',
          name: 'videos',
          manifestsByRelativeFolder: <String, SidecarManifest>{},
        ),
      ],
    );

    final preparation = await useCase.prepare(backup);

    expect(preparation.automaticRootMappings, <String, String>{
      '/current/photos': currentRoot.id,
    });
    expect(preparation.unmatchedRoots.single.originalPath, '/old/videos');
  });

  test(
    'reports explicitly skipped saved roots without mutating repositories',
    () async {
      final directoryRepository = FakeDirectoryRepository();
      final mediaRepository = FakeMediaRepository();
      final tagRepository = FakeTagRepository();
      final favoritesRepository = FakeFavoritesRepository();
      final useCase = ImportSidecarsUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: favoritesRepository,
        tagRepository: tagRepository,
        createTagUseCase: CreateTagUseCase(tagRepository),
        assignTagUseCase: AssignTagUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
        sidecarRepository: FakeSidecarRepository(),
      );
      final backup = SidecarBackup(
        generatedAt: DateTime(2026),
        roots: <SidecarBackupRoot>[
          SidecarBackupRoot(
            originalPath: '/old/photos',
            name: 'photos',
            manifestsByRelativeFolder: <String, SidecarManifest>{
              '.': SidecarManifest(generatedAt: DateTime(2026)),
            },
          ),
        ],
      );

      final result = await useCase(
        backup: backup,
        rootMappings: const <String, String?>{'/old/photos': null},
      );

      expect(result.rootsSkipped, 1);
      expect(mediaRepository.upserted, isEmpty);
      expect(favoritesRepository.added, isEmpty);
      expect(tagRepository.tags, isEmpty);
    },
  );

  test(
    'writes heterogeneous directory tags with a single batch call',
    () async {
      DirectoryEntity dir(String path, [List<String> tags = const []]) {
        return DirectoryEntity(
          id: generateDirectoryId(path),
          path: path,
          name: path.split('/').last,
          thumbnailPath: null,
          tagIds: tags,
          lastModified: DateTime(2020),
        );
      }

      final keep = TagEntity(
        id: 't-keep',
        name: 'Keep',
        color: 0xFF111111,
        createdAt: DateTime(2020),
      );
      final rootA = dir('/lib', const <String>['t-keep']);
      final rootB = dir('/photos');

      final manifestA = SidecarManifest(
        generatedAt: DateTime(2026),
        folderTags: const <String>['Keep', 'Shared'],
        tags: const <String, SidecarTagDef>{
          'Keep': SidecarTagDef(color: 0xFF111111),
          'Shared': SidecarTagDef(color: 0xFFFF0000),
        },
      );
      final manifestB = SidecarManifest(
        generatedAt: DateTime(2026),
        folderTags: const <String>['Shared', 'Extra'],
        tags: const <String, SidecarTagDef>{
          // Same name, different color: first encounter must win.
          'Shared': SidecarTagDef(color: 0xFF0000FF),
          'Extra': SidecarTagDef(color: 0xFF00FF00),
        },
      );
      final backup = SidecarBackup(
        generatedAt: DateTime(2026),
        roots: <SidecarBackupRoot>[
          SidecarBackupRoot(
            originalPath: '/old/lib',
            name: 'lib',
            manifestsByRelativeFolder: <String, SidecarManifest>{
              '.': manifestA,
            },
          ),
          SidecarBackupRoot(
            originalPath: '/old/photos',
            name: 'photos',
            manifestsByRelativeFolder: <String, SidecarManifest>{
              '.': manifestB,
            },
          ),
        ],
      );

      final tagRepository = FakeTagRepository(<TagEntity>[keep]);
      final directoryRepository = FakeDirectoryRepository(<DirectoryEntity>[
        rootA,
        rootB,
      ]);
      final mediaRepository = FakeMediaRepository();
      final favoritesRepository = FakeFavoritesRepository();
      var counter = 0;
      final useCase = ImportSidecarsUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: favoritesRepository,
        tagRepository: tagRepository,
        createTagUseCase: CreateTagUseCase(
          tagRepository,
          generateId: () => 't-new-${counter++}',
        ),
        assignTagUseCase: AssignTagUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
        sidecarRepository: FakeSidecarRepository(
          readData: <String, List<SidecarFolderData>>{
            rootA.id: <SidecarFolderData>[
              SidecarFolderData(
                folderPath: '/lib',
                manifest: manifestA,
                liveStats: const <String, SidecarFileStat>{},
                missingFileNames: const <String>{},
              ),
            ],
            rootB.id: <SidecarFolderData>[
              SidecarFolderData(
                folderPath: '/photos',
                manifest: manifestB,
                liveStats: const <String, SidecarFileStat>{},
                missingFileNames: const <String>{},
              ),
            ],
          },
        ),
        mediaTypeResolver: (_) => MediaType.image,
      );

      final result = await useCase(
        backup: backup,
        rootMappings: <String, String?>{
          '/old/lib': rootA.id,
          '/old/photos': rootB.id,
        },
      );

      expect(result.manifestsRead, 2);
      expect(result.tagsCreated, 2); // Shared once + Extra; Keep reused.
      expect(result.failures, isEmpty);
      expect(
        directoryRepository.updateDirectoryTagsBatchCallCount,
        1,
        reason: 'directory tags must be written with one batch call',
      );
      final payload = directoryRepository.batchPayloads.single;
      expect(payload.keys.toSet(), <String>{rootA.id, rootB.id});

      final sharedId = tagRepository.tags
          .singleWhere((t) => t.name == 'Shared')
          .id;
      final extraId = tagRepository.tags
          .singleWhere((t) => t.name == 'Extra')
          .id;
      // First-encounter color precedence: manifestA's red wins over blue.
      expect(
        tagRepository.tags.singleWhere((t) => t.name == 'Shared').color,
        0xFFFF0000,
      );
      // Additive + deduplicated: existing Keep preserved, no duplicates.
      expect(payload[rootA.id], <String>['t-keep', sharedId]);
      expect(payload[rootB.id], <String>[sharedId, extraId]);
      expect(directoryRepository.updatedTags[rootA.id], <String>[
        't-keep',
        sharedId,
      ]);
      expect(directoryRepository.updatedTags[rootB.id], <String>[
        sharedId,
        extraId,
      ]);
    },
  );

  test('fetches tag and media snapshots concurrently', () async {
    final root = DirectoryEntity(
      id: generateDirectoryId('/lib'),
      path: '/lib',
      name: 'lib',
      thumbnailPath: null,
      tagIds: const <String>[],
      lastModified: DateTime(2020),
    );
    final folder = SidecarFolderData(
      folderPath: '/lib',
      manifest: SidecarManifest(
        generatedAt: DateTime(2026),
        tags: const <String, SidecarTagDef>{
          'New': SidecarTagDef(color: 0xFF123456),
        },
        files: const <String, SidecarFileEntry>{
          'IMG1.jpg': SidecarFileEntry(
            size: 10,
            mtimeMs: 1000,
            tags: <String>['New'],
          ),
        },
      ),
      liveStats: const <String, SidecarFileStat>{
        'IMG1.jpg': SidecarFileStat(size: 10, mtimeMs: 1000),
      },
      missingFileNames: const <String>{},
    );
    final backup = SidecarBackup(
      generatedAt: DateTime(2026),
      roots: <SidecarBackupRoot>[
        SidecarBackupRoot(
          originalPath: '/lib',
          name: 'lib',
          manifestsByRelativeFolder: <String, SidecarManifest>{
            '.': folder.manifest,
          },
        ),
      ],
    );

    final tagsStarted = Completer<void>();
    final mediaStarted = Completer<void>();
    final release = Completer<void>();
    final tagRepository = _GatedTagRepository(
      tagsStarted: tagsStarted,
      release: release,
    );
    final mediaRepository = _GatedMediaRepository(
      mediaStarted: mediaStarted,
      release: release,
    );
    final directoryRepository = FakeDirectoryRepository(<DirectoryEntity>[
      root,
    ]);
    final useCase = ImportSidecarsUseCase(
      directoryRepository: directoryRepository,
      mediaRepository: mediaRepository,
      favoritesRepository: FakeFavoritesRepository(),
      tagRepository: tagRepository,
      createTagUseCase: CreateTagUseCase(tagRepository),
      assignTagUseCase: AssignTagUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
      ),
      sidecarRepository: FakeSidecarRepository(
        readData: <String, List<SidecarFolderData>>{
          root.id: <SidecarFolderData>[folder],
        },
      ),
      mediaTypeResolver: (_) => MediaType.image,
    );

    final future = useCase(
      backup: backup,
      rootMappings: <String, String?>{'/lib': root.id},
    );
    // Both snapshots must start before either finishes: with serial awaits the
    // second starter would never fire until after release. Poll with an
    // iteration cap (mirroring the export gating test) so a serial
    // regression fails fast instead of hanging until the global timeout.
    // The release is guaranteed via addTearDown so a failure cannot leave
    // the pending import hanging the suite.
    addTearDown(() {
      if (!release.isCompleted) {
        release.complete();
      }
    });
    for (
      var i = 0;
      i < 100 && !(tagsStarted.isCompleted && mediaStarted.isCompleted);
      i++
    ) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(tagsStarted.isCompleted, isTrue);
    expect(mediaStarted.isCompleted, isTrue);
    if (!release.isCompleted) {
      release.complete();
    }

    final result = await future;
    // Output assertions accompany the instrumentation: the import really ran.
    expect(result.filesLinked, 1);
    expect(result.tagsCreated, 1);
    expect(mediaRepository.upserted, hasLength(1));
    expect(tagRepository.tags.map((t) => t.name), contains('New'));
  });

  test(
    'prepare matches normalized duplicates in order with first-unused id',
    () async {
      final first = DirectoryEntity(
        id: 'id-first',
        path: '/photos',
        name: 'photos',
        thumbnailPath: null,
        tagIds: const <String>[],
        lastModified: DateTime(2020),
      );
      final second = DirectoryEntity(
        id: 'id-second',
        path: '/photos/',
        name: 'photos',
        thumbnailPath: null,
        tagIds: const <String>[],
        lastModified: DateTime(2020),
      );
      final directoryRepository = FakeDirectoryRepository(<DirectoryEntity>[
        first,
        second,
      ]);
      final mediaRepository = FakeMediaRepository();
      final tagRepository = FakeTagRepository();
      final useCase = ImportSidecarsUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: FakeFavoritesRepository(),
        tagRepository: tagRepository,
        createTagUseCase: CreateTagUseCase(tagRepository),
        assignTagUseCase: AssignTagUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
        sidecarRepository: FakeSidecarRepository(),
      );
      final backup = SidecarBackup(
        generatedAt: DateTime(2026),
        roots: const <SidecarBackupRoot>[
          SidecarBackupRoot(
            originalPath: '/photos',
            name: 'photos',
            manifestsByRelativeFolder: <String, SidecarManifest>{},
          ),
          SidecarBackupRoot(
            originalPath: '/photos/',
            name: 'photos',
            manifestsByRelativeFolder: <String, SidecarManifest>{},
          ),
        ],
      );

      final preparation = await useCase.prepare(backup);

      expect(preparation.automaticRootMappings, <String, String>{
        '/photos': 'id-first',
        '/photos/': 'id-second',
      });
      expect(preparation.unmatchedRoots, isEmpty);
    },
  );

  test(
    'prepare auto-matches saved roots differing only by normalization',
    () async {
      // Regression: the index key must use the same canonicalized form that
      // p.equals compares, so a saved root that differs from the current
      // root only by trailing separators, doubled separators, or dot
      // segments still auto-maps instead of prompting. Export deliberately
      // preserves raw stored paths, so these spellings reach prepare.
      const aliases = <String>[
        '/photos/',
        '/photos//',
        '/photos/./',
        '/photos/sub/..',
      ];
      for (final alias in aliases) {
        final currentRoot = DirectoryEntity(
          id: 'id-only',
          path: '/photos',
          name: 'photos',
          thumbnailPath: null,
          tagIds: const <String>[],
          lastModified: DateTime(2020),
        );
        final directoryRepository = FakeDirectoryRepository(
          <DirectoryEntity>[currentRoot],
        );
        final mediaRepository = FakeMediaRepository();
        final tagRepository = FakeTagRepository();
        final useCase = ImportSidecarsUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
          favoritesRepository: FakeFavoritesRepository(),
          tagRepository: tagRepository,
          createTagUseCase: CreateTagUseCase(tagRepository),
          assignTagUseCase: AssignTagUseCase(
            directoryRepository: directoryRepository,
            mediaRepository: mediaRepository,
          ),
          sidecarRepository: FakeSidecarRepository(),
        );
        final backup = SidecarBackup(
          generatedAt: DateTime(2026),
          roots: <SidecarBackupRoot>[
            SidecarBackupRoot(
              originalPath: alias,
              name: 'photos',
              manifestsByRelativeFolder: const <String, SidecarManifest>{},
            ),
          ],
        );

        final preparation = await useCase.prepare(backup);

        expect(
          preparation.automaticRootMappings,
          <String, String>{alias: 'id-only'},
          reason: 'saved root "$alias" should auto-match current "/photos"',
        );
        expect(
          preparation.unmatchedRoots,
          isEmpty,
          reason: 'saved root "$alias" must not prompt for mapping',
        );
      }
    },
  );

  test(
    'prepare does not auto-map a relative saved root to an absolute current root',
    () async {
      // Parity with the pre-change p.equals scan: p.equals is
      // normalize-equality on POSIX, so a relative saved path must not match
      // an absolute current path even when they share a cwd-resolved
      // spelling. Reachable only via a hand-crafted backup (real exports
      // always write absolute stored paths).
      final currentRoot = DirectoryEntity(
        id: 'id-only',
        path: '/photos',
        name: 'photos',
        thumbnailPath: null,
        tagIds: const <String>[],
        lastModified: DateTime(2020),
      );
      final directoryRepository = FakeDirectoryRepository(
        <DirectoryEntity>[currentRoot],
      );
      final mediaRepository = FakeMediaRepository();
      final tagRepository = FakeTagRepository();
      final useCase = ImportSidecarsUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: FakeFavoritesRepository(),
        tagRepository: tagRepository,
        createTagUseCase: CreateTagUseCase(tagRepository),
        assignTagUseCase: AssignTagUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
        sidecarRepository: FakeSidecarRepository(),
      );
      final backup = SidecarBackup(
        generatedAt: DateTime(2026),
        roots: const <SidecarBackupRoot>[
          SidecarBackupRoot(
            originalPath: 'photos',
            name: 'photos',
            manifestsByRelativeFolder: <String, SidecarManifest>{},
          ),
        ],
      );

      final preparation = await useCase.prepare(backup);

      expect(preparation.automaticRootMappings, isEmpty);
      expect(preparation.unmatchedRoots, hasLength(1));
      expect(preparation.unmatchedRoots.single.originalPath, 'photos');
    },
  );

  test(
    'uses the default extension resolver and skips missing/unsupported files',
    () async {
      final root = DirectoryEntity(
        id: generateDirectoryId('/lib'),
        path: '/lib',
        name: 'lib',
        thumbnailPath: null,
        tagIds: const <String>[],
        lastModified: DateTime(2020),
      );
      final manifest = SidecarManifest(
        generatedAt: DateTime(2026),
        tags: const <String, SidecarTagDef>{
          'Keep': SidecarTagDef(color: 0xFF111111),
        },
        files: const <String, SidecarFileEntry>{
          'a.jpg': SidecarFileEntry(
            size: 10,
            mtimeMs: 1000,
            tags: <String>['Keep'],
          ),
          'b.mp3': SidecarFileEntry(size: 20, mtimeMs: 2000, tags: <String>[]),
          'c.xyz': SidecarFileEntry(
            size: 30,
            mtimeMs: 3000,
            tags: <String>['Keep'],
          ),
          'gone.jpg': SidecarFileEntry(
            size: 40,
            mtimeMs: 4000,
            tags: <String>['Keep'],
          ),
        },
      );
      final folder = SidecarFolderData(
        folderPath: '/lib',
        manifest: manifest,
        liveStats: const <String, SidecarFileStat>{
          'a.jpg': SidecarFileStat(size: 10, mtimeMs: 1000),
          'b.mp3': SidecarFileStat(size: 20, mtimeMs: 2000),
          'c.xyz': SidecarFileStat(size: 30, mtimeMs: 3000),
        },
        missingFileNames: const <String>{'gone.jpg'},
      );
      final backup = SidecarBackup(
        generatedAt: DateTime(2026),
        roots: <SidecarBackupRoot>[
          SidecarBackupRoot(
            originalPath: '/lib',
            name: 'lib',
            manifestsByRelativeFolder: <String, SidecarManifest>{
              '.': manifest,
            },
          ),
        ],
      );

      final tagRepository = FakeTagRepository();
      final directoryRepository = FakeDirectoryRepository(<DirectoryEntity>[
        root,
      ]);
      final mediaRepository = FakeMediaRepository();
      // No mediaTypeResolver: exercises the shared FileService default.
      final useCase = ImportSidecarsUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: FakeFavoritesRepository(),
        tagRepository: tagRepository,
        createTagUseCase: CreateTagUseCase(tagRepository),
        assignTagUseCase: AssignTagUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
        sidecarRepository: FakeSidecarRepository(
          readData: <String, List<SidecarFolderData>>{
            root.id: <SidecarFolderData>[folder],
          },
        ),
      );

      final result = await useCase(
        backup: backup,
        rootMappings: <String, String?>{'/lib': root.id},
      );

      expect(result.filesLinked, 2);
      expect(result.filesNotFound, 1);
      expect(result.manifestsRead, 1);
      final paths = mediaRepository.upserted.map((m) => m.path).toSet();
      expect(paths, <String>{'/lib/a.jpg', '/lib/b.mp3'});
      final byPath = <String, MediaEntity>{
        for (final m in mediaRepository.upserted) m.path: m,
      };
      expect(byPath['/lib/a.jpg']!.type, MediaType.image);
      expect(byPath['/lib/b.mp3']!.type, MediaType.audio);
      // Unsupported .xyz is skipped without counting as missing.
      expect(paths, isNot(contains('/lib/c.xyz')));
    },
  );

  test('missing batch rows stay skipped but favorites still apply', () async {
    final root = DirectoryEntity(
      id: generateDirectoryId('/lib'),
      path: '/lib',
      name: 'lib',
      thumbnailPath: null,
      tagIds: const <String>[],
      lastModified: DateTime(2020),
    );
    final manifest = SidecarManifest(
      generatedAt: DateTime(2026),
      folderTags: const <String>['New'],
      folderFavorite: true,
      tags: const <String, SidecarTagDef>{
        'New': SidecarTagDef(color: 0xFF123456),
      },
      files: const <String, SidecarFileEntry>{
        'a.jpg': SidecarFileEntry(
          size: 10,
          mtimeMs: 1000,
          tags: <String>[],
          favorite: true,
        ),
      },
    );
    final folder = SidecarFolderData(
      folderPath: '/lib',
      manifest: manifest,
      liveStats: const <String, SidecarFileStat>{
        'a.jpg': SidecarFileStat(size: 10, mtimeMs: 1000),
      },
      missingFileNames: const <String>{},
    );
    final backup = SidecarBackup(
      generatedAt: DateTime(2026),
      roots: <SidecarBackupRoot>[
        SidecarBackupRoot(
          originalPath: '/lib',
          name: 'lib',
          manifestsByRelativeFolder: <String, SidecarManifest>{
            '.': manifest,
          },
        ),
      ],
    );

    final tagRepository = FakeTagRepository();
    final directoryRepository = FakeDirectoryRepository(<DirectoryEntity>[
      root,
    ])..missingBatchIds.add(root.id);
    final mediaRepository = FakeMediaRepository();
    final favoritesRepository = FakeFavoritesRepository();
    final useCase = ImportSidecarsUseCase(
      directoryRepository: directoryRepository,
      mediaRepository: mediaRepository,
      favoritesRepository: favoritesRepository,
      tagRepository: tagRepository,
      createTagUseCase: CreateTagUseCase(tagRepository),
      assignTagUseCase: AssignTagUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
      ),
      sidecarRepository: FakeSidecarRepository(
        readData: <String, List<SidecarFolderData>>{
          root.id: <SidecarFolderData>[folder],
        },
      ),
      mediaTypeResolver: (_) => MediaType.image,
    );

    final result = await useCase(
      backup: backup,
      rootMappings: <String, String?>{'/lib': root.id},
    );

    expect(directoryRepository.updateDirectoryTagsBatchCallCount, 1);
    // Disappearing directory: skipped, not fatal; both favorites land.
    expect(result.failures, isEmpty);
    expect(result.favoritesApplied, 2);
    expect(favoritesRepository.added, hasLength(2));
  });

  test('batch persistence failures block favorites and are not silent',
      () async {
    DirectoryEntity dir(String path) => DirectoryEntity(
          id: generateDirectoryId(path),
          path: path,
          name: path.split('/').last,
          thumbnailPath: null,
          tagIds: const <String>[],
          lastModified: DateTime(2020),
        );
    final rootA = dir('/a');
    final rootB = dir('/b');
    SidecarFolderData folderFor(String folderPath, String tag) {
      final manifest = SidecarManifest(
        generatedAt: DateTime(2026),
        folderTags: <String>[tag],
        folderFavorite: true,
        tags: <String, SidecarTagDef>{
          tag: const SidecarTagDef(color: 0xFF123456),
        },
        files: const <String, SidecarFileEntry>{
          'a.jpg': SidecarFileEntry(size: 10, mtimeMs: 1000, tags: <String>[]),
        },
      );
      return SidecarFolderData(
        folderPath: folderPath,
        manifest: manifest,
        liveStats: const <String, SidecarFileStat>{
          'a.jpg': SidecarFileStat(size: 10, mtimeMs: 1000),
        },
        missingFileNames: const <String>{},
      );
    }

    SidecarBackup backupWith(SidecarManifest mA, SidecarManifest mB) {
      return SidecarBackup(
        generatedAt: DateTime(2026),
        roots: <SidecarBackupRoot>[
          SidecarBackupRoot(
            originalPath: '/old/a',
            name: 'a',
            manifestsByRelativeFolder: <String, SidecarManifest>{'.': mA},
          ),
          SidecarBackupRoot(
            originalPath: '/old/b',
            name: 'b',
            manifestsByRelativeFolder: <String, SidecarManifest>{'.': mB},
          ),
        ],
      );
    }

    Future<ImportSidecarsUseCase> buildUseCase(
      FakeDirectoryRepository directories,
      FakeMediaRepository media,
      FakeFavoritesRepository favorites,
      FakeTagRepository tags,
      Map<String, List<SidecarFolderData>> readData,
    ) async {
      return ImportSidecarsUseCase(
        directoryRepository: directories,
        mediaRepository: media,
        favoritesRepository: favorites,
        tagRepository: tags,
        createTagUseCase: CreateTagUseCase(tags),
        assignTagUseCase: AssignTagUseCase(
          directoryRepository: directories,
          mediaRepository: media,
        ),
        sidecarRepository: FakeSidecarRepository(readData: readData),
        mediaTypeResolver: (_) => MediaType.image,
      );
    }

    final folderA = folderFor('/a', 'TagA');
    final folderB = folderFor('/b', 'TagB');
    final backup = backupWith(folderA.manifest, folderB.manifest);
    final mappings = <String, String?>{
      '/old/a': rootA.id,
      '/old/b': rootB.id,
    };

    // Case 1: the batch throws (persistence exception).
    {
      final tags = FakeTagRepository();
      final directories = FakeDirectoryRepository(<DirectoryEntity>[
        dir('/a'),
        dir('/b'),
      ])..batchErrorToThrow = StateError('disk gone');
      final media = FakeMediaRepository();
      final favorites = FakeFavoritesRepository();
      final useCase = await buildUseCase(
        directories,
        media,
        favorites,
        tags,
        <String, List<SidecarFolderData>>{
          rootA.id: <SidecarFolderData>[folderA],
          rootB.id: <SidecarFolderData>[folderB],
        },
      );
      await expectLater(
        useCase(backup: backup, rootMappings: mappings),
        throwsStateError,
      );
      expect(directories.updateDirectoryTagsBatchCallCount, 1);
      // Media was already staged, but favorites must not follow a failure.
      expect(media.upserted, isNotEmpty);
      expect(favorites.added, isEmpty);
    }

    // Case 2: the batch reports a non-missing failure.
    {
      final tags = FakeTagRepository();
      final directories = FakeDirectoryRepository(<DirectoryEntity>[
        dir('/a'),
        dir('/b'),
      ])
        ..injectedBatchFailures[rootB.id] = 'locked';
      final media = FakeMediaRepository();
      final favorites = FakeFavoritesRepository();
      final useCase = await buildUseCase(
        directories,
        media,
        favorites,
        tags,
        <String, List<SidecarFolderData>>{
          rootA.id: <SidecarFolderData>[folderA],
          rootB.id: <SidecarFolderData>[folderB],
        },
      );
      final result = await useCase(backup: backup, rootMappings: mappings);
      expect(directories.updateDirectoryTagsBatchCallCount, 1);
      // Failures stay path-typed like every other entry: the batch key is a
      // directory id, but the reported failure must be the display path.
      expect(result.failures, contains('/b'));
      expect(result.failures, isNot(contains(rootB.id)));
      expect(result.failures.every((f) => f.startsWith('/')), isTrue);
      expect(result.favoritesApplied, 0);
      expect(favorites.added, isEmpty);
      expect(media.upserted, isNotEmpty);
    }
  });

  test(
    'non-missing batch failure reason survives in log diagnostics',
    () async {
      // Diagnostic regression: a non-missing batch failure (e.g. 'locked')
      // was reported only as its path in failures, dropping the reason
      // text. The reason must survive in the log diagnostics while failures
      // stays path-typed and favorites stay blocked.
      DirectoryEntity dir(String path) => DirectoryEntity(
            id: generateDirectoryId(path),
            path: path,
            name: path.split('/').last,
            thumbnailPath: null,
            tagIds: const <String>[],
            lastModified: DateTime(2020),
          );
      final root = dir('/b');
      final manifest = SidecarManifest(
        generatedAt: DateTime(2026),
        folderTags: const <String>['TagB'],
        folderFavorite: true,
        tags: const <String, SidecarTagDef>{
          'TagB': SidecarTagDef(color: 0xFF123456),
        },
        files: const <String, SidecarFileEntry>{
          'a.jpg': SidecarFileEntry(size: 10, mtimeMs: 1000, tags: <String>[]),
        },
      );
      final folder = SidecarFolderData(
        folderPath: '/b',
        manifest: manifest,
        liveStats: const <String, SidecarFileStat>{
          'a.jpg': SidecarFileStat(size: 10, mtimeMs: 1000),
        },
        missingFileNames: const <String>{},
      );
      final backup = SidecarBackup(
        generatedAt: DateTime(2026),
        roots: <SidecarBackupRoot>[
          SidecarBackupRoot(
            originalPath: '/old/b',
            name: 'b',
            manifestsByRelativeFolder: <String, SidecarManifest>{'.': manifest},
          ),
        ],
      );

      final captured = _CapturingLogOutput();
      LoggingService.instance.addOutput(captured);
      addTearDown(() {
        LoggingService.instance.removeOutput(captured);
      });

      final tagRepository = FakeTagRepository();
      final directoryRepository = FakeDirectoryRepository(<DirectoryEntity>[
        dir('/b'),
      ])
        ..injectedBatchFailures[root.id] = 'locked';
      final mediaRepository = FakeMediaRepository();
      final favoritesRepository = FakeFavoritesRepository();
      final useCase = ImportSidecarsUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: favoritesRepository,
        tagRepository: tagRepository,
        createTagUseCase: CreateTagUseCase(tagRepository),
        assignTagUseCase: AssignTagUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
        sidecarRepository: FakeSidecarRepository(
          readData: <String, List<SidecarFolderData>>{
            root.id: <SidecarFolderData>[folder],
          },
        ),
        mediaTypeResolver: (_) => MediaType.image,
      );

      final result = await useCase(
        backup: backup,
        rootMappings: <String, String?>{'/old/b': root.id},
      );

      // Path-typed failure entry retained, favorites still blocked.
      expect(result.failures, contains('/b'));
      expect(result.failures, isNot(contains(root.id)));
      expect(result.favoritesApplied, 0);
      expect(favoritesRepository.added, isEmpty);
      // The injected reason survives in the captured log diagnostics with
      // directory context, not just the bare path.
      expect(
        captured.messages.any(
          (message) => message.contains('locked') && message.contains('/b'),
        ),
        isTrue,
        reason: 'injected batch reason must survive in log diagnostics',
      );
    },
  );

  test(
    'joint snapshot failure throws the tags error without unhandled errors',
    () async {
      // Regression: both snapshot futures start together but only tags was
      // awaited first, so a media failure left mediaFuture without an error
      // listener and Dart reported an unhandled async error. flutter_test
      // fails on uncaught async errors, so this test passing proves both the
      // tags-priority error identity and the absence of the stray error.
      final root = DirectoryEntity(
        id: generateDirectoryId('/lib'),
        path: '/lib',
        name: 'lib',
        thumbnailPath: null,
        tagIds: const <String>[],
        lastModified: DateTime(2020),
      );
      final manifest = SidecarManifest(
        generatedAt: DateTime(2026),
        files: const <String, SidecarFileEntry>{
          'a.jpg': SidecarFileEntry(size: 10, mtimeMs: 1000, tags: <String>[]),
        },
      );
      final folder = SidecarFolderData(
        folderPath: '/lib',
        manifest: manifest,
        liveStats: const <String, SidecarFileStat>{
          'a.jpg': SidecarFileStat(size: 10, mtimeMs: 1000),
        },
        missingFileNames: const <String>{},
      );
      final backup = SidecarBackup(
        generatedAt: DateTime(2026),
        roots: <SidecarBackupRoot>[
          SidecarBackupRoot(
            originalPath: '/lib',
            name: 'lib',
            manifestsByRelativeFolder: <String, SidecarManifest>{
              '.': manifest,
            },
          ),
        ],
      );

      final tagsError = StateError('tags snapshot failed');
      final mediaError = StateError('media snapshot failed');
      final tagRepository = _FailingTagRepository(tagsError);
      final mediaRepository = _FailingMediaRepository(mediaError);
      final directoryRepository = FakeDirectoryRepository(<DirectoryEntity>[
        root,
      ]);
      final favoritesRepository = FakeFavoritesRepository();
      final useCase = ImportSidecarsUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: favoritesRepository,
        tagRepository: tagRepository,
        createTagUseCase: CreateTagUseCase(tagRepository),
        assignTagUseCase: AssignTagUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
        sidecarRepository: FakeSidecarRepository(
          readData: <String, List<SidecarFolderData>>{
            root.id: <SidecarFolderData>[folder],
          },
        ),
        mediaTypeResolver: (_) => MediaType.image,
      );

      // Tags priority preserved with error identity: the exact tags instance
      // surfaces even though media also failed.
      await expectLater(
        useCase(backup: backup, rootMappings: <String, String?>{'/lib': root.id}),
        throwsA(same(tagsError)),
      );
      // The failed import writes nothing downstream.
      expect(mediaRepository.upserted, isEmpty);
      expect(favoritesRepository.added, isEmpty);
      expect(tagRepository.created, isEmpty);
    },
  );

  test(
    'statFile maps unreadable-parent OS errors to missing, not throw',
    () async {
      // Truth check for the file-service comment: dart:io converts every
      // non-success OS stat response (here, a permission-denied parent) to
      // notFound, so the production statFile returns null and the file lands
      // in `missing` (filesNotFound), never in a folder-level failure.
      final tempRoot = await Directory.systemTemp.createTemp(
        'sidecar_stat_',
      );
      // Restore permissions first so cleanup can never strand a chmod-000
      // directory, even if an assertion below fails.
      addTearDown(() async {
        try {
          await Process.run('chmod', <String>['755', tempRoot.path]);
        } catch (_) {
          // Best effort: deletion below still attempted.
        }
        if (await tempRoot.exists()) {
          await tempRoot.delete(recursive: true);
        }
      });
      final locked = await Directory('${tempRoot.path}/locked').create();
      final file = File('${locked.path}/a.jpg');
      await file.writeAsBytes(<int>[1]);
      await Process.run('chmod', <String>['000', locked.path]);
      try {
        final stat = await const BookmarkSidecarFileService().statFile(
          file.path,
        );
        expect(
          stat,
          isNull,
          reason: 'OS stat errors classify as notFound/missing',
        );
      } finally {
        await Process.run('chmod', <String>['755', locked.path]);
      }
    },
  );

  test(
    'batch fake does not report failures for unattempted directories',
    () async {
      final root = DirectoryEntity(
        id: generateDirectoryId('/lib'),
        path: '/lib',
        name: 'lib',
        thumbnailPath: null,
        tagIds: const <String>[],
        lastModified: DateTime(2020),
      );
      final directories = FakeDirectoryRepository(<DirectoryEntity>[root])
        ..injectedBatchFailures[root.id] = 'locked'
        ..injectedBatchFailures['out-of-batch-id'] = 'phantom';

      final result = await directories.updateDirectoryTagsBatch(
        <String, List<String>>{
          root.id: const <String>['t-1'],
        },
      );

      expect(result.failureReasons, contains(root.id));
      expect(result.failureReasons[root.id], 'locked');
      expect(
        result.failureReasons,
        isNot(contains('out-of-batch-id')),
        reason: 'fake must not report failures for unattempted directories',
      );
      expect(result.failureReasons, hasLength(1));
      expect(result.successfulIds, isEmpty);
    },
  );

  test(
    'case/whitespace aliases across files and folder tags share one creation',
    () async {
      const rootPath = '/lib';
      final rootId = generateDirectoryId(rootPath);
      final root = DirectoryEntity(
        id: rootId,
        path: rootPath,
        name: 'lib',
        thumbnailPath: null,
        tagIds: const <String>[],
        lastModified: DateTime(2020),
      );
      final folderA = SidecarFolderData(
        folderPath: '/lib/a',
        manifest: SidecarManifest(
          generatedAt: DateTime(2026),
          tags: const <String, SidecarTagDef>{
            'Sunset': SidecarTagDef(color: 0xFFFF0000),
          },
          files: const <String, SidecarFileEntry>{
            'IMG1.jpg': SidecarFileEntry(
              size: 10,
              mtimeMs: 1000,
              tags: <String>['Sunset', ' sunset', '   '],
              favorite: true,
            ),
            'IMG2.jpg': SidecarFileEntry(
              size: 20,
              mtimeMs: 2000,
              tags: <String>['SUNSET '],
            ),
          },
        ),
        liveStats: const <String, SidecarFileStat>{
          'IMG1.jpg': SidecarFileStat(size: 10, mtimeMs: 1000),
          'IMG2.jpg': SidecarFileStat(size: 20, mtimeMs: 2000),
        },
        missingFileNames: const <String>{},
      );
      final rootFolder = SidecarFolderData(
        folderPath: rootPath,
        manifest: SidecarManifest(
          generatedAt: DateTime(2026),
          folderTags: <String>['  SUNSET  '],
          folderFavorite: true,
          tags: <String, SidecarTagDef>{},
        ),
        liveStats: const <String, SidecarFileStat>{},
        missingFileNames: const <String>{},
      );
      final backup = SidecarBackup(
        generatedAt: DateTime(2026),
        roots: <SidecarBackupRoot>[
          SidecarBackupRoot(
            originalPath: '/old/library',
            name: 'library',
            manifestsByRelativeFolder: <String, SidecarManifest>{
              'a': folderA.manifest,
              '.': rootFolder.manifest,
            },
          ),
        ],
      );

      final tagRepository = FakeTagRepository();
      final directoryRepository = FakeDirectoryRepository(<DirectoryEntity>[
        root,
      ]);
      final mediaRepository = FakeMediaRepository();
      final favoritesRepository = FakeFavoritesRepository();
      final useCase = ImportSidecarsUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: favoritesRepository,
        tagRepository: tagRepository,
        createTagUseCase: CreateTagUseCase(
          tagRepository,
          generateId: () => 't-sunset',
        ),
        assignTagUseCase: AssignTagUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
        sidecarRepository: FakeSidecarRepository(
          readData: <String, List<SidecarFolderData>>{
            rootId: <SidecarFolderData>[folderA, rootFolder],
          },
        ),
        mediaTypeResolver: (_) => MediaType.image,
      );

      final result = await useCase(
        backup: backup,
        rootMappings: <String, String?>{'/old/library': rootId},
      );

      // One creation for every case/whitespace spelling, blank skipped.
      expect(result.tagsCreated, 1);
      expect(tagRepository.tags, hasLength(1));
      final sunsetId = tagRepository.tags.single.id;
      expect(tagRepository.tags.single.name, 'Sunset');
      // Exact-name vocabulary wins for the first encounter.
      expect(tagRepository.tags.single.color, 0xFFFF0000);
      // Both files union the same id; the blank reference adds nothing.
      expect(mediaRepository.upserted, hasLength(2));
      for (final media in mediaRepository.upserted) {
        expect(media.tagIds, <String>[sunsetId]);
      }
      // The folder-tag alias reuses the same id with no second creation.
      expect(directoryRepository.batchPayloads, hasLength(1));
      expect(
        directoryRepository.batchPayloads.single[rootId],
        <String>[sunsetId],
      );
      expect(directoryRepository.updatedTags[rootId], <String>[sunsetId]);
      expect(result.filesLinked, 2);
      expect(result.manifestsRead, 2);
      expect(result.filesNotFound, 0);
      // IMG1 (media) plus the root itself (directory).
      expect(result.favoritesApplied, 2);
      expect(favoritesRepository.added, hasLength(2));
    },
  );

  test(
    'transient creation failure retries with first successful color winning',
    () async {
      const rootPath = '/lib';
      final rootId = generateDirectoryId(rootPath);
      final root = DirectoryEntity(
        id: rootId,
        path: rootPath,
        name: 'lib',
        thumbnailPath: null,
        tagIds: const <String>[],
        lastModified: DateTime(2020),
      );
      final folderA = SidecarFolderData(
        folderPath: '/lib/a',
        manifest: SidecarManifest(
          generatedAt: DateTime(2026),
          tags: <String, SidecarTagDef>{
            'Retry': SidecarTagDef(color: 0xFFFF0000),
          },
          files: <String, SidecarFileEntry>{
            'F1.jpg': SidecarFileEntry(
              size: 10,
              mtimeMs: 1000,
              tags: <String>['Retry'],
            ),
          },
        ),
        liveStats: const <String, SidecarFileStat>{
          'F1.jpg': SidecarFileStat(size: 10, mtimeMs: 1000),
        },
        missingFileNames: const <String>{},
      );
      final folderB = SidecarFolderData(
        folderPath: '/lib/b',
        manifest: SidecarManifest(
          generatedAt: DateTime(2026),
          tags: <String, SidecarTagDef>{
            'Retry': SidecarTagDef(color: 0xFF0000FF),
          },
          files: <String, SidecarFileEntry>{
            'F2.jpg': SidecarFileEntry(
              size: 20,
              mtimeMs: 2000,
              tags: <String>['Retry'],
            ),
            'F3.jpg': SidecarFileEntry(
              size: 30,
              mtimeMs: 3000,
              tags: <String>[' retry '],
            ),
          },
        ),
        liveStats: const <String, SidecarFileStat>{
          'F2.jpg': SidecarFileStat(size: 20, mtimeMs: 2000),
          'F3.jpg': SidecarFileStat(size: 30, mtimeMs: 3000),
        },
        missingFileNames: const <String>{},
      );
      final backup = SidecarBackup(
        generatedAt: DateTime(2026),
        roots: <SidecarBackupRoot>[
          SidecarBackupRoot(
            originalPath: '/old/library',
            name: 'library',
            manifestsByRelativeFolder: <String, SidecarManifest>{
              'a': folderA.manifest,
              'b': folderB.manifest,
            },
          ),
        ],
      );

      final innerTags = FakeTagRepository();
      final flakyTags = _FlakyTagRepository(innerTags, failFirstCreate: true);
      final directoryRepository = FakeDirectoryRepository(<DirectoryEntity>[
        root,
      ]);
      final mediaRepository = FakeMediaRepository();
      final useCase = ImportSidecarsUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: FakeFavoritesRepository(),
        tagRepository: flakyTags,
        createTagUseCase: CreateTagUseCase(
          flakyTags,
          generateId: () => 't-retry',
        ),
        assignTagUseCase: AssignTagUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
        sidecarRepository: FakeSidecarRepository(
          readData: <String, List<SidecarFolderData>>{
            rootId: <SidecarFolderData>[folderA, folderB],
          },
        ),
        mediaTypeResolver: (_) => MediaType.image,
      );

      final result = await useCase(
        backup: backup,
        rootMappings: <String, String?>{'/old/library': rootId},
      );

      // One failed attempt plus one success; the cached hit adds no call.
      expect(flakyTags.createCalls, 2);
      expect(result.tagsCreated, 1);
      expect(innerTags.tags, hasLength(1));
      // The failed red attempt leaves no trace; the successful blue wins.
      expect(innerTags.tags.single.color, 0xFF0000FF);
      expect(innerTags.tags.single.id, 't-retry');
      expect(mediaRepository.upserted, hasLength(3));
      // F1 was processed while creation still failed, so it stays untagged;
      // the retry and the later alias both resolve to the same id.
      expect(mediaRepository.upserted[0].tagIds, isEmpty);
      expect(mediaRepository.upserted[1].tagIds, <String>['t-retry']);
      expect(mediaRepository.upserted[2].tagIds, <String>['t-retry']);
      expect(result.filesLinked, 3);
      expect(result.failures, isEmpty);
      // F1's reference failed before the retry succeeded and F1 was never
      // revisited, so one assignment stays lost even though the tag now
      // exists: the counter is monotonic per reference, not per tag name.
      expect(result.tagsSkipped, 1);
      expect(
        result.describe(),
        contains('1 tag assignment could not be restored.'),
      );
    },
  );

  test(
    'permanent creation failure surfaces tagsSkipped instead of silent success',
    () async {
      const rootPath = '/lib';
      final rootId = generateDirectoryId(rootPath);
      final root = DirectoryEntity(
        id: rootId,
        path: rootPath,
        name: 'lib',
        thumbnailPath: null,
        tagIds: const <String>[],
        lastModified: DateTime(2020),
      );
      final manifest = SidecarManifest(
        generatedAt: DateTime(2026),
        tags: <String, SidecarTagDef>{
          'Doomed': SidecarTagDef(color: 0xFF111111),
        },
        files: <String, SidecarFileEntry>{
          'F1.jpg': SidecarFileEntry(
            size: 10,
            mtimeMs: 1000,
            tags: <String>['Doomed'],
          ),
        },
      );
      final folder = SidecarFolderData(
        folderPath: '/lib/a',
        manifest: manifest,
        liveStats: const <String, SidecarFileStat>{
          'F1.jpg': SidecarFileStat(size: 10, mtimeMs: 1000),
        },
        missingFileNames: const <String>{},
      );
      final backup = SidecarBackup(
        generatedAt: DateTime(2026),
        roots: <SidecarBackupRoot>[
          SidecarBackupRoot(
            originalPath: '/old/library',
            name: 'library',
            manifestsByRelativeFolder: <String, SidecarManifest>{
              'a': manifest,
            },
          ),
        ],
      );
      final tagRepository = FakeTagRepository();
      final failingTags = _AlwaysFailingTagRepository(tagRepository);
      final directoryRepository = FakeDirectoryRepository(<DirectoryEntity>[
        root,
      ]);
      final mediaRepository = FakeMediaRepository();
      final useCase = ImportSidecarsUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: FakeFavoritesRepository(),
        tagRepository: failingTags,
        createTagUseCase: CreateTagUseCase(failingTags),
        assignTagUseCase: AssignTagUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
        sidecarRepository: FakeSidecarRepository(
          readData: <String, List<SidecarFolderData>>{
            rootId: <SidecarFolderData>[folder],
          },
        ),
        mediaTypeResolver: (_) => MediaType.image,
      );

      final result = await useCase(
        backup: backup,
        rootMappings: <String, String?>{'/old/library': rootId},
      );

      // The file still links (untagged) and the folder reads fine, but the
      // loss is counted and described instead of reading as success.
      expect(result.filesLinked, 1);
      expect(result.tagsCreated, 0);
      expect(result.failures, isEmpty);
      expect(result.tagsSkipped, 1);
      expect(
        result.describe(),
        contains('1 tag assignment could not be restored.'),
      );
    },
  );

  test(
    'missing, unsupported, and unused vocabulary create no tags',
    () async {
      final root = DirectoryEntity(
        id: generateDirectoryId('/lib'),
        path: '/lib',
        name: 'lib',
        thumbnailPath: null,
        tagIds: const <String>[],
        lastModified: DateTime(2020),
      );
      final manifest = SidecarManifest(
        generatedAt: DateTime(2026),
        tags: <String, SidecarTagDef>{
          'Ghost': SidecarTagDef(color: 0xFF111111),
          'Odd': SidecarTagDef(color: 0xFF222222),
          'Unused': SidecarTagDef(color: 0xFF333333),
        },
        files: <String, SidecarFileEntry>{
          'ok.jpg': SidecarFileEntry(size: 10, mtimeMs: 1000),
          'gone.jpg': SidecarFileEntry(
            size: 40,
            mtimeMs: 4000,
            tags: <String>['Ghost'],
          ),
          'skip.xyz': SidecarFileEntry(
            size: 30,
            mtimeMs: 3000,
            tags: <String>['Odd'],
          ),
        },
      );
      final folder = SidecarFolderData(
        folderPath: '/lib',
        manifest: manifest,
        liveStats: const <String, SidecarFileStat>{
          'ok.jpg': SidecarFileStat(size: 10, mtimeMs: 1000),
          'skip.xyz': SidecarFileStat(size: 30, mtimeMs: 3000),
        },
        missingFileNames: const <String>{'gone.jpg'},
      );
      final backup = SidecarBackup(
        generatedAt: DateTime(2026),
        roots: <SidecarBackupRoot>[
          SidecarBackupRoot(
            originalPath: '/lib',
            name: 'lib',
            manifestsByRelativeFolder: <String, SidecarManifest>{'.': manifest},
          ),
        ],
      );

      final tagRepository = FakeTagRepository();
      final directoryRepository = FakeDirectoryRepository(<DirectoryEntity>[
        root,
      ]);
      final mediaRepository = FakeMediaRepository();
      final useCase = ImportSidecarsUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: FakeFavoritesRepository(),
        tagRepository: tagRepository,
        createTagUseCase: CreateTagUseCase(tagRepository),
        assignTagUseCase: AssignTagUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
        sidecarRepository: FakeSidecarRepository(
          readData: <String, List<SidecarFolderData>>{
            root.id: <SidecarFolderData>[folder],
          },
        ),
        mediaTypeResolver: (String path) =>
            path.endsWith('.xyz') ? null : MediaType.image,
      );

      final result = await useCase(
        backup: backup,
        rootMappings: <String, String?>{'/lib': root.id},
      );

      expect(result.filesLinked, 1);
      expect(result.filesNotFound, 1);
      expect(result.manifestsRead, 1);
      expect(result.tagsCreated, 0);
      expect(tagRepository.tags, isEmpty);
      expect(mediaRepository.upserted, hasLength(1));
      expect(mediaRepository.upserted.single.path, '/lib/ok.jpg');
      expect(mediaRepository.upserted.single.tagIds, isEmpty);
    },
  );

  test('non-root folder tags create no tags and write no batches', () async {
    final root = DirectoryEntity(
      id: generateDirectoryId('/lib'),
      path: '/lib',
      name: 'lib',
      thumbnailPath: null,
      tagIds: const <String>[],
      lastModified: DateTime(2020),
    );
    final manifest = SidecarManifest(
      generatedAt: DateTime(2026),
      folderTags: <String>['SubTag'],
      tags: <String, SidecarTagDef>{
        'SubTag': SidecarTagDef(color: 0xFF123456),
      },
      files: <String, SidecarFileEntry>{
        'a.jpg': SidecarFileEntry(size: 10, mtimeMs: 1000),
      },
    );
    final folder = SidecarFolderData(
      folderPath: '/lib/sub',
      manifest: manifest,
      liveStats: const <String, SidecarFileStat>{
        'a.jpg': SidecarFileStat(size: 10, mtimeMs: 1000),
      },
      missingFileNames: const <String>{},
    );
    final backup = SidecarBackup(
      generatedAt: DateTime(2026),
      roots: <SidecarBackupRoot>[
        SidecarBackupRoot(
          originalPath: '/old/lib',
          name: 'lib',
          manifestsByRelativeFolder: <String, SidecarManifest>{
            'sub': manifest,
          },
        ),
      ],
    );

    final tagRepository = FakeTagRepository();
    final directoryRepository = FakeDirectoryRepository(<DirectoryEntity>[
      root,
    ]);
    final mediaRepository = FakeMediaRepository();
    final useCase = ImportSidecarsUseCase(
      directoryRepository: directoryRepository,
      mediaRepository: mediaRepository,
      favoritesRepository: FakeFavoritesRepository(),
      tagRepository: tagRepository,
      createTagUseCase: CreateTagUseCase(tagRepository),
      assignTagUseCase: AssignTagUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
      ),
      sidecarRepository: FakeSidecarRepository(
        readData: <String, List<SidecarFolderData>>{
          root.id: <SidecarFolderData>[folder],
        },
      ),
      mediaTypeResolver: (_) => MediaType.image,
    );

    final result = await useCase(
      backup: backup,
      rootMappings: <String, String?>{'/old/lib': root.id},
    );

    expect(result.filesLinked, 1);
    expect(result.manifestsRead, 1);
    expect(result.tagsCreated, 0);
    expect(tagRepository.tags, isEmpty);
    expect(directoryRepository.updateDirectoryTagsBatchCallCount, 0);
    expect(directoryRepository.updatedTags, isEmpty);
    expect(mediaRepository.upserted, hasLength(1));
    expect(mediaRepository.upserted.single.tagIds, isEmpty);
  });

  test(
    'duplicate media ids do not accumulate earlier imported assignments',
    () async {
      final root = DirectoryEntity(
        id: generateDirectoryId('/lib'),
        path: '/lib',
        name: 'lib',
        thumbnailPath: null,
        tagIds: const <String>[],
        lastModified: DateTime(2020),
      );
      final manifestA = SidecarManifest(
        generatedAt: DateTime(2026),
        tags: <String, SidecarTagDef>{
          'TagA': SidecarTagDef(color: 0xFFFF0000),
        },
        files: <String, SidecarFileEntry>{
          'dup.jpg': SidecarFileEntry(
            size: 10,
            mtimeMs: 1000,
            tags: <String>['TagA'],
          ),
        },
      );
      final manifestB = SidecarManifest(
        generatedAt: DateTime(2026),
        tags: <String, SidecarTagDef>{
          'TagB': SidecarTagDef(color: 0xFF0000FF),
        },
        files: <String, SidecarFileEntry>{
          'dup.jpg': SidecarFileEntry(
            size: 10,
            mtimeMs: 1000,
            tags: <String>['TagB'],
          ),
        },
      );
      final folderA = SidecarFolderData(
        folderPath: '/lib/a',
        manifest: manifestA,
        liveStats: const <String, SidecarFileStat>{
          'dup.jpg': SidecarFileStat(size: 10, mtimeMs: 1000),
        },
        missingFileNames: const <String>{},
      );
      final folderB = SidecarFolderData(
        folderPath: '/lib/b',
        manifest: manifestB,
        liveStats: const <String, SidecarFileStat>{
          'dup.jpg': SidecarFileStat(size: 10, mtimeMs: 1000),
        },
        missingFileNames: const <String>{},
      );
      final backup = SidecarBackup(
        generatedAt: DateTime(2026),
        roots: <SidecarBackupRoot>[
          SidecarBackupRoot(
            originalPath: '/old/lib',
            name: 'lib',
            manifestsByRelativeFolder: <String, SidecarManifest>{
              'a': manifestA,
              'b': manifestB,
            },
          ),
        ],
      );

      final tagRepository = FakeTagRepository();
      final directoryRepository = FakeDirectoryRepository(<DirectoryEntity>[
        root,
      ]);
      final mediaRepository = FakeMediaRepository();
      var counter = 0;
      final useCase = ImportSidecarsUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: FakeFavoritesRepository(),
        tagRepository: tagRepository,
        createTagUseCase: CreateTagUseCase(
          tagRepository,
          generateId: () => 't-dup-${counter++}',
        ),
        assignTagUseCase: AssignTagUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
        sidecarRepository: FakeSidecarRepository(
          readData: <String, List<SidecarFolderData>>{
            root.id: <SidecarFolderData>[folderA, folderB],
          },
        ),
        mediaTypeResolver: (_) => MediaType.image,
      );

      final result = await useCase(
        backup: backup,
        rootMappings: <String, String?>{'/old/lib': root.id},
      );

      expect(result.filesLinked, 2);
      expect(result.tagsCreated, 2);
      expect(mediaRepository.upserted, hasLength(2));
      final first = mediaRepository.upserted[0];
      final second = mediaRepository.upserted[1];
      // Same metadata recomputes the same media id in both folders.
      expect(first.id, second.id);
      final tagAId =
          tagRepository.tags.singleWhere((t) => t.name == 'TagA').id;
      final tagBId =
          tagRepository.tags.singleWhere((t) => t.name == 'TagB').id;
      // Each occurrence unions only the snapshot plus its own entry's tags.
      expect(first.tagIds, <String>[tagAId]);
      expect(second.tagIds, <String>[tagBId]);
      // Both linked, but the second upsert overwrote the first: counted
      // and described instead of silent.
      expect(result.duplicateMediaIds, 1);
      expect(
        result.describe(),
        contains('1 duplicate file overwritten by a later entry.'),
      );
    },
  );

  test(
    'cross-root report and access failures keep exact progress and order',
    () async {
      DirectoryEntity dir(String path) => DirectoryEntity(
            id: generateDirectoryId(path),
            path: path,
            name: path.split('/').last,
            thumbnailPath: null,
            tagIds: const <String>[],
            lastModified: DateTime(2020),
          );
      final rootA = dir('/a');
      final rootB = dir('/b');
      final manifestA = SidecarManifest(
        generatedAt: DateTime(2026),
        files: <String, SidecarFileEntry>{
          'a.jpg': SidecarFileEntry(size: 10, mtimeMs: 1000),
        },
      );
      final emptyManifest = SidecarManifest(generatedAt: DateTime(2026));
      final folderA = SidecarFolderData(
        folderPath: '/a',
        manifest: manifestA,
        liveStats: const <String, SidecarFileStat>{
          'a.jpg': SidecarFileStat(size: 10, mtimeMs: 1000),
        },
        missingFileNames: const <String>{},
      );
      final backup = SidecarBackup(
        generatedAt: DateTime(2026),
        roots: <SidecarBackupRoot>[
          SidecarBackupRoot(
            originalPath: '/old/a',
            name: 'a',
            manifestsByRelativeFolder: <String, SidecarManifest>{
              '.': manifestA,
              'sub': emptyManifest,
            },
          ),
          SidecarBackupRoot(
            originalPath: '/old/b',
            name: 'b',
            manifestsByRelativeFolder: <String, SidecarManifest>{
              '.': emptyManifest,
              'sub': emptyManifest,
            },
          ),
        ],
      );

      final tagRepository = FakeTagRepository();
      final directoryRepository = FakeDirectoryRepository(<DirectoryEntity>[
        dir('/a'),
        dir('/b'),
      ]);
      final mediaRepository = FakeMediaRepository();
      final favoritesRepository = FakeFavoritesRepository();
      final useCase = ImportSidecarsUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: favoritesRepository,
        tagRepository: tagRepository,
        createTagUseCase: CreateTagUseCase(tagRepository),
        assignTagUseCase: AssignTagUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
        sidecarRepository: _CrossRootSidecarRepository(
          aId: rootA.id,
          folderA: folderA,
          bId: rootB.id,
        ),
        mediaTypeResolver: (_) => MediaType.image,
      );

      final progress = <List<int>>[];
      final result = await useCase(
        backup: backup,
        rootMappings: <String, String?>{
          '/old/a': rootA.id,
          '/old/b': rootB.id,
        },
        onProgress: (int done, int total) =>
            progress.add(<int>[done, total]),
      );

      // Manifest count is the progress total; both roots advance in order.
      expect(progress, <List<int>>[
        <int>[1, 4],
        <int>[2, 4],
        <int>[3, 4],
        <int>[4, 4],
      ]);
      // Report failures precede the later root's access failure, in order.
      expect(result.failures, <String>['/a/bad1', '/b']);
      expect(result.failures.every((f) => f.startsWith('/')), isTrue);
      expect(result.manifestsRead, 1);
      expect(result.filesLinked, 1);
      expect(result.rootsSkipped, 0);
      expect(result.filesNotFound, 0);
      expect(result.favoritesApplied, 0);
      expect(mediaRepository.upserted, hasLength(1));
      expect(favoritesRepository.added, isEmpty);
    },
  );

  test('prepare exposes hasTrackedRoots', () async {
    final root = DirectoryEntity(
      id: 'id-only',
      path: '/photos',
      name: 'photos',
      thumbnailPath: null,
      tagIds: const <String>[],
      lastModified: DateTime(2020),
    );
    ImportSidecarsUseCase buildWith(List<DirectoryEntity> dirs) {
      final directoryRepository = FakeDirectoryRepository(dirs);
      final mediaRepository = FakeMediaRepository();
      final tagRepository = FakeTagRepository();
      return ImportSidecarsUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: FakeFavoritesRepository(),
        tagRepository: tagRepository,
        createTagUseCase: CreateTagUseCase(tagRepository),
        assignTagUseCase: AssignTagUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
        sidecarRepository: FakeSidecarRepository(),
      );
    }

    final backup = SidecarBackup(
      generatedAt: DateTime(2026),
      roots: const <SidecarBackupRoot>[
        SidecarBackupRoot(
          originalPath: '/photos',
          name: 'photos',
          manifestsByRelativeFolder: <String, SidecarManifest>{},
        ),
      ],
    );

    final withRoots = await buildWith(<DirectoryEntity>[root]).prepare(backup);
    expect(withRoots.hasTrackedRoots, isTrue);
    expect(withRoots.automaticRootMappings, <String, String>{
      '/photos': 'id-only',
    });

    final withoutRoots = await buildWith(const <DirectoryEntity>[]).prepare(
      backup,
    );
    expect(withoutRoots.hasTrackedRoots, isFalse);
    expect(withoutRoots.unmatchedRoots, hasLength(1));
  });

  test(
    'irrelevant-dominated cache imports with exact outcomes',
    () async {
      // Workload: 2000 cached media are irrelevant to the one imported file.
      // Before the change every cached tag set was copied into its own Set;
      // after, only the eligible file's union allocates. Assertions stay on
      // exact outcomes (no timing, no reimplementation of the union).
      const irrelevantCount = 2000;
      final irrelevant = <MediaEntity>[
        for (var i = 0; i < irrelevantCount; i++)
          MediaEntity(
            id: 'irr-$i',
            path: '/lib/irr-$i.jpg',
            name: 'irr-$i.jpg',
            type: MediaType.image,
            size: i,
            lastModified: DateTime.fromMillisecondsSinceEpoch(1000 + i),
            tagIds: <String>['x-$i-a', 'x-$i-b', 'x-$i-c'],
            directoryId: generateDirectoryId('/lib'),
          ),
      ];
      final keepTag = TagEntity(
        id: 't-keep',
        name: 'Keep',
        color: 0xFF111111,
        createdAt: DateTime(2020),
      );
      final imgId = generateMediaIdFromMetadata(
        size: 10,
        lastModified: DateTime.fromMillisecondsSinceEpoch(1000),
        fileName: 'IMG1.jpg',
      );
      final relevant = MediaEntity(
        id: imgId,
        path: '/lib/a/IMG1.jpg',
        name: 'IMG1.jpg',
        type: MediaType.image,
        size: 10,
        lastModified: DateTime.fromMillisecondsSinceEpoch(1000),
        tagIds: const <String>['t-keep'],
        directoryId: generateDirectoryId('/lib/a'),
      );
      final beforeFirstTags = List<String>.of(irrelevant.first.tagIds);
      final root = DirectoryEntity(
        id: generateDirectoryId('/lib'),
        path: '/lib',
        name: 'lib',
        thumbnailPath: null,
        tagIds: const <String>[],
        lastModified: DateTime(2020),
      );
      final manifest = SidecarManifest(
        generatedAt: DateTime(2026),
        tags: <String, SidecarTagDef>{
          'Keep': SidecarTagDef(color: 0xFF111111),
          'Novel': SidecarTagDef(color: 0xFF222222),
        },
        files: <String, SidecarFileEntry>{
          'IMG1.jpg': SidecarFileEntry(
            size: 10,
            mtimeMs: 1000,
            tags: <String>['Keep', 'Novel'],
            favorite: true,
          ),
        },
      );
      final folder = SidecarFolderData(
        folderPath: '/lib/a',
        manifest: manifest,
        liveStats: const <String, SidecarFileStat>{
          'IMG1.jpg': SidecarFileStat(size: 10, mtimeMs: 1000),
        },
        missingFileNames: const <String>{},
      );
      final backup = SidecarBackup(
        generatedAt: DateTime(2026),
        roots: <SidecarBackupRoot>[
          SidecarBackupRoot(
            originalPath: '/old/lib',
            name: 'lib',
            manifestsByRelativeFolder: <String, SidecarManifest>{
              'a': manifest,
            },
          ),
        ],
      );

      final tagRepository = FakeTagRepository(<TagEntity>[keepTag]);
      final directoryRepository = FakeDirectoryRepository(<DirectoryEntity>[
        root,
      ]);
      final mediaRepository = FakeMediaRepository(
        <MediaEntity>[...irrelevant, relevant],
      );
      final favoritesRepository = FakeFavoritesRepository();
      var counter = 0;
      final useCase = ImportSidecarsUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: favoritesRepository,
        tagRepository: tagRepository,
        createTagUseCase: CreateTagUseCase(
          tagRepository,
          generateId: () => 't-novel-${counter++}',
        ),
        assignTagUseCase: AssignTagUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
        sidecarRepository: FakeSidecarRepository(
          readData: <String, List<SidecarFolderData>>{
            root.id: <SidecarFolderData>[folder],
          },
        ),
        mediaTypeResolver: (_) => MediaType.image,
      );

      final result = await useCase(
        backup: backup,
        rootMappings: <String, String?>{'/old/lib': root.id},
      );

      expect(result.filesLinked, 1);
      expect(result.manifestsRead, 1);
      expect(result.tagsCreated, 1);
      expect(result.favoritesApplied, 1);
      expect(result.filesNotFound, 0);
      // Only the eligible file is upserted, never the 2000 cached rows.
      expect(mediaRepository.upserted, hasLength(1));
      final novelId =
          tagRepository.tags.singleWhere((t) => t.name == 'Novel').id;
      expect(mediaRepository.upserted.single.tagIds.toSet(), <String>{
        't-keep',
        novelId,
      });
      expect(tagRepository.tags, hasLength(2));
      expect(favoritesRepository.added, hasLength(1));
      // The irrelevant cache rows are untouched by the import.
      expect(irrelevant.first.tagIds, beforeFirstTags);
    },
  );
}

/// Capturing [LogOutput] for asserting diagnostic log content.
class _CapturingLogOutput implements LogOutput {
  final List<String> messages = <String>[];

  @override
  void write(LogLevel level, String message, Map<String, dynamic>? context) {
    messages.add('${level.name}: $message${context ?? ''}');
  }
}

class _GatedTagRepository implements TagRepository {
  _GatedTagRepository({
    required this.tagsStarted,
    required this.release,
  });

  final Completer<void> tagsStarted;
  final Completer<void> release;
  final List<TagEntity> _tags = <TagEntity>[];

  List<TagEntity> get tags => List<TagEntity>.unmodifiable(_tags);

  @override
  Future<List<TagEntity>> getTags() async {
    if (!tagsStarted.isCompleted) {
      tagsStarted.complete();
    }
    await release.future;
    return List<TagEntity>.of(_tags);
  }

  @override
  Future<void> createTag(TagEntity tag) async => _tags.add(tag);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _GatedMediaRepository implements MediaRepository {
  _GatedMediaRepository({
    required this.mediaStarted,
    required this.release,
  });

  final Completer<void> mediaStarted;
  final Completer<void> release;
  final List<MediaEntity> upserted = <MediaEntity>[];

  @override
  Future<List<MediaEntity>> getAllMedia() async {
    if (!mediaStarted.isCompleted) {
      mediaStarted.complete();
    }
    await release.future;
    return const <MediaEntity>[];
  }

  @override
  Future<void> upsertMedia(List<MediaEntity> media) async =>
      upserted.addAll(media);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Tag snapshot that always fails with [error], recording created tags.
class _FailingTagRepository implements TagRepository {
  _FailingTagRepository(this.error);

  final Object error;
  final List<TagEntity> created = <TagEntity>[];

  @override
  Future<List<TagEntity>> getTags() async => throw error;

  @override
  Future<void> createTag(TagEntity tag) async => created.add(tag);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Media snapshot that always fails with [error], recording upserts.
class _FailingMediaRepository implements MediaRepository {
  _FailingMediaRepository(this.error);

  final Object error;
  final List<MediaEntity> upserted = <MediaEntity>[];

  @override
  Future<List<MediaEntity>> getAllMedia() async => throw error;

  @override
  Future<void> upsertMedia(List<MediaEntity> media) async =>
      upserted.addAll(media);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Tag repository that fails the first [createTag] call, then delegates.
///
/// Models a transient persistence failure so the import's retry path is
/// exercised through the real [CreateTagUseCase]: the first reference gets
/// no id, the retry succeeds, and later aliases hit the cached success.
class _FlakyTagRepository implements TagRepository {
  _FlakyTagRepository(this._inner, {this.failFirstCreate = false});

  final FakeTagRepository _inner;
  final bool failFirstCreate;
  int createCalls = 0;

  List<TagEntity> get tags => _inner.tags;

  @override
  Future<List<TagEntity>> getTags() => _inner.getTags();

  @override
  Future<void> createTag(TagEntity tag) async {
    createCalls++;
    if (failFirstCreate && createCalls == 1) {
      throw StateError('transient creation failure');
    }
    return _inner.createTag(tag);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Tag repository whose creation always fails, so the import's permanent-
/// failure path is exercised through the real [CreateTagUseCase].
class _AlwaysFailingTagRepository implements TagRepository {
  _AlwaysFailingTagRepository(this._inner);

  final FakeTagRepository _inner;

  @override
  Future<List<TagEntity>> getTags() => _inner.getTags();

  @override
  Future<void> createTag(TagEntity tag) async {
    throw StateError('permanent creation failure');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Sidecar repository returning one folder plus a report failure for [aId]
/// and throwing after a single progress callback for [bId].
class _CrossRootSidecarRepository implements SidecarRepository {
  _CrossRootSidecarRepository({
    required this.aId,
    required this.folderA,
    required this.bId,
  });

  final String aId;
  final SidecarFolderData folderA;
  final String bId;

  @override
  Future<SidecarReadReport> resolveBackupRoot(
    SidecarBackupRoot backupRoot,
    DirectoryEntity currentRoot, {
    void Function()? onFolderProcessed,
  }) async {
    if (currentRoot.id == bId) {
      onFolderProcessed?.call();
      throw StateError('disk gone');
    }
    for (final _ in backupRoot.manifestsByRelativeFolder.values) {
      onFolderProcessed?.call();
    }
    return SidecarReadReport(
      folders: <SidecarFolderData>[folderA],
      failures: const <String>['/a/bad1'],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
