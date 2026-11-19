import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../../core/services/logging_service.dart';
import '../../../../shared/utils/playback_speed_applier.dart';
import '../../../../shared/utils/playback_speed_policy.dart';
import '../../../media_library/domain/entities/media_entity.dart';

/// Video player dedicated to the slideshow experience.
///
/// It keeps the [`SlideshowViewModel`] informed about playback progress and
/// notifies when the current video has finished so the carousel can advance to
/// the following media item.
/// Playback speed used when the platform rejects the requested speed.
const double _kFallbackPlaybackSpeed = 1.0;

class SlideshowVideoPlayer extends StatefulWidget {
  const SlideshowVideoPlayer({
    super.key,
    required this.media,
    required this.isPlaying,
    required this.isMuted,
    required this.isVideoLooping,
    required this.playbackSpeed,
    required this.onProgress,
    required this.onCompleted,
    required this.seekNotifier,
    this.onPositionUpdate,
    this.onDurationUpdate,
    this.onPlaybackSpeedRejected,
  });

  final MediaEntity media;
  final bool isPlaying;
  final bool isMuted;
  final bool isVideoLooping;
  final double playbackSpeed;
  final ValueChanged<double> onProgress;
  final VoidCallback onCompleted;
  final ValueNotifier<Duration?> seekNotifier;
  final ValueChanged<Duration>? onPositionUpdate;
  final ValueChanged<Duration>? onDurationUpdate;
  final PlaybackSpeedRejectedCallback? onPlaybackSpeedRejected;

  @override
  State<SlideshowVideoPlayer> createState() => _SlideshowVideoPlayerState();
}

class _SlideshowVideoPlayerState extends State<SlideshowVideoPlayer> {
  VideoPlayerController? _controller;
  PlaybackSpeedApplier? _playbackSpeedApplier;
  bool _hasCompleted = false;

  /// Terminal init-failure flag. Set once the active generation's controller
  /// fails to initialize; it is view-model-local UI state (not a structural
  /// revision bump) that swaps the endless spinner for a static error
  /// affordance and stops all listener/progress activity for the failed
  /// controller. Reset on every new init generation (path change / retry).
  bool _hasInitFailed = false;

  /// Generation guard for async controller initialization. Each
  /// [_initializeController] run captures the generation it started with and
  /// abandons its work (disposing the controller it created) when a newer
  /// run has superseded it, so a stale `initialize()` future can never
  /// clobber the active controller, leak listeners, or call `play()` after a
  /// path change, seek-notifier replacement, or dispose.
  int _initGeneration = 0;

  /// The seek notifier currently observed. Tracked so a replaced notifier is
  /// detached (no stale seeks, no listener leak).
  ValueNotifier<Duration?>? _observedSeekNotifier;

  /// Last samples forwarded to the view model. Unchanged decoder samples are
  /// suppressed here (the view model additionally suppresses and coalesces),
  /// keeping progress publications proportional to actual playback movement.
  Duration? _sentPosition;
  Duration? _sentDuration;
  double? _sentProgress;

  VideoPlayerController? get _activeController => _controller;

  @override
  void initState() {
    super.initState();
    _observedSeekNotifier = widget.seekNotifier;
    widget.seekNotifier.addListener(_onSeekRequested);
    unawaited(_initializeController());
  }

  @override
  void didUpdateWidget(SlideshowVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.seekNotifier != oldWidget.seekNotifier) {
      oldWidget.seekNotifier.removeListener(_onSeekRequested);
      widget.seekNotifier.addListener(_onSeekRequested);
      _observedSeekNotifier = widget.seekNotifier;
    }

    if (widget.media.path != oldWidget.media.path) {
      unawaited(_initializeController());
      return;
    }

    final controller = _activeController;
    if (controller == null || !controller.value.isInitialized) {
      return;
    }

