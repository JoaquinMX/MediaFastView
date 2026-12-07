import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media_library/domain/entities/media_entity.dart';
import '../../../../shared/utils/playback_speed_policy.dart';
import '../../../../shared/utils/tag_mutation_service.dart';
import '../../../tagging/domain/entities/tag_entity.dart';
import '../../../settings/domain/entities/playback_settings.dart';
import '../../../../shared/providers/settings_providers.dart';

/// Sealed class representing the state of slideshow.
sealed class SlideshowState {
  const SlideshowState();
}

/// Slideshow idle state.
class SlideshowIdle extends SlideshowState {
  const SlideshowIdle();
}

/// Slideshow playing state.
class SlideshowPlaying extends SlideshowState {
  const SlideshowPlaying({
    required this.currentIndex,
    required this.isPlaying,
    required this.isLooping,
    required this.isVideoLooping,
    required this.isMuted,
    required this.progress,
    this.currentPosition = Duration.zero,
    this.totalDuration = Duration.zero,
    required this.isShuffleEnabled,
    required this.imageDisplayDuration,
    required this.playbackSpeed,
    this.structureRevision = 0,
  });

  final int currentIndex;
  final bool isPlaying;
  final bool isLooping;
  final bool isVideoLooping;
  final bool isMuted;
  final double progress;
  final Duration currentPosition;
  final Duration totalDuration;
  final bool isShuffleEnabled;
  final Duration imageDisplayDuration;
  final double playbackSpeed;

  /// Structural revision counter (see [SlideshowViewModel.structuralKey]).
  ///
  /// Progress-only publications ([SlideshowViewModel.updateProgress],
  /// [SlideshowViewModel.updateVideoPosition],
  /// [SlideshowViewModel.updateVideoDuration]) preserve this value so that
  /// structural selectors do not rebuild on ticks. Every structural mutation
  /// (navigation, tag revision, deletion, shuffle, playback toggles) bumps it.
  final int structureRevision;

  SlideshowPlaying copyWith({
    int? currentIndex,
    bool? isPlaying,
    bool? isLooping,
    bool? isVideoLooping,
    bool? isMuted,
    double? progress,
    Duration? currentPosition,
    Duration? totalDuration,
    bool? isShuffleEnabled,
    Duration? imageDisplayDuration,
    double? playbackSpeed,
    int? structureRevision,
  }) {
    return SlideshowPlaying(
      currentIndex: currentIndex ?? this.currentIndex,
      isPlaying: isPlaying ?? this.isPlaying,
      isLooping: isLooping ?? this.isLooping,
      isVideoLooping: isVideoLooping ?? this.isVideoLooping,
      isMuted: isMuted ?? this.isMuted,
      progress: progress ?? this.progress,
      currentPosition: currentPosition ?? this.currentPosition,
      totalDuration: totalDuration ?? this.totalDuration,
      isShuffleEnabled: isShuffleEnabled ?? this.isShuffleEnabled,
      imageDisplayDuration: imageDisplayDuration ?? this.imageDisplayDuration,
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      structureRevision: structureRevision ?? this.structureRevision,
    );
  }
}

/// Slideshow paused state.
class SlideshowPaused extends SlideshowState {
  const SlideshowPaused({
    required this.currentIndex,
    required this.isLooping,
    required this.isVideoLooping,
    required this.isMuted,
    required this.progress,
    required this.isShuffleEnabled,
    required this.imageDisplayDuration,
    required this.playbackSpeed,
    this.structureRevision = 0,
  });

  final int currentIndex;
  final bool isLooping;
  final bool isVideoLooping;
  final bool isMuted;
  final double progress;
  final bool isShuffleEnabled;
  final Duration imageDisplayDuration;
  final double playbackSpeed;

  /// Structural revision counter, mirroring [SlideshowPlaying.structureRevision].
  final int structureRevision;
}

/// Slideshow finished state.
class SlideshowFinished extends SlideshowState {
  const SlideshowFinished();
}

/// ViewModel for managing slideshow state and operations.
class SlideshowViewModel extends StateNotifier<SlideshowState> {
  SlideshowViewModel(
    this._mediaList, {
    required TagMutationService tagMutationService,
    required PlaybackSettings playbackSettings,
  }) : _tagMutationService = tagMutationService,
       _playbackSettings = playbackSettings,
       super(const SlideshowIdle()) {
    if (_mediaList.isNotEmpty) {
      _initializeSlideshow();
    }
  }

  final List<MediaEntity> _mediaList;
  final TagMutationService _tagMutationService;
  final PlaybackSettings _playbackSettings;
  Timer? _timer;
  final Random _random = Random();
  bool _isShuffleEnabled = false;
  Duration _imageDisplayDuration = const Duration(seconds: 5);
  double _playbackSpeed = 1.0;
  List<int> _playOrder = [];
  static const Duration _progressInterval = Duration(milliseconds: 100);

