import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/models/media_lookup_mode.dart';
import 'package:media_fast_view/core/models/video_frame_lookup_precision.dart';
import 'package:media_fast_view/features/settings/domain/entities/app_settings.dart';
import 'package:media_fast_view/features/settings/domain/entities/playback_settings.dart';
import 'package:media_fast_view/features/settings/domain/repositories/settings_repository.dart';
import 'package:media_fast_view/features/settings/presentation/view_models/settings_view_model.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';

/// In-memory [SettingsRepository] with programmable failures, gates, and
/// call logging so tests assert persisted outcomes, not mere calls.
class _FakeSettingsRepository implements SettingsRepository {
  AppSettings persisted = const AppSettings.initial();

  /// Remaining failures per method name; each hit throws a [StateError].
  final Map<String, int> failures = <String, int>{};

  /// When true, a failing playback save first applies the attempted payload
  /// to [persisted] before throwing, simulating surviving keys landing on
  /// disk while the save reports failure.
  bool partialPlaybackFailure = false;

  /// When true, a failing single-key save first applies the attempted value
  /// to [persisted] before throwing, simulating a platform store whose
  /// in-memory cache holds the rejected value (false-ack) while the save
  /// reports failure.
  bool partialSingleKeyFailure = false;

  /// Remaining load failures for [loadSettings].
  int loadFailures = 0;

  /// Optional gate awaited at the start of [loadSettings] so tests can issue
  /// a mutation mid-reload.
  Completer<void>? loadGate;

  /// Optional gates awaited at the start of the matching save.
  final Map<String, Completer<void>> saveGates = <String, Completer<void>>{};

  final List<String> events = <String>[];
  final List<ThemeMode> themeStarted = <ThemeMode>[];
  final List<PlaybackSettings> playbackPayloads = <PlaybackSettings>[];
  final List<Duration> slideshowSaves = <Duration>[];
  int loadCalls = 0;

  Future<void> _save(String method, void Function() apply) async {
    events.add('$method:start');
    final gate = saveGates[method];
    if (gate != null) {
      await gate.future;
    }
    final remaining = failures[method] ?? 0;
    if (remaining > 0) {
      failures[method] = remaining - 1;
      if (partialSingleKeyFailure) {
        // The rejected value still lands in the store before the failure
        // surfaces, like a false-acked platform write.
        apply();
      }
      events.add('$method:error');
      throw StateError('fake $method failure');
    }
    apply();
    events.add('$method:finish');
  }

  @override
  Future<AppSettings> loadSettings() async {
    loadCalls += 1;
    events.add('load:start');
    final gate = loadGate;
    if (gate != null) {
      await gate.future;
    }
    if (loadFailures > 0) {
      loadFailures -= 1;
      events.add('load:error');
      throw StateError('fake load failure');
    }
    events.add('load:finish');
    return persisted;
  }

  @override
  Future<void> saveThemeMode(ThemeMode themeMode) {
    themeStarted.add(themeMode);
    return _save(
      'saveThemeMode',
      () => persisted = persisted.copyWith(themeMode: themeMode),
    );
  }

  @override
  Future<void> saveThumbnailDiskCacheEnabled(bool enabled) {
    return _save(
      'saveThumbnailDiskCacheEnabled',
      () => persisted = persisted.copyWith(thumbnailDiskCacheEnabled: enabled),
    );
  }

  @override
  Future<void> saveDeleteFromSourceEnabled(bool enabled) {
    return _save(
      'saveDeleteFromSourceEnabled',
      () => persisted = persisted.copyWith(deleteFromSourceEnabled: enabled),
    );
  }

  @override
  Future<void> saveImageLookupHistoryEnabled(bool enabled) {
    return _save(
      'saveImageLookupHistoryEnabled',
      () => persisted = persisted.copyWith(imageLookupHistoryEnabled: enabled),
    );
  }

  @override
  Future<void> saveMediaLookupMode(MediaLookupMode mode) {
    return _save(
      'saveMediaLookupMode',
      () => persisted = persisted.copyWith(mediaLookupMode: mode),
    );
  }

