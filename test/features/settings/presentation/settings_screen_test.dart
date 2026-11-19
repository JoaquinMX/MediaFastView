import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/models/media_lookup_mode.dart';
import 'package:media_fast_view/core/models/video_frame_lookup_precision.dart';
import 'package:media_fast_view/core/utils/file_size_formatter.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/video_maximum_frame_index_data_source.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_maximum_frame_index_chunk.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_maximum_frame_index_status.dart';
import 'package:media_fast_view/features/settings/domain/entities/app_settings.dart';
import 'package:media_fast_view/features/settings/domain/entities/playback_settings.dart';
import 'package:media_fast_view/features/settings/domain/repositories/settings_repository.dart';
import 'package:media_fast_view/features/settings/presentation/screens/settings_screen.dart';
import 'package:media_fast_view/features/settings/presentation/view_models/settings_view_model.dart';
import 'package:media_fast_view/features/thumbnails/data/thumbnail_disk_cache.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_batch_progress.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_batch_controller.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_providers.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/duplicate_providers.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';

/// In-memory [SettingsRepository] so the real [SettingsViewModel] (and its
/// real use cases) runs without SharedPreferences or Isar.
class _FakeSettingsRepository implements SettingsRepository {
  AppSettings settings = const AppSettings.initial();
  Object? loadError;
  Future<AppSettings>? gatedLoad;
  bool failSlideshowSave = false;
  final List<Duration> slideshowSaves = [];

  @override
  Future<AppSettings> loadSettings() async {
    final gated = gatedLoad;
    if (gated != null) {
      return gated;
    }
    final error = loadError;
    if (error != null) {
      throw error;
    }
    return settings;
  }

  @override
  Future<void> saveThemeMode(ThemeMode themeMode) async {
    settings = settings.copyWith(themeMode: themeMode);
  }

  @override
  Future<void> saveThumbnailDiskCacheEnabled(bool enabled) async {
    settings = settings.copyWith(thumbnailDiskCacheEnabled: enabled);
  }

  @override
  Future<void> saveImageLookupHistoryEnabled(bool enabled) async {
    settings = settings.copyWith(imageLookupHistoryEnabled: enabled);
  }

  @override
  Future<void> saveMediaLookupMode(MediaLookupMode mode) async {
    settings = settings.copyWith(mediaLookupMode: mode);
  }

  @override
  Future<void> saveVideoFrameLookupPrecision(
    VideoFrameLookupPrecision precision,
  ) async {
    settings = settings.copyWith(videoFrameLookupPrecision: precision);
  }

  @override
  Future<void> saveDeleteFromSourceEnabled(bool enabled) async {
    settings = settings.copyWith(deleteFromSourceEnabled: enabled);
  }

  @override
  Future<void> savePlaybackSettings(PlaybackSettings value) async {
    settings = settings.copyWith(playbackSettings: value);
  }

  @override
  Future<void> saveAutoNavigateSiblingDirectories(bool enabled) async {
    settings = settings.copyWith(autoNavigateSiblingDirectories: enabled);
  }

  @override
  Future<void> saveNavigateToSiblingAfterDirectoryDelete(bool enabled) async {
    settings = settings.copyWith(
      navigateToSiblingAfterDirectoryDelete: enabled,
    );
  }

  @override
  Future<void> saveShowDirectoryTaggedMediaCounts(bool enabled) async {
    settings = settings.copyWith(showDirectoryTaggedMediaCounts: enabled);
  }

  @override
  Future<void> saveSlideshowControlsHideDelay(Duration delay) async {
    slideshowSaves.add(delay);
    if (failSlideshowSave) {
      throw StateError('disk gone');
    }
    settings = settings.copyWith(slideshowControlsHideDelay: delay);
  }
}

class _FakeIndexDataSource implements VideoMaximumFrameIndexDataSource {
  int cacheSize = 4096;

  @override
  Future<int> getCacheSize() async => cacheSize;

  @override
  Future<void> clear() async {
    cacheSize = 0;
  }

  @override
  Future<Map<String, VideoMaximumFrameIndexStatus>> getStatuses(
    Iterable<String> mediaIds,
  ) async {
    return const <String, VideoMaximumFrameIndexStatus>{};
  }

  @override
  Stream<VideoMaximumFrameIndexChunk> streamChunks(String mediaId) {
    return const Stream.empty();
  }

  @override
  Future<void> begin(VideoMaximumFrameIndexStatus status) async {}

  @override
  Future<void> putChunk(VideoMaximumFrameIndexChunk chunk) async {}

  @override
  Future<void> complete(VideoMaximumFrameIndexStatus status) async {}

