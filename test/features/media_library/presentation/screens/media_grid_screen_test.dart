import 'dart:io';

import 'package:flutter/material.dart' hide MediaQuery;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/constants/ui_constants.dart';
import 'package:media_fast_view/core/utils/batch_update_result.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_entity.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_item_type.dart';
import 'package:media_fast_view/features/favorites/domain/repositories/favorites_repository.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_media_counts.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_query.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/paged_media_repository.dart';
import 'package:media_fast_view/features/media_library/domain/use_cases/get_media_use_case.dart';
import 'package:media_fast_view/features/media_library/domain/use_cases/update_directory_access_use_case.dart';
import 'package:media_fast_view/features/media_library/presentation/models/directory_navigation_target.dart';
import 'package:media_fast_view/features/media_library/presentation/screens/media_grid_screen.dart';
import 'package:media_fast_view/features/media_library/presentation/view_models/media_grid_view_model.dart';
import 'package:media_fast_view/features/media_library/presentation/widgets/media_grid_item.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';
import 'package:mockito/mockito.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../view_models/media_view_model_test.mocks.dart';

class _ScreenMediaRepository implements MediaRepository, PagedMediaRepository {
  _ScreenMediaRepository(this.items);

  final List<MediaEntity> items;

  /// Global ordering before slicing, mirroring the production paged path, so
  /// the screen test exercises the real bounded resident window instead of
  /// the legacy retain-everything mode.
  List<MediaEntity> _scope(MediaQuery query) {
    Iterable<MediaEntity> scoped = items;
    final target = query.targetDirectoryPath;
    if (target != null && target.isNotEmpty) {
      scoped = scoped.where((m) => p.equals(p.dirname(m.path), target));
    } else if (query.directoryIds.isNotEmpty) {
      scoped = scoped.where((m) => query.directoryIds.contains(m.directoryId));
    }
    final sorted = scoped.toList();
    sorted.sort((a, b) {
      final result = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      if (result != 0) {
        return query.ascending ? result : -result;
      }
      return a.id.compareTo(b.id);
    });
    return sorted;
  }

  @override
  Future<MediaPage> queryMediaPage(MediaQuery query) async {
    final ordered = _scope(query);
    final size = query.pageSize.clamp(1, MediaQuery.maxPageSize);
    final start = query.pageIndex * size;
    final pageItems = start >= ordered.length
        ? const <MediaEntity>[]
        : ordered.sublist(start, (start + size).clamp(0, ordered.length));
    return MediaPage(
      items: List<MediaEntity>.unmodifiable(pageItems),
      totalCount: ordered.length,
      pageIndex: query.pageIndex,
      pageSize: size,
      generation: 0,
    );
  }

  @override
  Future<int> countMedia(MediaQuery query) async => _scope(query).length;

  @override
  Future<List<MediaEntity>> resolveMediaByIds(List<String> ids) async {
    if (ids.length > PagedMediaRepository.maxResolvedIds) {
      throw ArgumentError('bounded to ${PagedMediaRepository.maxResolvedIds}');
    }
    final byId = {for (final m in items) m.id: m};
    return <MediaEntity>[
      for (final id in ids.toSet())
        if (byId.containsKey(id)) byId[id]!,
    ];
  }

  @override
  Future<List<MediaEntity>> getMediaForDirectoryPath(
    String directoryPath, {
    String? bookmarkData,
  }) async {
    return items.where((m) => m.directoryId == '/dir1').toList();
  }

  @override
  Future<List<MediaEntity>> getMediaForDirectory(String directoryId) async {
    return items.where((m) => m.directoryId == directoryId).toList();
  }

  @override
  Future<List<MediaEntity>> getAllMedia() async =>
      List<MediaEntity>.from(items);

  @override
  Future<Map<String, DirectoryMediaCounts>> getDirectoryMediaCounts() async =>
      const <String, DirectoryMediaCounts>{};