  @override
  Future<void> saveVideoFrameLookupPrecision(
    VideoFrameLookupPrecision precision,
  ) {
    return _save(
      'saveVideoFrameLookupPrecision',
      () =>
          persisted = persisted.copyWith(videoFrameLookupPrecision: precision),
    );
  }

  @override
  Future<void> savePlaybackSettings(PlaybackSettings settings) {
    playbackPayloads.add(settings);
    final remaining = failures['savePlaybackSettings'] ?? 0;
    if (remaining > 0 && partialPlaybackFailure) {
      failures['savePlaybackSettings'] = remaining - 1;
      events.add('savePlaybackSettings:start');
      // Surviving keys land before the failure surfaces.
      persisted = persisted.copyWith(playbackSettings: settings);
      events.add('savePlaybackSettings:error');
      throw StateError('fake savePlaybackSettings failure');
    }
    return _save(
      'savePlaybackSettings',
      () => persisted = persisted.copyWith(playbackSettings: settings),
    );
  }

  @override
  Future<void> saveAutoNavigateSiblingDirectories(bool enabled) {
    return _save(
      'saveAutoNavigateSiblingDirectories',
      () => persisted = persisted.copyWith(
        autoNavigateSiblingDirectories: enabled,
      ),
    );
  }

  @override
  Future<void> saveNavigateToSiblingAfterDirectoryDelete(bool enabled) {
    return _save(
      'saveNavigateToSiblingAfterDirectoryDelete',
      () => persisted = persisted.copyWith(
        navigateToSiblingAfterDirectoryDelete: enabled,
      ),
    );
  }

  @override
  Future<void> saveShowDirectoryTaggedMediaCounts(bool enabled) {
    return _save(
      'saveShowDirectoryTaggedMediaCounts',
      () => persisted = persisted.copyWith(
        showDirectoryTaggedMediaCounts: enabled,
      ),
    );
  }

  @override
  Future<void> saveSlideshowControlsHideDelay(Duration delay) {
    slideshowSaves.add(delay);
    return _save(
      'saveSlideshowControlsHideDelay',
      () => persisted = persisted.copyWith(slideshowControlsHideDelay: delay),
    );
  }
}

ProviderContainer _makeContainer(_FakeSettingsRepository fake) {
  final container = ProviderContainer(
    overrides: [settingsRepositoryProvider.overrideWithValue(fake)],
  );
  addTearDown(container.dispose);
  return container;
}

Future<SettingsViewModel> _readyNotifier(ProviderContainer container) async {
  await container.read(settingsViewModelProvider.future);
  return container.read(settingsViewModelProvider.notifier);
}

AppSettings _published(ProviderContainer container) {
  return container.read(settingsViewModelProvider).value!;
}