  /// Structural revision bumped on every structural mutation (navigation, tag
  /// revision, deletion, shuffle, playback toggles). Published into
  /// [SlideshowPlaying.structureRevision]/[SlideshowPaused.structureRevision]
  /// so structural selectors observe media replacement/tag revision/deletion/
  /// shuffle changes that [SlideshowViewModel.currentIndex] alone cannot
  /// distinguish. Progress-only publications never bump it.
  int _structureRevision = 0;

  /// Bounded cadence for coalesced video-sample publication. Video listeners
  /// fire at decoder rate; samples are published leading-edge immediately and
  /// then at most once per window, keeping state emissions bounded while
  /// progress controls stay live. Seek, control and terminal updates bypass
  /// the window via [immediate] publishes.
  static const Duration _videoPublishInterval = Duration(milliseconds: 100);
  Timer? _videoWindowTimer;
  double? _pendingProgress;
  Duration? _pendingPosition;
  Duration? _pendingDuration;

  double get _imageProgressIncrement {
    final durationMs = _imageDisplayDuration.inMilliseconds;
    if (durationMs <= 0) {
      return 1.0;
    }
    return _progressInterval.inMilliseconds / durationMs;
  }

  int get currentIndex {
    final index = switch (state) {
      SlideshowPlaying(:final currentIndex) => currentIndex,
      SlideshowPaused(:final currentIndex) => currentIndex,
      _ => 0,
    };

    if (_playOrder.isEmpty) {
      return index;
    }

    if (index < 0) {
      return 0;
    }

    if (index >= _playOrder.length) {
      return _playOrder.length - 1;
    }

    return index;
  }

  Future<TagMutationResult> toggleTag(TagEntity tag) async {
    final media = currentMedia;
    if (media == null) {
      return const TagMutationResult(outcome: TagMutationOutcome.unchanged);
    }

    // Capture the target identity before the await: a concurrent deletion
    // or navigation during the mutation must not retarget the in-place
    // write. The slot is resolved by identity after the await, so a target
    // that survived with a shifted index still refreshes; a removed target
    // (no matching id) still drops the in-place write.
    final targetId = media.id;

    final result = await _tagMutationService.toggleTagForMedia(media, tag);

    // Resolve the write slot by identity: the captured index may be stale
    // when an earlier item was removed mid-await. Only drop the write when
    // the target itself is gone. The result is returned on all paths.
    if (result.updatedMedia != null) {
      final slot = _mediaList.indexWhere((m) => m.id == targetId);
      if (slot >= 0) {
        _mediaList[slot] = result.updatedMedia!;
        _emitStateUpdate();
      }
    }

    return result;
  }

  bool get isPlaying =>
      state is SlideshowPlaying && (state as SlideshowPlaying).isPlaying;
  bool get isLooping => switch (state) {
    SlideshowPlaying(:final isLooping) => isLooping,
    SlideshowPaused(:final isLooping) => isLooping,
    _ => false,
  };
  bool get isVideoLooping => switch (state) {
    SlideshowPlaying(:final isVideoLooping) => isVideoLooping,
    SlideshowPaused(:final isVideoLooping) => isVideoLooping,
    _ => false,
  };
  bool get isMuted => switch (state) {
    SlideshowPlaying(:final isMuted) => isMuted,
    SlideshowPaused(:final isMuted) => isMuted,
    _ => false,
  };
  double get playbackSpeed => switch (state) {
    SlideshowPlaying(:final playbackSpeed) => playbackSpeed,
    SlideshowPaused(:final playbackSpeed) => playbackSpeed,
    _ => _playbackSpeed,
  };

  MediaEntity? get currentMedia {
    if (_mediaList.isEmpty || _playOrder.isEmpty) {
      return null;
    }
    final orderIndex = currentIndex;
    if (orderIndex < 0 || orderIndex >= _playOrder.length) {
      return null;
    }
    final mediaIndex = _playOrder[orderIndex];
    if (mediaIndex < 0 || mediaIndex >= _mediaList.length) {
      return null;
    }
    return _mediaList[mediaIndex];
  }

  int get totalItems =>
      _playOrder.isNotEmpty ? _playOrder.length : _mediaList.length;

  /// Live view of the slideshow media in play order terms.
  ///
  /// The family provider keys on this [List] instance identity, so structural
  /// change signals travel through [structureRevision], not through a new
  /// list object. Callers must not mutate the returned list.
  List<MediaEntity> get mediaList => _mediaList;

