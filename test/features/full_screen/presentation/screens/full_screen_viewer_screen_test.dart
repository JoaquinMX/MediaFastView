import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';

import 'package:media_fast_view/features/full_screen/domain/entities/viewer_state_entity.dart';
import 'package:media_fast_view/features/full_screen/domain/paged_media_viewer_source.dart';
import 'package:media_fast_view/features/full_screen/presentation/screens/full_screen_viewer_screen.dart';
import 'package:media_fast_view/features/full_screen/presentation/view_models/full_screen_view_model.dart';
import 'package:media_fast_view/features/full_screen/presentation/widgets/full_screen_controls_overlay.dart';
import 'package:media_fast_view/features/full_screen/presentation/widgets/full_screen_image_viewer.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/settings/domain/entities/playback_settings.dart';
import 'package:media_fast_view/features/tagging/domain/entities/tag_entity.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/widgets/media_progress_indicator.dart';

import '../mocks.dart';
import '../../support/full_screen_test_fakes.dart';

void main() {
  late Directory tempDir;

  // setUpAll runs in the real-async zone; a testWidgets setUp runs in the
  // FakeAsync zone where Directory.systemTemp.createTemp never completes.
  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('fs_screen');
  });
  tearDownAll(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  setUp(() {
    addTearDown(() {
      imageCache.clear();
      imageCache.clearLiveImages();
    });
  });

  // Real file write: must run inside tester.runAsync, never directly in a
  // testWidgets body (FakeAsync zone).
  Future<MediaEntity> fileMedia(WidgetTester tester, String name) async {
    final file = await tester.runAsync(() => writeFixtureImage(tempDir, name));
    return MediaEntity(
      id: name,
      path: file!.path,
      name: name,
      type: MediaType.image,
      size: 10,
      lastModified: DateTime.utc(2026),
      tagIds: const <String>[],
      directoryId: 'dir-1',
    );
  }

  FullScreenViewModel buildViewModel() {
    final favorites = MockFavoritesRepository();
    final tags = MockTagLookup();
    when(favorites.isFavorite(any)).thenAnswer((_) async => false);
    when(tags.getAllTags()).thenAnswer((_) async => const <TagEntity>[]);
    when(tags.getTagsByIds(any)).thenAnswer((_) async => const <TagEntity>[]);
    final viewModel = FullScreenViewModel(
      MockLoadMediaForViewingUseCase(),
      MockFavoritesViewModel(),
      favorites,
      MockAssignTagUseCase(),
      tags,
      MockTagCacheRefresher(),
      const PlaybackSettings(
        autoplayVideos: false,
        loopVideos: false,
        startMuted: false,
      ),
    );
    // Prime the notifier to Loading via a stalled paged init (real prod
    // path, superseded by every test's real init through the generation
    // guards). Without this, FullScreenViewerScreen's initState re-init
    // commits `state = FullScreenLoading()` synchronously while the widget
    // tree is still building, which trips Riverpod's build-phase guard
    // ("Tried to modify a provider while the widget tree was building") in
    // debug/test mode. When primed, that commit is an identical-const no-op
    // (StateNotifier skips notify on identical) and init proceeds normally.
    // Proven independent of the FakeAsync-IO fix: the zero-file-IO tests
    // (collection guard, unavailable member) failed with this exact throw.
    unawaited(viewModel.initializePaged(_StalledPagedSource(), 'prime'));
    return viewModel;
  }

  Future<void> pumpDirectoryViewer(
    WidgetTester tester,
    FullScreenViewModel viewModel,
    List<MediaEntity> mediaList,
  ) async {
    // The viewer decodes real fixture files (FileImage), so the pumps that
    // drive that in-widget IO live in runAsync.
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fullScreenViewModelProvider.overrideWith((ref) => viewModel),
          ],
          child: MaterialApp(
            home: FullScreenViewerScreen(
              directoryPath: '/dir',
              mediaList: mediaList,
            ),
          ),
        ),
      );
      // Bounded init wait: an indeterminate progress indicator never quiesces
      // under pumpAndSettle, so poll bounded frames and assert the init outcome
      // explicitly instead of hanging when init stalls.
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final settled = viewModel.state;
        if (settled is FullScreenLoaded || settled is FullScreenError) {
          break;
        }
      }
    });
    expect(viewModel.state, isA<FullScreenLoaded>());
  }

  testWidgets(
    'renders controls; position ticks emit without changing the counter',
    (tester) async {
      final viewModel = buildViewModel();
      final items = [
        await fileMedia(tester, 's-a.png'),
        await fileMedia(tester, 's-b.png'),
        await fileMedia(tester, 's-c.png'),
      ];
      await pumpDirectoryViewer(tester, viewModel, items);

      expect(find.byType(FullScreenImageViewer), findsOneWidget);
      expect(find.byType(FullScreenControlsOverlay), findsOneWidget);
      expect(find.byType(MediaProgressIndicator), findsOneWidget);
      expect(find.text('1 / 3'), findsOneWidget);

      var emissions = 0;
      final removeListener = viewModel.addListener(
        (_) => emissions++,
        fireImmediately: false,
      );

      viewModel.updateVideoPosition(const Duration(seconds: 1));
      viewModel.updateVideoPosition(const Duration(seconds: 2));
      viewModel.updateVideoPosition(const Duration(seconds: 3));
      await tester.pump();
      expect(emissions, 3);
      expect(find.text('1 / 3'), findsOneWidget);
      expect(find.byType(FullScreenImageViewer), findsOneWidget);

      viewModel.updateVideoPosition(const Duration(seconds: 3));
      await tester.pump();
      expect(emissions, 3);

      removeListener();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets('keyboard arrows navigate and escape pops', (tester) async {
    final viewModel = buildViewModel();
    final items = [
      await fileMedia(tester, 'k-a.png'),
      await fileMedia(tester, 'k-b.png'),
      await fileMedia(tester, 'k-c.png'),
    ];
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fullScreenViewModelProvider.overrideWith((ref) => viewModel),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => FullScreenViewerScreen(
                            directoryPath: '/dir',
                            mediaList: items,
                          ),
                        ),
                      );
                    },
                    child: const Text('open viewer'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await pumpRealSettle(tester);
    });
    await tester.tap(find.text('open viewer'));
    await tester.runAsync(() => pumpRealSettle(tester));
    expect(find.text('1 / 3'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.runAsync(() => pumpRealSettle(tester));
    expect(find.text('2 / 3'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.runAsync(() => pumpRealSettle(tester));
    expect(find.text('1 / 3'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.runAsync(() => pumpRealSettle(tester));
    expect(find.text('3 / 3'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.runAsync(() => pumpRealSettle(tester));
    expect(find.text('1 / 3'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.runAsync(() => pumpRealSettle(tester));
    expect(find.text('open viewer'), findsOneWidget);
    expect(find.byType(FullScreenViewerScreen), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('covering route preserves the viewer position', (tester) async {
    final viewModel = buildViewModel();
    final items = [
      await fileMedia(tester, 'c-a.png'),
      await fileMedia(tester, 'c-b.png'),
    ];
    await pumpDirectoryViewer(tester, viewModel, items);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.runAsync(() => pumpRealSettle(tester));
    expect(find.text('2 / 2'), findsOneWidget);

    final context = tester.element(find.byType(FullScreenViewerScreen));
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              const Scaffold(body: Center(child: Text('cover route'))),
        ),
      ),
    );
    await tester.runAsync(() => pumpRealSettle(tester));
    expect(find.text('cover route'), findsOneWidget);

    final cover = tester.element(find.text('cover route'));
    Navigator.of(cover).pop();
    await tester.runAsync(() => pumpRealSettle(tester));

    expect(find.text('2 / 2'), findsOneWidget);
    expect((viewModel.state as FullScreenLoaded).currentIndex, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('profile switch shows the collection guard', (tester) async {
    final viewModel = buildViewModel();
    final profile = ActiveProfileIdNotifier('p1');
    final source = ControllableOrgSource(
      profileId: 'p1',
      onLoad: (_) async => windowAround(total: 5, anchor: 2, radius: 2),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fullScreenViewModelProvider.overrideWith((ref) => viewModel),
          activeProfileIdProvider.overrideWith(() => profile),
        ],
        child: MaterialApp(
          home: FullScreenViewerScreen.collection(
            source: source,
            assetId: 'asset-2',
          ),
        ),
      ),
    );
    await pumpBoundedSettle(tester);
    expect(find.byType(FullScreenImageViewer), findsOneWidget);

    profile.state = 'p2';
    await pumpBoundedSettle(tester);
    expect(
      find.text('Profile changed. Close collection viewer.'),
      findsOneWidget,
    );
    expect(find.byType(FullScreenImageViewer), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('unavailable member renders the notice', (tester) async {
    final viewModel = buildViewModel();
    final source = CountingPagedSource(
      onLoad: (_) async =>
          windowAround(total: 5, anchor: 2, radius: 2, unavailable: const {2}),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fullScreenViewModelProvider.overrideWith((ref) => viewModel),
        ],
        child: MaterialApp(
          home: FullScreenViewerScreen.collection(
            source: source,
            assetId: 'asset-2',
          ),
        ),
      ),
    );
    await pumpBoundedSettle(tester);

    expect(find.byType(FullScreenImageViewer), findsNothing);
    expect(find.textContaining('unavailable'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}

/// Never-resolving paged source used only to prime a fresh view model to
/// Loading (see buildViewModel). The pending load is superseded by each
/// test's real init via the view-model generation guards; it holds no timers,
/// so no pending-timer warnings at test end.
final class _StalledPagedSource implements PagedMediaViewerSource {
  @override
  Future<PagedMediaViewerWindow> loadWindow(String anchorAssetId) =>
      Completer<PagedMediaViewerWindow>().future;
}
