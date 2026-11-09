import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../../core/services/logging_service.dart';
import '../../../../shared/utils/playback_speed_applier.dart';
import '../../../../shared/utils/playback_speed_policy.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import 'full_screen_image_provider.dart';

/// Full-screen video player widget
class FullScreenVideoPlayer extends StatefulWidget {
  const FullScreenVideoPlayer({
    super.key,
    required this.media,
    required this.isPlaying,
    required this.isMuted,
    required this.isLooping,
    required this.playbackSpeed,
    required this.onPositionUpdate,
    required this.onDurationUpdate,
    required this.onPlayingStateUpdate,
    this.onPlaybackSpeedRejected,
    this.activePlayerMediaId,
  });

  final MediaEntity media;
  final bool isPlaying;
  final bool isMuted;
  final bool isLooping;
  final double playbackSpeed;
  final ValueChanged<Duration> onPositionUpdate;
  final ValueChanged<Duration> onDurationUpdate;
  final ValueChanged<bool> onPlayingStateUpdate;
  final PlaybackSpeedRejectedCallback? onPlaybackSpeedRejected;

  /// P1 contract — active-player input (optional).
  ///
  /// Names the media item the shared player should currently drive. Null
  /// (the default) means "drive the on-screen media" (see
  /// [shouldDriveFullScreenPlayer]). While a non-null id names a different
  /// item, this player must not autoplay.
  final String? activePlayerMediaId;

  @override
  State<FullScreenVideoPlayer> createState() => FullScreenVideoPlayerState();
}