    if (widget.isMuted != oldWidget.isMuted) {
      controller.setVolume(widget.isMuted ? 0.0 : 1.0);
    }
    if (widget.isVideoLooping != oldWidget.isVideoLooping) {
      _hasCompleted = false;
      controller.setLooping(widget.isVideoLooping);
    }
    if (widget.playbackSpeed != oldWidget.playbackSpeed) {
      _playbackSpeedApplier?.request(widget.playbackSpeed);
    }
    if (widget.isPlaying != oldWidget.isPlaying) {
      _hasCompleted = false;
      if (widget.isPlaying) {
        controller.play();
      } else {
        controller.pause();
      }
    }
  }

  Future<void> _initializeController() async {
    final generation = ++_initGeneration;
    final previousController = _controller;
    _controller = null;
    _playbackSpeedApplier?.dispose();
    _playbackSpeedApplier = null;
    if (previousController != null) {
      previousController.removeListener(_onVideoUpdate);
      // Teardown never stalls (re)init: the platform controller's disposal
      // awaits its event-subscription cancel, which has no prompt completion
      // guarantee (notably under flutter_test's fake async), while the
      // generation guard below already protects against stale continuations.
      // Listener removal above is synchronous, so no further widget callbacks
      // can fire after this point.
      unawaited(
        previousController.dispose().then(
          (_) {},
          onError: (Object error) {
            LoggingService.instance.error(
              'Failed to dispose previous slideshow video for '
              '${widget.media.path}: $error',
            );
          },
        ),
      );
    }
    if (!mounted || generation != _initGeneration) {
      return;
    }

    _hasCompleted = false;
    _hasInitFailed = false;
    _sentPosition = null;
    _sentDuration = null;
    _sentProgress = null;
    final controller = VideoPlayerController.file(File(widget.media.path));
    _controller = controller;

    try {
      await controller.initialize();
      if (!mounted ||
          generation != _initGeneration ||
          !identical(_controller, controller)) {
        // Same no-stall teardown rationale as above: a superseded controller
        // is abandoned here and must not block its generation's successor.
        unawaited(
          controller.dispose().then(
            (_) {},
            onError: (Object error) {
              LoggingService.instance.error(
                'Failed to dispose superseded slideshow video for '
                '${widget.media.path}: $error',
              );
            },
          ),
        );
        return;
      }
      await controller.setVolume(widget.isMuted ? 0.0 : 1.0);
      await controller.setLooping(widget.isVideoLooping);
      final initialPlaybackSpeed = await _applyInitialPlaybackSpeed(controller);
      if (!mounted ||
          generation != _initGeneration ||
          !identical(_controller, controller)) {
        // Same no-stall teardown rationale as above: a superseded controller
        // is abandoned here and must not block its generation's successor.
        unawaited(
          controller.dispose().then(
            (_) {},
            onError: (Object error) {
              LoggingService.instance.error(
                'Failed to dispose superseded slideshow video for '
                '${widget.media.path}: $error',
              );
            },
          ),
        );
        return;
      }
      var effectiveSpeed = initialPlaybackSpeed.speed;
      var speedRejected = initialPlaybackSpeed.wasRejected;
      _playbackSpeedApplier = _createPlaybackSpeedApplier(
        controller,
        effectiveSpeed,
      );
      controller.addListener(_onVideoUpdate);

      // Consume a seek requested while no controller was attached instead of
      // dropping it, then clear the slot.
      final pendingSeek = widget.seekNotifier.value;
      if (pendingSeek != null) {
        await controller.seekTo(pendingSeek);
        widget.seekNotifier.value = null;
      }

      if (widget.isPlaying) {
        try {
          await controller.play();
        } catch (error, stackTrace) {
          // The platform applies the playback speed lazily when playback
          // starts, so a rejected speed surfaces here — after the platform
          // has already accepted the play request — rather than at
          // setPlaybackSpeed time. A retry after restoring 1.0
          // distinguishes the two cases: if playback now proceeds, the
          // failure was the speed (fall back, report, continue init);
          // otherwise it is a genuine playback failure and the original
          // error is rethrown.
          var recovered = false;
          if (widget.playbackSpeed != _kFallbackPlaybackSpeed) {
            try {
              await controller.setPlaybackSpeed(_kFallbackPlaybackSpeed);
              await controller.play();
              recovered = true;
            } catch (_) {
              // Fall through to rethrow the original play failure below.
            }
          }
          if (!recovered) {
            rethrow;
          }
          _reportPlaybackSpeedRejection(
            widget.playbackSpeed,
            _kFallbackPlaybackSpeed,
            error,
            stackTrace,
          );
          effectiveSpeed = _kFallbackPlaybackSpeed;
          speedRejected = true;
        }
      }

      widget.onProgress(0.0);

      if (mounted) {
        setState(() {});
      }

      if (!speedRejected && widget.playbackSpeed != effectiveSpeed) {
        _playbackSpeedApplier?.request(widget.playbackSpeed);
      }
    } catch (error) {
      if (!identical(_controller, controller)) {
        // A newer generation owns [_controller]; this controller is already
        // disposed or abandoned, so there is nothing to report against.
        return;
      }
      // Terminal failure for this generation: detach so no further listener
      // emissions or progress publications fire, release the broken
      // controller without stalling init (same no-stall rationale as above),
      // and publish the static error affordance. No retry loop: a path change
      // starts a fresh generation that resets [_hasInitFailed].
      controller.removeListener(_onVideoUpdate);
      _controller = null;
      _playbackSpeedApplier?.dispose();
      _playbackSpeedApplier = null;
      unawaited(
        controller.dispose().then(
          (_) {},
          onError: (Object disposeError) {
            LoggingService.instance.error(
              'Failed to dispose failed slideshow video for '
              '${widget.media.path}: $disposeError',
            );
          },
        ),
      );
      LoggingService.instance.error(
        'Failed to initialize slideshow video for ${widget.media.path}: $error',
      );
      _hasInitFailed = true;
      if (mounted) {
        setState(() {});
      }
    }
  }

  Future<({double speed, bool wasRejected})> _applyInitialPlaybackSpeed(
    VideoPlayerController controller,
  ) async {
    final requestedSpeed = widget.playbackSpeed;
    const fallbackSpeed = _kFallbackPlaybackSpeed;

    try {
      await controller.setPlaybackSpeed(requestedSpeed);
      return (speed: requestedSpeed, wasRejected: false);
    } catch (error, stackTrace) {
      await _restoreInitialPlaybackSpeed(controller, fallbackSpeed);
      _reportPlaybackSpeedRejection(
        requestedSpeed,
        fallbackSpeed,
        error,
        stackTrace,
      );
      return (speed: fallbackSpeed, wasRejected: true);
    }
  }

  Future<void> _restoreInitialPlaybackSpeed(
    VideoPlayerController controller,
    double fallbackSpeed,
  ) async {
    try {
      await controller.setPlaybackSpeed(fallbackSpeed);
    } catch (error, stackTrace) {
      LoggingService.instance.error(
        'Failed to restore slideshow playback speed to '
        '${PlaybackSpeedPolicy.format(fallbackSpeed)}x: $error',
      );
      LoggingService.instance.debug(
        'Slideshow playback speed restore stack trace: $stackTrace',
      );
    }
  }

  PlaybackSpeedApplier _createPlaybackSpeedApplier(
    VideoPlayerController controller,
    double initialSpeed,
  ) {
    return PlaybackSpeedApplier(
      apply: controller.setPlaybackSpeed,
      initialSpeed: initialSpeed,
      onRejected: _reportPlaybackSpeedRejection,
    );
  }

  void _reportPlaybackSpeedRejection(
    double attemptedSpeed,
    double fallbackSpeed,
    Object error,
    StackTrace stackTrace,
  ) {
    LoggingService.instance.error(
      'Failed to set slideshow playback speed to '
      '${PlaybackSpeedPolicy.format(attemptedSpeed)}x: $error',
    );
    LoggingService.instance.debug(
      'Slideshow playback speed stack trace: $stackTrace',
    );
    if (mounted) {
      widget.onPlaybackSpeedRejected?.call(attemptedSpeed, fallbackSpeed);
    }
  }

  void _onVideoUpdate() {
    final controller = _activeController;
    if (controller == null || !mounted) return;

    final value = controller.value;
    final duration = value.duration;
    final position = value.position;

    // Suppress unchanged samples so decoder-rate listener traffic does not
    // become progress publications when playback has not moved.
    if (position != _sentPosition) {
      _sentPosition = position;
      widget.onPositionUpdate?.call(position);
    }
    if (duration != _sentDuration) {
      _sentDuration = duration;
      widget.onDurationUpdate?.call(duration);
    }

    if (duration > Duration.zero) {
      final progress = (position.inMilliseconds / duration.inMilliseconds)
          .clamp(0.0, 1.0)
          .toDouble();
      if (progress != _sentProgress) {
        _sentProgress = progress;
        widget.onProgress(progress);
      }
    }

    final hasFinished = duration > Duration.zero && position >= duration;
    if (!widget.isVideoLooping &&
        widget.isPlaying &&
        hasFinished &&
        !_hasCompleted) {
      _hasCompleted = true;
      if (1.0 != _sentProgress) {
        _sentProgress = 1.0;
        widget.onProgress(1.0);
      }
      widget.onCompleted();
    } else if (!hasFinished) {
      _hasCompleted = false;
    }
  }

  void _onSeekRequested() {
    final position = widget.seekNotifier.value;
    final controller = _activeController;
    if (position == null) return;
    if (controller == null || !controller.value.isInitialized) {
      // No attached controller yet: leave the value in place; the pending
      // init consumes it (see [_initializeController]).
      return;
    }
    controller.seekTo(position);
    widget.seekNotifier.value = null; // Reset
  }

  @override
  void dispose() {
    // Invalidate in-flight inits first so their continuations abandon
    // controller creation instead of touching a defunct state.
    _initGeneration++;
    _observedSeekNotifier?.removeListener(_onSeekRequested);
    _observedSeekNotifier = null;
    _playbackSpeedApplier?.dispose();
    _playbackSpeedApplier = null;
    final controller = _controller;
    _controller = null;
    controller?.removeListener(_onVideoUpdate);
    // Same no-stall rationale as the init paths, with the same logged
    // onError convention: disposal must never throw out of dispose().
    final toDispose = controller;
    if (toDispose != null) {
      unawaited(
        toDispose.dispose().then(
          (_) {},
          onError: (Object error) {
            LoggingService.instance.error(
              'Failed to dispose slideshow video for '
              '${widget.media.path}: $error',
            );
          },
        ),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // NOTE (round-2): init failure previously fell through to the spinner
    // below (controller null / uninitialized), rendering an endless loading
    // indicator for a dead player. The terminal [_hasInitFailed] state now
    // renders a static error affordance instead: no spinner, no retry loop.
    if (_hasInitFailed) {
      return Center(
        child: Semantics(
          label: 'Video could not be loaded',
          child: Icon(Icons.error_outline, size: 64, color: Colors.white),
        ),
      );
    }
    final controller = _activeController;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    // Audio-only assets have no video surface, so render a music icon instead
    // while the controller drives playback and progress.
    if (widget.media.type == MediaType.audio) {
      return _buildAudioSurface(context);
    }

    return Center(
      child: AspectRatio(
        aspectRatio: controller.value.aspectRatio,
        child: VideoPlayer(controller),
      ),
    );
  }

  Widget _buildAudioSurface(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.music_note,
            size: 160,
            color: colorScheme.onSurface.withValues(alpha: 0.7),
          ),
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              widget.media.name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colorScheme.onSurface, fontSize: 18),
            ),
          ),
        ],
      ),
    );
  }
}