  void _emitStateUpdate() {
    // Tag revisions mutate [_mediaList] in place without touching any state
    // field, so the revision bump is the only signal structural selectors
    // (which cannot see the list) observe. Deliberately a fresh state
    // instance: identity change is the notification.
    _discardVideoPending();
    final revision = ++_structureRevision;
    state = switch (state) {
      SlideshowPlaying(
        :final currentIndex,
        :final isPlaying,
        :final isLooping,
        :final isVideoLooping,
        :final isMuted,
        :final progress,
        :final currentPosition,
        :final totalDuration,
        :final isShuffleEnabled,
        :final imageDisplayDuration,
        :final playbackSpeed,
      ) =>
        SlideshowPlaying(
          currentIndex: currentIndex,
          isPlaying: isPlaying,
          isLooping: isLooping,
          isVideoLooping: isVideoLooping,
          isMuted: isMuted,
          progress: progress,
          currentPosition: currentPosition,
          totalDuration: totalDuration,
          isShuffleEnabled: isShuffleEnabled,
          imageDisplayDuration: imageDisplayDuration,
          playbackSpeed: playbackSpeed,
          structureRevision: revision,
        ),
      SlideshowPaused(
        :final currentIndex,
        :final isLooping,
        :final isVideoLooping,
        :final isMuted,
        :final progress,
        :final isShuffleEnabled,
        :final imageDisplayDuration,
        :final playbackSpeed,
      ) =>
        SlideshowPaused(
          currentIndex: currentIndex,
          isLooping: isLooping,
          isVideoLooping: isVideoLooping,
          isMuted: isMuted,
          progress: progress,
          isShuffleEnabled: isShuffleEnabled,
          imageDisplayDuration: imageDisplayDuration,
          playbackSpeed: playbackSpeed,
          structureRevision: revision,
        ),
      _ => state,
    };
  }

  void _initializeSlideshow() {
    _rebuildPlayOrder();
    _discardVideoPending();
    state = SlideshowPaused(
      currentIndex: 0,
      isLooping: false,
      isVideoLooping: false,
      isMuted: _playbackSettings.startMuted,
      progress: 0.0,
      isShuffleEnabled: _isShuffleEnabled,
      imageDisplayDuration: _imageDisplayDuration,
      playbackSpeed: _playbackSpeed,
      structureRevision: ++_structureRevision,
    );
  }

  /// Starts the slideshow.
  void startSlideshow() {
    if (_mediaList.isEmpty) return;
    if (_playOrder.isEmpty) {
      _rebuildPlayOrder();
    }
    if (_playOrder.isEmpty) return;

    _discardVideoPending();
    state = SlideshowPlaying(
      currentIndex: currentIndex,
      isPlaying: true,
      isLooping: isLooping,
      isVideoLooping: isVideoLooping,
      isMuted: isMuted,
      progress: 0.0,
      isShuffleEnabled: _isShuffleEnabled,
      imageDisplayDuration: _imageDisplayDuration,
      playbackSpeed: _playbackSpeed,
      structureRevision: ++_structureRevision,
    );

    _startTimer();
  }

  /// Pauses the slideshow.
  void pauseSlideshow() {
    _timer?.cancel();
    _discardVideoPending();
    final revision = ++_structureRevision;
    state = switch (state) {
      SlideshowPlaying(
        :final currentIndex,
        :final isLooping,
        :final isVideoLooping,
        :final isMuted,
        :final progress,
      ) =>
        SlideshowPaused(
          currentIndex: currentIndex,
          isLooping: isLooping,
          isVideoLooping: isVideoLooping,
          isMuted: isMuted,
          progress: progress,
          isShuffleEnabled: _isShuffleEnabled,
          imageDisplayDuration: _imageDisplayDuration,
          playbackSpeed: _playbackSpeed,
          structureRevision: revision,
        ),
      _ => state,
    };
  }

  /// Resumes the slideshow.
  void resumeSlideshow() {
    if (_mediaList.isEmpty) return;

    _discardVideoPending();
    final revision = ++_structureRevision;
    state = switch (state) {
      SlideshowPaused(
        :final currentIndex,
        :final isLooping,
        :final isVideoLooping,
        :final isMuted,
        :final progress,
      ) =>
        SlideshowPlaying(
          currentIndex: currentIndex,
          isPlaying: true,
          isLooping: isLooping,
          isVideoLooping: isVideoLooping,
          isMuted: isMuted,
          progress: progress,
          isShuffleEnabled: _isShuffleEnabled,
          imageDisplayDuration: _imageDisplayDuration,
          playbackSpeed: _playbackSpeed,
          structureRevision: revision,
        ),
      _ => state,
    };

    _startTimer();
  }

  /// Stops the slideshow.
  void stopSlideshow() {
    _timer?.cancel();
    _discardVideoPending();
    state = const SlideshowIdle();
  }