void main() {
  test('updates apply optimistically before persistence settles', () async {
    final fake = _FakeSettingsRepository();
    fake.saveGates['saveThemeMode'] = Completer<void>();
    final container = _makeContainer(fake);
    final notifier = await _readyNotifier(container);

    final pending = notifier.updateThemeMode(ThemeMode.dark);

    // Optimistic: visible immediately while the write is still gated.
    expect(_published(container).themeMode, ThemeMode.dark);
    expect(fake.persisted.themeMode, ThemeMode.system);

    fake.saveGates['saveThemeMode']!.complete();
    await pending;

    expect(_published(container).themeMode, ThemeMode.dark);
    expect(fake.persisted.themeMode, ThemeMode.dark);
  });

  test('same-field updates persist in call order', () async {
    final fake = _FakeSettingsRepository();
    final container = _makeContainer(fake);
    final notifier = await _readyNotifier(container);

    final first = notifier.updateThemeMode(ThemeMode.light);
    final second = notifier.updateThemeMode(ThemeMode.dark);
    await Future.wait([first, second]);

    expect(fake.themeStarted, [ThemeMode.light, ThemeMode.dark]);
    expect(_published(container).themeMode, ThemeMode.dark);
    expect(fake.persisted.themeMode, ThemeMode.dark);
  });

  test('a failed field does not erase an unrelated change', () async {
    final fake = _FakeSettingsRepository();
    fake.failures['saveThemeMode'] = 1;
    final container = _makeContainer(fake);
    final notifier = await _readyNotifier(container);

    await Future.wait([
      notifier.updateThemeMode(ThemeMode.dark),
      notifier.updateThumbnailDiskCache(false),
    ]);

    expect(_published(container).themeMode, ThemeMode.system);
    expect(_published(container).thumbnailDiskCacheEnabled, isFalse);
    expect(fake.persisted.themeMode, ThemeMode.system);
    expect(fake.persisted.thumbnailDiskCacheEnabled, isFalse);
  });

  test('failed autoplay then successful loop keeps loop only', () async {
    final fake = _FakeSettingsRepository();
    fake.failures['savePlaybackSettings'] = 1;
    final container = _makeContainer(fake);
    final notifier = await _readyNotifier(container);

    await Future.wait([
      notifier.updateAutoplayVideos(true),
      notifier.updateLoopVideos(true),
    ]);

    expect(_published(container).playbackSettings.autoplayVideos, isFalse);
    expect(_published(container).playbackSettings.loopVideos, isTrue);
    expect(fake.persisted.playbackSettings.autoplayVideos, isFalse);
    expect(fake.persisted.playbackSettings.loopVideos, isTrue);
    // The retried write was derived from confirmed settings, so the
    // rolled-back autoplay value did not leak into the loop payload.
    // The failed write also triggers a best-effort repair of the confirmed
    // snapshot, hence three payloads: attempt, repair, retried loop write.
    expect(fake.playbackPayloads.length, 3);
    expect(fake.playbackPayloads.first.autoplayVideos, isTrue);
    expect(fake.playbackPayloads[1].autoplayVideos, isFalse);
    expect(fake.playbackPayloads[1].loopVideos, isFalse);
    expect(fake.playbackPayloads[1].startMuted, isFalse);
    expect(fake.playbackPayloads.last.autoplayVideos, isFalse);
    expect(fake.playbackPayloads.last.loopVideos, isTrue);
  });

  test('the queue recovers after a failure', () async {
    final fake = _FakeSettingsRepository();
    fake.failures['saveThemeMode'] = 1;
    final container = _makeContainer(fake);
    final notifier = await _readyNotifier(container);

    await notifier.updateThemeMode(ThemeMode.dark);
    expect(_published(container).themeMode, ThemeMode.system);

    await notifier.updateThemeMode(ThemeMode.light);
    expect(_published(container).themeMode, ThemeMode.light);
    expect(fake.persisted.themeMode, ThemeMode.light);
  });

  test('refresh waits for pending writes before reloading', () async {
    final fake = _FakeSettingsRepository();
    fake.saveGates['saveThemeMode'] = Completer<void>();
    final container = _makeContainer(fake);
    final notifier = await _readyNotifier(container);
    final loadsBeforeRefresh = fake.loadCalls;

    final update = notifier.updateThemeMode(ThemeMode.dark);
    final refresh = notifier.refreshSettings();
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }

    // The reload has not started while the write is still gated.
    expect(fake.loadCalls, loadsBeforeRefresh);
    expect(_published(container).themeMode, ThemeMode.dark);

    fake.saveGates['saveThemeMode']!.complete();
    await Future.wait([update, refresh]);

    expect(fake.loadCalls, loadsBeforeRefresh + 1);
    expect(
      fake.events.indexOf('saveThemeMode:finish'),
      lessThan(fake.events.lastIndexOf('load:start')),
    );
    expect(_published(container).themeMode, ThemeMode.dark);
    expect(fake.persisted.themeMode, ThemeMode.dark);
  });

  test('a failed load can be retried through refresh', () async {
    final fake = _FakeSettingsRepository();
    fake.loadFailures = 1;
    final container = _makeContainer(fake);

    await expectLater(
      container.read(settingsViewModelProvider.future),
      throwsA(isA<StateError>()),
    );
    expect(container.read(settingsViewModelProvider).hasError, isTrue);

    final notifier = container.read(settingsViewModelProvider.notifier);
    await notifier.refreshSettings();

    expect(container.read(settingsViewModelProvider).hasValue, isTrue);
    expect(_published(container).themeMode, ThemeMode.system);
    expect(fake.loadCalls, 2);
  });

  test('slideshow delay updates clamp to the supported range', () async {
    final fake = _FakeSettingsRepository();
    final container = _makeContainer(fake);
    final notifier = await _readyNotifier(container);

    await notifier.updateSlideshowControlsHideDelay(
      const Duration(seconds: 999),
    );
    expect(
      _published(container).slideshowControlsHideDelay,
      const Duration(seconds: 30),
    );
    expect(
      fake.persisted.slideshowControlsHideDelay,
      const Duration(seconds: 30),
    );

    await notifier.updateSlideshowControlsHideDelay(Duration.zero);
    expect(
      _published(container).slideshowControlsHideDelay,
      const Duration(seconds: 1),
    );
    expect(
      fake.persisted.slideshowControlsHideDelay,
      const Duration(seconds: 1),
    );
    expect(fake.slideshowSaves, [
      const Duration(seconds: 30),
      const Duration(seconds: 1),
    ]);
  });

  test(
    'failed playback write repairs disk to the confirmed snapshot',
    () async {
      final fake = _FakeSettingsRepository();
      fake.partialPlaybackFailure = true;
      fake.failures['savePlaybackSettings'] = 1;
      final container = _makeContainer(fake);
      final notifier = await _readyNotifier(container);
      final confirmed = fake.persisted.playbackSettings;

      await notifier.updateAutoplayVideos(true);

      // The surviving key landed before the failure surfaced, but the repair
      // re-persisted the confirmed snapshot so disk matches the reverted UI.
      expect(_published(container).playbackSettings.autoplayVideos, isFalse);
      expect(fake.persisted.playbackSettings.autoplayVideos, isFalse);
      expect(fake.persisted.playbackSettings, confirmed);
      expect(fake.playbackPayloads.length, 2);
      expect(fake.playbackPayloads.first.autoplayVideos, isTrue);
      expect(fake.playbackPayloads.last, confirmed);
    },
  );

  test(
    'repair failure still reverts the UI and keeps the queue usable',
    () async {
      final fake = _FakeSettingsRepository();
      fake.partialPlaybackFailure = true;
      fake.failures['savePlaybackSettings'] = 2;
      final container = _makeContainer(fake);
      final notifier = await _readyNotifier(container);

      await notifier.updateAutoplayVideos(true);

      expect(_published(container).playbackSettings.autoplayVideos, isFalse);
      // Both the write and its repair failed; the queue must still recover.
      await notifier.updateLoopVideos(true);
      expect(_published(container).playbackSettings.loopVideos, isTrue);
      expect(fake.persisted.playbackSettings.loopVideos, isTrue);
    },
  );

  test(
    'refresh with unsettled writes does not adopt the torn snapshot',
    () async {
      final fake = _FakeSettingsRepository();
      fake.saveGates['savePlaybackSettings'] = Completer<void>();
      final container = _makeContainer(fake);
      final notifier = await _readyNotifier(container);
      notifier.refreshSettleTimeout = const Duration(milliseconds: 50);
      final loadsBeforeRefresh = fake.loadCalls;

      final update = notifier.updateAutoplayVideos(true);
      expect(_published(container).playbackSettings.autoplayVideos, isTrue);

      // Simulate a torn mid-write triple visible on disk while the write hangs:
      // loop/startMuted were never chosen by the user.
      fake.persisted = fake.persisted.copyWith(
        playbackSettings: const PlaybackSettings(
          autoplayVideos: true,
          loopVideos: true,
          startMuted: true,
        ),
      );

      // The settle bound elapses with the write still gated; the caller returns
      // after a warning while the reload stays queued behind the slow write,
      // so no reload has started and the torn snapshot is never adopted.
      await notifier.refreshSettings();

      expect(fake.loadCalls, loadsBeforeRefresh);
      expect(_published(container).playbackSettings.autoplayVideos, isTrue);
      expect(_published(container).playbackSettings.loopVideos, isFalse);
      expect(_published(container).playbackSettings.startMuted, isFalse);

      fake.saveGates['savePlaybackSettings']!.complete();
      await update;
      // Let the still-queued deferred reload run.
      await notifier.refreshSettings();

      // The hung write persisted from the original confirmed baseline, so the
      // never-chosen torn values did not leak into disk or the UI.
      expect(_published(container).playbackSettings.autoplayVideos, isTrue);
      expect(_published(container).playbackSettings.loopVideos, isFalse);
      expect(_published(container).playbackSettings.startMuted, isFalse);
      expect(fake.persisted.playbackSettings.autoplayVideos, isTrue);
      expect(fake.persisted.playbackSettings.loopVideos, isFalse);
      expect(fake.persisted.playbackSettings.startMuted, isFalse);
    },
  );

  test('mutation enqueued after a refresh timeout persists in order behind the '
      'slow write', () async {
    final fake = _FakeSettingsRepository();
    fake.saveGates['saveThemeMode'] = Completer<void>();
    final container = _makeContainer(fake);
    final notifier = await _readyNotifier(container);
    notifier.refreshSettleTimeout = const Duration(milliseconds: 50);

    final slow = notifier.updateThemeMode(ThemeMode.dark);
    // Times out while the write is gated; the queue itself is untouched.
    await notifier.refreshSettings();

    // Enqueued after the timeout: must serialize behind the slow write
    // instead of running concurrently with it.
    final later = notifier.updateThumbnailDiskCache(false);
    expect(_published(container).themeMode, ThemeMode.dark);
    expect(_published(container).thumbnailDiskCacheEnabled, isFalse);

    fake.saveGates['saveThemeMode']!.complete();
    await Future.wait([slow, later]);
    // Let the still-queued deferred reload run without adopting mid-write
    // state.
    await notifier.refreshSettings();

    // No lost update: both mutations persisted, in call order.
    expect(fake.persisted.themeMode, ThemeMode.dark);
    expect(fake.persisted.thumbnailDiskCacheEnabled, isFalse);
    expect(_published(container).themeMode, ThemeMode.dark);
    expect(_published(container).thumbnailDiskCacheEnabled, isFalse);
    expect(
      fake.events.indexOf('saveThemeMode:finish'),
      lessThan(fake.events.indexOf('saveThumbnailDiskCacheEnabled:finish')),
    );
  });

  test('a second refresh after a timeout does not reload mid-write', () async {
    final fake = _FakeSettingsRepository();
    fake.saveGates['savePlaybackSettings'] = Completer<void>();
    final container = _makeContainer(fake);
    final notifier = await _readyNotifier(container);
    notifier.refreshSettleTimeout = const Duration(milliseconds: 50);
    final loadsBeforeRefresh = fake.loadCalls;

    final update = notifier.updateAutoplayVideos(true);
    fake.persisted = fake.persisted.copyWith(
      playbackSettings: const PlaybackSettings(
        autoplayVideos: true,
        loopVideos: true,
        startMuted: true,
      ),
    );

    await notifier.refreshSettings();
    await notifier.refreshSettings();

    // Both refreshes timed out while the write was gated; neither started a
    // reload concurrently with the write.
    expect(fake.loadCalls, loadsBeforeRefresh);
    expect(_published(container).playbackSettings.loopVideos, isFalse);
    expect(_published(container).playbackSettings.startMuted, isFalse);

    fake.saveGates['savePlaybackSettings']!.complete();
    await update;
    // Drain the queued deferred reloads.
    await notifier.refreshSettings();

    expect(fake.persisted.playbackSettings.autoplayVideos, isTrue);
    expect(fake.persisted.playbackSettings.loopVideos, isFalse);
    expect(fake.persisted.playbackSettings.startMuted, isFalse);
    expect(_published(container).playbackSettings.autoplayVideos, isTrue);
    expect(_published(container).playbackSettings.loopVideos, isFalse);
    expect(_published(container).playbackSettings.startMuted, isFalse);
  });

  test('a failed write is never adopted or persisted', () async {
    final fake = _FakeSettingsRepository();
    fake.failures['saveThemeMode'] = 1;
    final container = _makeContainer(fake);
    final notifier = await _readyNotifier(container);

    await notifier.updateThemeMode(ThemeMode.dark);

    expect(_published(container).themeMode, ThemeMode.system);
    expect(fake.persisted.themeMode, ThemeMode.system);

    await notifier.refreshSettings();

    expect(_published(container).themeMode, ThemeMode.system);
    expect(fake.persisted.themeMode, ThemeMode.system);
    expect((await fake.loadSettings()).themeMode, ThemeMode.system);
  });

  test('false-acked single-key save is repaired so loadSettings never returns '
      'the rejected value', () async {
    final fake = _FakeSettingsRepository();
    fake.partialSingleKeyFailure = true;
    fake.failures['saveDeleteFromSourceEnabled'] = 1;
    final container = _makeContainer(fake);
    final notifier = await _readyNotifier(container);

    await notifier.updateDeleteFromSource(true);

    // The rejected value briefly polluted the store, but the repair
    // re-persisted the confirmed value.
    expect(_published(container).deleteFromSourceEnabled, isFalse);
    expect(fake.persisted.deleteFromSourceEnabled, isFalse);

    // A later same-process load (refresh, new view-model, other consumer)
    // observes the confirmed value, never the rejected one.
    final reloaded = await fake.loadSettings();
    expect(reloaded.deleteFromSourceEnabled, isFalse);
  });

  test('repair failure is retried once and converges to confirmed', () async {
    final fake = _FakeSettingsRepository();
    final container = _makeContainer(fake);
    final notifier = await _readyNotifier(container);
    // The write lands the rejected value then throws (false-ack); the first
    // repair attempt fails on its verification load, so without the bounded
    // retry the store would keep the rejected value.
    fake.partialSingleKeyFailure = true;
    fake.failures['saveThemeMode'] = 1;
    fake.loadFailures = 1;

    await notifier.updateThemeMode(ThemeMode.dark);

    // Persist attempt + the retry's repair write; the first repair attempt
    // never reached its write (load failed), the retry re-verified and
    // re-persisted confirmed so the store converges.
    expect(fake.themeStarted, [ThemeMode.dark, ThemeMode.system]);
    expect(_published(container).themeMode, ThemeMode.system);
    expect(fake.persisted.themeMode, ThemeMode.system);

    // The queue stays usable for the mutation behind the failure.
    await notifier.updateThemeMode(ThemeMode.light);
    expect(_published(container).themeMode, ThemeMode.light);
    expect(fake.persisted.themeMode, ThemeMode.light);
  });

  test(
    'double repair failure still reverts the UI and keeps the queue usable',
    () async {
      final fake = _FakeSettingsRepository();
      final container = _makeContainer(fake);
      final notifier = await _readyNotifier(container);
      fake.partialSingleKeyFailure = true;
      fake.failures['saveThemeMode'] = 1;
      // Both the repair and its single bounded retry fail on the verification
      // load, so the divergence is logged as an error naming the affected keys
      // while the UI still reverts to confirmed.
      fake.loadFailures = 2;

      await notifier.updateThemeMode(ThemeMode.dark);

      expect(fake.themeStarted, [ThemeMode.dark]);
      expect(_published(container).themeMode, ThemeMode.system);

      // The queue stays usable for the mutation behind the failure.
      await notifier.updateThemeMode(ThemeMode.light);
      expect(_published(container).themeMode, ThemeMode.light);
      expect(fake.persisted.themeMode, ThemeMode.light);
    },
  );

  test('toggle issued during reload still persists once and survives', () async {
    final fake = _FakeSettingsRepository();
    final container = _makeContainer(fake);
    final notifier = await _readyNotifier(container);
    // Gate only the reload's load, not the initial build's.
    fake.loadGate = Completer<void>();
    final loadsBeforeRefresh = fake.loadCalls;

    final refresh = notifier.refreshSettings();
    // Wait until the reload has actually started its load.
    for (var i = 0; i < 100 && fake.loadCalls == loadsBeforeRefresh; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(fake.loadCalls, loadsBeforeRefresh + 1);

    // Issued mid-load: must not be dropped even though the published state
    // is a loading-with-previous snapshot.
    final toggle = notifier.updateThemeMode(ThemeMode.dark);
    expect(_published(container).themeMode, ThemeMode.dark);

    // The gated load completes with the old snapshot; releasing it lets the
    // reload finish, then the queued persist runs.
    fake.loadGate!.complete();
    await Future.wait([refresh, toggle]);

    // Persisted exactly once with the toggled payload and survived the reload:
    // the post-load rebase guard restored the optimistic UI instead of the
    // stale snapshot winning.
    expect(fake.themeStarted, [ThemeMode.dark]);
    expect(fake.persisted.themeMode, ThemeMode.dark);
    expect(_published(container).themeMode, ThemeMode.dark);
  });

  test(
    'toggle issued during a failing reload leaves a data state, not error',
    () async {
      final fake = _FakeSettingsRepository();
      final container = _makeContainer(fake);
      final notifier = await _readyNotifier(container);
      // The reload's load fails while the mid-reload toggle is still pending.
      fake.loadFailures = 1;
      fake.loadGate = Completer<void>();
      final loadsBeforeRefresh = fake.loadCalls;

      final refresh = notifier.refreshSettings();
      // Wait until the reload has actually started its load.
      for (var i = 0; i < 100 && fake.loadCalls == loadsBeforeRefresh; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(fake.loadCalls, loadsBeforeRefresh + 1);

      // Issued mid-load: must not be dropped even though the published state
      // is a loading-with-previous snapshot.
      final toggle = notifier.updateThemeMode(ThemeMode.dark);
      expect(_published(container).themeMode, ThemeMode.dark);

      // The gated load completes with a failure; releasing it lets the reload
      // finish in error, then the queued persist runs.
      fake.loadGate!.complete();
      await Future.wait([refresh, toggle]);

      // The successful persist republishes over the failed load, so the screen
      // shows the user's change instead of sticking on a load error.
      expect(
        container.read(settingsViewModelProvider).hasError,
        isFalse,
        reason: 'successful pending persist must clear the failed-load error',
      );
      expect(container.read(settingsViewModelProvider).hasValue, isTrue);
      expect(fake.themeStarted, [ThemeMode.dark]);
      expect(fake.persisted.themeMode, ThemeMode.dark);
      expect(_published(container).themeMode, ThemeMode.dark);
    },
  );

  test('same-value single-key update skips the queue and the write', () async {
    final fake = _FakeSettingsRepository();
    final container = _makeContainer(fake);
    final notifier = await _readyNotifier(container);
    fake.events.clear();

    // Theme is already system: re-setting it must not touch the store.
    await notifier.updateThemeMode(ThemeMode.system);
    expect(
      fake.events.where((event) => event.startsWith('saveThemeMode')),
      isEmpty,
      reason: 'no-op update must not persist',
    );
    expect(_published(container).themeMode, ThemeMode.system);
    expect(fake.persisted.themeMode, ThemeMode.system);
  });

  test('same-value playback update skips the write', () async {
    final fake = _FakeSettingsRepository();
    final container = _makeContainer(fake);
    final notifier = await _readyNotifier(container);

    // Change once so the flag differs from the default, then clear the log.
    await notifier.updateAutoplayVideos(true);
    expect(_published(container).playbackSettings.autoplayVideos, isTrue);
    fake.events.clear();
    fake.playbackPayloads.clear();

    // Re-setting the current playback snapshot must not persist again.
    await notifier.updateAutoplayVideos(true);
    expect(
      fake.events.where((event) => event.startsWith('savePlaybackSettings')),
      isEmpty,
      reason: 'no-op playback update must not persist',
    );
    expect(fake.playbackPayloads, isEmpty);
  });

  test('same-value update still enqueues while a write is pending', () async {
    final fake = _FakeSettingsRepository();
    final container = _makeContainer(fake);
    final notifier = await _readyNotifier(container);

    // Gate the first write so it stays pending while the second is issued.
    fake.saveGates['saveThemeMode'] = Completer<void>();
    final first = notifier.updateThemeMode(ThemeMode.dark);
    // Optimistic value is now dark; the seemingly redundant second update
    // must stay queued because the in-flight write may still fail.
    final second = notifier.updateThemeMode(ThemeMode.dark);
    fake.saveGates['saveThemeMode']!.complete();
    await Future.wait([first, second]);

    expect(fake.themeStarted, [ThemeMode.dark, ThemeMode.dark]);
    expect(fake.persisted.themeMode, ThemeMode.dark);
  });

  test('same-value update persists again after double repair failure '
      'and skips once reconverged', () async {
    final fake = _FakeSettingsRepository()..partialPlaybackFailure = true;
    final container = _makeContainer(fake);
    final notifier = await _readyNotifier(container);

    // The persist fails after landing on disk and both unconditional
    // playback repairs fail too: the store may still hold the rejected
    // value, so the tracker must treat it as diverged.
    fake.failures['savePlaybackSettings'] = 3;
    await notifier.updateAutoplayVideos(true);
    // One persist plus two unconditional repairs, all failing: the store is
    // treated as diverged even though the last partial repair payload
    // happens to match confirmed again.
    expect(fake.playbackPayloads.length, 3);
    expect(_published(container).playbackSettings.autoplayVideos, isFalse);

    // Same value as confirmed must still be re-persisted: it reconverges
    // the store instead of being skipped.
    fake.events.clear();
    await notifier.updateAutoplayVideos(false);
    expect(
      fake.events.where((event) => event.startsWith('savePlaybackSettings')),
      isNotEmpty,
      reason: 'diverged store must be reconverged, not skipped',
    );
    expect(fake.persisted.playbackSettings.autoplayVideos, isFalse);

    // The successful persist reconverged the store: the next same-value
    // update is a genuine no-op and skips the write.
    fake.events.clear();
    fake.playbackPayloads.clear();
    await notifier.updateAutoplayVideos(false);
    expect(
      fake.events.where((event) => event.startsWith('savePlaybackSettings')),
      isEmpty,
      reason: 'reconverged store allows the skip again',
    );
    expect(fake.playbackPayloads, isEmpty);
  });

  test(
    'same-value single-key update persists again while its key diverges',
    () async {
      final fake = _FakeSettingsRepository();
      final container = _makeContainer(fake);
      final notifier = await _readyNotifier(container);

      // The persist fails and both repair reads fail too, so the theme key
      // is treated as diverged even though the store never changed.
      fake.failures['saveThemeMode'] = 1;
      fake.loadFailures = 2;
      await notifier.updateThemeMode(ThemeMode.dark);
      expect(fake.themeStarted, [ThemeMode.dark]);
      expect(_published(container).themeMode, ThemeMode.system);

      // Same value as confirmed must still be re-persisted for this key.
      fake.events.clear();
      await notifier.updateThemeMode(ThemeMode.system);
      expect(
        fake.events.where((event) => event.startsWith('saveThemeMode')),
        isNotEmpty,
        reason: 'diverged single-key update must reconverge, not skip',
      );
      expect(fake.themeStarted, [ThemeMode.dark, ThemeMode.system]);

      // Reconverged: the next same-value update skips the write again.
      fake.events.clear();
      await notifier.updateThemeMode(ThemeMode.system);
      expect(
        fake.events.where((event) => event.startsWith('saveThemeMode')),
        isEmpty,
        reason: 'reconverged key allows the skip again',
      );
    },
  );

  test(
    'same-value playback update still enqueues while a write is pending',
    () async {
      final fake = _FakeSettingsRepository();
      final container = _makeContainer(fake);
      final notifier = await _readyNotifier(container);

      // Gate the first playback write so it stays pending.
      fake.saveGates['savePlaybackSettings'] = Completer<void>();
      final first = notifier.updateAutoplayVideos(true);
      // Optimistic playback is now enabled; the seemingly redundant second
      // update must stay queued because the in-flight write may still fail.
      final second = notifier.updateAutoplayVideos(true);
      fake.saveGates['savePlaybackSettings']!.complete();
      await Future.wait([first, second]);

      expect(fake.playbackPayloads.length, 2);
      expect(fake.persisted.playbackSettings.autoplayVideos, isTrue);
    },
  );
}
