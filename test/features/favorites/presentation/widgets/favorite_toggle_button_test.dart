import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_entity.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_item_type.dart';
import 'package:media_fast_view/features/favorites/domain/repositories/favorites_repository.dart';
import 'package:media_fast_view/features/favorites/domain/use_cases/favorite_media_use_case.dart';
import 'package:media_fast_view/features/favorites/presentation/view_models/favorites_view_model.dart';
import 'package:media_fast_view/features/favorites/presentation/widgets/favorite_toggle_button.dart';
import 'package:media_fast_view/core/utils/batch_update_result.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_media_counts.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/media_library/domain/use_cases/get_media_use_case.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';

MediaEntity _media(String id) => MediaEntity(
  id: id,
  path: '/$id.jpg',
  name: '$id.jpg',
  type: MediaType.image,
  size: 1,
  lastModified: DateTime(2025),
  tagIds: const <String>[],
  directoryId: 'dir',
);

class _Favorites implements FavoritesRepository {
  final Map<String, FavoriteEntity> values = <String, FavoriteEntity>{};
  bool failAdd = false;

  void seedMedia(Iterable<String> ids) {
    for (final id in ids) {
      values[id] = FavoriteEntity(
        itemId: id,
        itemType: FavoriteItemType.media,
        addedAt: DateTime(2025),
      );
    }
  }

  @override
  Future<List<String>> getFavoriteMediaIds() async => values.values
      .where((favorite) => favorite.itemType == FavoriteItemType.media)
      .map((favorite) => favorite.itemId)
      .toList();

  @override
  Future<List<String>> getFavoriteDirectoryIds() async => values.values
      .where((favorite) => favorite.itemType == FavoriteItemType.directory)
      .map((favorite) => favorite.itemId)
      .toList();

  @override
  Future<List<FavoriteEntity>> getFavorites() async => values.values.toList();

  @override
  Future<bool> isFavorite(
    String itemId, {
    FavoriteItemType type = FavoriteItemType.media,
  }) async => values[itemId]?.itemType == type;

  @override
  Future<void> addFavorite(String mediaId) => addFavorites(<FavoriteEntity>[
    FavoriteEntity(
      itemId: mediaId,
      itemType: FavoriteItemType.media,
      addedAt: DateTime(2025),
    ),
  ]);

  @override
  Future<void> addFavorites(List<FavoriteEntity> favorites) async {
    if (failAdd) throw StateError('write failed');
    for (final favorite in favorites) {
      values[favorite.itemId] = favorite;
    }
  }

  @override
  Future<void> removeFavorite(String itemId) async => values.remove(itemId);

  @override
  Future<void> removeFavorites(List<String> itemIds) async {
    for (final id in itemIds) {
      values.remove(id);
    }
  }
}

class _Media implements MediaRepository {
  final List<MediaEntity> cache = <MediaEntity>[];

  @override
  Future<List<MediaEntity>> getAllMedia() async => List.of(cache);

  @override
  Future<MediaEntity?> getMediaById(String id) async =>
      cache.where((media) => media.id == id).firstOrNull;

  @override
  Future<void> upsertMedia(List<MediaEntity> media) async =>
      cache.addAll(media);

  @override
  Future<List<MediaEntity>> getMediaForDirectoryPath(
    String directoryPath, {
    String? bookmarkData,
  }) => throw UnimplementedError();
  @override
  Future<List<MediaEntity>> getMediaForDirectory(String directoryId) =>
      throw UnimplementedError();
  @override
  Future<Map<String, DirectoryMediaCounts>> getDirectoryMediaCounts() =>
      throw UnimplementedError();
  @override
  Future<List<MediaEntity>> filterMediaByTagsForDirectory(
    List<String> tagIds,
    String directoryPath, {
    String? bookmarkData,
  }) => throw UnimplementedError();
  @override
  Future<List<MediaEntity>> filterMediaByTags(List<String> tagIds) =>
      throw UnimplementedError();
  @override
  Future<void> updateMediaTags(String mediaId, List<String> tagIds) =>
      throw UnimplementedError();
  @override
  Future<BatchUpdateResult> updateMediaTagsBatch(
    Map<String, List<String>> mediaTags,
  ) => throw UnimplementedError();
  @override
  Future<void> removeMediaForDirectory(String directoryId) =>
      throw UnimplementedError();
  @override
  Future<void> removeMediaNotInDirectories(List<String> directoryIds) =>
      throw UnimplementedError();
  @override
  Future<int> pruneMissingMedia() => throw UnimplementedError();
  @override
  Future<int> rescanLibrary({void Function(int done, int total)? onProgress}) =>
      throw UnimplementedError();
  @override
  Future<void> clearAllMedia() => throw UnimplementedError();
}

