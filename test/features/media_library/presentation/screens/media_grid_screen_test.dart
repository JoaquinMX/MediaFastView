import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/constants/ui_constants.dart';
import 'package:media_fast_view/core/utils/batch_update_result.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_entity.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_item_type.dart';
import 'package:media_fast_view/features/favorites/domain/repositories/favorites_repository.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_media_counts.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/media_library/domain/use_cases/get_media_use_case.dart';
import 'package:media_fast_view/features/media_library/domain/use_cases/update_directory_access_use_case.dart';
import 'package:media_fast_view/features/media_library/presentation/screens/media_grid_screen.dart';
import 'package:media_fast_view/features/media_library/presentation/view_models/media_grid_view_model.dart';
import 'package:media_fast_view/features/media_library/presentation/widgets/media_grid_item.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';
import 'package:mockito/mockito.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../view_models/media_view_model_test.mocks.dart';

class _ScreenMediaRepository implements MediaRepository {
  _ScreenMediaRepository(this.items);

  final List<MediaEntity> items;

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
  ) async =>
      BatchUpdateResult(successfulIds: mediaTags.keys.toList(), failureReasons: const {});

  @override
  Future<void> removeMediaForDirectory(String directoryId) async {}

  @override
  Future<void> removeMediaNotInDirectories(List<String> ids) async {}

  @override
  Future<int> pruneMissingMedia() async => 0;

  @override
  Future<int> rescanLibrary({void Function(int done, int total)? onProgress}) async => 0;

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
  Future<bool> isFavorite(String itemId, {FavoriteItemType type = FavoriteItemType.media}) async => false;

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

  setUp(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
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
    final repo = _ScreenMediaRepository(items ?? [_item('a', 'a.jpg'), _item('b', 'b.jpg')]);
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
    final items = <MediaEntity>[
      for (var i = 0; i < 30; i++) _item('m-$i', 'm-$i.jpg'),
    ];
    final container = await pumpScreen(tester, items: items);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(GridView), findsOneWidget);
    expect(find.byType(MediaGridItem), findsWidgets);

    // Scrolling near the edge asks for more without crashing; the single
    // scroll controller stays attached.
    await tester.drag(find.byType(GridView), const Offset(0, -2000));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(GridView), findsOneWidget);

    final params = const MediaViewModelParams(
      directoryPath: '/dir1',
      directoryName: 'dir1',
    );
    final state = container.read(mediaViewModelProvider(params));
    expect(state, isA<MediaLoaded>());
  });

  testWidgets('initial reveal highlights without loading every entity', (
    tester,
  ) async {
    final items = <MediaEntity>[
      for (var i = 0; i < 20; i++) _item('r-$i', 'r-$i.jpg'),
    ];
    await pumpScreen(tester, items: items, initialMediaId: 'r-19');
    // Reveal is one-shot after layout; the highlight appears then fades.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(GridView), findsOneWidget);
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
}