class FullScreenVideoPlayerState extends State<FullScreenVideoPlayer>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  VoidCallback? _controllerListener;
  PlaybackSpeedApplier? _playbackSpeedApplier;

  // Generation-guarded init ownership with bounded coalescing.
  //
  // [_initGeneration] invalidates obsolete async work: every fresh attempt
  // captures its generation and re-checks it after each async boundary.
  // While one attempt is in flight, newer requests coalesce into a single
  // pending slot ([_pendingMedia]/[_pendingRecreate]); superseded requests
  // never start their own attempt.
  int _initGeneration = 0;
  bool _initInFlight = false;
  MediaEntity? _pendingMedia;
  bool _pendingRecreate = false;

  // Controller under construction. Tracked so stop/dispose/lifecycle can
  // quiet it even before it is installed as [_controller].
  VideoPlayerController? _initializingController;

  // Changed-only listener caches. Reset on every fresh install.
  Duration? _lastPosition;
  Duration? _lastDuration;
  bool? _lastPlaying;

  // Local lifecycle + stop intent. Backgrounded apps never autoplay;
  // returning to the foreground only resumes when the latest widget intent
  // still asks for playback (so a deliberate pause is never overridden).
  // [_stopRequested] is scoped to the media it was issued for: a new media
  // init clears it, while stop-during-init suppresses that media's autoplay.
  bool _appActive = true;
  bool _stopRequested = false;
  String? _stopRequestedMediaKey;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _appActive =
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_initializePlayer(widget.media));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) {
      return;
    }
    if (state == AppLifecycleState.resumed) {
      _appActive = true;
      // Resume only when the latest intent still asks for playback.
      if (widget.isPlaying &&
          !_stopRequestedFor(widget.media) &&
          _shouldDrive(widget.media)) {
        final controller = _controller;
        if (controller != null && mounted) {
          unawaited(_guardedPlay(controller));
        }
      }
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      _appActive = false;
      final controller = _controller;
      final initializing = _initializingController;
      if (controller != null) {
        unawaited(_guardedPause(controller));
      }
      if (initializing != null && !identical(initializing, controller)) {
        unawaited(_guardedPause(initializing));
      }
    }
  }

  @override
  void didUpdateWidget(FullScreenVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.media.id != oldWidget.media.id ||
        widget.media.path != oldWidget.media.path) {
      unawaited(_initializePlayer(widget.media, recreateController: true));
      return;
    }

    final driveChanged =
        widget.activePlayerMediaId != oldWidget.activePlayerMediaId;
    final controller = _controller;
    if (controller != null) {
      if (widget.isMuted != oldWidget.isMuted) {
        unawaited(_guardedVolume(controller, widget.isMuted ? 0.0 : 1.0));
      }
      if (widget.isLooping != oldWidget.isLooping) {
        unawaited(_guardedLooping(controller, widget.isLooping));
      }
      if (widget.playbackSpeed != oldWidget.playbackSpeed) {
        _playbackSpeedApplier?.request(widget.playbackSpeed);
      }
      if (widget.isPlaying != oldWidget.isPlaying || driveChanged) {
        _applyPlayIntent(controller);
      }
    } else if (driveChanged &&
        widget.isPlaying &&
        _shouldDrive(widget.media) &&
        _appActive &&
        !_stopRequestedFor(widget.media)) {
      // No installed controller yet; the in-flight init reconciles the
      // latest intent on completion, so nothing to do here.
    }
  }

  /// Applies the latest play/pause intent to an installed controller.
  ///
  /// Covered/offstage/profile-invalid content (non-driving), backgrounded
  /// apps, and stop-requested media never autoplay.
  void _applyPlayIntent(VideoPlayerController controller) {
    if (!mounted || _disposed) {
      return;
    }
    if (!identical(controller, _controller)) {
      return;
    }
    if (widget.isPlaying &&
        _shouldDrive(widget.media) &&
        _appActive &&
        !_stopRequestedFor(widget.media)) {
      unawaited(_guardedPlay(controller));
    } else {
      unawaited(_guardedPause(controller));
    }
  }

  bool _shouldDrive(MediaEntity media) {
    return shouldDriveFullScreenPlayer(
      currentMediaId: media.id,
      activeMediaId: widget.activePlayerMediaId,
    );
  }

  static String _mediaKey(MediaEntity media) => '${media.id}\n${media.path}';

  bool _isMediaCurrent(MediaEntity media) {
    return widget.media.id == media.id && widget.media.path == media.path;
  }

  bool _stopRequestedFor(MediaEntity media) {
    return _stopRequested && _stopRequestedMediaKey == _mediaKey(media);
  }

  bool _attemptCurrent(int generation, MediaEntity media) {
    if (_disposed || !mounted) {
      return false;
    }
    if (generation != _initGeneration) {
      return false;
    }
    return _isMediaCurrent(media);
  }

  Future<void> _initializePlayer(
    MediaEntity media, {
    bool recreateController = false,
  }) async {
    if (_disposed) {
      return;
    }
    if (_initInFlight) {
      // Bounded coalescing: only the latest superseding request survives.
      _pendingMedia = media;
      _pendingRecreate = _pendingRecreate || recreateController;
      // Invalidate the in-flight attempt so its controller can never play,
      // install itself, or publish callbacks.
      _initGeneration++;
      return;
    }
    _initInFlight = true;
    try {
      var current = media;
      var recreate = recreateController;
      while (true) {
        if (_disposed) {
          return;
        }
        final generation = ++_initGeneration;
        await _performInitialization(
          current,
          recreateController: recreate,
          generation: generation,
        );
        if (_disposed) {
          return;
        }
        final pending = _pendingMedia;
        if (pending == null) {
          return;
        }
        _pendingMedia = null;
        current = pending;
        recreate = _pendingRecreate;
        _pendingRecreate = false;
      }
    } finally {
      _initInFlight = false;
      // A request that landed after the drain check restarts the loop.
      if (_pendingMedia != null && !_disposed) {
        final pending = _pendingMedia;
        _pendingMedia = null;
        final recreate = _pendingRecreate;
        _pendingRecreate = false;
        if (pending != null) {
          unawaited(_initializePlayer(pending, recreateController: recreate));
        }
      }
    }
  }

  Future<void> _performInitialization(
    MediaEntity media, {
    required bool recreateController,
    required int generation,
  }) async {
    if (_disposed) {
      return;
    }
    // A new media attempt supersedes any stop request for previous media.
    if (!_isMediaCurrent(media)) {
      return;
    }
    // A stop issued for previous media does not suppress this attempt.
    if (_stopRequested && !_stopRequestedFor(media)) {
      _stopRequested = false;
      _stopRequestedMediaKey = null;
    }

    if (recreateController || _controller == null) {
      _detachInstalledForReplacement();
      if (!_attemptCurrent(generation, media)) {
        return;
      }

      final controller = VideoPlayerController.file(File(media.path));
      _initializingController = controller;
      try {
        await controller.initialize();
        if (!_attemptCurrent(generation, media)) {
          _forgetInitializing(controller);
          _releaseControllerInstance(controller, null);
          return;
        }
        if (!controller.value.isInitialized) {
          _forgetInitializing(controller);
          _releaseControllerInstance(controller, null);
          return;
        }

        await _guardedVolume(controller, widget.isMuted ? 0.0 : 1.0);
        if (!_attemptCurrent(generation, media)) {
          _forgetInitializing(controller);
          _releaseControllerInstance(controller, null);
          return;
        }
        await _guardedLooping(controller, widget.isLooping);
        if (!_attemptCurrent(generation, media)) {
          _forgetInitializing(controller);
          _releaseControllerInstance(controller, null);
          return;
        }

        final initialPlaybackSpeed = await _applyInitialPlaybackSpeed(
          controller,
          generation,
          media,
        );
        if (!_attemptCurrent(generation, media)) {
          _forgetInitializing(controller);
          _releaseControllerInstance(controller, null);
          return;
        }

        // Bind the listener to this exact controller + generation so an
        // obsolete controller can never publish.
        void listener() => _handleUpdate(controller, generation);
        controller.addListener(listener);

        if (widget.isPlaying &&
            _shouldDrive(media) &&
            _appActive &&
            !_stopRequestedFor(media)) {
          await _guardedPlay(controller);
          if (!_attemptCurrent(generation, media)) {
            _forgetInitializing(controller);
            try {
              controller.removeListener(listener);
            } catch (_) {
              // Listener removal is best-effort during teardown.
            }
            _releaseControllerInstance(controller, null);
            return;
          }
        }

        if (!_attemptCurrent(generation, media)) {
          _forgetInitializing(controller);
          try {
            controller.removeListener(listener);
          } catch (_) {
            // Listener removal is best-effort during teardown.
          }
          _releaseControllerInstance(controller, null);
          return;
        }

        // Reset changed-only caches so the first notification publishes.
        _lastPosition = null;
        _lastDuration = null;
        _lastPlaying = null;
        _forgetInitializing(controller);
        _controller = controller;
        _controllerListener = listener;
        _playbackSpeedApplier = _createPlaybackSpeedApplier(
          controller,
          initialPlaybackSpeed.speed,
        );
        if (mounted && !_disposed) {
          setState(() {});
        }
        _publishCurrentValues(controller, generation);
        _reconcileLatestIntent(controller, generation, media);

        if (!initialPlaybackSpeed.wasRejected &&
            widget.playbackSpeed != initialPlaybackSpeed.speed &&
            _attemptCurrent(generation, media)) {
          _playbackSpeedApplier?.request(widget.playbackSpeed);
        }
      } catch (error, stackTrace) {
        LoggingService.instance.error(
          'Failed to initialize video controller for ${media.path}: $error',
        );
        LoggingService.instance.debug(
          'Video initialization stack trace: $stackTrace',
        );
        _forgetInitializing(controller);
        _releaseControllerInstance(controller, null);
      }
      return;
    }

    // Controller already exists; ensure state matches widget configuration.
    final existing = _controller;
    if (existing == null || _disposed || !mounted) {
      return;
    }
    unawaited(_guardedVolume(existing, widget.isMuted ? 0.0 : 1.0));
    unawaited(_guardedLooping(existing, widget.isLooping));
    _playbackSpeedApplier?.request(widget.playbackSpeed);
    _applyPlayIntent(existing);
  }

  /// Reconciles the latest mute/loop/speed/play intent after a delayed init,
  /// since widget configuration may have changed while initializing.
  void _reconcileLatestIntent(
    VideoPlayerController controller,
    int generation,
    MediaEntity media,
  ) {
    if (!_attemptCurrent(generation, media)) {
      return;
    }
    if (!identical(controller, _controller)) {
      return;
    }
    unawaited(_guardedVolume(controller, widget.isMuted ? 0.0 : 1.0));
    unawaited(_guardedLooping(controller, widget.isLooping));
    _playbackSpeedApplier?.request(widget.playbackSpeed);
    _applyPlayIntent(controller);
  }

  void _handleUpdate(VideoPlayerController controller, int generation) {
    if (_disposed || !mounted) {
      return;
    }
    if (generation != _initGeneration) {
      return;
    }
    if (!identical(controller, _controller)) {
      return;
    }
    _publishCurrentValues(controller, generation);
  }

  /// Publishes only values that changed since the last notification.
  void _publishCurrentValues(VideoPlayerController controller, int generation) {
    if (_disposed || !mounted) {
      return;
    }
    if (generation != _initGeneration) {
      return;
    }
    if (!identical(controller, _controller)) {
      return;
    }
    if (!controller.value.isInitialized) {
      return;
    }
    final position = controller.value.position;
    final duration = controller.value.duration;
    final isPlaying = controller.value.isPlaying;

    if (_lastPosition != position) {
      _lastPosition = position;
      widget.onPositionUpdate(position);
    }
    if (_lastDuration != duration) {
      _lastDuration = duration;
      widget.onDurationUpdate(duration);
    }
    if (_lastPlaying != isPlaying) {
      _lastPlaying = isPlaying;
      widget.onPlayingStateUpdate(isPlaying);
    }
  }

  Future<({double speed, bool wasRejected})> _applyInitialPlaybackSpeed(
    VideoPlayerController controller,
    int generation,
    MediaEntity media,
  ) async {
    final requestedSpeed = widget.playbackSpeed;
    const fallbackSpeed = 1.0;

    try {
      await controller.setPlaybackSpeed(requestedSpeed);
      return (speed: requestedSpeed, wasRejected: false);
    } catch (error, stackTrace) {
      await _restoreInitialPlaybackSpeed(controller, fallbackSpeed);
      if (_attemptCurrent(generation, media)) {
        _reportPlaybackSpeedRejection(
          requestedSpeed,
          fallbackSpeed,
          error,
          stackTrace,
        );
      }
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
        'Failed to restore full-screen playback speed to '
        '${PlaybackSpeedPolicy.format(fallbackSpeed)}x: $error',
      );
      LoggingService.instance.debug(
        'Playback speed restore stack trace: $stackTrace',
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
      'Failed to set full-screen playback speed to '
      '${PlaybackSpeedPolicy.format(attemptedSpeed)}x: $error',
    );
    LoggingService.instance.debug('Playback speed stack trace: $stackTrace');
    if (mounted && !_disposed) {
      widget.onPlaybackSpeedRejected?.call(attemptedSpeed, fallbackSpeed);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    // Invalidate pending async work first so obsolete attempts release
    // their controllers instead of installing them.
    _initGeneration++;
    _pendingMedia = null;
    _pendingRecreate = false;
    try {
      WidgetsBinding.instance.removeObserver(this);
    } catch (_) {
      // Observer removal is best-effort during teardown.
    }
    // Synchronously detach ownership/listeners; never call setState here.
    final installed = _controller;
    final installedListener = _controllerListener;
    _controller = null;
    _controllerListener = null;
    final initializing = _initializingController;
    _initializingController = null;
    _playbackSpeedApplier?.dispose();
    _playbackSpeedApplier = null;
    _lastPosition = null;
    _lastDuration = null;
    _lastPlaying = null;
    if (installedListener != null && installed != null) {
      try {
        installed.removeListener(installedListener);
      } catch (_) {
        // Listener removal is best-effort during teardown.
      }
    }
    if (installed != null) {
      _releaseControllerInstance(installed, null);
    }
    if (initializing != null && !identical(initializing, installed)) {
      _releaseControllerInstance(initializing, null);
    }
    super.dispose();
  }

  Future<void> stopPlayback() async {
    if (_disposed) {
      return;
    }
    _stopRequested = true;
    _stopRequestedMediaKey = _mediaKey(widget.media);
    // Invalidate any in-flight autoplay decision without cancelling the
    // coalesced init loop itself.
    _initGeneration++;
    final installed = _controller;
    final initializing = _initializingController;
    if (installed != null) {
      await _guardedPause(installed);
      await _guardedVolume(installed, 0.0);
    }
    if (initializing != null && !identical(initializing, installed)) {
      await _guardedPause(initializing);
      await _guardedVolume(initializing, 0.0);
    }
  }

  Future<void> seekTo(Duration position) async {
    if (_disposed) {
      return;
    }
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return;
    }

    try {
      await controller.seekTo(position);
    } catch (e) {
      LoggingService.instance.error('Video seek error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_controller == null || !_controller!.value.isInitialized) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    // Audio-only assets have no video surface (and a degenerate aspect ratio),
    // so render a music icon + filename while the controller drives playback.
    if (widget.media.type == MediaType.audio) {
      return _buildAudioSurface(context);
    }

    return Center(
      child: AspectRatio(
        aspectRatio: _controller!.value.aspectRatio,
        child: VideoPlayer(_controller!),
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

  // --- Guarded controller helpers (never throw) ---

  Future<void> _guardedPlay(VideoPlayerController controller) async {
    try {
      await controller.play();
    } catch (error) {
      LoggingService.instance.error('Video play error: $error');
    }
  }

  Future<void> _guardedPause(VideoPlayerController controller) async {
    try {
      await controller.pause();
    } catch (error) {
      LoggingService.instance.error('Video pause error: $error');
    }
  }

  Future<void> _guardedVolume(
    VideoPlayerController controller,
    double volume,
  ) async {
    try {
      await controller.setVolume(volume);
    } catch (error) {
      LoggingService.instance.error('Video volume error: $error');
    }
  }

  Future<void> _guardedLooping(
    VideoPlayerController controller,
    bool looping,
  ) async {
    try {
      await controller.setLooping(looping);
    } catch (error) {
      LoggingService.instance.error('Video looping error: $error');
    }
  }

  /// Synchronously detaches the installed controller for replacement without
  /// triggering a rebuild; the released instance is disposed best-effort in
  /// the background. Each instance is released exactly once.
  void _detachInstalledForReplacement() {
    final installed = _controller;
    final listener = _controllerListener;
    _controller = null;
    _controllerListener = null;
    _playbackSpeedApplier?.dispose();
    _playbackSpeedApplier = null;
    _lastPosition = null;
    _lastDuration = null;
    _lastPlaying = null;
    if (installed == null) {
      return;
    }
    if (listener != null) {
      try {
        installed.removeListener(listener);
      } catch (_) {
        // Listener removal is best-effort during teardown.
      }
    }
    _releaseControllerInstance(installed, null);
  }

  void _forgetInitializing(VideoPlayerController controller) {
    if (identical(_initializingController, controller)) {
      _initializingController = null;
    }
  }

  /// Best-effort release of one controller instance: pause/mute/dispose each
  /// attempt independently so a preliminary failure never skips disposal.
  /// Never throws and never touches widget state.
  void _releaseControllerInstance(
    VideoPlayerController controller,
    VoidCallback? listener,
  ) {
    if (listener != null) {
      try {
        controller.removeListener(listener);
      } catch (_) {
        // Listener removal is best-effort during teardown.
      }
    }
    unawaited(_quietDispose(controller));
  }

  Future<void> _quietDispose(VideoPlayerController controller) async {
    try {
      await controller.pause();
    } catch (_) {
      // Best-effort: continue to mute/dispose regardless.
    }
    try {
      await controller.setVolume(0.0);
    } catch (_) {
      // Best-effort: continue to dispose regardless.
    }
    try {
      await controller.dispose();
    } catch (error, stackTrace) {
      LoggingService.instance.error(
        'Failed to dispose video controller: $error',
      );
      LoggingService.instance.debug('Video dispose stack trace: $stackTrace');
    }
  }
}