class _CountingButton extends ConsumerWidget {
  const _CountingButton({required this.media, required this.onBuild});

  final MediaEntity media;
  final VoidCallback onBuild;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Mirrors FavoriteToggleButton's own watches so this counter rebuilds
    // exactly when the button rebuilds: on its membership flip or its own
    // busy flip, never on another item's change or a silent background
    // refresh that leaves both untouched.
    ref.watch(isMediaFavoriteProvider(media.id));
    ref.watch(isFavoriteBusyProvider(media.id));
    onBuild();
    return FavoriteToggleButton(media: media);
  }
}

void main() {
  testWidgets('shows persisted membership and reports successful outcome', (
    tester,
  ) async {
    final favorites = _Favorites();
    final media = _Media()..cache.addAll(<MediaEntity>[_media('a')]);
    final callbacks = <bool>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          favoritesRepositoryProvider.overrideWith(
            (ref) => FavoritesRepositoryNotifier(favorites),
          ),
          favoriteMediaUseCaseProvider.overrideWithValue(
            FavoriteMediaUseCase(media, GetMediaUseCase(media)),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: FavoriteToggleButton(
              media: _media('a'),
              onToggle: callbacks.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);

    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    expect(favorites.values.containsKey('a'), isTrue);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(callbacks, <bool>[true]);
  });

  testWidgets('another item membership change does not rebuild this selector', (
    tester,
  ) async {
    final favorites = _Favorites()..seedMedia(<String>['a']);
    final media = _Media()
      ..cache.addAll(<MediaEntity>[_media('a'), _media('b')]);
    var aBuilds = 0;
    var bBuilds = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          favoritesRepositoryProvider.overrideWith(
            (ref) => FavoritesRepositoryNotifier(favorites),
          ),
          favoriteMediaUseCaseProvider.overrideWithValue(
            FavoriteMediaUseCase(media, GetMediaUseCase(media)),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: <Widget>[
                _CountingButton(
                  media: _media('a'),
                  onBuild: () => aBuilds++,
                ),
                _CountingButton(
                  media: _media('b'),
                  onBuild: () => bBuilds++,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Populated loaded state: 'a' is a favorite, 'b' is not.
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    final aBefore = aBuilds;
    final bBefore = bBuilds;
    await tester.tap(find.byType(IconButton).last);
    await tester.pumpAndSettle();
    expect(favorites.values.containsKey('b'), isTrue);
    // The background refresh is silent (content already visible), so the
    // unaffected item's selector never rebuilds while the toggled one does.
    expect(aBuilds, aBefore);
    expect(bBuilds, greaterThan(bBefore));
    expect(find.byIcon(Icons.favorite), findsNWidgets(2));
  });

  testWidgets('idle button does not rebuild during silent background refresh', (
    tester,
  ) async {
    final favorites = _Favorites()..seedMedia(<String>['a']);
    final media = _Media()
      ..cache.addAll(<MediaEntity>[_media('a'), _media('b')]);
    var aBuilds = 0;
    var bBuilds = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          favoritesRepositoryProvider.overrideWith(
            (ref) => FavoritesRepositoryNotifier(favorites),
          ),
          favoriteMediaUseCaseProvider.overrideWithValue(
            FavoriteMediaUseCase(media, GetMediaUseCase(media)),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: <Widget>[
                _CountingButton(
                  media: _media('a'),
                  onBuild: () => aBuilds++,
                ),
                _CountingButton(
                  media: _media('b'),
                  onBuild: () => bBuilds++,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    final aBefore = aBuilds;
    final bBefore = bBuilds;

    // Silent background refresh: content already visible, so no loading
    // flash and neither item's membership nor busy state flips.
    final element = tester.element(find.byType(Scaffold));
    final container = ProviderScope.containerOf(element);
    await container
        .read(favoritesViewModelProvider.notifier)
        .loadFavorites();
    await tester.pumpAndSettle();

    expect(aBuilds, aBefore);
    expect(bBuilds, bBefore);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
  });

  testWidgets('failed persistence does not report a successful inversion', (
    tester,
  ) async {
    final favorites = _Favorites()..failAdd = true;
    final media = _Media()..cache.add(_media('a'));
    final callbacks = <bool>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          favoritesRepositoryProvider.overrideWith(
            (ref) => FavoritesRepositoryNotifier(favorites),
          ),
          favoriteMediaUseCaseProvider.overrideWithValue(
            FavoriteMediaUseCase(media, GetMediaUseCase(media)),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: FavoriteToggleButton(
              media: _media('a'),
              onToggle: callbacks.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    expect(favorites.values, isEmpty);
    expect(callbacks, isEmpty);
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
  });
}
