import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/favorites/domain/use_cases/favorite_media_use_case.dart';
import 'package:media_fast_view/features/favorites/presentation/view_models/favorites_view_model.dart';
import 'package:media_fast_view/features/media_library/data/models/media_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/tag_entity.dart';
import 'package:media_fast_view/features/media_library/domain/use_cases/get_media_use_case.dart';
import 'package:media_fast_view/features/media_library/presentation/widgets/media_grid_item.dart';
import 'package:media_fast_view/features/tagging/domain/entities/saved_filter_entity.dart';
import 'package:media_fast_view/features/tagging/domain/enums/tag_filter_mode.dart';
import 'package:media_fast_view/features/tagging/domain/enums/tag_media_type_filter.dart';
import 'package:media_fast_view/features/tagging/domain/use_cases/assign_tag_use_case.dart';
import 'package:media_fast_view/features/tagging/domain/use_cases/filter_by_tags_use_case.dart';
import 'package:media_fast_view/features/tagging/domain/use_cases/get_tags_use_case.dart';
import 'package:media_fast_view/features/tagging/presentation/screens/tags_screen.dart';
import 'package:media_fast_view/features/tagging/presentation/view_models/tags_view_model.dart';
import 'package:media_fast_view/features/tagging/presentation/widgets/directory_filter_tree.dart';
import 'package:media_fast_view/features/full_screen/presentation/screens/full_screen_viewer_screen.dart';
import 'package:media_fast_view/features/profiles/domain/entities/profile_entity.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/navigation_provider.dart';
import 'package:media_fast_view/shared/providers/profile_providers.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';
import 'package:mockito/mockito.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../view_models/tags_view_model_test.mocks.dart';

/// The real view model, with the loaders that would reach for Isar stubbed out
/// and [clearMediaSelection] counted. The selection logic underneath is the
/// production one — what is on trial here is whether a key press reaches it.
class _StubTagsViewModel extends TagsViewModel {
  _StubTagsViewModel(
    super.getTags,
    super.filterByTags,
    super.favorites,
    super.mediaDataSource,
    super.directories,
    super.assignTag,
  );

  int clearCalls = 0;

  @override
  Future<void> loadTags() async {}

  @override
  Future<void> refreshTags() async {}

  @override
  void clearMediaSelection() {
    clearCalls += 1;
    super.clearMediaSelection();
  }

  /// An empty-but-loaded tab: enough for the grid to exist, with no tiles to
  /// decode image files for.
  void emitLoaded() {
    state = const TagsLoaded(
      sections: [],
      selectedTagIds: {},
      optionalTagIds: {},
      excludedTagIds: {},
      filterMode: TagFilterMode.any,
      mediaTypeFilter: TagMediaTypeFilter.all,
      selectionMode: TagSelectionMode.required,
      libraryDirectories: [],
      selectedDirectoryPaths: {},
      mediaById: {},
    );
  }
}

class _StubFavoritesViewModel extends FavoritesViewModel {
  _StubFavoritesViewModel(super.repository, super.favoriteMedia);

  @override
  Future<void> loadFavorites() async {}
}

/// Stands in for `DirectoryGridScreen`, which needs a repository stack of its
/// own. All this test needs from it is its *focus* shape: an autofocusing [Focus]
/// over an Escape [Shortcuts], sitting first in the stack — the tab that wins the
/// focus at startup and holds it while the Tags tab is in the background.
class _FakeLibraryScreen extends StatefulWidget {
  const _FakeLibraryScreen();

  @override
  State<_FakeLibraryScreen> createState() => _FakeLibraryScreenState();
}

class _FakeLibraryScreenState extends State<_FakeLibraryScreen> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'FakeLibrary');

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: <LogicalKeySet, Intent>{
        LogicalKeySet(LogicalKeyboardKey.escape): const DoNothingIntent(),
      },
      child: Focus(
        focusNode: _focusNode,
        autofocus: true,
        child: const Scaffold(body: Text('library')),
      ),
    );
  }
}

/// `MainNavigation`, reduced to the part that decides who owns the keyboard.
///
/// The `IndexedStack` is the whole reason these tests exist: it hides the tabs it
/// is not showing behind an `ExcludeFocus`, so pumping [TagsScreen] on its own
/// would let a screen that cannot answer the keyboard in the real app pass.
class _TabShell extends ConsumerWidget {
  const _TabShell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(selectedTabProvider);
    return Scaffold(
      body: IndexedStack(
        index: tab.index,
        children: const <Widget>[
          _FakeLibraryScreen(),
          TagsScreen(),
          SizedBox.shrink(),
        ],
      ),
    );
  }
}

