import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_media_counts.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/presentation/models/directory_preview.dart';
import 'package:media_fast_view/features/media_library/presentation/providers/directory_preview_providers.dart';
import 'package:media_fast_view/features/media_library/presentation/widgets/directory_thumbnail.dart';
import 'package:media_fast_view/features/media_library/presentation/widgets/media_grid_item.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';
import 'package:visibility_detector/visibility_detector.dart';

MediaEntity _videoMedia() {
  return MediaEntity(
    id: 'hover-video',
    path: '/library/clip.mp4',
    name: 'clip.mp4',
    type: MediaType.video,
    size: 1,
    lastModified: DateTime(2025),
    tagIds: const <String>[],
    directoryId: 'directory',
  );
}

MediaEntity _nestedDirectory() {
  return MediaEntity(
    id: 'nested-directory',
    path: '/library/root/nested',
    name: 'nested',
    type: MediaType.directory,
    size: 0,
    lastModified: DateTime(2025),
    tagIds: const <String>[],
    directoryId: 'root',
  );
}

Widget _videoSubject() {
  return ProviderScope(
    overrides: <Override>[
      activeProfileIdProvider.overrideWith(
        () => ActiveProfileIdNotifier('profile-1'),
      ),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 200,
          height: 250,
          child: MediaGridItem(
            media: _videoMedia(),
            onTap: () {},
            onSelectionToggle: () {},
            isSelected: false,
            isSelectionMode: false,
          ),
        ),
      ),
    ),
  );
}

Widget _directorySubject(DirectoryPreviewCatalog catalog) {
  return ProviderScope(
    overrides: <Override>[
      directoryPreviewCatalogProvider.overrideWith((ref, query) => catalog),
      activeProfileIdProvider.overrideWith(
        () => ActiveProfileIdNotifier('profile-1'),
      ),
      showDirectoryTaggedMediaCountsProvider.overrideWithValue(false),
      directoryMediaCountsProvider.overrideWith(
        (ref) => const <String, DirectoryMediaCounts>{},
      ),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 200,
          height: 250,
          child: MediaGridItem(
            media: _nestedDirectory(),
            onTap: () {},
            onSelectionToggle: () {},
            isSelected: false,
            isSelectionMode: false,
          ),
        ),
      ),
    ),
  );
}

Future<void> _hoverCenter(WidgetTester tester, Type type) async {
  final mouse = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(
    mouse.addPointer(location: const Offset(0, 0)),
  );
  await tester.sendEventToBinding(
    mouse.hover(tester.getCenter(find.byType(type))),
  );
  await tester.pump();
}

void main() {
  setUp(() {
    final previousInterval =
        VisibilityDetectorController.instance.updateInterval;
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    addTearDown(
      () => VisibilityDetectorController.instance.updateInterval =
          previousInterval,
    );
  });

  testWidgets('releases hover video resources when unmounted', (tester) async {
    await tester.pumpWidget(_videoSubject());
    await tester.pumpAndSettle();

    await _hoverCenter(tester, MediaGridItem);
    await tester.pump(const Duration(milliseconds: 100));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(MediaGridItem), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('clears hover playback state when backgrounded', (tester) async {
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    await tester.pumpWidget(_videoSubject());
    await tester.pumpAndSettle();

    await _hoverCenter(tester, MediaGridItem);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byTooltip('Manage tags'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    expect(find.byTooltip('Manage tags'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancels an armed preview dwell when disposed', (tester) async {
    const catalog = DirectoryPreviewCatalog(
      previews: <DirectoryPreview>[
        DirectoryVideoPreview(
          sourcePath: '/library/root/nested/one.mp4',
          thumbnailPath: '/cache/one.jpg',
        ),
        DirectoryVideoPreview(
          sourcePath: '/library/root/nested/two.mp4',
          thumbnailPath: '/cache/two.jpg',
        ),
      ],
    );
    await tester.pumpWidget(_directorySubject(catalog));
    await tester.pumpAndSettle();
    expect(find.byKey(DirectoryPreviewCollage.collageKey), findsOneWidget);

    await _hoverCenter(tester, MediaGridItem);
    // Unmount before the 250ms dwell fires.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 180));
    await tester.pump(const Duration(milliseconds: 2500));

    expect(find.byType(MediaGridItem), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