  /// Goes to the next item in the slideshow.
  void nextItem() {
    if (_mediaList.isEmpty || _playOrder.isEmpty) return;

    final nextIndex = (currentIndex + 1) % _playOrder.length;
    if (nextIndex == 0 && !isLooping) {
      // End of slideshow
      _timer?.cancel();
      state = const SlideshowFinished();
      return;
    }

    _goToIndex(nextIndex);
  }

  /// Goes to the previous item in the slideshow.
  void previousItem() {
    if (_mediaList.isEmpty || _playOrder.isEmpty) return;

    final prevIndex = currentIndex > 0
        ? currentIndex - 1
        : _playOrder.length - 1;
    _goToIndex(prevIndex);
  }

  /// Goes to a specific index in the slideshow.
  void goToIndex(int index) {
    if (index < 0 || index >= _playOrder.length) return;
    _goToIndex(index);
  }

  void _goToIndex(int index) {
    final wasPlaying = isPlaying;
    _timer?.cancel();
    _discardVideoPending();
    _playbackSpeed = playbackSpeed;
    final revision = ++_structureRevision;

    state = switch (state) {
      SlideshowPlaying(
        :final isLooping,
        :final isVideoLooping,
        :final isMuted,
      ) =>
        SlideshowPlaying(
          currentIndex: index,
          isPlaying: wasPlaying,
          isLooping: isLooping,
          isVideoLooping: isVideoLooping,
          isMuted: isMuted,
          progress: 0.0,
          isShuffleEnabled: _isShuffleEnabled,
          imageDisplayDuration: _imageDisplayDuration,
          playbackSpeed: _playbackSpeed,
          structureRevision: revision,
        ),
      SlideshowPaused(
        :final isLooping,
        :final isVideoLooping,
        :final isMuted,
      ) =>
        SlideshowPaused(
          currentIndex: index,
          isLooping: isLooping,
          isVideoLooping: isVideoLooping,
          isMuted: isMuted,
          progress: 0.0,
          isShuffleEnabled: _isShuffleEnabled,
          imageDisplayDuration: _imageDisplayDuration,
          playbackSpeed: _playbackSpeed,
          structureRevision: revision,
        ),
      _ =>
        wasPlaying
            ? SlideshowPlaying(
                currentIndex: index,
                isPlaying: wasPlaying,
                isLooping: false,
                isVideoLooping: isVideoLooping,
                isMuted: false,
                progress: 0.0,
                isShuffleEnabled: _isShuffleEnabled,
                imageDisplayDuration: _imageDisplayDuration,
                playbackSpeed: _playbackSpeed,
                structureRevision: revision,
              )
            : SlideshowPaused(
                currentIndex: index,
                isLooping: false,
                isVideoLooping: isVideoLooping,
                isMuted: false,
                progress: 0.0,
                isShuffleEnabled: _isShuffleEnabled,
                imageDisplayDuration: _imageDisplayDuration,
                playbackSpeed: _playbackSpeed,
                structureRevision: revision,
              ),
    };

    if (wasPlaying) {
      _startTimer();
    }
  }

  /// Removes the current item from the slideshow after it has been deleted
  /// from disk, advancing to the next item. Returns `false` when the slideshow
  /// becomes empty (the screen should close).
  bool removeCurrentItem() {
    if (_mediaList.isEmpty || _playOrder.isEmpty) return false;

    final orderIndex = currentIndex;
    if (orderIndex < 0 || orderIndex >= _playOrder.length) return false;
    final mediaIndex = _playOrder[orderIndex];
    if (mediaIndex < 0 || mediaIndex >= _mediaList.length) return false;

    _timer?.cancel();
    _mediaList.removeAt(mediaIndex);

    if (_mediaList.isEmpty) {
      _playOrder = <int>[];
      _discardVideoPending();
      state = const SlideshowFinished();
      return false;
    }

    // Preserve the survivor order the user was seeing: drop only the removed
    // play-order entry and shift indices above it down by one. A full rebuild
    // (with reshuffle) is only a fallback for an inconsistent order.
    _playOrder.removeAt(orderIndex);
    for (var i = 0; i < _playOrder.length; i++) {
      if (_playOrder[i] > mediaIndex) {
        _playOrder[i] = _playOrder[i] - 1;
      }
    }
    if (_playOrder.length != _mediaList.length ||
        _playOrder.any((entry) => entry < 0 || entry >= _mediaList.length) ||
        _playOrder.toSet().length != _playOrder.length) {
      _rebuildPlayOrder();
    }
    final newIndex = orderIndex.clamp(0, _playOrder.length - 1);
    _goToIndex(newIndex);
    return true;
  }

