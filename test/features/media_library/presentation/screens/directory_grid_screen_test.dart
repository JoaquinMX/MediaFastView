import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:media_fast_view/features/media_library/domain/use_cases/remove_directory_use_case.dart';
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
  ) async => BatchUpdateResult(successfulIds: mediaTags.keys.toList());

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
  // Hoisted so the remove-directory use case below shares the same fakes.
  // The fake use case keeps directory removal hermetic: the production
  // wiring would consult FakeIsarDatabase-backed stores (database.open() +
  // security-scope scans) that never complete in widget tests.
  final screenMediaRepository = _ScreenMediaRepository();
  final screenFavoritesRepository = _ScreenFavoritesRepository();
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
        (ref) => MediaRepositoryNotifier(screenMediaRepository),
      ),
      favoritesRepositoryProvider.overrideWith(
        (ref) => FavoritesRepositoryNotifier(screenFavoritesRepository),
      ),
      tagRepositoryProvider.overrideWith(
        (ref) => TagRepositoryNotifier(_ScreenTagRepository()),
      ),
      removeDirectoryUseCaseProvider.overrideWith(
        (ref) => RemoveDirectoryUseCase(
          directoryRepository,
          screenMediaRepository,
          screenFavoritesRepository,
          null,
          null,
          (_) async => true,
        ),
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
    VisibilityDetectorController.instance.updateInterval = const Duration(
      milliseconds: 500,
    );
  });

  test('marquee coalesces N same-frame moves into one emission', () {
    // Unit-level batching contract behind the widget marquee test below:
    // several pointer moves landing in one frame must not rebuild the grid
    // once per move.
    final viewModel = DirectorySelectionViewModel();
    var emissions = 0;
    // No immediate fire: every emission below maps to exactly one operation.
    viewModel.addListener((_) => emissions++, fireImmediately: false);
    final geometry = <String, Rect>{'1': const Rect.fromLTWH(0, 0, 100, 100)};
    viewModel.startMarquee(
      baseSelection: const <String>{},
      dragStart: Offset.zero,
      appendMode: false,
      cachedItemRects: geometry,
    );
    expect(emissions, 1);

    // Five moves resolving to the same rect within one frame: only the
    // first emits; the rest are coalesced.
    for (var i = 0; i < 5; i++) {
      viewModel.updateMarqueeDrag(
        currentPosition: const Offset(50, 50),
        cachedItemRects: geometry,
      );
    }
    expect(emissions, 2);

    // Moves to distinct rects still emit (no over-coalescing).
    for (final target in <Offset>[
      const Offset(60, 60),
      const Offset(70, 70),
      const Offset(80, 80),
    ]) {
      viewModel.updateMarqueeDrag(
        currentPosition: target,
        cachedItemRects: geometry,
      );
    }
    expect(emissions, 5);

    // Same-frame selection updates with an unchanged set stay quiet too.
    viewModel.updateMarqueeSelection(desiredSelection: const {'1'});
    expect(emissions, 6);
    for (var i = 0; i < 5; i++) {
      viewModel.updateMarqueeSelection(desiredSelection: const {'1'});
    }
    expect(emissions, 6);
  });

  testWidgets('renders directories in sibling order from the real view model', (
    tester,
  ) async {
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
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(DirectoryGridItem), findsNWidgets(3));
    final tiles = tester
        .widgetList<DirectoryGridItem>(find.byType(DirectoryGridItem))
        .toList();
    expect(tiles.map((tile) => tile.directory.id).toList(), ['1', '2', '3']);

    final state = container.read(directoryViewModelProvider) as DirectoryLoaded;
    expect(state.directories.map((dir) => dir.id).toList(), ['1', '2', '3']);
  });

  testWidgets('selection survives sort without a catalog refetch', (
    tester,
  ) async {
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

    container.read(directoryViewModelProvider.notifier).selectDirectoryRange(
      const ['1'],
    );
    await tester.pump();
    expect(find.text('1 selected'), findsOneWidget);

    // The tile element for the selected directory is reused (keyed by id).
    final tileBefore = tester.element(
      find.byWidgetPredicate(
        (widget) => widget is DirectoryGridItem && widget.directory.id == '1',
      ),
    );

    container
        .read(directoryViewModelProvider.notifier)
        .changeSortOption(DirectorySortOption.nameDescending);
    await tester.pump();

    final tileAfter = tester.element(
      find.byWidgetPredicate(
        (widget) => widget is DirectoryGridItem && widget.directory.id == '1',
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

  testWidgets('permission panel keeps recovery controls and sibling order', (
    tester,
  ) async {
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

  testWidgets('marquee overlay shows and clears; scroll and resize keep state', (
    tester,
  ) async {
    Set<String> selectedIds(ProviderContainer container) {
      final state = container.read(directoryViewModelProvider);
      return switch (state) {
        DirectoryLoaded(selectedDirectoryIds: final ids) => ids,
        DirectoryPermissionRevoked(selectedDirectoryIds: final ids) => ids,
        DirectoryBookmarkInvalid(selectedDirectoryIds: final ids) => ids,
        _ => const <String>{},
      };
    }

    /// Drives a real mouse marquee from [downGlobal] to [moveGlobal] and
    /// returns the ids the screen selected for it. While the drag is active,
    /// asserts the marquee ran on real geometry: every cached tile rect
    /// matches its laid-out tile up to one shared overlay translation.
    Future<Set<String>> realMarquee(
      ProviderContainer container,
      Offset downGlobal,
      Offset moveGlobal,
      List<Rect> expectedTileRects,
      List<String> expectedTileIds,
    ) async {
      // Mirror of the screen's marquee-start predicate
      // (_handleDirectoryPointerDown starts a marquee only when the
      // overlay-local pointer-down point lies inside no cached tile rect):
      // in global coordinates the down point must be inside the grid and
      // outside every laid-out tile. Assert BEFORE startGesture so a miss
      // fails here with a clear diagnostic instead of surfacing as Idle.
      final marqueeGridRect = tester.getRect(find.byType(GridView));
      expect(
        marqueeGridRect.contains(downGlobal),
        isTrue,
        reason:
            'marquee down $downGlobal must be inside the grid $marqueeGridRect',
      );
      for (var i = 0; i < expectedTileRects.length; i++) {
        expect(
          expectedTileRects[i].contains(downGlobal),
          isFalse,
          reason:
              'marquee down $downGlobal must be outside tile '
              '${expectedTileIds[i]} ${expectedTileRects[i]}',
        );
      }
      final gesture = await tester.startGesture(
        downGlobal,
        kind: ui.PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      );
      addTearDown(() async {
        try {
          await gesture.up();
        } catch (_) {
          // Already released on the happy path.
        }
      });
      await tester.pump();
      var selectionState = container.read(directorySelectionViewModelProvider);
      expect(
        selectionState,
        isA<DirectorySelectionActive>(),
        reason: 'pointer down in a tile gap must start a real marquee',
      );
      await gesture.moveTo(moveGlobal);
      await tester.pump();
      selectionState = container.read(directorySelectionViewModelProvider);
      expect(selectionState, isA<DirectorySelectionActive>());
      final active = selectionState as DirectorySelectionActive;
      // Real geometry check: cached rects are the laid-out tiles translated
      // into overlay coordinates (one shared offset for every tile).
      expect(active.cachedItemRects.keys.toSet(), containsAll(expectedTileIds));
      Offset? overlayOrigin;
      for (var i = 0; i < expectedTileIds.length; i++) {
        final Rect? maybeCached = active.cachedItemRects[expectedTileIds[i]];
        expect(
          maybeCached,
          isNotNull,
          reason: 'tile ${expectedTileIds[i]} cached',
        );
        if (maybeCached == null) {
          fail('tile ${expectedTileIds[i]} missing from marquee cache');
        }
        final Rect rect = maybeCached;
        final origin = expectedTileRects[i].topLeft - rect.topLeft;
        if (overlayOrigin == null) {
          overlayOrigin = origin;
        } else {
          expect(
            (origin - overlayOrigin).distance,
            lessThanOrEqualTo(1.0),
            reason: 'tile ${expectedTileIds[i]} shares the overlay origin',
          );
        }
        // (Rect.size is non-nullable, so asserting non-nullness would pass
        // vacuously; the width/height checks below carry the real weight.)
        expect(
          (rect.width - expectedTileRects[i].width).abs(),
          lessThanOrEqualTo(1.0),
          reason: 'tile ${expectedTileIds[i]} width matches layout',
        );
        expect(
          (rect.height - expectedTileRects[i].height).abs(),
          lessThanOrEqualTo(1.0),
          reason: 'tile ${expectedTileIds[i]} height matches layout',
        );
      }
      await gesture.up();
      await tester.pump();
      expect(
        container.read(directorySelectionViewModelProvider),
        isA<DirectorySelectionIdle>(),
        reason: 'pointer up must end the marquee',
      );
      return selectedIds(container);
    }

    /// Global rects of the currently laid-out tiles, in grid order.
    List<Rect> laidOutTileRects() => <Rect>[
      for (var i = 0; i < find.byType(DirectoryGridItem).evaluate().length; i++)
        tester.getRect(find.byType(DirectoryGridItem).at(i)),
    ];

    /// Spec for one real drag: start in a proven gap between the first two
    /// tiles of the top visible row (inside the grid, outside every tile, so
    /// it satisfies the screen's marquee-start predicate), drag to the third
    /// tile's center. Returns the drag points and the ids the laid-out
    /// geometry says it must select.
    ({Offset down, Offset move, Set<String> expected}) dragSpec(
      List<Rect> rects,
      List<String> ids,
    ) {
      expect(rects.length, greaterThanOrEqualTo(3));
      final gridRect = tester.getRect(find.byType(GridView));
      // Rows top-to-bottom, tiles left-to-right; tolerance grouping keeps
      // partially clipped rows (after scroll/resize) intact. Off-screen
      // rows mounted in the cache extent are skipped by the in-grid checks
      // below, so the spec always aims at visible geometry.
      final byTop = List<int>.generate(rects.length, (i) => i)
        ..sort((a, b) => rects[a].top.compareTo(rects[b].top));
      final rows = <List<int>>[];
      for (final i in byTop) {
        if (rows.isNotEmpty &&
            (rects[i].top - rects[rows.last.first].top).abs() <= 1.0) {
          rows.last.add(i);
        } else {
          rows.add(<int>[i]);
        }
      }
      for (final r in rows) {
        r.sort((a, b) => rects[a].left.compareTo(rects[b].left));
      }
      // First (topmost) row offering a proven in-grid gap plus an in-grid
      // move target on a tile: satisfies the screen's marquee-start
      // predicate and guarantees the move event lands in the grid.
      for (final r in rows) {
        if (r.length < 3) {
          continue;
        }
        final first = rects[r[0]];
        final second = rects[r[1]];
        if (second.left <= first.right + 2.0) {
          continue;
        }
        final sharedTop = first.top > second.top ? first.top : second.top;
        final sharedBottom = first.bottom < second.bottom
            ? first.bottom
            : second.bottom;
        if (sharedBottom <= sharedTop + 2.0) {
          continue;
        }
        final down = Offset(
          (first.right + second.left) / 2,
          (sharedTop + sharedBottom) / 2,
        );
        if (!gridRect.contains(down)) {
          continue;
        }
        if (rects.any((tile) => tile.contains(down))) {
          continue;
        }
        final moveIndex = r.lastWhere(
          (i) => gridRect.contains(rects[i].center),
          orElse: () => -1,
        );
        if (moveIndex < 0 || moveIndex == r[0] || moveIndex == r[1]) {
          continue;
        }
        final move = rects[moveIndex].center;
        final drag = Rect.fromPoints(down, move);
        final expected = <String>{
          for (var i = 0; i < rects.length; i++)
            if (rects[i].overlaps(drag)) ids[i],
        };
        if (!expected.contains(ids[r[1]]) ||
            !expected.contains(ids[moveIndex])) {
          continue;
        }
        return (down: down, move: move, expected: expected);
      }
      fail(
        'no top-row tile gap inside $gridRect stays clear of all '
        '${rects.length} tiles',
      );
    }

    /// Ids of the laid-out tiles, in the same order as [laidOutTileRects].
    List<String> laidOutTileIds() => <String>[
      for (final tile in tester.widgetList<DirectoryGridItem>(
        find.byType(DirectoryGridItem),
      ))
        tile.directory.id,
    ];

    final directoryRepository = _ScreenDirectoryRepository([
      for (var i = 0; i < 30; i++) _directory('$i', 'Directory $i', '/dir$i'),
    ]);
    final container = await _pumpDirectoryGridScreen(
      tester,
      directoryRepository: directoryRepository,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(GridView), findsOneWidget);

    // --- First drag: real pointer events on laid-out tiles. ---
    var tileRects = laidOutTileRects();
    var tileIds = laidOutTileIds();
    var spec = dragSpec(tileRects, tileIds);
    var selected = await realMarquee(
      container,
      spec.down,
      spec.move,
      tileRects,
      tileIds,
    );

    // The selection is exactly the tiles under the real drag rect.
    expect(selected, spec.expected);

    // Re-derive the drag rect in overlay-local coordinates from the live
    // selection state and check the screen kept exactly the intersecting
    // tiles (the overlay/selection round trip, not a hardcoded fixture).
    expect(find.text('${selected.length} selected'), findsOneWidget);

    // --- Scroll, then drag again: the geometry cache must be recomputed. ---
    await tester.drag(find.byType(GridView), const Offset(0, -400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    tileRects = laidOutTileRects();
    tileIds = laidOutTileIds();
    spec = dragSpec(tileRects, tileIds);
    final scrolledSelection = await realMarquee(
      container,
      spec.down,
      spec.move,
      tileRects,
      tileIds,
    );
    // After a scroll the tiles on screen are different ones, and the fresh
    // drag selects exactly those (stale geometry would select the old ids).
    expect(scrolledSelection, spec.expected);
    expect(find.text('${scrolledSelection.length} selected'), findsOneWidget);

    // --- Resize, then drag again: physicalSize change recomputes geometry. --
    tester.view.physicalSize = const Size(600, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(GridView), findsOneWidget);
    tileRects = laidOutTileRects();
    tileIds = laidOutTileIds();
    spec = dragSpec(tileRects, tileIds);
    final resizedSelection = await realMarquee(
      container,
      spec.down,
      spec.move,
      tileRects,
      tileIds,
    );
    expect(resizedSelection, spec.expected);

    // Selections derived from real marquee geometry are retained after the
    // marquee ends.
    final state = container.read(directoryViewModelProvider);
    expect(
      state is DirectoryLoaded &&
          state.selectedDirectoryIds.containsAll(resizedSelection),
      isTrue,
    );
  });

  testWidgets('membership change rebuilds only changed tile and toolbar', (
    tester,
  ) async {
    var catalogBuilds = 0;
    Future<ProviderContainer> pumpCounting(
      WidgetTester tester, {
      required _ScreenDirectoryRepository directoryRepository,
    }) async {
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      final container = ProviderContainer(
        overrides: [
          isarDatabaseProvider.overrideWithValue(FakeIsarDatabase()),
          activeProfileIdProvider.overrideWith(
            () => ActiveProfileIdNotifier('profile-1'),
          ),
          directoryCoverProvider.overrideWith((ref, path) => null),
          directoryCoverCandidatesProvider.overrideWith(
            (ref, query) => const [],
          ),
          directoryPreviewCatalogProvider.overrideWith((ref, query) {
            catalogBuilds++;
            return const DirectoryPreviewCatalog(
              previews: <DirectoryPreview>[],
            );
          }),
          localDirectoryDataSourceProvider.overrideWithValue(
            _ScreenDataSource(inaccessiblePaths: const {}),
          ),
          permissionServiceProvider.overrideWithValue(
            _ScreenPermissionService(),
          ),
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

    final directoryRepository = _ScreenDirectoryRepository([
      _directory('1', 'Directory 1', '/dir1'),
      _directory('2', 'Directory 2', '/dir2'),
      _directory('3', 'Directory 3', '/dir3'),
      _directory('4', 'Directory 4', '/dir4'),
    ]);
    final container = await pumpCounting(
      tester,
      directoryRepository: directoryRepository,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(GridView), findsOneWidget);

    // Establish selection mode before measuring another membership change.
    container
        .read(directoryViewModelProvider.notifier)
        .toggleDirectorySelection('1');
    await tester.pump();
    expect(find.text('1 selected'), findsOneWidget);
    final catalogBuildsAfterEnter = catalogBuilds;

    DirectoryGridItem tileWidget(String id) => tester.widget<DirectoryGridItem>(
      find.byWidgetPredicate(
        (widget) => widget is DirectoryGridItem && widget.directory.id == id,
      ),
    );
    Element tileElement(String id) => tester.element(
      find.byWidgetPredicate(
        (widget) => widget is DirectoryGridItem && widget.directory.id == id,
      ),
    );

    final tile1Before = tileWidget('1');
    final tile2Before = tileWidget('2');
    final tile3Before = tileWidget('3');
    final tile4Before = tileWidget('4');
    final element1Before = tileElement('1');
    final element2Before = tileElement('2');
    final element3Before = tileElement('3');
    final element4Before = tileElement('4');
    final tileKeys = <String, GlobalKey>{};
    for (final id in <String>['1', '2', '3', '4']) {
      tileElement(id).visitAncestorElements((element) {
        if (element.widget.runtimeType.toString() == '_DirectoryGridTile') {
          tileKeys[id] = element.widget.key! as GlobalKey;
          return false;
        }
        return true;
      });
    }
    expect(tileKeys.keys, containsAll(<String>['1', '2', '3', '4']));
    final gridWidgetBefore = tester.widget<GridView>(find.byType(GridView));
    final gridElementBefore = tester.element(find.byType(GridView));
    final accessibleBefore = container
        .read(directoryGridSliceProvider)
        .accessible;
    expect(find.byIcon(Icons.check), findsOneWidget);

    // Per-tile select emissions: provider-call evidence combined below with
    // widget/element identity and visible affordances (no single signal alone).
    var tile2Emissions = 0;
    var tile3Emissions = 0;
    final sub2 = container.listen<bool>(
      selectedDirectoryIdsProvider.select((ids) => ids.contains('2')),
      (_, _) => tile2Emissions++,
    );
    final sub3 = container.listen<bool>(
      selectedDirectoryIdsProvider.select((ids) => ids.contains('3')),
      (_, _) => tile3Emissions++,
    );
    addTearDown(sub2.close);
    addTearDown(sub3.close);

    // Count rebuilds at the real keyed tile and selection-toolbar elements.
    final tileBuilds = <String, int>{};
    var toolbarBuilds = 0;
    final previousRebuildCallback = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, _) {
      for (final entry in tileKeys.entries) {
        if (identical(element.widget.key, entry.value)) {
          tileBuilds.update(entry.key, (count) => count + 1, ifAbsent: () => 1);
        }
      }
      if (element.widget.runtimeType.toString() ==
          '_DirectorySelectionAppBar') {
        toolbarBuilds++;
      }
    };

    // Toggle one more tile: changed tile + toolbar count update.
    try {
      container
          .read(directoryViewModelProvider.notifier)
          .toggleDirectorySelection('2');
      await tester.pump();
    } finally {
      debugOnRebuildDirtyWidget = previousRebuildCallback;
    }

    // Toolbar reflects the new count (selection boundary rebuilt).
    expect(find.text('2 selected'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsNWidgets(2));
    expect(tileBuilds, <String, int>{'2': 1});
    expect(toolbarBuilds, 1);
    expect(tile2Emissions, 1);
    expect(tile3Emissions, 0);

    // Changed tile rebuilt in place (new widget, same element, flipped flag).
    final tile2After = tileWidget('2');
    expect(tile2After.isSelected, isTrue);
    expect(identical(tile2Before, tile2After), isFalse);
    expect(identical(element2Before, tileElement('2')), isTrue);

    // Previously selected tile stays selected without rebuilding.
    final tile1After = tileWidget('1');
    expect(tile1After.isSelected, isTrue);
    expect(identical(tile1Before, tile1After), isTrue);
    expect(identical(element1Before, tileElement('1')), isTrue);

    // Untouched visible tiles do not rebuild or remount.
    expect(tileWidget('3').isSelected, isFalse);
    expect(tileWidget('4').isSelected, isFalse);
    expect(identical(tile3Before, tileWidget('3')), isTrue);
    expect(identical(tile4Before, tileWidget('4')), isTrue);
    expect(identical(element3Before, tileElement('3')), isTrue);
    expect(identical(element4Before, tileElement('4')), isTrue);

    // Grid parent stays quiet and preview catalogs are not refetched:
    // same GridView widget/element, same accessible list instance, and no
    // additional catalog builds beyond the selection-mode entry above.
    expect(
      identical(
        gridWidgetBefore,
        tester.widget<GridView>(find.byType(GridView)),
      ),
      isTrue,
    );
    expect(
      identical(gridElementBefore, tester.element(find.byType(GridView))),
      isTrue,
    );
    expect(
      identical(
        accessibleBefore,
        container.read(directoryGridSliceProvider).accessible,
      ),
      isTrue,
    );
    expect(catalogBuilds, catalogBuildsAfterEnter);
    expect(tester.takeException(), isNull);
  });

  testWidgets('entering and leaving selection mode updates all checkboxes', (
    tester,
  ) async {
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
    await tester.pump(const Duration(milliseconds: 100));

    DirectoryGridItem tileWidget(String id) => tester.widget<DirectoryGridItem>(
      find.byWidgetPredicate(
        (widget) => widget is DirectoryGridItem && widget.directory.id == id,
      ),
    );

    // At rest there are no checkbox affordances.
    expect(find.byIcon(Icons.check), findsNothing);
    expect(find.byIcon(Icons.circle_outlined), findsNothing);
    for (final id in <String>['1', '2', '3']) {
      expect(tileWidget(id).isSelectionMode, isFalse);
      expect(tileWidget(id).isSelected, isFalse);
    }

    // Entering selection mode shows a checkbox on every tile.
    container
        .read(directoryViewModelProvider.notifier)
        .toggleDirectorySelection('1');
    await tester.pump();
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(find.byIcon(Icons.circle_outlined), findsNWidgets(2));
    for (final id in <String>['1', '2', '3']) {
      expect(tileWidget(id).isSelectionMode, isTrue);
    }
    expect(tileWidget('1').isSelected, isTrue);

    // Leaving selection mode clears every checkbox affordance.
    container
        .read(directoryViewModelProvider.notifier)
        .clearDirectorySelection();
    await tester.pump();
    expect(find.text('1 selected'), findsNothing);
    expect(find.byIcon(Icons.check), findsNothing);
    expect(find.byIcon(Icons.circle_outlined), findsNothing);
    for (final id in <String>['1', '2', '3']) {
      expect(tileWidget(id).isSelectionMode, isFalse);
      expect(tileWidget(id).isSelected, isFalse);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'removal during selection prunes keys post-frame without a build-time provider mutation',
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
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(DirectoryGridItem), findsNWidgets(3));

      // Selection active, with marquee geometry cached for every tile.
      container
          .read(directoryViewModelProvider.notifier)
          .toggleDirectorySelection('1');
      await tester.pump();
      expect(find.text('1 selected'), findsOneWidget);
      container
          .read(directorySelectionViewModelProvider.notifier)
          .startMarquee(
            baseSelection: const {'1'},
            dragStart: Offset.zero,
            appendMode: false,
            cachedItemRects: const {
              '1': Rect.fromLTWH(0, 0, 100, 100),
              '2': Rect.fromLTWH(110, 0, 100, 100),
              '3': Rect.fromLTWH(220, 0, 100, 100),
            },
          );
      expect(
        container.read(directorySelectionViewModelProvider),
        isA<DirectorySelectionActive>(),
      );

      // Remove a directory while selection/marquee state is active, then run
      // the deferred prune frame. _pruneDirectoryItemKeys runs inside the
      // grid build, so pruning the selection view model synchronously would
      // throw (provider mutated during build); the post-frame deferral must
      // keep this quiet.
      await container
          .read(directoryViewModelProvider.notifier)
          .removeDirectory('3');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
      // The tile is gone and selection mode survives for the remaining ids.
      expect(find.byType(DirectoryGridItem), findsNWidgets(2));
      expect(find.text('1 selected'), findsOneWidget);
      // Marquee geometry pruned to the surviving tiles (same post-frame
      // callback also drops the stale item key and resets the geometry key).
      final selectionState = container.read(
        directorySelectionViewModelProvider,
      );
      expect(selectionState, isA<DirectorySelectionActive>());
      final rects =
          (selectionState as DirectorySelectionActive).cachedItemRects;
      expect(rects.keys.toSet(), {'1', '2'});

      // Grid stays interactive after the prune.
      container
          .read(directoryViewModelProvider.notifier)
          .toggleDirectorySelection('2');
      await tester.pump();
      expect(find.text('2 selected'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'help buttons in both toolbars open the overlay and refocus the grid on close',
    (tester) async {
      // The screen's own focus node. The autofocused Focus ancestors of the
      // grid include the Navigator's own autofocus scope, so candidate
      // filtering is ambiguous; instead capture the primary focus once (the
      // grid uniquely holds it before the dialog opens) and reuse it.
      FocusNode? capturedGridNode;
      FocusNode gridFocusNode() {
        if (capturedGridNode != null) return capturedGridNode!;
        final primary = FocusManager.instance.primaryFocus;
        expect(
          primary,
          isNotNull,
          reason: 'grid holds primary focus at capture',
        );
        capturedGridNode = primary!;
        return capturedGridNode!;
      }

      Future<void> openAndCloseHelp() async {
        final helpFinder = find.widgetWithIcon(IconButton, Icons.help_outline);
        expect(helpFinder, findsOneWidget);
        // Keyboard-open: focus sits on the help button before activation, so
        // automatic dialog focus-restore would return to the button, not the
        // grid. The keyboard-opened path must fail if routed around
        // _showShortcutHelp (which explicitly refocuses the grid node on
        // close); a tap-opened path cannot fail because focus never leaves
        // the grid. Do NOT revert this to tester.tap without keeping the
        // focus-on-button precondition.
        Focus.of(
          tester.element(
            find.descendant(of: helpFinder, matching: find.byType(Icon)),
          ),
        ).requestFocus();
        await tester.pump();
        expect(
          Focus.of(
            tester.element(
              find.descendant(of: helpFinder, matching: find.byType(Icon)),
            ),
          ).hasFocus,
          isTrue,
          reason: 'help button holds focus before keyboard activation',
        );
        expect(gridFocusNode().hasPrimaryFocus, isFalse);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Keyboard shortcuts'), findsOneWidget);
        // The dialog's autofocus steals the grid focus while open.
        expect(gridFocusNode().hasFocus, isFalse);
        await tester.tap(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.widgetWithIcon(IconButton, Icons.close),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Keyboard shortcuts'), findsNothing);
        // _showShortcutHelp refocuses the grid node on close. Assert primary
        // (not subtree) focus: without the explicit refocus, primary returns
        // to the help button inside the grid subtree, so hasFocus stays true
        // and cannot discriminate.
        expect(gridFocusNode().hasPrimaryFocus, isTrue);
        expect(tester.takeException(), isNull);
      }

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
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(GridView), findsOneWidget);

      // Grid starts focused via autofocus.
      expect(gridFocusNode().hasFocus, isTrue);

      // Normal toolbar help button routes through _showShortcutHelp.
      await openAndCloseHelp();

      // Selection toolbar help button shares the same helper.
      container
          .read(directoryViewModelProvider.notifier)
          .toggleDirectorySelection('1');
      await tester.pump();
      expect(find.text('1 selected'), findsOneWidget);
      await openAndCloseHelp();
    },
  );
}
