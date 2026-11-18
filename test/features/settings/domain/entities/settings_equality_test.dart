import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/models/media_lookup_mode.dart';
import 'package:media_fast_view/core/models/video_frame_lookup_precision.dart';
import 'package:media_fast_view/features/settings/domain/entities/app_settings.dart';
import 'package:media_fast_view/features/settings/domain/entities/playback_settings.dart';

void main() {
  group('PlaybackSettings equality', () {
    test('identical field values compare equal with matching hash codes',
        () {
      const first = PlaybackSettings(
        autoplayVideos: true,
        loopVideos: false,
        startMuted: true,
      );
      const second = PlaybackSettings(
        autoplayVideos: true,
        loopVideos: false,
        startMuted: true,
      );
      expect(first, second);
      expect(first.hashCode, second.hashCode);
    });

    test('each field participates in equality', () {
      const base = PlaybackSettings.initial();
      expect(
        base.copyWith(autoplayVideos: true),
        isNot(base),
      );
      expect(base.copyWith(loopVideos: true), isNot(base));
      expect(base.copyWith(startMuted: true), isNot(base));
    });

    test('copyWith without arguments preserves equality', () {
      const base = PlaybackSettings(
        autoplayVideos: true,
        loopVideos: true,
        startMuted: true,
      );
      expect(base.copyWith(), base);
    });
  });

  group('AppSettings equality', () {
    test('identical snapshots compare equal with matching hash codes', () {
      const first = AppSettings.initial();
      const second = AppSettings.initial();
      expect(first, second);
      expect(first.hashCode, second.hashCode);
    });

    test('copyWith without arguments preserves equality', () {
      const base = AppSettings.initial();
      expect(base.copyWith(), base);
    });

    test('each field participates in equality', () {
      const base = AppSettings.initial();
      expect(base.copyWith(themeMode: ThemeMode.dark), isNot(base));
      expect(
        base.copyWith(thumbnailDiskCacheEnabled: false),
        isNot(base),
      );
      expect(
        base.copyWith(imageLookupHistoryEnabled: true),
        isNot(base),
      );
      expect(
        base.copyWith(mediaLookupMode: MediaLookupMode.videoFromFrame),
        isNot(base),
      );
      expect(
        base.copyWith(
          videoFrameLookupPrecision: VideoFrameLookupPrecision.maximum,
        ),
        isNot(base),
      );
      expect(base.copyWith(deleteFromSourceEnabled: true), isNot(base));
      expect(
        base.copyWith(
          playbackSettings: base.playbackSettings.copyWith(loopVideos: true),
        ),
        isNot(base),
      );
      // An equal-but-not-identical nested snapshot keeps the parent equal.
      expect(
        base.copyWith(
          playbackSettings: const PlaybackSettings.initial(),
        ),
        base,
      );
      // The type guards reject non-entity objects instead of throwing.
      expect(base == Object(), isFalse);
      // ignore: unrelated_type_equality_checks
      expect(base.playbackSettings == Object(), isFalse);
      expect(
        base.copyWith(autoNavigateSiblingDirectories: true),
        isNot(base),
      );
      expect(
        base.copyWith(navigateToSiblingAfterDirectoryDelete: true),
        isNot(base),
      );
      expect(
        base.copyWith(showDirectoryTaggedMediaCounts: true),
        isNot(base),
      );
      expect(
        base.copyWith(
          slideshowControlsHideDelay: const Duration(seconds: 7),
        ),
        isNot(base),
      );
    });
  });
}