  /// Toggles loop mode.
  void toggleLoop() {
    _discardVideoPending();
    final revision = ++_structureRevision;
    state = switch (state) {
      SlideshowPlaying(
        :final currentIndex,
        :final isPlaying,
        :final isLooping,
        :final isVideoLooping,
        :final isMuted,
        :final progress,
        :final currentPosition,
        :final totalDuration,
        :final isShuffleEnabled,
        :final imageDisplayDuration,
        :final playbackSpeed,
      ) =>
        SlideshowPlaying(
          currentIndex: currentIndex,
          isPlaying: isPlaying,
          isLooping: !isLooping,
          isVideoLooping: isVideoLooping,
          isMuted: isMuted,
          progress: progress,
          currentPosition: currentPosition,
          totalDuration: totalDuration,
          isShuffleEnabled: isShuffleEnabled,
          imageDisplayDuration: imageDisplayDuration,
          playbackSpeed: playbackSpeed,
          structureRevision: revision,
        ),
      SlideshowPaused(
        :final currentIndex,
        :final isLooping,
        :final isVideoLooping,
        :final isMuted,
        :final progress,
        :final isShuffleEnabled,
        :final imageDisplayDuration,
        :final playbackSpeed,
      ) =>
        SlideshowPaused(
          currentIndex: currentIndex,
          isLooping: !isLooping,
          isVideoLooping: isVideoLooping,
          isMuted: isMuted,
          progress: progress,
          isShuffleEnabled: isShuffleEnabled,
          imageDisplayDuration: imageDisplayDuration,
          playbackSpeed: playbackSpeed,
          structureRevision: revision,
        ),
      _ => state,
    };
  }

  /// Toggles looping for the current video item without advancing the slideshow.
  void toggleVideoLoop() {
    _discardVideoPending();
    final revision = ++_structureRevision;
    state = switch (state) {
      SlideshowPlaying(
        :final currentIndex,
        :final isPlaying,
        :final isLooping,
        :final isVideoLooping,
        :final isMuted,
        :final progress,
        :final currentPosition,
        :final totalDuration,
        :final isShuffleEnabled,
        :final imageDisplayDuration,
        :final playbackSpeed,
      ) =>
        SlideshowPlaying(
          currentIndex: currentIndex,
          isPlaying: isPlaying,
          isLooping: isLooping,
          isVideoLooping: !isVideoLooping,
          isMuted: isMuted,
          progress: progress,
          currentPosition: currentPosition,
          totalDuration: totalDuration,
          isShuffleEnabled: isShuffleEnabled,
          imageDisplayDuration: imageDisplayDuration,
          playbackSpeed: playbackSpeed,
          structureRevision: revision,
        ),
      SlideshowPaused(
        :final currentIndex,
        :final isLooping,
        :final isVideoLooping,
        :final isMuted,
        :final progress,
        :final isShuffleEnabled,
        :final imageDisplayDuration,
        :final playbackSpeed,
      ) =>
        SlideshowPaused(
          currentIndex: currentIndex,
          isLooping: isLooping,
          isVideoLooping: !isVideoLooping,
          isMuted: isMuted,
          progress: progress,
          isShuffleEnabled: isShuffleEnabled,
          imageDisplayDuration: imageDisplayDuration,
          playbackSpeed: playbackSpeed,
          structureRevision: revision,
        ),
      _ => state,
    };
  }

  /// Toggles mute state.
  void toggleMute() {
    _discardVideoPending();
    final revision = ++_structureRevision;
    state = switch (state) {
      SlideshowPlaying(
        :final currentIndex,
        :final isPlaying,
        :final isLooping,
        :final isVideoLooping,
        :final isMuted,
        :final progress,
        :final currentPosition,
        :final totalDuration,
        :final isShuffleEnabled,
        :final imageDisplayDuration,
        :final playbackSpeed,
      ) =>
        SlideshowPlaying(
          currentIndex: currentIndex,
          isPlaying: isPlaying,
          isLooping: isLooping,
          isVideoLooping: isVideoLooping,
          isMuted: !isMuted,
          progress: progress,
          currentPosition: currentPosition,
          totalDuration: totalDuration,
          isShuffleEnabled: isShuffleEnabled,
          imageDisplayDuration: imageDisplayDuration,
          playbackSpeed: playbackSpeed,
          structureRevision: revision,
        ),
      SlideshowPaused(
        :final currentIndex,
        :final isLooping,
        :final isVideoLooping,
        :final isMuted,
        :final progress,
        :final isShuffleEnabled,
        :final imageDisplayDuration,
        :final playbackSpeed,
      ) =>
        SlideshowPaused(
          currentIndex: currentIndex,
          isLooping: isLooping,
          isVideoLooping: isVideoLooping,
          isMuted: !isMuted,
          progress: progress,
          isShuffleEnabled: isShuffleEnabled,
          imageDisplayDuration: imageDisplayDuration,
          playbackSpeed: playbackSpeed,
          structureRevision: revision,
        ),
      _ => state,
    };
  }