void main() {
  late _StubTagsViewModel viewModel;
  late ProviderContainer container;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    final tagRepository = MockTagRepository();
    final directoryRepository = MockDirectoryRepository();
    final mediaRepository = MockMediaRepository();
    final favoritesRepository = MockFavoritesRepository();
    final mediaDataSource = MockIsarMediaDataSource();

    when(tagRepository.getTags()).thenAnswer((_) async => const []);
    when(
      favoritesRepository.getFavoriteMediaIds(),
    ).thenAnswer((_) async => const <String>[]);

    viewModel = _StubTagsViewModel(
      GetTagsUseCase(tagRepository),
      FilterByTagsUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
      ),
      favoritesRepository,
      mediaDataSource,
      directoryRepository,
      AssignTagUseCase(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
      ),
    );

    container = ProviderContainer(
      overrides: [
        // Seeded the way `main` does. The app bar's profile switcher reads this,
        // and the notifier throws rather than defaulting — an unseeded profile
        // would silently scope the app to a library that owns nothing.
        activeProfileIdProvider.overrideWith(
          () => ActiveProfileIdNotifier('profile-1'),
        ),
        profilesProvider.overrideWith(
          (ref) async => <ProfileEntity>[
            ProfileEntity(
              id: 'profile-1',
              name: 'Default',
              sortOrder: 0,
              createdAt: DateTime(2024, 1, 1),
            ),
          ],
        ),
        tagsViewModelProvider.overrideWith((ref) => viewModel),
        favoritesViewModelProvider.overrideWith(
          (ref) => _StubFavoritesViewModel(
            favoritesRepository,
            FavoriteMediaUseCase(
              mediaRepository,
              GetMediaUseCase(mediaRepository),
            ),
          ),
        ),
        savedFiltersProvider.overrideWith((ref) async => const []),
      ],
    );
  });

  tearDown(() => container.dispose());

  Future<void> pumpShell(WidgetTester tester) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: _TabShell()),
      ),
    );
    await tester.pump();
  }

  /// Two pumps: the first reveals the tab and runs the post-frame focus request,
  /// the second applies it. This is the real sequence — the focus cannot be taken
  /// any earlier than the frame that lifts the `ExcludeFocus`.
  Future<void> showTab(WidgetTester tester, AppTab tab) async {
    container.read(selectedTabProvider.notifier).state = tab;
    await tester.pump();
    await tester.pump();
  }

  void enterSelectionMode() {
    viewModel.emitLoaded();
    viewModel.toggleMediaSelection('media-1');
  }

  TagsLoaded loaded() => container.read(tagsViewModelProvider) as TagsLoaded;

  group('TagsScreen keyboard shortcuts', () {
    testWidgets('Escape leaves selection mode, as it does in the Library tab', (
      tester,
    ) async {
      await pumpShell(tester);
      await showTab(tester, AppTab.tags);

      enterSelectionMode();
      await tester.pump();
      expect(loaded().isSelectionMode, isTrue);
      expect(loaded().selectedMediaIds, {'media-1'});

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      expect(viewModel.clearCalls, 1);
      expect(loaded().isSelectionMode, isFalse);
      expect(loaded().selectedMediaIds, isEmpty);
    });

    testWidgets('Escape with nothing selected is harmless', (tester) async {
      await pumpShell(tester);
      await showTab(tester, AppTab.tags);

      viewModel.emitLoaded();
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      expect(loaded().isSelectionMode, isFalse);
    });

    testWidgets('Escape still works after a trip through another tab', (
      tester,
    ) async {
      // Coming back is not the same as arriving: `autofocus` has already fired
      // and will not fire again, so the tab has to ask for the focus every time.
      await pumpShell(tester);
      await showTab(tester, AppTab.tags);
      await showTab(tester, AppTab.library);
      await showTab(tester, AppTab.tags);

      enterSelectionMode();
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      expect(viewModel.clearCalls, 1);
      expect(loaded().isSelectionMode, isFalse);
    });

    testWidgets('a backgrounded Tags tab does not answer the keyboard', (
      tester,
    ) async {
      // The other side of the hand-off: while the Library tab is up, Escape is
      // its shortcut to interpret, not this one's.
      await pumpShell(tester);
      await showTab(tester, AppTab.tags);
      await showTab(tester, AppTab.library);

      enterSelectionMode();
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      expect(viewModel.clearCalls, 0);
      expect(loaded().isSelectionMode, isTrue);
    });
  });

  group('TagsScreen populated-grid subscriptions (P4)', () {
    const ids = <String>[
      'media-1',
      'media-2',
      'media-3',
      'media-4',
      'media-5',
      'media-6',
    ];

    DirectoryEntity testRoot() => DirectoryEntity(
      id: 'dir-1',
      path: '/media',
      name: 'media',
      thumbnailPath: null,
      tagIds: const [],
      lastModified: DateTime(2024, 1, 1),
    );

    MediaEntity testAudio(String id) => MediaEntity(
      id: id,
      path: '/media/$id.mp3',
      name: '$id.mp3',
      type: MediaType.audio,
      size: 100,
      lastModified: DateTime(2024, 1, 1),
      tagIds: const ['tag-1'],
      directoryId: 'dir-1',
    );

    TagsLoaded populatedLoaded({
      String tagName = 'Alpha',
      Color color = const Color(0xFF2196F3),
      Set<String> selectedTags = const {},
      Set<String> excludedTags = const {},
      bool includeFavorites = false,
    }) {
      final root = testRoot();
      return TagsLoaded(
        sections: [
          if (includeFavorites)
            const TagSection(
              id: 'favorites',
              name: 'Favorites',
              isFavorites: true,
              directories: [],
              mediaIds: ['media-1'],
              itemCount: 1,
            ),
          TagSection(
            id: 'tag-1',
            name: tagName,
            isFavorites: false,
            directories: [
              TagDirectoryContent(directory: root, mediaIds: ids),
            ],
            mediaIds: const [],
            itemCount: ids.length,
            color: color,
          ),
        ],
        selectedTagIds: selectedTags,
        optionalTagIds: const {},
        excludedTagIds: excludedTags,
        filterMode: TagFilterMode.any,
        mediaTypeFilter: TagMediaTypeFilter.all,
        selectionMode: TagSelectionMode.required,
        libraryDirectories: [root],
        selectedDirectoryPaths: const {},
        mediaById: {for (final id in ids) id: testAudio(id)},
      );
    }

    _StubTagsViewModel seededViewModel() {
      final tagRepository = MockTagRepository();
      final directoryRepository = MockDirectoryRepository();
      final mediaRepository = MockMediaRepository();
      final favoritesRepository = MockFavoritesRepository();
      final mediaDataSource = MockIsarMediaDataSource();
      when(tagRepository.getTags()).thenAnswer((_) async => const []);
      when(
        favoritesRepository.getFavoriteMediaIds(),
      ).thenAnswer((_) async => const <String>[]);
      return _StubTagsViewModel(
        GetTagsUseCase(tagRepository),
        FilterByTagsUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
        favoritesRepository,
        mediaDataSource,
        directoryRepository,
        AssignTagUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
      );
    }

    ProviderContainer seededContainer(
      _StubTagsViewModel vm, {
      List<SavedFilterEntity> savedFilters = const [],
    }) {
      return ProviderContainer(
        overrides: [
          activeProfileIdProvider.overrideWith(
            () => ActiveProfileIdNotifier('profile-1'),
          ),
          profilesProvider.overrideWith(
            (ref) async => <ProfileEntity>[
              ProfileEntity(
                id: 'profile-1',
                name: 'Default',
                sortOrder: 0,
                createdAt: DateTime(2024, 1, 1),
              ),
            ],
          ),
          tagsViewModelProvider.overrideWith((ref) => vm),
          favoritesViewModelProvider.overrideWith(
            (ref) => _StubFavoritesViewModel(
              MockFavoritesRepository(),
              FavoriteMediaUseCase(
                MockMediaRepository(),
                GetMediaUseCase(MockMediaRepository()),
              ),
            ),
          ),
          savedFiltersProvider.overrideWith((ref) async => savedFilters),
        ],
      );
    }

    Future<void> pumpTags(
      WidgetTester tester,
      ProviderContainer c,
    ) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: const MaterialApp(home: TagsScreen()),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    /// Leaves no pending visibility-detector timers for teardown.
    ///
    /// [MediaGridItem] wraps each tile in a [VisibilityDetector] whose
    /// callbacks are batched on a package-static 500ms [Timer]. A lone
    /// `pump(interval)` fires the pending one, but the very frame it draws
    /// schedules the next, so teardown still trips ("A Timer is still pending
    /// even after the widget tree was disposed") — and only on the first grid
    /// test of the run, since the orphaned static timer then goes stale. The
    /// package README's remedy is to unmount the tree before the test ends and
    /// then let the orphaned timer fire with nothing left to reschedule it.
    /// Not a timing assertion: just timer hygiene after the real assertions.
    Future<void> flushTileTimers(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 600));
    }

    /// Selects the tag through the real view-model path, which also syncs the
    /// view model's private tag buckets with the directly-seeded state.
    Future<void> selectTagOne(
      _StubTagsViewModel vm,
      WidgetTester tester,
    ) async {
      vm.setTagSelected('tag-1', true);
      await tester.pump();
    }

    void tallViewport(WidgetTester tester) {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1.0;
      });
    }

    TagsLoaded readLoaded(ProviderContainer c) =>
        c.read(tagsViewModelProvider) as TagsLoaded;

    testWidgets(
      'toggling one tile rebuilds zero headers/trees and only that tile',
      (tester) async {
        tallViewport(tester);
        final vm = seededViewModel();
        vm.state = populatedLoaded();
        final c = seededContainer(vm);
        addTearDown(c.dispose);

        await pumpTags(tester, c);
        await selectTagOne(vm, tester);
        expect(find.byType(MediaGridItem), findsNWidgets(ids.length));
        expect(find.byType(DirectoryFilterTree), findsOneWidget);

        // Settle into selection mode: entering it may rebuild every tile, so
        // the isolation proof starts from the settled state.
        vm.toggleMediaSelection('media-1');
        await tester.pump();
        expect(readLoaded(c).selectedMediaIds, {'media-1'});
        expect(find.text('1 selected'), findsOneWidget);

        final treeBefore = tester.widget<DirectoryFilterTree>(
          find.byType(DirectoryFilterTree),
        );
        final searchBefore = tester.widget<TextField>(
          find.byType(TextField),
        );
        final chipsBefore = tester
            .widgetList<FilterChip>(find.byType(FilterChip))
            .toList();
        final choicesBefore = tester
            .widgetList<ChoiceChip>(find.byType(ChoiceChip))
            .toList();
        final tilesBefore = tester
            .widgetList<MediaGridItem>(find.byType(MediaGridItem))
            .toList();
        expect(tilesBefore.length, ids.length);

        // The act under test: one unique displayed id, settled mode.
        vm.toggleMediaSelection('media-2');
        await tester.pump();

        // Selection/count outcomes on the real view-model path.
        expect(readLoaded(c).selectedMediaIds, {'media-1', 'media-2'});
        expect(readLoaded(c).isSelectionMode, isTrue);
        expect(find.text('2 selected'), findsOneWidget);

        // Zero filter-header/directory-tree rebuilds: identical instances.
        expect(
          identical(
            treeBefore,
            tester.widget<DirectoryFilterTree>(
              find.byType(DirectoryFilterTree),
            ),
          ),
          isTrue,
        );
        expect(
          identical(
            searchBefore,
            tester.widget<TextField>(find.byType(TextField)),
          ),
          isTrue,
        );
        final chipsAfter = tester
            .widgetList<FilterChip>(find.byType(FilterChip))
            .toList();
        expect(chipsAfter.length, chipsBefore.length);
        for (var i = 0; i < chipsAfter.length; i++) {
          expect(identical(chipsBefore[i], chipsAfter[i]), isTrue);
        }
        final choicesAfter = tester
            .widgetList<ChoiceChip>(find.byType(ChoiceChip))
            .toList();
        expect(choicesAfter.length, choicesBefore.length);
        for (var i = 0; i < choicesAfter.length; i++) {
          expect(identical(choicesBefore[i], choicesAfter[i]), isTrue);
        }

        // Only the affected tile rebuilt among the V visible tiles.
        final tilesAfter = tester
            .widgetList<MediaGridItem>(find.byType(MediaGridItem))
            .toList();
        expect(tilesAfter.length, ids.length);
        for (var i = 0; i < tilesAfter.length; i++) {
          if (tilesAfter[i].media.id == 'media-2') {
            expect(identical(tilesBefore[i], tilesAfter[i]), isFalse);
            expect(tilesBefore[i].isSelected, isFalse);
            expect(tilesAfter[i].isSelected, isTrue);
          } else {
            expect(identical(tilesBefore[i], tilesAfter[i]), isTrue);
          }
        }

        // GlobalKey identity survives the toggle for every tile.
        for (var i = 0; i < tilesAfter.length; i++) {
          expect(identical(tilesBefore[i].key, tilesAfter[i].key), isTrue);
        }
        expect(
          tilesAfter
              .where((tile) => tile.isSelected)
              .map((tile) => tile.media.id)
              .toSet(),
          {'media-1', 'media-2'},
        );
        await flushTileTimers(tester);
      },
    );

    testWidgets('entering and exiting selection mode updates tiles and bar', (
      tester,
    ) async {
      tallViewport(tester);
      final vm = seededViewModel();
      vm.state = populatedLoaded();
      final c = seededContainer(vm);
      addTearDown(c.dispose);

      await pumpTags(tester, c);
      await selectTagOne(vm, tester);
      for (final tile in tester.widgetList<MediaGridItem>(
        find.byType(MediaGridItem),
      )) {
        expect(tile.isSelectionMode, isFalse);
      }

      vm.toggleMediaSelection('media-3');
      await tester.pump();
      expect(readLoaded(c).isSelectionMode, isTrue);
      expect(find.text('1 selected'), findsOneWidget);
      for (final tile in tester.widgetList<MediaGridItem>(
        find.byType(MediaGridItem),
      )) {
        expect(tile.isSelectionMode, isTrue);
        expect(tile.isSelected, tile.media.id == 'media-3');
      }

      vm.clearMediaSelection();
      await tester.pump();
      expect(readLoaded(c).isSelectionMode, isFalse);
      expect(readLoaded(c).selectedMediaIds, isEmpty);
      expect(find.byTooltip('Manage tags'), findsOneWidget);
      for (final tile in tester.widgetList<MediaGridItem>(
        find.byType(MediaGridItem),
      )) {
        expect(tile.isSelectionMode, isFalse);
        expect(tile.isSelected, isFalse);
      }
      await flushTileTimers(tester);
    });

    testWidgets('range selection replaces and appends through real methods', (
      tester,
    ) async {
      tallViewport(tester);
      final vm = seededViewModel();
      vm.state = populatedLoaded();
      final c = seededContainer(vm);
      addTearDown(c.dispose);

      await pumpTags(tester, c);
      await selectTagOne(vm, tester);

      // The marquee reports rectangles through this method.
      vm.selectMediaRange(['media-3', 'media-4'], append: false);
      await tester.pump();
      expect(readLoaded(c).selectedMediaIds, {'media-3', 'media-4'});
      expect(find.text('2 selected'), findsOneWidget);

      vm.selectMediaRange(['media-5'], append: true);
      await tester.pump();
      expect(readLoaded(c).selectedMediaIds, {
        'media-3',
        'media-4',
        'media-5',
      });
      expect(find.text('3 selected'), findsOneWidget);

      vm.enableMediaSelectionMode();
      vm.clearMediaSelection();
      await tester.pump();
      expect(readLoaded(c).isSelectionMode, isFalse);
      expect(readLoaded(c).selectedMediaIds, isEmpty);
      await flushTileTimers(tester);
    });

    testWidgets('excluding the tag empties the grid and pruning lets it back', (
      tester,
    ) async {
      tallViewport(tester);
      final vm = seededViewModel();
      vm.state = populatedLoaded();
      final c = seededContainer(vm);
      addTearDown(c.dispose);

      await pumpTags(tester, c);
      await selectTagOne(vm, tester);
      expect(find.byType(MediaGridItem), findsNWidgets(ids.length));

      // Excluding the selected tag also deselects it, by view-model design.
      vm.setTagExcluded('tag-1', true);
      await tester.pump();
      expect(find.byType(MediaGridItem), findsNothing);
      expect(find.text('No media found for the selected tags'), findsOneWidget);

      vm.setTagExcluded('tag-1', false);
      await tester.pump();
      expect(find.text('Select tags to view their media'), findsOneWidget);

      await selectTagOne(vm, tester);
      expect(find.byType(MediaGridItem), findsNWidgets(ids.length));

      vm.toggleMediaSelection('media-1');
      await tester.pump();
      expect(readLoaded(c).selectedMediaIds, {'media-1'});
      expect(find.text('1 selected'), findsOneWidget);
      await flushTileTimers(tester);
    });

    testWidgets('scrolling keeps the selection and the tiles', (tester) async {
      tallViewport(tester);
      final vm = seededViewModel();
      vm.state = populatedLoaded();
      final c = seededContainer(vm);
      addTearDown(c.dispose);

      await pumpTags(tester, c);
      await selectTagOne(vm, tester);
      vm.toggleMediaSelection('media-1');
      await tester.pump();
      expect(find.text('1 selected'), findsOneWidget);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
      await tester.pump();
      expect(readLoaded(c).selectedMediaIds, {'media-1'});
      expect(find.text('1 selected'), findsOneWidget);
      expect(find.byType(MediaGridItem), findsWidgets);
      await flushTileTimers(tester);
    });

    testWidgets('tapping a tile opens the viewer with the grid collection', (
      tester,
    ) async {
      tallViewport(tester);
      final vm = seededViewModel();
      vm.state = populatedLoaded();
      final c = seededContainer(vm);
      addTearDown(c.dispose);

      await pumpTags(tester, c);
      await selectTagOne(vm, tester);
      expect(readLoaded(c).isSelectionMode, isFalse);

      await tester.tap(find.byType(MediaGridItem).first);
      await tester.pump();
      await tester.pump();

      final viewer = tester.widget<FullScreenViewerScreen>(
        find.byType(FullScreenViewerScreen),
      );
      expect(viewer.initialMediaId, 'media-1');
      expect(viewer.mediaList?.map((item) => item.id).toList(), ids);
      await flushTileTimers(tester);
    });

    testWidgets('refreshing favorites drops the removed favorites section', (
      tester,
    ) async {
      tallViewport(tester);
      final vm = seededViewModel();
      vm.state = populatedLoaded(includeFavorites: true);
      final c = seededContainer(vm);
      addTearDown(c.dispose);

      await pumpTags(tester, c);
      expect(find.text('Favorites • 1 item'), findsOneWidget);

      await selectTagOne(vm, tester);
      expect(find.byType(MediaGridItem), findsNWidgets(ids.length));

      await vm.refreshFavorites();
      await tester.pump();
      expect(find.text('Favorites • 1 item'), findsNothing);
      expect(find.text('Alpha • 6 items'), findsOneWidget);
      expect(
        (c.read(tagsViewModelProvider) as TagsLoaded).sections.any(
          (section) => section.isFavorites,
        ),
        isFalse,
      );
      expect(find.byType(MediaGridItem), findsNWidgets(ids.length));
      await flushTileTimers(tester);
    });

    testWidgets('a same-id rename and recolour reaches the chips', (
      tester,
    ) async {
      tallViewport(tester);
      final vm = seededViewModel();
      vm.state = populatedLoaded();
      final c = seededContainer(vm);
      addTearDown(c.dispose);

      await pumpTags(tester, c);
      expect(find.text('Alpha • 6 items'), findsOneWidget);

      // What a tag reload publishes for a rename: same ids, new metadata.
      // TagEntity equality is id-only, so the screen must fingerprint the
      // displayed name/colour rather than the ids.
      final current = readLoaded(c);
      vm.state = current.copyWith(
        sections: [
          TagSection(
            id: 'tag-1',
            name: 'Beta',
            isFavorites: false,
            directories: [
              TagDirectoryContent(
                directory: testRoot(),
                mediaIds: ids,
              ),
            ],
            mediaIds: const [],
            itemCount: ids.length,
            color: const Color(0xFFF44336),
          ),
        ],
      );
      await tester.pump();

      expect(find.text('Beta • 6 items'), findsOneWidget);
      expect(find.text('Alpha • 6 items'), findsNothing);
    });

    testWidgets('applying a saved filter prunes unknown tags with a report', (
      tester,
    ) async {
      tallViewport(tester);
      final vm = seededViewModel();
      vm.state = populatedLoaded(selectedTags: const {});
      final ghost = SavedFilterEntity(
        id: 'ghost',
        name: 'Ghost',
        definition: const SavedFilterDefinition(
          requiredTagIds: {'tag-1', 'ghost-tag'},
        ),
        createdAt: DateTime(2024, 1, 1),
        updatedAt: DateTime(2024, 1, 1),
      );
      final c = seededContainer(vm, savedFilters: [ghost]);
      addTearDown(c.dispose);

      await pumpTags(tester, c);
      expect(find.text('Select tags to view their media'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('saved_filter_ghost')));
      await tester.pump();

      expect(readLoaded(c).selectedTagIds, {'tag-1'});
      expect(readLoaded(c).appliedFilterId, 'ghost');
      expect(find.textContaining('no longer exist'), findsOneWidget);
      expect(find.byType(MediaGridItem), findsNWidgets(ids.length));

      await tester.tap(find.byKey(const ValueKey('saved_filter_ghost')));
      await tester.pump();
      expect(readLoaded(c).selectedTagIds, isEmpty);
      expect(find.text('Select tags to view their media'), findsOneWidget);
      await flushTileTimers(tester);
    });

    testWidgets('loading and error transitions show status and retry', (
      tester,
    ) async {
      final vm = seededViewModel();
      final c = seededContainer(vm);
      addTearDown(c.dispose);

      vm.state = const TagsLoading();
      await pumpTags(tester, c);
      expect(find.byType(CircularProgressIndicator), findsWidgets);

      vm.state = const TagsError('boom');
      await tester.pump();
      expect(find.text('Error: boom'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(find.text('Error: boom'), findsOneWidget);
    });
  });

  group('TagsScreen reload paths (P4)', () {
    DirectoryEntity reloadRoot() => DirectoryEntity(
      id: 'dir-1',
      path: '/media',
      name: 'media',
      thumbnailPath: null,
      tagIds: const [],
      lastModified: DateTime(2024, 1, 1),
    );

    MediaModel reloadModel(String id, {List<String> tagIds = const ['tag-1']}) =>
        MediaModel(
          id: id,
          path: '/media/$id.mp3',
          name: '$id.mp3',
          type: MediaType.audio,
          size: 100,
          lastModified: DateTime(2024, 1, 1),
          tagIds: tagIds,
          directoryId: 'dir-1',
        );

    ProviderContainer reloadContainer(
      TagsViewModel vm, {
      List<SavedFilterEntity> savedFilters = const [],
    }) {
      return ProviderContainer(
        overrides: [
          activeProfileIdProvider.overrideWith(
            () => ActiveProfileIdNotifier('profile-1'),
          ),
          profilesProvider.overrideWith(
            (ref) async => <ProfileEntity>[
              ProfileEntity(
                id: 'profile-1',
                name: 'Default',
                sortOrder: 0,
                createdAt: DateTime(2024, 1, 1),
              ),
            ],
          ),
          tagsViewModelProvider.overrideWith((ref) => vm),
          favoritesViewModelProvider.overrideWith(
            (ref) => _StubFavoritesViewModel(
              MockFavoritesRepository(),
              FavoriteMediaUseCase(
                MockMediaRepository(),
                GetMediaUseCase(MockMediaRepository()),
              ),
            ),
          ),
          savedFiltersProvider.overrideWith((ref) async => savedFilters),
        ],
      );
    }

    TagsViewModel reloadViewModel({
      required MockTagRepository tagRepository,
      required MockDirectoryRepository directoryRepository,
      required MockMediaRepository mediaRepository,
      required MockFavoritesRepository favoritesRepository,
      required MockIsarMediaDataSource mediaDataSource,
    }) {
      return TagsViewModel(
        GetTagsUseCase(tagRepository),
        FilterByTagsUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
        favoritesRepository,
        mediaDataSource,
        directoryRepository,
        AssignTagUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: mediaRepository,
        ),
      );
    }

    void stubLibrary({
      required MockTagRepository tagRepository,
      required MockDirectoryRepository directoryRepository,
      required MockFavoritesRepository favoritesRepository,
      required MockIsarMediaDataSource mediaDataSource,
      required List<TagEntity> tags,
      required List<MediaModel> media,
      List<String> favoriteIds = const [],
    }) {
      when(
        directoryRepository.refreshChangedLibraryRoots(),
      ).thenAnswer((_) async {});
      when(
        directoryRepository.getDirectories(),
      ).thenAnswer((_) async => [reloadRoot()]);
      when(mediaDataSource.getMedia()).thenAnswer((_) async => media);
      when(tagRepository.getTags()).thenAnswer((_) async => tags);
      when(
        favoritesRepository.getFavoriteMediaIds(),
      ).thenAnswer((_) async => favoriteIds);
    }

    Future<void> pumpReloaded(
      WidgetTester tester,
      ProviderContainer c,
    ) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: const MaterialApp(home: TagsScreen()),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();
    }

    /// Same visibility-timer hygiene as the populated-grid group's
    /// [flushTileTimers]: unmount the grid, then let the orphaned detector
    /// timer fire with no tree left to reschedule it.
    Future<void> flushReloadTimers(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 600));
    }

    List<MediaModel> sixModels() => const [
      'media-1',
      'media-2',
      'media-3',
      'media-4',
      'media-5',
      'media-6',
    ].map((id) => reloadModel(id)).toList();

    List<TagEntity> alphaTags() => [
      TagEntity(
        id: 'tag-1',
        name: 'Alpha',
        color: 0xFF2196F3,
        createdAt: DateTime(2024, 1, 1),
      ),
    ];

    testWidgets('real load populates the grid and a rename refreshes it', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      addTearDown(() {
        tester.view.physicalSize = const Size(800, 600);
      });
      final tagRepository = MockTagRepository();
      final directoryRepository = MockDirectoryRepository();
      final mediaRepository = MockMediaRepository();
      final favoritesRepository = MockFavoritesRepository();
      final mediaDataSource = MockIsarMediaDataSource();
      stubLibrary(
        tagRepository: tagRepository,
        directoryRepository: directoryRepository,
        favoritesRepository: favoritesRepository,
        mediaDataSource: mediaDataSource,
        tags: alphaTags(),
        media: sixModels(),
      );
      final vm = reloadViewModel(
        tagRepository: tagRepository,
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: favoritesRepository,
        mediaDataSource: mediaDataSource,
      );
      final c = reloadContainer(vm);
      addTearDown(c.dispose);

      await pumpReloaded(tester, c);
      vm.setTagSelected('tag-1', true);
      await tester.pump();
      expect(find.text('Alpha • 6 items'), findsOneWidget);
      expect(find.byType(MediaGridItem), findsNWidgets(6));

      // Same id, new displayed metadata through the real refresh path.
      stubLibrary(
        tagRepository: tagRepository,
        directoryRepository: directoryRepository,
        favoritesRepository: favoritesRepository,
        mediaDataSource: mediaDataSource,
        tags: [
          TagEntity(
            id: 'tag-1',
            name: 'Beta',
            color: 0xFFF44336,
            createdAt: DateTime(2024, 1, 1),
          ),
        ],
        media: sixModels(),
      );
      await vm.refreshTags();
      await tester.pump();

      expect(find.text('Beta • 6 items'), findsOneWidget);
      expect(find.text('Alpha • 6 items'), findsNothing);
      expect(find.byType(MediaGridItem), findsNWidgets(6));
      await flushReloadTimers(tester);
    });

    testWidgets('favorites refresh adds and removes the favorites section', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      addTearDown(() {
        tester.view.physicalSize = const Size(800, 600);
      });
      final tagRepository = MockTagRepository();
      final directoryRepository = MockDirectoryRepository();
      final mediaRepository = MockMediaRepository();
      final favoritesRepository = MockFavoritesRepository();
      final mediaDataSource = MockIsarMediaDataSource();
      stubLibrary(
        tagRepository: tagRepository,
        directoryRepository: directoryRepository,
        favoritesRepository: favoritesRepository,
        mediaDataSource: mediaDataSource,
        tags: alphaTags(),
        media: sixModels(),
      );
      final vm = reloadViewModel(
        tagRepository: tagRepository,
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: favoritesRepository,
        mediaDataSource: mediaDataSource,
      );
      final c = reloadContainer(vm);
      addTearDown(c.dispose);

      await pumpReloaded(tester, c);
      expect(find.text('Favorites'), findsNothing);

      stubLibrary(
        tagRepository: tagRepository,
        directoryRepository: directoryRepository,
        favoritesRepository: favoritesRepository,
        mediaDataSource: mediaDataSource,
        tags: alphaTags(),
        media: sixModels(),
        favoriteIds: const ['media-1'],
      );
      await vm.refreshFavorites();
      await tester.pump();
      expect(find.text('Favorites • 1 item'), findsOneWidget);

      stubLibrary(
        tagRepository: tagRepository,
        directoryRepository: directoryRepository,
        favoritesRepository: favoritesRepository,
        mediaDataSource: mediaDataSource,
        tags: alphaTags(),
        media: sixModels(),
      );
      await vm.refreshFavorites();
      await tester.pump();
      expect(find.text('Favorites • 1 item'), findsNothing);
      await flushReloadTimers(tester);
    });

    testWidgets('a throwing load shows the error and retry recovers', (
      tester,
    ) async {
      final tagRepository = MockTagRepository();
      final directoryRepository = MockDirectoryRepository();
      final mediaRepository = MockMediaRepository();
      final favoritesRepository = MockFavoritesRepository();
      final mediaDataSource = MockIsarMediaDataSource();
      stubLibrary(
        tagRepository: tagRepository,
        directoryRepository: directoryRepository,
        favoritesRepository: favoritesRepository,
        mediaDataSource: mediaDataSource,
        tags: alphaTags(),
        media: sixModels(),
      );
      final vm = reloadViewModel(
        tagRepository: tagRepository,
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: favoritesRepository,
        mediaDataSource: mediaDataSource,
      );
      final c = reloadContainer(vm);
      addTearDown(c.dispose);

      await pumpReloaded(tester, c);
      expect(find.byType(TagsScreen), findsOneWidget);

      when(tagRepository.getTags()).thenThrow(Exception('db down'));
      await vm.loadTags();
      await tester.pump();
      expect(find.textContaining('Exception: db down'), findsOneWidget);

      when(tagRepository.getTags()).thenAnswer((_) async => alphaTags());
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Exception: db down'), findsNothing);
    });

    testWidgets('a profile reload swaps the data and prunes the selection', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      addTearDown(() {
        tester.view.physicalSize = const Size(800, 600);
      });
      final tagRepository = MockTagRepository();
      final directoryRepository = MockDirectoryRepository();
      final mediaRepository = MockMediaRepository();
      final favoritesRepository = MockFavoritesRepository();
      final mediaDataSource = MockIsarMediaDataSource();
      stubLibrary(
        tagRepository: tagRepository,
        directoryRepository: directoryRepository,
        favoritesRepository: favoritesRepository,
        mediaDataSource: mediaDataSource,
        tags: alphaTags(),
        media: sixModels(),
      );
      final vm = reloadViewModel(
        tagRepository: tagRepository,
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: favoritesRepository,
        mediaDataSource: mediaDataSource,
      );
      final c = reloadContainer(vm);
      addTearDown(c.dispose);

      await pumpReloaded(tester, c);
      vm.setTagSelected('tag-1', true);
      await tester.pump();
      expect(find.byType(MediaGridItem), findsNWidgets(6));

      // The other profile owns nothing in common: new tag, new media.
      stubLibrary(
        tagRepository: tagRepository,
        directoryRepository: directoryRepository,
        favoritesRepository: favoritesRepository,
        mediaDataSource: mediaDataSource,
        tags: [
          TagEntity(
            id: 'tag-9',
            name: 'Gamma',
            color: 0xFF4CAF50,
            createdAt: DateTime(2024, 1, 1),
          ),
        ],
        media: [reloadModel('media-9', tagIds: const ['tag-9'])],
      );
      await vm.loadTags();
      await tester.pump();
      await tester.pump();

      final loaded = c.read(tagsViewModelProvider) as TagsLoaded;
      expect(loaded.selectedTagIds, isEmpty);
      expect(find.text('Gamma • 1 item'), findsOneWidget);
      expect(find.text('Alpha • 6 items'), findsNothing);
      expect(find.text('Select tags to view their media'), findsOneWidget);
      await flushReloadTimers(tester);
    });
  });
}
