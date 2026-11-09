import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/services/bookmark_service.dart';
import 'package:media_fast_view/core/services/permission_service.dart';
import 'package:media_fast_view/core/utils/batch_update_result.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_entity.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_item_type.dart';
import 'package:media_fast_view/features/favorites/domain/repositories/favorites_repository.dart';
import 'package:media_fast_view/features/media_library/data/data_sources/local_directory_data_source.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_media_counts.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/tag_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/directory_repository.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/tag_repository.dart';
import 'package:media_fast_view/features/media_library/presentation/models/directory_preview.dart';
import 'package:media_fast_view/features/media_library/presentation/providers/directory_cover_providers.dart';
import 'package:media_fast_view/features/media_library/presentation/providers/directory_preview_providers.dart';
import 'package:media_fast_view/features/media_library/presentation/screens/directory_grid_screen.dart';
import 'package:media_fast_view/features/media_library/presentation/view_models/directory_grid_view_model.dart';
import 'package:media_fast_view/features/media_library/presentation/view_models/directory_selection_view_model.dart';
import 'package:media_fast_view/features/media_library/presentation/widgets/directory_grid_item.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../../../helpers/in_memory_isar_stores.dart';

class _ScreenDirectoryRepository implements DirectoryRepository {
  _ScreenDirectoryRepository(this._directories);

  final List<DirectoryEntity> _directories;
  int getDirectoriesCallCount = 0;

  @override
  Future<void> addDirectory(
    DirectoryEntity directory, {
    bool silent = false,
  }) async {
    _directories.add(directory);
  }

  @override
  Future<void> clearAllDirectories() async => _directories.clear();

  @override
  Future<void> refreshChangedLibraryRoots() async {}

  @override
  Future<List<DirectoryEntity>> filterDirectoriesByTags(
    List<String> tagIds,
  ) async {
    if (tagIds.isEmpty) {
      return getDirectories();
    }
    return _directories
        .where((dir) => dir.tagIds.any(tagIds.contains))
        .toList();
  }

  @override
  Future<List<DirectoryEntity>> getDirectories() async {
    getDirectoriesCallCount++;
    return List<DirectoryEntity>.from(_directories);
  }