  /// Updates playback speed for video items.
  void setPlaybackSpeed(double speed) {
    final normalizedSpeed = PlaybackSpeedPolicy.normalize(speed);
    if (normalizedSpeed == null || normalizedSpeed == _playbackSpeed) {
      return;
    }

    _playbackSpeed = normalizedSpeed;
    _discardVideoPending();
    final revision = ++_structureRevision;
    state = switch (state) {
      SlideshowPlaying(
        :final currentIndex,
        :final isPlaying,
        :final isLooping,
        :final isVideoLooping,
        :final isMuted,
        :final progress,
        :final currentPosition,
        :final totalDuration,
        :final isShuffleEnabled,
        :final imageDisplayDuration,
      ) =>
        SlideshowPlaying(
          currentIndex: currentIndex,
          isPlaying: isPlaying,
          isLooping: isLooping,
          isVideoLooping: isVideoLooping,
          isMuted: isMuted,
          progress: progress,
          currentPosition: currentPosition,
          totalDuration: totalDuration,
          isShuffleEnabled: isShuffleEnabled,
          imageDisplayDuration: imageDisplayDuration,
          playbackSpeed: normalizedSpeed,
          structureRevision: revision,
        ),
      SlideshowPaused(
        :final currentIndex,
        :final isLooping,
        :final isVideoLooping,
        :final isMuted,
        :final progress,
        :final isShuffleEnabled,
        :final imageDisplayDuration,
      ) =>
        SlideshowPaused(
          currentIndex: currentIndex,
          isLooping: isLooping,
          isVideoLooping: isVideoLooping,
          isMuted: isMuted,
          progress: progress,
          isShuffleEnabled: isShuffleEnabled,
          imageDisplayDuration: imageDisplayDuration,
          playbackSpeed: normalizedSpeed,
          structureRevision: revision,
        ),
      _ => state,
    };
  }

  /// Toggles shuffle mode and rebuilds the play order.
  void toggleShuffle() {
    if (_mediaList.isEmpty) return;

    final previousMediaIndex =
        _playOrder.isNotEmpty && currentIndex < _playOrder.length
        ? _playOrder[currentIndex]
        : null;

    _isShuffleEnabled = !_isShuffleEnabled;
    _rebuildPlayOrder();

    if (_playOrder.isEmpty) {
      return;
    }

    final newIndex = previousMediaIndex != null
        ? _playOrder.indexOf(previousMediaIndex)
        : 0;

    _goToIndex(newIndex >= 0 ? newIndex : 0);
  }

  /// Updates the image display duration and restarts the timer if needed.
  void setImageDisplayDuration(Duration duration) {
    if (duration.inMilliseconds <= 0) return;
    // Unchanged durations are a no-op: no timer restart, no pending-sample
    // discard, no progress reset, no revision bump, no emission.
    if (duration == _imageDisplayDuration) return;

    _imageDisplayDuration = duration;
    final wasPlaying = isPlaying;
    _timer?.cancel();
    _discardVideoPending();
    final revision = ++_structureRevision;

    state = switch (state) {
      SlideshowPlaying(
        :final currentIndex,
        :final isLooping,
        :final isVideoLooping,
        :final isMuted,
        :final playbackSpeed,
      ) =>
        SlideshowPlaying(
          currentIndex: currentIndex,
          isPlaying: true,
          isLooping: isLooping,
          isVideoLooping: isVideoLooping,
          isMuted: isMuted,
          progress: 0.0,
          isShuffleEnabled: _isShuffleEnabled,
          imageDisplayDuration: _imageDisplayDuration,
          playbackSpeed: playbackSpeed,
          structureRevision: revision,
        ),
      SlideshowPaused(
        :final currentIndex,
        :final isLooping,
        :final isVideoLooping,
        :final isMuted,
        :final playbackSpeed,
      ) =>
        SlideshowPaused(
          currentIndex: currentIndex,
          isLooping: isLooping,
          isVideoLooping: isVideoLooping,
          isMuted: isMuted,
          progress: 0.0,
          isShuffleEnabled: _isShuffleEnabled,
          imageDisplayDuration: _imageDisplayDuration,
          playbackSpeed: playbackSpeed,
          structureRevision: revision,
        ),
      SlideshowIdle() =>
        _playOrder.isEmpty
            ? const SlideshowIdle()
            : SlideshowPaused(
                currentIndex: 0,
                isLooping: false,
                isVideoLooping: false,
                isMuted: false,
                progress: 0.0,
                isShuffleEnabled: _isShuffleEnabled,
                imageDisplayDuration: _imageDisplayDuration,
                playbackSpeed: _playbackSpeed,
                structureRevision: revision,
              ),
      _ => state,
    };

    if (wasPlaying) {
      _startTimer();
    }
  }

