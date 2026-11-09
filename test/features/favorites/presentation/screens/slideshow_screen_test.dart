import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_entity.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_item_type.dart';
import 'package:media_fast_view/features/favorites/domain/repositories/favorites_repository.dart';
import 'package:media_fast_view/features/favorites/domain/use_cases/favorite_media_use_case.dart';
import 'package:media_fast_view/features/favorites/presentation/screens/slideshow_screen.dart';
import 'package:media_fast_view/features/favorites/presentation/view_models/slideshow_view_model.dart';
import 'package:media_fast_view/features/favorites/presentation/widgets/slideshow_overlay.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_media_counts.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/media_library/domain/use_cases/get_media_use_case.dart';
import 'package:media_fast_view/features/tagging/domain/entities/tag_entity.dart';
import 'package:media_fast_view/features/tagging/domain/repositories/tag_repository.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';
import 'package:media_fast_view/features/settings/domain/entities/playback_settings.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';
import 'package:media_fast_view/shared/utils/tag_lookup.dart';
import 'package:media_fast_view/shared/utils/tag_mutation_service.dart';
import '../view_models/slideshow_view_model_test.mocks.dart';
import 'package:media_fast_view/core/utils/batch_update_result.dart';

/// 1x1 transparent PNG.
const List<int> _kPngBytes = <int>[
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1,
  0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 10, 73, 68, 65, 84,
  120, 156, 99, 0, 1, 0, 0, 5, 0, 1, 13, 10, 45, 180, 0, 0, 0, 0, 73, 69,
  78, 68, 174, 66, 96, 130,
];

MediaEntity _still(String id, String path) => MediaEntity(
  id: id,
  path: path,
  name: '$id.png',
  type: MediaType.image,
  size: 10,
  lastModified: DateTime(2025),
  tagIds: const <String>[],
  directoryId: 'dir',
);

class _EmptyTags implements TagRepository {
  @override
  Future<List<TagEntity>> getTags() async => const <TagEntity>[];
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

class _EmptyFavorites implements FavoritesRepository {
  @override
  Future<List<FavoriteEntity>> getFavorites() async => const [];
  @override
  Future<List<String>> getFavoriteMediaIds() async => const [];
  @override
  Future<List<String>> getFavoriteDirectoryIds() async => const [];
  @override
  Future<void> addFavorite(String mediaId) async {}
  @override
  Future<void> addFavorites(List<FavoriteEntity> favorites) async {}
  @override
  Future<void> removeFavorite(String itemId) async {}
  @override
  Future<void> removeFavorites(List<String> itemIds) async {}
  @override
  Future<bool> isFavorite(
    String itemId, {
    FavoriteItemType type = FavoriteItemType.media,
  }) async => false;
}

class _ThrowingMedia implements MediaRepository {
  @override
  Future<List<MediaEntity>> getAllMedia() async => throw UnimplementedError();
  @override
  Future<MediaEntity?> getMediaById(String id) =>
      throw UnimplementedError();
  @override
  Future<void> upsertMedia(List<MediaEntity> media) async =>
      throw UnimplementedError();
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
  Future<void> clearAllMedia() async => throw UnimplementedError();
}

void main() {
  late Directory tempDir;
  late MediaEntity first;
  late MediaEntity second;
  late List<MediaEntity> items;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('slideshow_screen_test');
    final firstFile = File('${tempDir.path}/a.png')
      ..writeAsBytesSync(_kPngBytes);
    final secondFile = File('${tempDir.path}/b.png')
      ..writeAsBytesSync(_kPngBytes);
    first = _still('a', firstFile.path);
    second = _still('b', secondFile.path);
    items = <MediaEntity>[first, second];
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<void> pumpScreen(WidgetTester tester) {
    final mediaRepo = _ThrowingMedia();
    return tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          tagLookupProvider.overrideWithValue(TagLookup(_EmptyTags())),
          tagMutationServiceProvider.overrideWithValue(
            MockTagMutationService(),
          ),
          videoPlaybackSettingsProvider.overrideWithValue(
            const PlaybackSettings.initial(),
          ),
          slideshowControlsHideDelayProvider.overrideWithValue(
            const Duration(minutes: 10),
          ),
          favoritesRepositoryProvider.overrideWith(
            (ref) => FavoritesRepositoryNotifier(_EmptyFavorites()),
          ),
          favoriteMediaUseCaseProvider.overrideWithValue(
            FavoriteMediaUseCase(mediaRepo, GetMediaUseCase(mediaRepo)),
          ),
        ],
        child: MaterialApp(
          home: SlideshowScreen(mediaList: items),
        ),
      ),
    );
  }

  SlideshowViewModel viewModelOf(WidgetTester tester) {
    final element = tester.element(find.byType(SlideshowScreen));
    final container = ProviderScope.containerOf(element);
    return container.read(slideshowViewModelProvider(items).notifier);
  }

  testWidgets('progress ticks leave still image and overlay shell untouched',
      (tester) async {
    await pumpScreen(tester);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(Image), findsOneWidget);

    // Start playback through the production view model, then settle the
    // structural rebuild it causes before capturing the baseline.
    viewModelOf(tester).resumeSlideshow();
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final imageBefore = tester.widget<Image>(find.byType(Image));
    final overlayBefore =
        tester.widget<SlideshowOverlay>(find.byType(SlideshowOverlay));

    // Let progress ticks flow.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // Ticks advanced playback state.
    final state = viewModelOf(tester).state;
    expect(state, isA<SlideshowPlaying>());
    expect((state as SlideshowPlaying).progress, greaterThan(0.0));

    // ...but neither the still image nor the overlay shell rebuilt.
    final imageAfter = tester.widget<Image>(find.byType(Image));
    final overlayAfter =
        tester.widget<SlideshowOverlay>(find.byType(SlideshowOverlay));
    expect(identical(imageAfter, imageBefore), isTrue);
    expect(identical(overlayAfter, overlayBefore), isTrue);
  });

  testWidgets('navigation swaps the still image structurally', (tester) async {
    await pumpScreen(tester);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    viewModelOf(tester).startSlideshow();
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final imageBefore = tester.widget<Image>(find.byType(Image));

    viewModelOf(tester).nextItem();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // Structural change propagated: a different image is displayed.
    final imageAfter = tester.widget<Image>(find.byType(Image));
    expect(identical(imageAfter, imageBefore), isFalse);
    // The revision-sensitive cache key carries the file path.
    expect('${imageAfter.key}', contains('b.png'));
    expect(find.text('2 / 2'), findsOneWidget);
  });





  // NOTE: the grey-placeholder error path (Image.file errorBuilder) is not
  // covered here: in flutter_test image load failures never reach
  // errorBuilder — neither under fake async nor tester.runAsync (verified
  // with a bare Image.file probe). The renderer itself is pre-existing code
  // preserved unchanged by this track.
}