  @override
  Future<MediaEntity?> getMediaById(String id) async {
    try {
      return items.firstWhere((m) => m.id == id);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<MediaEntity>> filterMediaByTags(List<String> tagIds) async {
    if (tagIds.isEmpty) {
      return List<MediaEntity>.from(items);
    }
    return items.where((m) => m.tagIds.any(tagIds.contains)).toList();
  }

  @override
  Future<List<MediaEntity>> filterMediaByTagsForDirectory(
    List<String> tagIds,
    String directoryPath, {
    String? bookmarkData,
  }) async {
    final scoped = await getMediaForDirectoryPath(directoryPath);
    if (tagIds.isEmpty) {
      return scoped;
    }
    return scoped.where((m) => m.tagIds.any(tagIds.contains)).toList();
  }

  @override
  Future<void> updateMediaTags(String mediaId, List<String> tagIds) async {}

  @override
  Future<BatchUpdateResult> updateMediaTagsBatch(
    Map<String, List<String>> mediaTags,
  ) async => BatchUpdateResult(
    successfulIds: mediaTags.keys.toList(),
    failureReasons: const {},
  );

  @override
  Future<void> removeMediaForDirectory(String directoryId) async {}

  @override
  Future<void> removeMediaNotInDirectories(List<String> ids) async {}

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

MediaEntity _item(String id, String name) {
  return MediaEntity(
    id: id,
    path: '/dir1/$name',
    name: name,
    type: MediaType.image,
    size: 10,
    lastModified: DateTime(2024, 1, 1),
    tagIds: const [],
    directoryId: '/dir1',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Duration previousVisibilityUpdateInterval;

  setUp(() {
    previousVisibilityUpdateInterval =
        VisibilityDetectorController.instance.updateInterval;
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  tearDown(() {
    VisibilityDetectorController.instance.updateInterval =
        previousVisibilityUpdateInterval;
  });

  Future<ProviderContainer> pumpScreen(
    WidgetTester tester, {
    List<MediaEntity>? items,
    String? initialMediaId,
  }) async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    final mediaCache = MockIsarMediaDataSource();
    when(mediaCache.getMedia()).thenAnswer((_) async => []);
    when(mediaCache.getMediaForDirectory(any)).thenAnswer((_) async => []);
    when(mediaCache.removeMediaForDirectory(any)).thenAnswer((_) async {});
    when(mediaCache.upsertMedia(any)).thenAnswer((_) async {});
    final repo = _ScreenMediaRepository(
      items ?? [_item('a', 'a.jpg'), _item('b', 'b.jpg')],
    );
    final favs = _ScreenFavoritesRepository();
    final dirRepo = MockDirectoryRepository();
    when(
      dirRepo.updateDirectoryMetadata(
        any,
        path: anyNamed('path'),
        name: anyNamed('name'),
        bookmarkData: anyNamed('bookmarkData'),
      ),
    ).thenAnswer((_) async {});
    final updateUseCase = UpdateDirectoryAccessUseCase(dirRepo);
    final getMedia = GetMediaUseCase(repo);

    final container = ProviderContainer(
      overrides: [
        activeProfileIdProvider.overrideWith(
          () => ActiveProfileIdNotifier('test-profile'),
        ),
        favoritesRepositoryProvider.overrideWith(
          (ref) => FavoritesRepositoryNotifier(favs),
        ),
        mediaRepositoryProvider.overrideWith(
          (ref) => MediaRepositoryNotifier(repo),
        ),
        mediaViewModelProvider.overrideWithProvider((params) {
          return StateNotifierProvider.autoDispose<MediaViewModel, MediaState>(
            (ref) => MediaViewModel(
              ref,
              params,
              getMediaUseCase: getMedia,
              mediaDataSource: mediaCache,
              updateDirectoryAccessUseCase: updateUseCase,
            ),
          );
        }),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: MediaGridScreen(
            directoryPath: '/dir1',
            directoryName: 'dir1',
            initialMediaId: initialMediaId,
          ),
        ),
      ),
    );
    return container;
  }

  testWidgets('grid renders bounded window and scrolls', (tester) async {
    // 350 rows: more than the 100/page x 3-resident window, so the
    // residence bound below actually engages instead of passing vacuously.
    final items = <MediaEntity>[
      for (var i = 0; i < 350; i++) _item('m-$i', 'm-$i.jpg'),
    ];
    const residentBound =
        MediaViewModel.gridPageSize * MediaViewModel.maxResidentPages;
    final container = await pumpScreen(tester, items: items);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(GridView), findsOneWidget);
    expect(find.byType(MediaGridItem), findsWidgets);

    const params = MediaViewModelParams(
      directoryPath: '/dir1',
      directoryName: 'dir1',
    );
    final viewModel = container.read(mediaViewModelProvider(params).notifier);
    // The whole result is known while residence stays bounded.
    expect(viewModel.totalCount, 350);
    expect(viewModel.residentCount, lessThanOrEqualTo(residentBound));
    final MediaState state = container.read(mediaViewModelProvider(params));
    expect(state, isA<MediaLoaded>());
    expect((state as MediaLoaded).totalCount, 350);

    // Scrolling near the edge asks for more without crashing; the single
    // scroll controller stays attached and residence stays bounded.
    await tester.drag(find.byType(GridView), const Offset(0, -2000));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(GridView), findsOneWidget);
    expect(viewModel.residentCount, lessThanOrEqualTo(residentBound));
    final MediaState rescrolled = container.read(
      mediaViewModelProvider(params),
    );
    expect(rescrolled, isA<MediaLoaded>());
    expect((rescrolled as MediaLoaded).totalCount, 350);
  });

  testWidgets('initial reveal highlights without loading every entity', (
    tester,
  ) async {
    final items = <MediaEntity>[
      for (var i = 0; i < 20; i++) _item('r-$i', 'r-$i.jpg'),
    ];
    const params = MediaViewModelParams(
      directoryPath: '/dir1',
      directoryName: 'dir1',
    );
    final container = await pumpScreen(
      tester,
      items: items,
      initialMediaId: 'r-19',
    );
    // Reveal is one-shot after layout; the highlight appears then fades.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(GridView), findsOneWidget);
    // The reveal target is called out on exactly one tile ...
    expect(
      find.byWidgetPredicate(
        (widget) => widget is MediaGridItem && widget.isHighlighted,
      ),
      findsOneWidget,
    );
    // ... while residence stays bounded to the first page, not every entity.
    final viewModel = container.read(mediaViewModelProvider(params).notifier);
    expect(viewModel.totalCount, 20);
    expect(
      viewModel.residentCount,
      lessThanOrEqualTo(
        MediaViewModel.gridPageSize * MediaViewModel.maxResidentPages,
      ),
    );
    // The target resolves inside the resident window.
    expect(await viewModel.ensureMediaVisible('r-19'), isNotNull);
  });

  testWidgets('text preview truncates on rune boundaries, not UTF-16 units', (
    tester,
  ) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('media-grid-item-surrogate-'),
    ))!;
    addTearDown(() async {
      await tester.runAsync(() => directory.delete(recursive: true));
    });
    // The 200-char cut straddles an astral character (a UTF-16 surrogate
    // pair): truncating by code units would split the pair and render a
    // replacement character.
    const astral = '\u{1D11E}';
    final content =
        '${'a' * (UiContent.textPreviewMaxLength - 1)}$astral${'b' * 50}';
    final file = File('${directory.path}/notes.txt');
    await tester.runAsync(() => file.writeAsString(content));
    final stat = (await tester.runAsync(() => file.stat()))!;
    final media = MediaEntity(
      id: 'text-surrogate',
      path: file.path,
      name: 'notes.txt',
      type: MediaType.text,
      size: stat.size,
      lastModified: stat.modified,
      tagIds: const <String>[],
      directoryId: 'directory',
    );

    await tester.runAsync(
      () => tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 200,
                height: 250,
                child: MediaGridItem(
                  media: media,
                  onTap: () {},
                  onSelectionToggle: () {},
                  isSelected: false,
                  isSelectionMode: false,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 2)),
    );
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('${'a' * 199}$astral...'), findsOneWidget);
    expect(find.textContaining('�'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('membership change rebuilds only changed tile and toolbar', (
    tester,
  ) async {
    final items = <MediaEntity>[
      _item('a', 'a.jpg'),
      _item('b', 'b.jpg'),
      _item('c', 'c.jpg'),
      _item('d', 'd.jpg'),
    ];
    final container = await pumpScreen(tester, items: items);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(GridView), findsOneWidget);
    const params = MediaViewModelParams(
      directoryPath: '/dir1',
      directoryName: 'dir1',
    );

    // Establish selection mode before measuring another membership change.
    container
        .read(mediaViewModelProvider(params).notifier)
        .toggleMediaSelection('a');
    await tester.pump();
    expect(find.text('1 selected'), findsOneWidget);

    MediaGridItem tileWidget(String id) => tester.widget<MediaGridItem>(
      find.byWidgetPredicate(
        (widget) => widget is MediaGridItem && widget.media.id == id,
      ),
    );
    Element tileElement(String id) => tester.element(
      find.byWidgetPredicate(
        (widget) => widget is MediaGridItem && widget.media.id == id,
      ),
    );

    final aWidgetBefore = tileWidget('a');
    final bWidgetBefore = tileWidget('b');
    final cWidgetBefore = tileWidget('c');
    final dWidgetBefore = tileWidget('d');
    final aElementBefore = tileElement('a');
    final bElementBefore = tileElement('b');
    final cElementBefore = tileElement('c');
    final dElementBefore = tileElement('d');
    final tileKeys = <String, GlobalKey>{};
    for (final id in <String>['a', 'b', 'c', 'd']) {
      tileElement(id).visitAncestorElements((element) {
        if (element.widget.runtimeType.toString() == '_MediaGridTile') {
          tileKeys[id] = element.widget.key! as GlobalKey;
          return false;
        }
        return true;
      });
    }
    expect(tileKeys.keys, containsAll(<String>['a', 'b', 'c', 'd']));
    final gridWidgetBefore = tester.widget<GridView>(find.byType(GridView));
    final gridElementBefore = tester.element(find.byType(GridView));
    final mediaBefore = container.read(mediaGridItemsProvider(params));
    expect(find.byIcon(Icons.check), findsOneWidget);

    // Per-tile select emissions: provider-call evidence combined below with
    // widget/element identity and visible affordances (no single signal alone).
    var bEmissions = 0;
    var cEmissions = 0;
    final subB = container.listen<bool>(
      selectedMediaIdsProvider(params).select((ids) => ids.contains('b')),
      (_, _) => bEmissions++,
    );
    final subC = container.listen<bool>(
      selectedMediaIdsProvider(params).select((ids) => ids.contains('c')),
      (_, _) => cEmissions++,
    );
    addTearDown(subB.close);
    addTearDown(subC.close);

    // Instrument Flutter's real dirty-element callback so tile and toolbar
    // rebuild counts are observed at the production ConsumerWidget elements.
    final tileBuilds = <String, int>{};
    var toolbarBuilds = 0;
    final previousRebuildCallback = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, _) {
      for (final entry in tileKeys.entries) {
        if (identical(element.widget.key, entry.value)) {
          tileBuilds.update(entry.key, (count) => count + 1, ifAbsent: () => 1);
        }
      }
      if (element.widget.runtimeType.toString() == '_MediaSelectionAppBar') {
        toolbarBuilds++;
      }
    };

    // Toggle one more tile: changed tile + toolbar count update.
    try {
      container
          .read(mediaViewModelProvider(params).notifier)
          .toggleMediaSelection('b');
      await tester.pump();
    } finally {
      debugOnRebuildDirtyWidget = previousRebuildCallback;
    }

    // Toolbar reflects the new count (selection boundary rebuilt).
    expect(find.text('2 selected'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsNWidgets(2));
    expect(tileBuilds, <String, int>{'b': 1});
    expect(toolbarBuilds, 1);
    expect(bEmissions, 1);
    expect(cEmissions, 0);

    // Changed tile rebuilt in place (new widget, same element, flipped flag).
    final bWidgetAfter = tileWidget('b');
    expect(bWidgetAfter.isSelected, isTrue);
    expect(identical(bWidgetBefore, bWidgetAfter), isFalse);
    expect(identical(bElementBefore, tileElement('b')), isTrue);

    // Previously selected tile stays selected without rebuilding.
    final aWidgetAfter = tileWidget('a');
    expect(aWidgetAfter.isSelected, isTrue);
    expect(identical(aWidgetBefore, aWidgetAfter), isTrue);
    expect(identical(aElementBefore, tileElement('a')), isTrue);

    // Untouched visible tiles do not rebuild or remount.
    expect(tileWidget('c').isSelected, isFalse);
    expect(tileWidget('d').isSelected, isFalse);
    expect(identical(cWidgetBefore, tileWidget('c')), isTrue);
    expect(identical(dWidgetBefore, tileWidget('d')), isTrue);
    expect(identical(cElementBefore, tileElement('c')), isTrue);
    expect(identical(dElementBefore, tileElement('d')), isTrue);

    // Grid parent stays quiet: same GridView widget and element, and the
    // resident list instance is reused across the selection-only emission.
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
      identical(mediaBefore, container.read(mediaGridItemsProvider(params))),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('entering and leaving selection mode updates all checkboxes', (
    tester,
  ) async {
    final items = <MediaEntity>[
      _item('a', 'a.jpg'),
      _item('b', 'b.jpg'),
      _item('c', 'c.jpg'),
    ];
    final container = await pumpScreen(tester, items: items);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    const params = MediaViewModelParams(
      directoryPath: '/dir1',
      directoryName: 'dir1',
    );

    MediaGridItem tileWidget(String id) => tester.widget<MediaGridItem>(
      find.byWidgetPredicate(
        (widget) => widget is MediaGridItem && widget.media.id == id,
      ),
    );

    // At rest there are no checkbox affordances.
    expect(find.byIcon(Icons.check), findsNothing);
    expect(find.byIcon(Icons.circle_outlined), findsNothing);
    for (final id in <String>['a', 'b', 'c']) {
      expect(tileWidget(id).isSelectionMode, isFalse);
      expect(tileWidget(id).isSelected, isFalse);
    }

    // Entering selection mode shows a checkbox on every tile.
    container
        .read(mediaViewModelProvider(params).notifier)
        .toggleMediaSelection('a');
    await tester.pump();
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(find.byIcon(Icons.circle_outlined), findsNWidgets(2));
    for (final id in <String>['a', 'b', 'c']) {
      expect(tileWidget(id).isSelectionMode, isTrue);
    }
    expect(tileWidget('a').isSelected, isTrue);

    // Leaving selection mode clears every checkbox affordance.
    container
        .read(mediaViewModelProvider(params).notifier)
        .clearMediaSelection();
    await tester.pump();
    expect(find.text('1 selected'), findsNothing);
    expect(find.byIcon(Icons.check), findsNothing);
    expect(find.byIcon(Icons.circle_outlined), findsNothing);
    for (final id in <String>['a', 'b', 'c']) {
      expect(tileWidget(id).isSelectionMode, isFalse);
      expect(tileWidget(id).isSelected, isFalse);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('viewer callbacks receive the latest resident window', (
    tester,
  ) async {
    final items = <MediaEntity>[
      for (var i = 0; i < 350; i++) _item('m-$i', 'm-$i.jpg'),
    ];
    final container = await pumpScreen(tester, items: items);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    const params = MediaViewModelParams(
      directoryPath: '/dir1',
      directoryName: 'dir1',
    );
    final viewModel = container.read(mediaViewModelProvider(params).notifier);
    expect(viewModel.totalCount, 350);
    const residentBound =
        MediaViewModel.gridPageSize * MediaViewModel.maxResidentPages;
    expect(viewModel.residentCount, lessThanOrEqualTo(residentBound));

    // The viewer resolves the whole result from the latest window, not a
    // stale cache: all 350 ids in global order.
    final whole = await viewModel.wholeResultForViewerResult();
    expect(whole.totalCount, 350);
    expect(whole.items, hasLength(350));
    expect(whole.items.first.id, 'm-0');
    expect(whole.items.map((item) => item.id).toSet(), <String>{
      for (var i = 0; i < 350; i++) 'm-$i',
    });
    expect(viewModel.residentCount, lessThanOrEqualTo(residentBound));
    expect(tester.takeException(), isNull);
  });

  group('siblingNavigationAfterDelete (F2 sibling-after-delete navigation)', () {
    List<DirectoryNavigationTarget> siblingsOf(List<String> ids) => [
      for (final id in ids) DirectoryNavigationTarget(path: '/$id', name: id),
    ];

    test(
      'first of three navigates to the next sibling and drops the deleted',
      () {
        final target = siblingNavigationAfterDelete(
          siblings: siblingsOf(['a', 'b', 'c']),
          currentIndex: 0,
        );
        expect(target, isNotNull);
        expect(target!.path, '/b');
        expect(target.name, 'b');
        expect(target.siblings.map((sibling) => sibling.path).toList(), [
          '/b',
          '/c',
        ]);
        expect(target.index, 0);
      },
    );

    test('middle navigates to the next sibling with a remapped index', () {
      final target = siblingNavigationAfterDelete(
        siblings: siblingsOf(['a', 'b', 'c', 'd']),
        currentIndex: 1,
      );
      expect(target, isNotNull);
      expect(target!.path, '/c');
      expect(target.siblings.map((sibling) => sibling.path).toList(), [
        '/a',
        '/c',
        '/d',
      ]);
      expect(target.index, 1);
    });

    test('last navigates to the previous sibling with a remapped index', () {
      final target = siblingNavigationAfterDelete(
        siblings: siblingsOf(['a', 'b', 'c']),
        currentIndex: 2,
      );
      expect(target, isNotNull);
      expect(target!.path, '/b');
      expect(target.siblings.map((sibling) => sibling.path).toList(), [
        '/a',
        '/b',
      ]);
      expect(target.index, 1);
    });

    test('two siblings from the first navigate to the survivor at index 0', () {
      final target = siblingNavigationAfterDelete(
        siblings: siblingsOf(['a', 'b']),
        currentIndex: 0,
      );
      expect(target, isNotNull);
      expect(target!.path, '/b');
      expect(target.siblings.map((sibling) => sibling.path).toList(), ['/b']);
      expect(target.index, 0);
    });

    test('two siblings from the last navigate to the survivor at index 0', () {
      final target = siblingNavigationAfterDelete(
        siblings: siblingsOf(['a', 'b']),
        currentIndex: 1,
      );
      expect(target, isNotNull);
      expect(target!.path, '/a');
      expect(target.siblings.map((sibling) => sibling.path).toList(), ['/a']);
      expect(target.index, 0);
    });

    test('single sibling returns null so the caller pops', () {
      expect(
        siblingNavigationAfterDelete(
          siblings: siblingsOf(['a']),
          currentIndex: 0,
        ),
        isNull,
      );
    });

    test('empty sibling list returns null so the caller pops', () {
      expect(
        siblingNavigationAfterDelete(
          siblings: const <DirectoryNavigationTarget>[],
          currentIndex: 0,
        ),
        isNull,
      );
    });

    test('out-of-range index returns null so the caller pops', () {
      final siblings = siblingsOf(['a', 'b', 'c']);
      expect(
        siblingNavigationAfterDelete(siblings: siblings, currentIndex: -1),
        isNull,
      );
      expect(
        siblingNavigationAfterDelete(siblings: siblings, currentIndex: 3),
        isNull,
      );
      expect(
        siblingNavigationAfterDelete(siblings: siblings, currentIndex: 99),
        isNull,
      );
    });

    test('bookmark data survives the sibling handoff', () {
      const siblings = [
        DirectoryNavigationTarget(path: '/a', name: 'a', bookmarkData: 'bm-a'),
        DirectoryNavigationTarget(path: '/b', name: 'b', bookmarkData: 'bm-b'),
      ];
      final target = siblingNavigationAfterDelete(
        siblings: siblings,
        currentIndex: 0,
      );
      expect(target, isNotNull);
      expect(target!.path, '/b');
      expect(target.bookmarkData, 'bm-b');
      expect(target.siblings, hasLength(1));
      expect(target.siblings.single.bookmarkData, 'bm-b');
    });

    test('siblingNavigationAfterDelete selects navigate vs pop targets', () {
      // The screen reads navigateToSiblingAfterDirectoryDeleteProvider and
      // only attempts the sibling navigation above when it is true; a null
      // helper result always falls back to pop. Driving
      // _deleteCurrentDirectory itself in a pump test is too entangled (it
      // awaits a confirm dialog, trashes files on real IO, and touches the
      // directory repository), so the branch is pinned here through the
      // helper outcomes that select each route: siblings available selects
      // navigate, a lone entry selects pop. (No provider round-trip
      // assertions: overriding a provider with a value and reading it back
      // cannot fail and proves nothing about the delete path.)
      // Preference on + siblings available -> helper yields a target (navigate).
      expect(
        siblingNavigationAfterDelete(
          siblings: siblingsOf(['a', 'b']),
          currentIndex: 0,
        ),
        isNotNull,
      );
      // Preference on but no other sibling -> null (pop despite the setting).
      expect(
        siblingNavigationAfterDelete(
          siblings: siblingsOf(['a']),
          currentIndex: 0,
        ),
        isNull,
      );
    });
  });

  testWidgets(
    'help button opened from the keyboard refocuses the grid on close',
    (tester) async {
      // Mirrors the directory-screen help-focus contract: the keyboard-opened
      // path must fail if routed around _showShortcutHelp (which explicitly
      // refocuses the grid node on close). Opening with tester.tap cannot
      // fail because focus never leaves the grid, so this test focuses the
      // help button first and activates it with Enter instead. Do NOT revert
      // this to a tap without keeping the focus-on-button precondition.
      FocusNode? capturedGridNode;
      FocusNode gridFocusNode() {
        if (capturedGridNode != null) return capturedGridNode!;
        final primary = FocusManager.instance.primaryFocus;
        expect(primary, isNotNull, reason: 'grid holds primary focus');
        capturedGridNode = primary!;
        return capturedGridNode!;
      }

      await pumpScreen(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(GridView), findsOneWidget);
      expect(gridFocusNode().hasFocus, isTrue);

      final helpFinder = find.widgetWithIcon(IconButton, Icons.help_outline);
      expect(helpFinder, findsOneWidget);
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
      // Primary (not subtree) focus: without _showShortcutHelp, primary
      // returns to the help button inside the grid subtree, so hasFocus
      // stays true and cannot discriminate.
      expect(gridFocusNode().hasPrimaryFocus, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