  /// Records image/video progress samples from the media widget.
  ///
  /// The raw value is stored as-is (no clamping here; progress bars clamp at
  /// render, e.g. `MediaPlaybackControls` clamps to 0..1). Identical samples
  /// are suppressed. The first sample in an idle window publishes immediately
  /// (leading edge) and further samples coalesce to [_videoPublishInterval];
  /// terminal samples (`progress >= 1.0`) publish immediately so completion is
  /// reported exactly once (repeat terminal samples are then suppressed as
  /// unchanged).
  void updateProgress(double progress) {
    final current = state;
    if (current is! SlideshowPlaying) return;
    if (progress == current.progress) {
      // Matches the committed value: nothing new from this call. Buffered
      // newer samples (if any) are left untouched for the window flush.
      return;
    }
    if (progress >= 1.0) {
      _pendingProgress = progress;
      _publishPendingVideoSample();
      return;
    }
    _noteVideoSample(progress: progress);
  }

  void updateVideoPosition(Duration position) {
    final current = state;
    if (current is! SlideshowPlaying) return;
    if (position == current.currentPosition && _pendingPosition == null) {
      return;
    }
    _noteVideoSample(position: position);
  }

  void updateVideoDuration(Duration duration) {
    final current = state;
    if (current is! SlideshowPlaying) return;
    if (duration == current.totalDuration && _pendingDuration == null) {
      return;
    }
    _noteVideoSample(duration: duration);
  }

  /// Merges a video sample into the pending publication.
  ///
  /// Leading edge publishes immediately and opens a coalescing window;
  /// samples arriving inside the window buffer and flush as one trailing
  /// publication, bounding emissions to ~1/[_videoPublishInterval] plus the
  /// leading edge regardless of decoder callback rate.
  void _noteVideoSample({
    double? progress,
    Duration? position,
    Duration? duration,
  }) {
    final current = state;
    if (current is! SlideshowPlaying) {
      _discardVideoPending();
      return;
    }
    final mergedProgress = progress ?? _pendingProgress ?? current.progress;
    final mergedPosition =
        position ?? _pendingPosition ?? current.currentPosition;
    final mergedDuration =
        duration ?? _pendingDuration ?? current.totalDuration;
    if (mergedProgress == current.progress &&
        mergedPosition == current.currentPosition &&
        mergedDuration == current.totalDuration) {
      _discardVideoPending();
      return;
    }
    _pendingProgress = mergedProgress == current.progress
        ? null
        : mergedProgress;
    _pendingPosition = mergedPosition == current.currentPosition
        ? null
        : mergedPosition;
    _pendingDuration = mergedDuration == current.totalDuration
        ? null
        : mergedDuration;
    if (_pendingProgress == null &&
        _pendingPosition == null &&
        _pendingDuration == null) {
      return;
    }
    if (_videoWindowTimer == null) {
      _publishPendingVideoSample();
      _openVideoWindow();
    }
  }

  void _openVideoWindow() {
    _videoWindowTimer?.cancel();
    _videoWindowTimer = Timer(_videoPublishInterval, () {
      _videoWindowTimer = null;
      if (_pendingProgress != null ||
          _pendingPosition != null ||
          _pendingDuration != null) {
        _publishPendingVideoSample();
        _openVideoWindow();
      }
    });
  }

  /// Publishes buffered video samples as a single state emission.
  ///
  /// Only changed fields are written; [structureRevision] is preserved so
  /// progress publications never trip structural selectors.
  void _publishPendingVideoSample() {
    final current = state;
    if (current is! SlideshowPlaying) {
      _discardVideoPending();
      return;
    }
    if (_pendingProgress == null &&
        _pendingPosition == null &&
        _pendingDuration == null) {
      return;
    }
    state = current.copyWith(
      progress: _pendingProgress ?? current.progress,
      currentPosition: _pendingPosition ?? current.currentPosition,
      totalDuration: _pendingDuration ?? current.totalDuration,
    );
    _pendingProgress = null;
    _pendingPosition = null;
    _pendingDuration = null;
  }

  void _discardVideoPending() {
    _videoWindowTimer?.cancel();
    _videoWindowTimer = null;
    _pendingProgress = null;
    _pendingPosition = null;
    _pendingDuration = null;
  }

  void seekVideo(Duration position) {
    // Flush any coalesced sample first so the pre-seek position is not lost
    // or merged into the post-seek update: seek callbacks are immediate.
    _publishPendingVideoSample();
    // This will be called by the view model, and the onSeekRequested callback will handle it
    onSeekRequested?.call(position);
  }

