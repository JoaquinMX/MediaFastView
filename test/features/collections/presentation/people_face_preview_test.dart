import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_grouping_service.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/people_face_preview.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/thumbnails/presentation/media_thumbnail.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_providers.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';

void main() {
  testWidgets(
    'full photo uses scoped current media, outlines the fitted face, and does not select the row',
    (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final catalog = _Catalog();
      final generations = StreamController<int>();
      generations.add(0);
      addTearDown(generations.close);
      var selected = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            libraryMediaCatalogProvider.overrideWithValue(catalog),
            activeProfileIdProvider.overrideWith(
              () => ActiveProfileIdNotifier('profile-1'),
            ),
            peopleFaceCatalogGenerationProvider.overrideWith(
              (ref) => generations.stream,
            ),
            thumbnailDiskCacheEnabledProvider.overrideWithValue(false),
            thumbnailProvider.overrideWith(
              (ref, request) async => throw StateError('No decoder in test'),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => CheckboxListTile(
                  value: selected,
                  onChanged: (value) => setState(() => selected = value!),
                  title: PeopleFacePreview(
                    profileId: 'profile-1',
                    rootDirectoryIds: const <String>['root-1'],
                    face: _face(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(catalog.lastProfileId, 'profile-1');
      expect(catalog.lastPaths, <String>['/profile-1/family-photo.jpg']);
      expect(catalog.lastRootDirectoryIds, <String>['root-1']);
      expect(find.byKey(const Key('view-full-photo-anchor-1')), findsOneWidget);
      expect(selected, isFalse);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const Key('view-full-photo-anchor-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('people-full-photo-dialog')), findsOneWidget);
      expect(find.text('family-photo.jpg'), findsOneWidget);
      expect(
        find.byKey(const Key('people-full-photo-face-outline')),
        findsOneWidget,
      );
      final photo = tester.widget<MediaThumbnail>(
        find.byKey(const Key('people-full-photo-image')),
      );
      expect(photo.fit, BoxFit.contain);
      expect(photo.bookmarkData, 'fresh-profile-bookmark');
      expect(selected, isFalse);
      expect(tester.takeException(), isNull);

      final fittedFace = faceBoundsRectForFit(
        face: _face(),
        viewportSize: const Size(200, 300),
        fit: BoxFit.contain,
      );
      expect(fittedFace, const Rect.fromLTWH(50, 105, 100, 45));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('people-full-photo-dialog')), findsNothing);
      expect(selected, isFalse);

      await tester.tap(find.byKey(const Key('view-full-photo-anchor-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('close-full-photo')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('people-full-photo-dialog')), findsNothing);
      expect(selected, isFalse);

      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      expect(selected, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'changed or profile-invisible faces expose no full-photo action',
    (tester) async {
      final catalog = _Catalog(revision: 'revision-2');
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            libraryMediaCatalogProvider.overrideWithValue(catalog),
            activeProfileIdProvider.overrideWith(
              () => ActiveProfileIdNotifier('profile-1'),
            ),
            peopleFaceCatalogGenerationProvider.overrideWith(
              (ref) => Stream<int>.value(0),
            ),
            thumbnailDiskCacheEnabledProvider.overrideWithValue(false),
            thumbnailProvider.overrideWith(
              (ref, request) async => throw StateError('No decoder in test'),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: PeopleFacePreview(
                profileId: 'profile-1',
                rootDirectoryIds: <String>['root-1'],
                face: PeopleGroupSuggestionFace(
                  anchorId: 'anchor-1',
                  assetId: 'asset-1',
                  mediaId: 'media-1',
                  path: '/profile-1/family-photo.jpg',
                  revision: 'revision-1',
                  sourceWidth: 1600,
                  sourceHeight: 900,
                  left: 0.25,
                  top: 0.1,
                  width: 0.5,
                  height: 0.4,
                  similarity: 1,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('File changed or unavailable'), findsOneWidget);
      expect(find.byKey(const Key('view-full-photo-anchor-1')), findsNothing);
      expect(catalog.lastProfileId, 'profile-1');
      expect(catalog.lastRootDirectoryIds, <String>['root-1']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('active-profile changes revoke an already open full photo', (
    tester,
  ) async {
    final catalog = _Catalog();
    final activeProfile = _SwitchableProfile();
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          libraryMediaCatalogProvider.overrideWithValue(catalog),
          activeProfileIdProvider.overrideWith(() => activeProfile),
          peopleFaceCatalogGenerationProvider.overrideWith(
            (ref) => Stream<int>.value(0),
          ),
          thumbnailDiskCacheEnabledProvider.overrideWithValue(false),
          thumbnailProvider.overrideWith(
            (ref, request) async => throw StateError('No decoder in test'),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: PeopleFacePreview(
              profileId: 'profile-1',
              rootDirectoryIds: <String>['root-1'],
              face: _testFace,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('view-full-photo-anchor-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('people-full-photo-image')), findsOneWidget);

    await activeProfile.switchTo('profile-2');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('people-full-photo-image')), findsNothing);
    expect(
      find.text('Photo is not available in the active profile.'),
      findsOneWidget,
    );
    expect(find.text('family-photo.jpg'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('catalog visibility changes recheck the open photo', (
    tester,
  ) async {
    final catalog = _Catalog();
    final generations = StreamController<int>();
    generations.add(0);
    addTearDown(generations.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          libraryMediaCatalogProvider.overrideWithValue(catalog),
          activeProfileIdProvider.overrideWith(
            () => ActiveProfileIdNotifier('profile-1'),
          ),
          peopleFaceCatalogGenerationProvider.overrideWith(
            (ref) => generations.stream,
          ),
          thumbnailDiskCacheEnabledProvider.overrideWithValue(false),
          thumbnailProvider.overrideWith(
            (ref, request) async => throw StateError('No decoder in test'),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: PeopleFacePreview(
              profileId: 'profile-1',
              rootDirectoryIds: <String>['root-1'],
              face: _testFace,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('view-full-photo-anchor-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('people-full-photo-image')), findsOneWidget);

    catalog.revokeVisibility();
    generations.add(1);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('people-full-photo-image')), findsNothing);
    expect(find.text('File changed or unavailable.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

const PeopleGroupSuggestionFace _testFace = PeopleGroupSuggestionFace(
  anchorId: 'anchor-1',
  assetId: 'asset-1',
  mediaId: 'media-1',
  path: '/profile-1/family-photo.jpg',
  revision: 'revision-1',
  sourceWidth: 1600,
  sourceHeight: 900,
  left: 0.25,
  top: 0.1,
  width: 0.5,
  height: 0.4,
  similarity: 1,
);

PeopleGroupSuggestionFace _face() => const PeopleGroupSuggestionFace(
  anchorId: 'anchor-1',
  assetId: 'asset-1',
  mediaId: 'media-1',
  path: '/profile-1/family-photo.jpg',
  revision: 'revision-1',
  sourceWidth: 1600,
  sourceHeight: 900,
  left: 0.25,
  top: 0.1,
  width: 0.5,
  height: 0.4,
  similarity: 1,
);

final class _Catalog extends Fake implements LibraryMediaCatalog {
  _Catalog({this.revision = 'revision-1'});

  final String revision;
  int _generation = 1;
  bool _visible = true;
  String? lastProfileId;
  List<String> lastPaths = const <String>[];
  List<String> lastRootDirectoryIds = const <String>[];

  @override
  int get generation => _generation;

  void revokeVisibility() {
    _visible = false;
    _generation++;
  }

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    lastProfileId = profileId;
    lastPaths = paths.toList(growable: false);
    lastRootDirectoryIds = List<String>.of(rootDirectoryIds);
    if (profileId != 'profile-1' ||
        !_visible ||
        !rootDirectoryIds.contains('root-1') ||
        !lastPaths.contains('/profile-1/family-photo.jpg')) {
      return const <String, LibraryCatalogAsset>{};
    }
    return <String, LibraryCatalogAsset>{
      '/profile-1/family-photo.jpg': LibraryCatalogAsset(
        mediaId: 'current-media-1',
        path: '/profile-1/family-photo.jpg',
        name: 'family-photo.jpg',
        revision: revision,
        type: MediaType.image,
        size: 100,
        lastModified: DateTime.utc(2026),
        directoryId: 'root-1',
        bookmarkData: 'fresh-profile-bookmark',
      ),
    };
  }
}

final class _SwitchableProfile extends ActiveProfileIdNotifier {
  _SwitchableProfile() : super('profile-1');

  @override
  Future<void> switchTo(String profileId) async {
    state = profileId;
  }
}
