import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/settings/data/repositories/settings_repository_impl.dart';
import 'package:media_fast_view/features/settings/domain/entities/playback_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

const MethodChannel _preferencesChannel = MethodChannel(
  'plugins.flutter.io/shared_preferences',
);

const String _autoplayKey = 'flutter.video_autoplay_enabled';
const String _loopKey = 'flutter.video_loop_enabled';
const String _startMutedKey = 'flutter.video_start_muted';

/// Waits until [condition] holds, failing the test on timeout.
Future<void> _waitFor(bool Function() condition) async {
  for (var i = 0; i < 200; i++) {
    if (condition()) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  throw StateError('Timed out waiting for condition.');
}

/// Flushes the event loop without wall-clock delays so not-yet-settled
/// asserts are deterministic: pending futures and microtasks run, but no
/// gated write can complete.
Future<void> _pumpEventLoop([int turns = 10]) async {
  for (var i = 0; i < turns; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Map<String, Object> backing;
  late List<String> startedWrites;
  late Map<String, Completer<void>> writeGates;
  late Set<String> falseAcks;
  late Map<String, Object> thrownErrors;

  setUp(() {
    backing = <String, Object>{};
    startedWrites = <String>[];
    writeGates = <String, Completer<void>>{};
    falseAcks = <String>{};
    thrownErrors = <String, Object>{};
    SharedPreferences.resetStatic();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_preferencesChannel, (call) async {
          switch (call.method) {
            case 'getAll':
              return Map<String, Object>.from(backing);
            case 'setBool':
              final args = call.arguments as Map<Object?, Object?>;
              final key = args['key'] as String;
              final value = args['value'] as bool;
              startedWrites.add(key);
              final gate = writeGates[key];
              if (gate != null) {
                await gate.future;
              }
              final error = thrownErrors[key];
              if (error != null) {
                throw error;
              }
              if (falseAcks.contains(key)) {
                return false;
              }
              backing[key] = value;
              return true;
            case 'setInt':
            case 'setString':
              final args = call.arguments as Map<Object?, Object?>;
              final key = args['key'] as String;
              final value = args['value'] as Object;
              startedWrites.add(key);
              final gate = writeGates[key];
              if (gate != null) {
                await gate.future;
              }
              final error = thrownErrors[key];
              if (error != null) {
                throw error;
              }
              if (falseAcks.contains(key)) {
                return false;
              }
              backing[key] = value;
              return true;
            case 'remove':
              final args = call.arguments as Map<Object?, Object?>;
              final key = args['key'] as String;
              backing.remove(key);
              return true;
            default:
              throw PlatformException(
                code: 'unsupported',
                message: 'Unexpected method ${call.method}',
              );
          }
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_preferencesChannel, null);
      SharedPreferences.resetStatic();
    });
  });

  test(
    'playback writes start together and the save settles after every ack',
    () async {
      for (final key in [_autoplayKey, _loopKey, _startMutedKey]) {
        writeGates[key] = Completer<void>();
      }
      const repository = SettingsRepositoryImpl();
      var settled = false;
      final pending = repository
          .savePlaybackSettings(
            const PlaybackSettings(
              autoplayVideos: true,
              loopVideos: true,
              startMuted: true,
            ),
          )
          .then<void>((_) {
            settled = true;
          });

      await _waitFor(() => startedWrites.length == 3);
      expect(
        startedWrites.toSet(),
        {_autoplayKey, _loopKey, _startMutedKey},
      );
      expect(settled, isFalse);

      // Two acknowledgements are not enough: the save must wait for all three.
      writeGates[_autoplayKey]!.complete();
      writeGates[_loopKey]!.complete();
      // Deterministic: await the completed gate futures, then pump the event
      // loop so the two gated writes apply. No wall-clock polling: the third
      // write stays gated, so the save cannot settle yet.
      await Future.wait([
        writeGates[_autoplayKey]!.future,
        writeGates[_loopKey]!.future,
      ]);
      await _pumpEventLoop(20);
      expect(backing[_autoplayKey], isTrue);
      expect(backing[_loopKey], isTrue);
      expect(settled, isFalse);

      writeGates[_startMutedKey]!.complete();
      await pending;
      expect(settled, isTrue);
      expect(backing[_autoplayKey], isTrue);
      expect(backing[_loopKey], isTrue);
      expect(backing[_startMutedKey], isTrue);
    },
  );

  test('persisted playback values reach the backing storage', () async {
    const repository = SettingsRepositoryImpl();

    await repository.savePlaybackSettings(
      const PlaybackSettings(
        autoplayVideos: true,
        loopVideos: false,
        startMuted: true,
      ),
    );
    final settings = await repository.loadSettings();

    expect(backing[_autoplayKey], isTrue);
    expect(backing[_loopKey], isFalse);
    expect(backing[_startMutedKey], isTrue);
    expect(settings.playbackSettings.autoplayVideos, isTrue);
    expect(settings.playbackSettings.loopVideos, isFalse);
    expect(settings.playbackSettings.startMuted, isTrue);
  });

  test('a false acknowledgement fails the playback save', () async {
    falseAcks.add(_loopKey);
    const repository = SettingsRepositoryImpl();

    await expectLater(
      repository.savePlaybackSettings(
        const PlaybackSettings(
          autoplayVideos: true,
          loopVideos: true,
          startMuted: true,
        ),
      ),
      throwsA(isA<StateError>()),
    );

    // Every write was still attempted before the save settled.
    expect(
      startedWrites.toSet(),
      {_autoplayKey, _loopKey, _startMutedKey},
    );
  });

  test('a thrown write failure propagates after every write settles',
      () async {
    thrownErrors[_autoplayKey] = PlatformException(code: 'disk-gone');
    for (final key in [_loopKey, _startMutedKey]) {
      writeGates[key] = Completer<void>();
    }
    const repository = SettingsRepositoryImpl();
    var settled = false;
    final pending = repository.savePlaybackSettings(
      const PlaybackSettings(
        autoplayVideos: true,
        loopVideos: true,
        startMuted: true,
      ),
    );
    unawaited(
      pending.then<void>(
        (_) {
          settled = true;
        },
        onError: (_) {
          settled = true;
        },
      ),
    );

    await _waitFor(() => startedWrites.length == 3);
    // The immediate throw must not settle the save while writes are pending.
    await _pumpEventLoop();
    expect(settled, isFalse);

    writeGates[_loopKey]!.complete();
    writeGates[_startMutedKey]!.complete();
    await expectLater(pending, throwsA(isA<PlatformException>()));
    expect(settled, isTrue);
  });
}