  Function(Duration)? onSeekRequested;

  void _rebuildPlayOrder() {
    _playOrder = List.generate(_mediaList.length, (index) => index);
    if (_isShuffleEnabled) {
      _playOrder.shuffle(_random);
    }
  }

  void _startTimer() {
    _timer?.cancel();

    // Only start timer for images; videos and audio handle their own timing
    final currentMedia = this.currentMedia;
    if (currentMedia != null && !currentMedia.type.isTimeBased) {
      _timer = Timer.periodic(_progressInterval, _updateProgress);
    }
  }

  void _updateProgress(Timer timer) {
    final currentMedia = this.currentMedia;
    if (currentMedia == null || currentMedia.type.isTimeBased) return;

    final current = state;
    if (current is! SlideshowPlaying) return;
    final updatedProgress = current.progress + _imageProgressIncrement;
    final clampedProgress = updatedProgress.clamp(0.0, 1.0).toDouble();

    if (clampedProgress >= 1.0) {
      nextItem();
    } else {
      // Image ticks already run at the bounded [_progressInterval] cadence,
      // so they publish immediately (preserving the legacy cadence exactly)
      // instead of entering the video-sample coalescing window. The revision
      // is preserved, keeping these emissions progress-only.
      state = current.copyWith(progress: clampedProgress);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _discardVideoPending();
    super.dispose();
  }
}

/// Subscription design for slideshow rebuild isolation.
///
/// The image timer (100ms) and video listeners (decoder rate) both publish
/// frequently. Widgets must not rebuild wholesale on every tick. Two
/// selector families split the state:
///
/// * [SlideshowStateSelectors.structuralKey] — everything that identifies
///   *what* is shown and *how* it is controlled (index, play/mute/loop/
///   shuffle/speed/duration flags, and [structureRevision]). Media cells,
///   the scaffold content, tags and the favorite button watch this.
///   `currentIndex` alone is intentionally insufficient: tag revisions,
///   deletions and shuffle reorders keep the index stable while changing
///   what is displayed, and only the revision distinguishes those.
/// * [SlideshowStateSelectors.progressKey] — the ticking triple
///   (progress, position, duration) watched exclusively by progress controls
///   (seek bars, progress indicators).
///
/// Progress publications preserve the revision, so structural selectors never
/// observe them; structural mutations bump the revision, so structural
/// selectors always observe them.
extension SlideshowStateSelectors on SlideshowState {
  /// Key for structural subscriptions (media identity + playback controls).
  Object get structuralKey => switch (this) {
    SlideshowPlaying(
      :final currentIndex,
      :final isPlaying,
      :final isLooping,
      :final isVideoLooping,
      :final isMuted,
      :final isShuffleEnabled,
      :final imageDisplayDuration,
      :final playbackSpeed,
      :final structureRevision,
    ) =>
      (
        currentIndex,
        isPlaying,
        isLooping,
        isVideoLooping,
        isMuted,
        isShuffleEnabled,
        imageDisplayDuration,
        playbackSpeed,
        structureRevision,
      ),
    SlideshowPaused(
      :final currentIndex,
      :final isLooping,
      :final isVideoLooping,
      :final isMuted,
      :final isShuffleEnabled,
      :final imageDisplayDuration,
      :final playbackSpeed,
      :final structureRevision,
    ) =>
      (
        currentIndex,
        false,
        isLooping,
        isVideoLooping,
        isMuted,
        isShuffleEnabled,
        imageDisplayDuration,
        playbackSpeed,
        structureRevision,
      ),
    SlideshowIdle() => 'idle',
    SlideshowFinished() => 'finished',
  };

  /// Key for progress-control subscriptions (ticks only).
  Object get progressKey => switch (this) {
    SlideshowPlaying(
      :final progress,
      :final currentPosition,
      :final totalDuration,
    ) =>
      (progress, currentPosition, totalDuration),
    SlideshowPaused(:final progress) => (
      progress,
      Duration.zero,
      Duration.zero,
    ),
    SlideshowIdle() => (0.0, Duration.zero, Duration.zero),
    SlideshowFinished() => (1.0, Duration.zero, Duration.zero),
  };
}

/// Provider for SlideshowViewModel with auto-dispose.
final slideshowViewModelProvider = StateNotifierProvider.autoDispose
    .family<SlideshowViewModel, SlideshowState, List<MediaEntity>>(
      (ref, mediaList) => SlideshowViewModel(
        mediaList,
        tagMutationService: ref.watch(tagMutationServiceProvider),
        playbackSettings: ref.watch(videoPlaybackSettingsProvider),
      ),
    );