  @override
  Future<void> delete(String mediaId) async {}
}

class _FakeThumbnailDiskCache extends ThumbnailDiskCache {
  int size = 2048;

  @override
  Future<int> sizeInBytes() async => size;

  @override
  Future<void> clear() async {
    size = 0;
  }
}

class _FakeBatchController extends ThumbnailBatchController {
  void emit(ThumbnailBatchProgress progress) {
    state = progress;
  }
}

class _Harness {
  _Harness({
    required this.repository,
    required this.indexDataSource,
    required this.diskCache,
  });

  final _FakeSettingsRepository repository;
  final _FakeIndexDataSource indexDataSource;
  final _FakeThumbnailDiskCache diskCache;
}

Future<_Harness> _pumpSettingsScreen(
  WidgetTester tester, {
  _FakeSettingsRepository? repository,
  List<Override> extraOverrides = const [],
}) async {
  final repo = repository ?? _FakeSettingsRepository();
  final index = _FakeIndexDataSource();
  final disk = _FakeThumbnailDiskCache();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(repo),
        activeProfileIdProvider.overrideWith(
          () => ActiveProfileIdNotifier('test-profile'),
        ),
        videoMaximumFrameIndexDataSourceProvider.overrideWithValue(index),
        thumbnailDiskCacheProvider.overrideWithValue(disk),
        ...extraOverrides,
      ],
      child: const MaterialApp(home: SettingsScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return _Harness(repository: repo, indexDataSource: index, diskCache: disk);
}

/// Installs a rebuild hook and returns the widget types rebuilt afterwards.
List<String> _trackRebuilds() {
  final rebuilt = <String>[];
  addTearDown(() {
    debugOnRebuildDirtyWidget = null;
  });
  debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
    rebuilt.add(element.widget.runtimeType.toString());
  };
  return rebuilt;
}

void _registerTearDown() {
  addTearDown(() {
    debugOnRebuildDirtyWidget = null;
  });
}

Finder _switchInTile(String title) {
  return find.descendant(
    of: find.widgetWithText(ListTile, title),
    matching: find.byType(Switch),
  );
}