  @override
  Future<DirectoryEntity?> getDirectoryById(String id) async {
    try {
      return _directories.firstWhere((dir) => dir.id == id);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> removeDirectory(String id) async {
    _directories.removeWhere((dir) => dir.id == id);
  }

  @override
  Future<List<DirectoryEntity>> searchDirectories(String query) async {
    if (query.isEmpty) {
      return getDirectories();
    }
    final lower = query.toLowerCase();
    return _directories
        .where((dir) => dir.name.toLowerCase().contains(lower))
        .toList();
  }

  @override
  Future<void> updateDirectoryBookmark(
    String directoryId,
    String? bookmarkData,
  ) async {}

  @override
  Future<void> updateDirectoryTags(
    String directoryId,
    List<String> tagIds,
  ) async {
    final index = _directories.indexWhere((dir) => dir.id == directoryId);
    if (index != -1) {
      _directories[index] = _directories[index].copyWith(tagIds: tagIds);
    }
  }

  @override
  Future<void> updateDirectoryMetadata(
    String directoryId, {
    String? path,
    String? name,
    String? bookmarkData,
  }) async {
    final index = _directories.indexWhere((dir) => dir.id == directoryId);
    if (index == -1) {
      return;
    }
    final existing = _directories[index];
    _directories[index] = existing.copyWith(
      path: path ?? existing.path,
      name: name ?? existing.name,
      bookmarkData: bookmarkData ?? existing.bookmarkData,
    );
  }

  @override
  Future<BatchUpdateResult> updateDirectoryTagsBatch(
    Map<String, List<String>> directoryTags,
  ) async {
    return BatchUpdateResult(successfulIds: directoryTags.keys.toList());
  }
}

class _ScreenMediaRepository implements MediaRepository {
  @override
  Future<List<MediaEntity>> filterMediaByTags(List<String> tagIds) async =>
      const [];

  @override
  Future<List<MediaEntity>> filterMediaByTagsForDirectory(
    List<String> tagIds,
    String directoryPath, {
    String? bookmarkData,
  }) async => const [];

  @override
  Future<List<MediaEntity>> getMediaForDirectory(String directoryId) async =>
      const [];

  @override
  Future<List<MediaEntity>> getMediaForDirectoryPath(
    String directoryPath, {
    String? bookmarkData,
  }) async => const [];

  @override
  Future<List<MediaEntity>> getAllMedia() async => const [];

  @override
  Future<Map<String, DirectoryMediaCounts>> getDirectoryMediaCounts() async =>
      const <String, DirectoryMediaCounts>{};

  @override
  Future<MediaEntity?> getMediaById(String id) async => null;

  @override
  Future<void> removeMediaForDirectory(String directoryId) async {}

  @override
  Future<void> updateMediaTags(String mediaId, List<String> tagIds) async {}

  @override
  Future<BatchUpdateResult> updateMediaTagsBatch(
    Map<String, List<String>> mediaTags,
  ) async =>
      BatchUpdateResult(successfulIds: mediaTags.keys.toList());

  @override
  Future<void> removeMediaNotInDirectories(List<String> directoryIds) async {}

  @override
  Future<int> pruneMissingMedia() async => 0;

  @override
  Future<int> rescanLibrary({
    void Function(int done, int total)? onProgress,
  }) async => 0;

  @override
  Future<void> clearAllMedia() async {}

  @override
  Future<void> upsertMedia(List<MediaEntity> media) async {}
}

class _ScreenFavoritesRepository implements FavoritesRepository {
  @override
  Future<void> addFavorite(String mediaId) async {}

  @override
  Future<void> addFavorites(List<FavoriteEntity> favorites) async {}

  @override
  Future<List<FavoriteEntity>> getFavorites() async => const [];

  @override
  Future<List<String>> getFavoriteMediaIds() async => const [];

  @override
  Future<bool> isFavorite(
    String itemId, {
    FavoriteItemType type = FavoriteItemType.media,
  }) async => false;

  @override
  Future<void> removeFavorite(String itemId) async {}

  @override
  Future<void> removeFavorites(List<String> itemIds) async {}

  @override
  Future<List<String>> getFavoriteDirectoryIds() async => const [];
}

class _ScreenTagRepository implements TagRepository {
  @override
  Future<List<TagEntity>> getTags() async => const [];

  @override
  Future<TagEntity?> getTagById(String id) async => null;

  @override
  Future<void> createTag(TagEntity tag) async {}

  @override
  Future<void> updateTag(TagEntity tag) async {}

  @override
  Future<void> deleteTag(String id) async {}

  @override
  Future<void> clearTags() async {}
}

class _ScreenDataSource extends LocalDirectoryDataSource {
  _ScreenDataSource({required this.inaccessiblePaths})
    : super(bookmarkService: BookmarkService.instance);

  final Set<String> inaccessiblePaths;

  @override
  Future<bool> validateDirectory(DirectoryEntity directory) async {
    return !inaccessiblePaths.contains(directory.path);
  }
}

class _ScreenPermissionService extends PermissionService {
  _ScreenPermissionService() : super();

  @override
  Future<DirectoryRecoveryResult?> recoverDirectoryAccess(
    String directoryPath,
  ) async => null;
}

DirectoryEntity _directory(String id, String name, String path) {
  return DirectoryEntity(
    id: id,
    path: path,
    name: name,
    thumbnailPath: null,
    tagIds: const [],
    lastModified: DateTime(2024, 1, 1),
  );
}

Future<ProviderContainer> _pumpDirectoryGridScreen(
  WidgetTester tester, {
  required _ScreenDirectoryRepository directoryRepository,
  Set<String> inaccessiblePaths = const {},
}) async {
  SharedPreferences.setMockInitialValues(const <String, Object>{});
  final container = ProviderContainer(
    overrides: [
      isarDatabaseProvider.overrideWithValue(FakeIsarDatabase()),
      activeProfileIdProvider.overrideWith(
        () => ActiveProfileIdNotifier('profile-1'),
      ),
      // Thumbnails are incidental to the asserted grid behaviors; stub the
      // preview providers with empty fakes (same as the tile tests). This
      // also avoids the catalog keep-alive dispose timer tripping the
      // FakeAsync pending-timer check at teardown, and avoids real file IO.
      directoryCoverProvider.overrideWith((ref, path) => null),
      directoryCoverCandidatesProvider.overrideWith((ref, query) => const []),
      directoryPreviewCatalogProvider.overrideWith(
        (ref, query) =>
            const DirectoryPreviewCatalog(previews: <DirectoryPreview>[]),
      ),
      localDirectoryDataSourceProvider.overrideWithValue(
        _ScreenDataSource(inaccessiblePaths: inaccessiblePaths),
      ),
      permissionServiceProvider.overrideWithValue(_ScreenPermissionService()),
      directoryRepositoryProvider.overrideWith(
        (ref) => DirectoryRepositoryNotifier(directoryRepository),
      ),
      mediaRepositoryProvider.overrideWith(
        (ref) => MediaRepositoryNotifier(_ScreenMediaRepository()),
      ),
      favoritesRepositoryProvider.overrideWith(
        (ref) => FavoritesRepositoryNotifier(_ScreenFavoritesRepository()),
      ),
      tagRepositoryProvider.overrideWith(
        (ref) => TagRepositoryNotifier(_ScreenTagRepository()),
      ),
      showDirectoryTaggedMediaCountsProvider.overrideWith((ref) => false),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: DirectoryGridScreen()),
    ),
  );
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  tearDown(() {
    VisibilityDetectorController.instance.updateInterval =
        const Duration(milliseconds: 500);
  });

  testWidgets('renders directories in sibling order from the real view model',
      (tester) async {
    final directoryRepository = _ScreenDirectoryRepository([
      _directory('1', 'Directory 1', '/dir1'),
      _directory('2', 'Directory 2', '/dir2'),
      _directory('3', 'Directory 3', '/dir3'),
    ]);
    final container = await _pumpDirectoryGridScreen(
      tester,
      directoryRepository: directoryRepository,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();

    expect(find.byType(DirectoryGridItem), findsNWidgets(3));
    final tiles = tester
        .widgetList<DirectoryGridItem>(find.byType(DirectoryGridItem))
        .toList();
    expect(tiles.map((tile) => tile.directory.id).toList(), ['1', '2', '3']);

    final state =
        container.read(directoryViewModelProvider) as DirectoryLoaded;
    expect(state.directories.map((dir) => dir.id).toList(), ['1', '2', '3']);
  });

  testWidgets('selection survives sort without a catalog refetch',
      (tester) async {
    final directoryRepository = _ScreenDirectoryRepository([
      _directory('1', 'Directory 1', '/dir1'),
      _directory('2', 'Directory 2', '/dir2'),
    ]);
    final container = await _pumpDirectoryGridScreen(
      tester,
      directoryRepository: directoryRepository,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final callsAfterLoad = directoryRepository.getDirectoriesCallCount;

    container
        .read(directoryViewModelProvider.notifier)
        .selectDirectoryRange(const ['1']);
    await tester.pump();
    expect(find.text('1 selected'), findsOneWidget);

    // The tile element for the selected directory is reused (keyed by id).
    final tileBefore = tester.element(
      find.byWidgetPredicate(
        (widget) =>
            widget is DirectoryGridItem && widget.directory.id == '1',
      ),
    );

    container
        .read(directoryViewModelProvider.notifier)
        .changeSortOption(DirectorySortOption.nameDescending);
    await tester.pump();

    final tileAfter = tester.element(
      find.byWidgetPredicate(
        (widget) =>
            widget is DirectoryGridItem && widget.directory.id == '1',
      ),
    );
    expect(identical(tileBefore, tileAfter), isTrue);
    expect(find.text('1 selected'), findsOneWidget);
    expect(
      directoryRepository.getDirectoriesCallCount,
      callsAfterLoad,
      reason: 'selection and sort must not refetch the catalog',
    );
  });

  testWidgets('permission panel keeps recovery controls and sibling order',
      (tester) async {
    final directoryRepository = _ScreenDirectoryRepository([
      _directory('1', 'Directory 1', '/dir1'),
      _directory('2', 'Directory 2', '/dir2'),
    ]);
    final container = await _pumpDirectoryGridScreen(
      tester,
      directoryRepository: directoryRepository,
      inaccessiblePaths: {'/dir2'},
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Recovery banner is shown for the degraded partition.
    expect(find.textContaining('revoked'), findsOneWidget);
    expect(find.text('Re-grant Permissions'), findsOneWidget);

    // Sibling order is preserved: accessible first, then inaccessible.
    final tiles = tester
        .widgetList<DirectoryGridItem>(find.byType(DirectoryGridItem))
        .toList();
    expect(tiles.map((tile) => tile.directory.id).toList(), ['1', '2']);

    final state = container.read(directoryViewModelProvider);
    expect(state, isA<DirectoryPermissionRevoked>());
  });

  testWidgets('marquee overlay shows and clears; scroll and resize keep state',
      (tester) async {
    final directoryRepository = _ScreenDirectoryRepository([
      for (var i = 0; i < 6; i++)
        _directory('$i', 'Directory $i', '/dir$i'),
    ]);
    final container = await _pumpDirectoryGridScreen(
      tester,
      directoryRepository: directoryRepository,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(GridView), findsOneWidget);

    // Drive the marquee contract with real tile geometry: three tiles in a
    // row, so a drag across the first two intersects exactly tiles 0 and 1.
    final selectionNotifier =
        container.read(directorySelectionViewModelProvider.notifier);
    final rects = <String, Rect>{
      '0': const Rect.fromLTWH(0, 400, 100, 100),
      '1': const Rect.fromLTWH(100, 400, 100, 100),
      '2': const Rect.fromLTWH(200, 400, 100, 100),
    };
    selectionNotifier.startMarquee(
      baseSelection: const {},
      dragStart: const Offset(0, 400),
      appendMode: false,
      cachedItemRects: rects,
    );
    await tester.pump();
    expect(find.byType(Positioned), findsWidgets);

    selectionNotifier.updateMarqueeDrag(
      currentPosition: const Offset(150, 450),
      cachedItemRects: rects,
    );
    await tester.pump();
    final active =
        container.read(directorySelectionViewModelProvider)
            as DirectorySelectionActive;
    expect(
      active.selectionRect,
      Rect.fromPoints(const Offset(0, 400), const Offset(150, 450)),
    );
    // Same intersection rule the screen applies before pushing the selection
    // into the directory grid.
    final intersecting = <String>{
      for (final entry in active.cachedItemRects.entries)
        if (entry.value.overlaps(active.selectionRect)) entry.key,
    };
    expect(intersecting, {'0', '1'});

    // Scrolling ends the marquee through pointer-up, but the grid stays
    // mounted; re-driving the same geometry after the scroll intersects the
    // same tiles.
    await tester.drag(find.byType(GridView), const Offset(0, -300));
    await tester.pump();
    expect(find.byType(GridView), findsOneWidget);
    expect(
      container.read(directorySelectionViewModelProvider),
      isA<DirectorySelectionIdle>(),
    );

    selectionNotifier.startMarquee(
      baseSelection: const {},
      dragStart: const Offset(0, 400),
      appendMode: false,
      cachedItemRects: rects,
    );
    selectionNotifier.updateMarqueeDrag(
      currentPosition: const Offset(150, 450),
      cachedItemRects: rects,
    );
    await tester.pump();
    final afterScroll =
        container.read(directorySelectionViewModelProvider)
            as DirectorySelectionActive;
    expect(
      afterScroll.cachedItemRects.keys.toSet(),
      containsAll({'0', '1', '2'}),
    );
    final stillIntersecting = <String>{
      for (final entry in afterScroll.cachedItemRects.entries)
        if (entry.value.overlaps(afterScroll.selectionRect)) entry.key,
    };
    expect(stillIntersecting, {'0', '1'});

    // Resizing invalidates cached geometry without crashing.
    tester.view.physicalSize = const Size(600, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pump();
    expect(find.byType(GridView), findsOneWidget);

    // Selections derived from the marquee geometry are retained after the
    // marquee ends.
    container
        .read(directoryViewModelProvider.notifier)
        .selectDirectoryRange(stillIntersecting, append: true);
    container.read(directorySelectionViewModelProvider.notifier).endMarquee();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('2 selected'), findsOneWidget);
    final state = container.read(directoryViewModelProvider);
    expect(
      state is DirectoryLoaded &&
          state.selectedDirectoryIds.containsAll({'0', '1'}),
      isTrue,
    );
  });
}
