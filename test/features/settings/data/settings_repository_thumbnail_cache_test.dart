import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/models/media_lookup_mode.dart';
import 'package:media_fast_view/core/models/video_frame_lookup_precision.dart';
import 'package:media_fast_view/features/settings/data/repositories/settings_repository_impl.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages -- test-only fake store; hosted transitively via shared_preferences.
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  SharedPreferencesStorePlatform? previousStore;

  setUp(() {
    previousStore = SharedPreferencesStorePlatform.instance;
    SharedPreferences.resetStatic();
  });

  tearDown(() {
    final previous = previousStore;
    if (previous != null) {
      SharedPreferencesStorePlatform.instance = previous;
    }
    SharedPreferences.resetStatic();
    previousStore = null;
  });

  test(
    'legacy decode-cap setting is removed and real cache defaults on',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'thumbnail_caching_enabled': false,
      });
      const repository = SettingsRepositoryImpl();

      final settings = await repository.loadSettings();
      final preferences = await SharedPreferences.getInstance();

      expect(settings.thumbnailDiskCacheEnabled, isTrue);
      expect(preferences.containsKey('thumbnail_caching_enabled'), isFalse);
    },
  );

  test('persists the new disk cache preference independently', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    const repository = SettingsRepositoryImpl();

    await repository.saveThumbnailDiskCacheEnabled(false);
    final settings = await repository.loadSettings();

    expect(settings.thumbnailDiskCacheEnabled, isFalse);
  });

  test('image lookup history defaults off and can be enabled', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    const repository = SettingsRepositoryImpl();

    expect(
      (await repository.loadSettings()).imageLookupHistoryEnabled,
      isFalse,
    );

    await repository.saveImageLookupHistoryEnabled(true);

    expect((await repository.loadSettings()).imageLookupHistoryEnabled, isTrue);
  });

  test(
    'media lookup mode defaults safely and remembers the last mode',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      const repository = SettingsRepositoryImpl();

      expect(
        (await repository.loadSettings()).mediaLookupMode,
        MediaLookupMode.mediaMatches,
      );

      await repository.saveMediaLookupMode(MediaLookupMode.videoFromFrame);

      expect(
        (await repository.loadSettings()).mediaLookupMode,
        MediaLookupMode.videoFromFrame,
      );
    },
  );

  test('maximum precision defaults off and persists independently', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    const repository = SettingsRepositoryImpl();

    expect(
      (await repository.loadSettings()).videoFrameLookupPrecision,
      VideoFrameLookupPrecision.standard,
    );

    await repository.saveVideoFrameLookupPrecision(
      VideoFrameLookupPrecision.maximum,
    );

    expect(
      (await repository.loadSettings()).videoFrameLookupPrecision,
      VideoFrameLookupPrecision.maximum,
    );
  });

  test('legacy precision values fall back to standard', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'video_frame_lookup_precision': 'future-value',
    });

    final settings = await const SettingsRepositoryImpl().loadSettings();

    expect(
      settings.videoFrameLookupPrecision,
      VideoFrameLookupPrecision.standard,
    );
  });

  test('settings default safely when storage is empty', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    final settings = await const SettingsRepositoryImpl().loadSettings();

    expect(settings.themeMode, ThemeMode.system);
    expect(settings.thumbnailDiskCacheEnabled, isTrue);
    expect(settings.deleteFromSourceEnabled, isFalse);
    expect(settings.imageLookupHistoryEnabled, isFalse);
    expect(settings.mediaLookupMode, MediaLookupMode.mediaMatches);
    expect(
      settings.videoFrameLookupPrecision,
      VideoFrameLookupPrecision.standard,
    );
    expect(settings.playbackSettings.autoplayVideos, isFalse);
    expect(settings.playbackSettings.loopVideos, isFalse);
    expect(settings.playbackSettings.startMuted, isFalse);
    expect(settings.slideshowControlsHideDelay, const Duration(seconds: 5));
  });

  test('every valid theme index round-trips', () async {
    for (final mode in ThemeMode.values) {
      SharedPreferences.resetStatic();
      SharedPreferences.setMockInitialValues(<String, Object>{
        'theme_mode': mode.index,
      });

      final settings = await const SettingsRepositoryImpl().loadSettings();

      expect(settings.themeMode, mode);
    }
  });

  test('negative theme index falls back to system', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{'theme_mode': -1});

    final settings = await const SettingsRepositoryImpl().loadSettings();

    expect(settings.themeMode, ThemeMode.system);
  });

  test('oversized theme index falls back to system', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'theme_mode': ThemeMode.values.length,
    });

    final settings = await const SettingsRepositoryImpl().loadSettings();

    expect(settings.themeMode, ThemeMode.system);
  });

  test('unknown media lookup mode name falls back safely', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'media_lookup_mode': 'no-such-mode',
    });

    final settings = await const SettingsRepositoryImpl().loadSettings();

    expect(settings.mediaLookupMode, MediaLookupMode.mediaMatches);
  });

  test('below-minimum hide delay clamps to one second', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'slideshowControlsHideDelay': -5,
    });

    final settings = await const SettingsRepositoryImpl().loadSettings();

    expect(settings.slideshowControlsHideDelay, const Duration(seconds: 1));
  });

  test('above-maximum hide delay clamps to thirty seconds', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'slideshowControlsHideDelay': 999,
    });

    final settings = await const SettingsRepositoryImpl().loadSettings();

    expect(settings.slideshowControlsHideDelay, const Duration(seconds: 30));
  });

  test('saving an out-of-range hide delay stores the clamped value', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    const repository = SettingsRepositoryImpl();

    await repository.saveSlideshowControlsHideDelay(
      const Duration(seconds: 999),
    );
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getInt('slideshowControlsHideDelay'), 30);
    expect(
      (await repository.loadSettings()).slideshowControlsHideDelay,
      const Duration(seconds: 30),
    );

    await repository.saveSlideshowControlsHideDelay(Duration.zero);
    expect(preferences.getInt('slideshowControlsHideDelay'), 1);
    expect(
      (await repository.loadSettings()).slideshowControlsHideDelay,
      const Duration(seconds: 1),
    );
  });

  test('legacy and v2 thumbnail keys coexist with v2 winning', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'thumbnail_caching_enabled': true,
      'thumbnail_disk_cache_enabled_v2': false,
    });
    const repository = SettingsRepositoryImpl();

    final settings = await repository.loadSettings();
    final preferences = await SharedPreferences.getInstance();

    expect(settings.thumbnailDiskCacheEnabled, isFalse);
    expect(preferences.containsKey('thumbnail_caching_enabled'), isFalse);
    expect(preferences.getBool('thumbnail_disk_cache_enabled_v2'), isFalse);
  });

  test('repeated loads agree and remove the legacy key once', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'thumbnail_caching_enabled': false,
    });
    const repository = SettingsRepositoryImpl();

    final first = await repository.loadSettings();
    final second = await repository.loadSettings();
    final preferences = await SharedPreferences.getInstance();

    expect(first.thumbnailDiskCacheEnabled, isTrue);
    expect(second.thumbnailDiskCacheEnabled, isTrue);
    expect(preferences.containsKey('thumbnail_caching_enabled'), isFalse);
  });

  test('seeding one preference leaves the others at defaults', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'theme_mode': ThemeMode.dark.index,
    });

    final settings = await const SettingsRepositoryImpl().loadSettings();

    expect(settings.themeMode, ThemeMode.dark);
    expect(settings.thumbnailDiskCacheEnabled, isTrue);
    expect(settings.imageLookupHistoryEnabled, isFalse);
    expect(settings.playbackSettings.autoplayVideos, isFalse);
  });

  test(
    'a false acknowledgement on a single-key save throws StateError',
    () async {
      SharedPreferences.resetStatic();
      final previous = SharedPreferencesStorePlatform.instance;
      SharedPreferencesStorePlatform.instance = _FalseAckStore(
        failKeys: {'flutter.theme_mode'},
      );
      try {
        await expectLater(
          const SettingsRepositoryImpl().saveThemeMode(ThemeMode.dark),
          throwsA(isA<StateError>()),
        );
      } finally {
        SharedPreferencesStorePlatform.instance = previous;
        SharedPreferences.resetStatic();
      }
    },
  );

  test(
    'wrong-typed theme_mode falls back to system without failing load',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'theme_mode': 'dark',
      });

      final settings = await const SettingsRepositoryImpl().loadSettings();

      expect(settings.themeMode, ThemeMode.system);
    },
  );

  test(
    'corrupt theme index load leaves the raw stored value untouched',
    () async {
      for (final corrupt in [-1, ThemeMode.values.length]) {
        SharedPreferences.resetStatic();
        SharedPreferences.setMockInitialValues(<String, Object>{
          'theme_mode': corrupt,
        });

        final settings = await const SettingsRepositoryImpl().loadSettings();
        final preferences = await SharedPreferences.getInstance();

        expect(settings.themeMode, ThemeMode.system);
        expect(preferences.get('theme_mode'), corrupt);
      }
    },
  );

  test('wrong-typed bools fall back independently', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'video_autoplay_enabled': 'yes',
      'video_loop_enabled': 1,
    });

    final settings = await const SettingsRepositoryImpl().loadSettings();

    expect(settings.playbackSettings.autoplayVideos, isFalse);
    expect(settings.playbackSettings.loopVideos, isFalse);
  });
}

/// Store that reports failure for the given prefixed keys while behaving
/// like the in-memory store otherwise.
class _FalseAckStore extends InMemorySharedPreferencesStore {
  _FalseAckStore({required this.failKeys}) : super.withData(<String, Object>{});

  final Set<String> failKeys;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (failKeys.contains(key)) {
      return false;
    }
    return super.setValue(valueType, key, value);
  }
}