void main() {
  testWidgets('shows a loading indicator while settings load', (tester) async {
    _registerTearDown();
    final gate = Completer<AppSettings>();
    addTearDown(() async {
      if (!gate.isCompleted) {
        gate.complete(const AppSettings.initial());
      }
      await tester.pumpAndSettle();
    });
    final repository = _FakeSettingsRepository();
    repository.gatedLoad = gate.future;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(repository),
          activeProfileIdProvider.overrideWith(
            () => ActiveProfileIdNotifier('test-profile'),
          ),
          videoMaximumFrameIndexDataSourceProvider.overrideWithValue(
            _FakeIndexDataSource(),
          ),
          thumbnailDiskCacheProvider.overrideWithValue(
            _FakeThumbnailDiskCache(),
          ),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);

    gate.complete(const AppSettings.initial());
    await tester.pumpAndSettle();

    expect(find.widgetWithText(ListTile, 'Theme'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('shows the error state and Retry recovers', (tester) async {
    _registerTearDown();
    final repository = _FakeSettingsRepository();
    repository.loadError = StateError('disk gone');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(repository),
          activeProfileIdProvider.overrideWith(
            () => ActiveProfileIdNotifier('test-profile'),
          ),
          videoMaximumFrameIndexDataSourceProvider.overrideWithValue(
            _FakeIndexDataSource(),
          ),
          thumbnailDiskCacheProvider.overrideWithValue(
            _FakeThumbnailDiskCache(),
          ),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Failed to load settings'), findsOneWidget);
    expect(find.textContaining('disk gone'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Theme'), findsNothing);

    repository.loadError = null;
    await tester.tap(find.widgetWithText(ElevatedButton, 'Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Failed to load settings'), findsNothing);
    expect(find.widgetWithText(ListTile, 'Theme'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Autoplay Videos'), findsOneWidget);
  });

  testWidgets(
    'toggling autoplay persists and leaves unrelated rows and the shell alone',
    (tester) async {
      final harness = await _pumpSettingsScreen(tester);
      expect(
        harness.repository.settings.playbackSettings.autoplayVideos,
        isFalse,
      );

      final rebuilt = _trackRebuilds();
      final autoplaySwitch = _switchInTile('Autoplay Videos');
      await tester.tap(autoplaySwitch);
      await tester.pumpAndSettle();

      expect(
        harness.repository.settings.playbackSettings.autoplayVideos,
        isTrue,
      );
      expect(tester.widget<Switch>(autoplaySwitch).value, isTrue);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      expect(rebuilt, contains('AutoplayVideosTile'));
      for (final unaffected in [
        'LoopVideosTile',
        'StartMutedTile',
        'ThemeSettingTile',
        'SlideshowControlsHideDelayTile',
        'VideoFrameLookupPrecisionTile',
        'MaximumPrecisionIndexTile',
        'SiblingNavigationTile',
        'ThumbnailDiskCacheTile',
        'GenerateThumbnailsTile',
        'ThumbnailCacheTile',
        'SettingsScreen',
      ]) {
        expect(rebuilt, isNot(contains(unaffected)), reason: unaffected);
      }
    },
  );

  testWidgets(
    'theme and thumbnail-cache toggles drive the dependent generation row',
    (tester) async {
      _registerTearDown();
      final harness = await _pumpSettingsScreen(tester);

      await tester.tap(find.byType(DropdownButton<ThemeMode>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dark').last);
      await tester.pumpAndSettle();

      expect(harness.repository.settings.themeMode, ThemeMode.dark);
      expect(find.widgetWithText(ListTile, 'Dark'), findsWidgets);

      final cacheSwitch = _switchInTile('Thumbnail Caching');
      await tester.scrollUntilVisible(cacheSwitch, 100);
      await tester.pumpAndSettle();
      await tester.tap(cacheSwitch);
      await tester.pumpAndSettle();

      expect(harness.repository.settings.thumbnailDiskCacheEnabled, isFalse);
      expect(
        find.text('Enable thumbnail caching to generate previews in advance.'),
        findsOneWidget,
      );

      await tester.tap(cacheSwitch);
      await tester.pumpAndSettle();

      expect(harness.repository.settings.thumbnailDiskCacheEnabled, isTrue);
      expect(
        find.text('Enable thumbnail caching to generate previews in advance.'),
        findsNothing,
      );
      expect(
        find.text('Generate image and video previews for the active library.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('thumbnail cache updates rebuild only their owning row', (
    tester,
  ) async {
    final harness = await _pumpSettingsScreen(tester);
    await tester.scrollUntilVisible(
      find.widgetWithText(ListTile, 'Clear Thumbnail Cache'),
      100,
    );
    await tester.pumpAndSettle();
    expect(
      find.text('${formatFileSize(2048)} currently stored'),
      findsOneWidget,
    );

    final rebuilt = _trackRebuilds();
    harness.diskCache.size = 5 * 1024 * 1024;
    ProviderScope.containerOf(
      tester.element(find.byType(SettingsScreen)),
    ).invalidate(thumbnailCacheUsageProvider);
    await tester.pumpAndSettle();

    expect(
      find.text('${formatFileSize(5 * 1024 * 1024)} currently stored'),
      findsOneWidget,
    );
    expect(rebuilt, contains('ThumbnailCacheTile'));
    for (final unaffected in [
      'AutoplayVideosTile',
      'LoopVideosTile',
      'GenerateThumbnailsTile',
      'MaximumPrecisionIndexTile',
      'SettingsScreen',
    ]) {
      expect(rebuilt, isNot(contains(unaffected)), reason: unaffected);
    }
  });

  testWidgets('batch progress updates rebuild only the generate row', (
    tester,
  ) async {
    _registerTearDown();
    final batchController = _FakeBatchController();
    await _pumpSettingsScreen(
      tester,
      extraOverrides: [
        thumbnailBatchControllerProvider.overrideWith(() => batchController),
      ],
    );
    await tester.scrollUntilVisible(
      find.widgetWithText(ListTile, 'Pre-generate Thumbnails'),
      100,
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Generate image and video previews for the active library.'),
      findsOneWidget,
    );

    final rebuilt = _trackRebuilds();
    batchController.emit(
      const ThumbnailBatchProgress(
        status: ThumbnailBatchStatus.running,
        total: 10,
        completed: 3,
        generated: 3,
        cacheHits: 0,
        failed: 0,
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('3 of 10 processed'), findsOneWidget);
    expect(rebuilt, contains('GenerateThumbnailsTile'));
    for (final unaffected in [
      'AutoplayVideosTile',
      'ThumbnailCacheTile',
      'ThumbnailDiskCacheTile',
      'SettingsScreen',
    ]) {
      expect(rebuilt, isNot(contains(unaffected)), reason: unaffected);
    }
  });

  testWidgets('slider drag previews without saving and commits once on release', (
    tester,
  ) async {
    _registerTearDown();
    final harness = await _pumpSettingsScreen(tester);
    const initialText =
        'Hide slideshow controls after 5 seconds of inactivity.';
    expect(find.text(initialText), findsOneWidget);

    final slider = find.byType(Slider);
    await tester.scrollUntilVisible(slider, 100);
    await tester.pumpAndSettle();
    final center = tester.getCenter(slider);
    final gesture = await tester.startGesture(center);

    await gesture.moveTo(center + const Offset(120, 0));
    await tester.pump();
    expect(find.text(initialText), findsNothing);
    expect(harness.repository.slideshowSaves, isEmpty);

    await gesture.moveTo(center + const Offset(220, 0));
    await tester.pump();
    await gesture.moveTo(center + const Offset(80, 0));
    await tester.pump();
    expect(harness.repository.slideshowSaves, isEmpty);

    await gesture.up();
    await tester.pumpAndSettle();

    expect(harness.repository.slideshowSaves, hasLength(1));
    final saved = harness.repository.slideshowSaves.single;
    expect(harness.repository.settings.slideshowControlsHideDelay, saved);
    expect(
      find.text(
        'Hide slideshow controls after ${saved.inSeconds} seconds of inactivity.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('slider drag to the extreme clamps to the maximum', (
    tester,
  ) async {
    _registerTearDown();
    final harness = await _pumpSettingsScreen(tester);
    final slider = find.byType(Slider);
    await tester.scrollUntilVisible(slider, 100);
    await tester.pumpAndSettle();

    final center = tester.getCenter(slider);
    final gesture = await tester.startGesture(center);
    await gesture.moveTo(center + const Offset(2000, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(harness.repository.slideshowSaves, hasLength(1));
    expect(
      harness.repository.slideshowSaves.single,
      const Duration(seconds: 30),
    );
    expect(
      find.text('Hide slideshow controls after 30 seconds of inactivity.'),
      findsOneWidget,
    );
  });

  testWidgets('keyboard adjustment commits one step', (tester) async {
    _registerTearDown();
    final harness = await _pumpSettingsScreen(tester);
    final slider = find.byType(Slider);
    await tester.scrollUntilVisible(slider, 100);
    await tester.pumpAndSettle();

    await tester.tap(slider);
    await tester.pumpAndSettle();
    expect(harness.repository.slideshowSaves, hasLength(1));
    final afterTap = harness.repository.slideshowSaves.single;

    final dynamic sliderState = tester.state(find.byType(Slider));
    sliderState.focusNode.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();

    expect(harness.repository.slideshowSaves, hasLength(2));
    expect(
      harness.repository.slideshowSaves.last,
      afterTap + const Duration(seconds: 1),
    );
    expect(
      harness.repository.settings.slideshowControlsHideDelay,
      afterTap + const Duration(seconds: 1),
    );
  });

  testWidgets('a failed save reconciles the preview to the stored value', (
    tester,
  ) async {
    _registerTearDown();
    final harness = await _pumpSettingsScreen(tester);
    harness.repository.failSlideshowSave = true;
    const initialText =
        'Hide slideshow controls after 5 seconds of inactivity.';
    expect(find.text(initialText), findsOneWidget);

    final slider = find.byType(Slider);
    await tester.scrollUntilVisible(slider, 100);
    await tester.pumpAndSettle();
    final center = tester.getCenter(slider);
    final gesture = await tester.startGesture(center);
    await gesture.moveTo(center + const Offset(160, 0));
    await tester.pump();

    expect(find.text(initialText), findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();

    expect(harness.repository.slideshowSaves, hasLength(1));
    expect(
      harness.repository.settings.slideshowControlsHideDelay,
      const Duration(seconds: 5),
    );
    expect(find.text(initialText), findsOneWidget);
  });

  testWidgets('a background refresh keeps the loaded list visible', (
    tester,
  ) async {
    _registerTearDown();
    final harness = await _pumpSettingsScreen(tester);
    expect(find.widgetWithText(ListTile, 'Theme'), findsOneWidget);

    // Gate the reload's load so the loading-with-value state is observable.
    final gate = Completer<AppSettings>();
    harness.repository.gatedLoad = gate.future;
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsScreen)),
    );
    final refresh = container
        .read(settingsViewModelProvider.notifier)
        .refreshSettings();
    await tester.pump();

    // Positive control: the reload is genuinely in flight with the old
    // value still present, so the assertions below pin the loading state
    // instead of passing vacuously.
    expect(container.read(settingsViewModelProvider).isLoading, isTrue);
    expect(container.read(settingsViewModelProvider).hasValue, isTrue);

    // The spinner must not replace the list while the reload is in flight:
    // tearing the subtree down would lose the scroll position and rebuild
    // every row for no visible change.
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.widgetWithText(ListTile, 'Theme'), findsOneWidget);

    gate.complete(const AppSettings.initial());
    await refresh;
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Theme'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
