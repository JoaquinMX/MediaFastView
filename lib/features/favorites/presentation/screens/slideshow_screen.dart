import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_fast_view/core/config/app_config.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';
import 'package:media_fast_view/shared/utils/playback_speed_policy.dart';

import '../../../media_library/domain/entities/media_entity.dart';
import '../../../../shared/widgets/delete_media_action.dart';
import '../../../../shared/widgets/zoom_pan_viewer.dart';

import '../view_models/slideshow_view_model.dart';
import '../widgets/slideshow_overlay.dart';
import '../widgets/slideshow_video_player.dart';

/// Injectable clock for the controls-hide deadline. Production defaults to
/// [DateTime.now]; tests override it with a steppable fake clock because
/// `tester.pump` advances the fake-async timer queue without advancing wall
/// time, so deadline arithmetic on [DateTime.now] could never be asserted in
/// widget tests. This is file-local state, not widget API: the
/// [SlideshowScreen] constructor is unchanged. Tests may reassign this seam
/// only temporarily and MUST restore it in teardown.
@visibleForTesting
DateTime Function() slideshowControlsHideNow = DateTime.now;

/// Full-screen slideshow screen for viewing favorite media items.
class SlideshowScreen extends ConsumerStatefulWidget {
  const SlideshowScreen({super.key, required this.mediaList});

  final List<MediaEntity> mediaList;

  @override
  ConsumerState<SlideshowScreen> createState() => _SlideshowScreenState();
}

class _SlideshowScreenState extends ConsumerState<SlideshowScreen> {
  late final FocusNode _focusNode;
  bool _areControlsVisible = true;
  Timer? _controlsHideTimer;

  /// Number of hide timers allocated by [_armControlsHideTimer].
  ///
  /// Test-only allocation evidence: rapid pointer activity must not churn
  /// timers (zone interception cannot observe creations because re-arms
  /// happen in timer-callback dispatch, not in the pumping zone), so widget
  /// tests read this counter instead. Production behavior is unchanged.
  @visibleForTesting
  int get hideTimerCreations => _hideTimerCreations;
  int _hideTimerCreations = 0;

  /// The timer uses [_lastControlsActivity] to re-arm for the remaining window
  /// when it fires early, so rapid pointer events allocate O(1) timers.
  DateTime _lastControlsActivity = slideshowControlsHideNow();
  Duration _controlsHideDelay = AppConfig.defaultSlideshowControlsHideDelay;
  final ValueNotifier<Duration?> _seekNotifier = ValueNotifier(null);

  /// View-model handle captured at init for dispose-time cleanup that must
  /// not re-read (and thereby resurrect) the auto-dispose family provider.
  late final SlideshowViewModel _viewModel;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode();
    // Enable fullscreen mode
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _controlsHideDelay = ref.read(slideshowControlsHideDelayProvider);
    _restartControlsHideTimer();

    // Set up seeking callback
    _viewModel = ref.read(
      slideshowViewModelProvider(widget.mediaList).notifier,
    );
    _viewModel.onSeekRequested = (position) {
      _seekNotifier.value = position;
    };
  }

  @override
  void dispose() {
    _controlsHideTimer?.cancel();
    _controlsHideTimer = null;
    _focusNode.dispose();
    // Screen-owned seek notifier: detach the view-model callback first so a
    // late seek can never touch the disposed notifier, then dispose it along
    // with any pending seek value.
    _viewModel.onSeekRequested = null;
    _seekNotifier.dispose();
    // Restore system UI
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Intentionally no whole-state `ref.watch` here: a state subscription
    // above the Scaffold would rebuild the scaffold, the media content, and
    // the overlay on every 100ms progress tick. Structural and progress
    // subscriptions live in [_SlideshowMediaHost] and [_SlideshowOverlayHost]
    // below, which select [SlideshowStateSelectors.structuralKey] and
    // [SlideshowStateSelectors.progressKey] respectively.
    ref.listen<Duration>(slideshowControlsHideDelayProvider, (previous, next) {
      _controlsHideDelay = next;
      _restartControlsHideTimer();
    });

    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _handleKeyEvent,
        child: MouseRegion(
          cursor: _shouldHideMouse
              ? SystemMouseCursors.none
              : SystemMouseCursors.basic,
          onEnter: (_) => _handlePointerActivity(),
          onHover: (_) => _handlePointerActivity(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Main content area (structural subscription only).
              _SlideshowMediaHost(
                mediaList: widget.mediaList,
                seekNotifier: _seekNotifier,
                onToggleControls: _toggleControlsVisibility,
                onPlaybackSpeedRejected: _handlePlaybackSpeedRejected,
              ),

              // Controls overlay (structural shell + live progress islands).
              if (_areControlsVisible)
                _SlideshowOverlayHost(
                  mediaList: widget.mediaList,
                  onClose: () => Navigator.of(context).pop(),
                  onPlayPause: _handlePlayPause,
                  onDelete: Platform.isMacOS ? _handleDeleteCurrentMedia : null,
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _toggleControlsVisibility() {
    if (_areControlsVisible) {
      _controlsHideTimer?.cancel();
      _controlsHideTimer = null;
      setState(() => _areControlsVisible = false);
    } else {
      setState(() => _areControlsVisible = true);
      _restartControlsHideTimer();
    }
  }

  void _handlePointerActivity() {
    if (!_areControlsVisible) {
      setState(() => _areControlsVisible = true);
    }
    _noteControlsActivity();
  }

  /// Hot path: records activity and arms a timer only when none is
  /// outstanding. The outstanding timer re-arms itself for the remainder if
  /// it fires before the deadline (see [_onControlsHideTimerFired]).
  void _noteControlsActivity() {
    _lastControlsActivity = slideshowControlsHideNow();
    if (_controlsHideTimer == null || !_controlsHideTimer!.isActive) {
      _armControlsHideTimer();
    }
  }

  /// Arms a single timer for the remaining inactivity window.
  void _armControlsHideTimer() {
    if (_controlsHideTimer?.isActive ?? false) {
      return;
    }
    _hideTimerCreations++;
    final remaining = SlideshowControlsHidePolicy.remainingDelay(
      now: slideshowControlsHideNow(),
      lastActivity: _lastControlsActivity,
      hideDelay: _controlsHideDelay,
    );
    _controlsHideTimer = Timer(remaining, _onControlsHideTimerFired);
  }

  void _onControlsHideTimerFired() {
    _controlsHideTimer = null;
    final remaining = SlideshowControlsHidePolicy.remainingDelay(
      now: slideshowControlsHideNow(),
      lastActivity: _lastControlsActivity,
      hideDelay: _controlsHideDelay,
    );
    if (remaining > Duration.zero) {
      // Fired early: more activity arrived after arming. Re-arm for the
      // remainder so hide lands on last-activity + delay. Routes through
      // the single creation site so the allocation counter observes it.
      _armControlsHideTimer();
      return;
    }
    if (mounted) {
      setState(() => _areControlsVisible = false);
    }
  }

  bool get _shouldHideMouse =>
      !_areControlsVisible &&
      (Platform.isMacOS || Platform.isWindows || Platform.isLinux);

  /// Cold path (init, hide-delay change, tap-to-show): resets the deadline to
  /// now + delay and arms a fresh timer. Pointer activity must use
  /// [_noteControlsActivity] instead so rapid hovers do not churn timers.
  void _restartControlsHideTimer() {
    _controlsHideTimer?.cancel();
    _controlsHideTimer = null;
    _lastControlsActivity = slideshowControlsHideNow();
    _armControlsHideTimer();
  }

  void _handlePlayPause() {
    final viewModel = ref.read(
      slideshowViewModelProvider(widget.mediaList).notifier,
    );
    final state = ref.read(slideshowViewModelProvider(widget.mediaList));

    if (state is SlideshowPlaying) {
      viewModel.pauseSlideshow();
    } else if (state is SlideshowPaused) {
      viewModel.resumeSlideshow();
    } else {
      viewModel.startSlideshow();
    }
  }

  void _handlePlaybackSpeedRejected(
    double attemptedSpeed,
    double fallbackSpeed,
  ) {
    if (!mounted) {
      return;
    }

    final viewModel = ref.read(
      slideshowViewModelProvider(widget.mediaList).notifier,
    );
    viewModel.setPlaybackSpeed(fallbackSpeed);

    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          '${PlaybackSpeedPolicy.format(attemptedSpeed)}x playback is not '
          'supported for this media. Restored '
          '${PlaybackSpeedPolicy.format(fallbackSpeed)}x.',
        ),
        backgroundColor: Theme.of(context).colorScheme.error,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Moves the current slideshow item to the Trash and advances (closing the
  /// slideshow when nothing is left). Pauses playback during confirmation.
  Future<void> _handleDeleteCurrentMedia() async {
    final viewModel = ref.read(
      slideshowViewModelProvider(widget.mediaList).notifier,
    );
    final media = viewModel.currentMedia;
    if (media == null) return;

    final wasPlaying = viewModel.isPlaying;
    if (wasPlaying) {
      viewModel.pauseSlideshow();
    }

    final deleted = await confirmAndDeleteMedia(context, media);
    if (!mounted) return;

    if (!deleted) {
      if (wasPlaying) {
        viewModel.resumeSlideshow();
      }
      return;
    }

    // The grid behind us drops the item from the mutation the delete published,
    // so it is already correct on return.
    final hasMore = viewModel.removeCurrentItem();
    if (!mounted) return;
    if (hasMore) {
      _focusNode.requestFocus();
    } else {
      Navigator.of(context).pop();
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final viewModel = ref.read(
      slideshowViewModelProvider(widget.mediaList).notifier,
    );

    switch (event.logicalKey) {
      case LogicalKeyboardKey.delete:
      case LogicalKeyboardKey.backspace:
        if (Platform.isMacOS) {
          unawaited(_handleDeleteCurrentMedia());
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;

      case LogicalKeyboardKey.arrowRight:
      case LogicalKeyboardKey.space:
        viewModel.nextItem();
        return KeyEventResult.handled;

      case LogicalKeyboardKey.arrowLeft:
        viewModel.previousItem();
        return KeyEventResult.handled;

      case LogicalKeyboardKey.escape:
        Navigator.of(context).pop();
        return KeyEventResult.handled;

      case LogicalKeyboardKey.keyP:
        _handlePlayPause();
        return KeyEventResult.handled;

      case LogicalKeyboardKey.keyL:
        viewModel.toggleLoop();
        return KeyEventResult.handled;

      case LogicalKeyboardKey.keyM:
        viewModel.toggleMute();
        return KeyEventResult.handled;

      case LogicalKeyboardKey.keyS:
        viewModel.toggleShuffle();
        return KeyEventResult.handled;

      default:
        return KeyEventResult.ignored;
    }
  }
}

/// Pure deadline arithmetic for the controls-hide timer.
///
/// [remainingDelay] returns `hideDelay - (now - lastActivity)`, clamped to
/// the interval from zero to [hideDelay]. The state keeps a deadline
/// and a single outstanding [Timer]; pointer activity only refreshes
/// `lastActivity`, and the timer callback re-arms for [remainingDelay] when
/// it fires early, so hide lands on last-activity + delay.
abstract final class SlideshowControlsHidePolicy {
  /// Remaining time until `lastActivity + hideDelay`, clamped to [hideDelay].
  static Duration remainingDelay({
    required DateTime now,
    required DateTime lastActivity,
    required Duration hideDelay,
  }) {
    var remaining = hideDelay - now.difference(lastActivity);
    if (remaining.isNegative) {
      remaining = Duration.zero;
    }
    if (remaining > hideDelay) {
      remaining = hideDelay;
    }
    return remaining;
  }
}

/// Decode policy for full-screen still images.
///
/// Replaces unbounded `Image.file` decoding with an explicit
/// viewport/DPR/zoom-aware budget via Flutter's image cache facilities:
///
/// * The decode width derives from the current viewport width, the device
///   pixel ratio, and the [ZoomPanViewer] zoom headroom (max 4x), so a 4x
///   pinch-zoom still resolves detail instead of magnifying a 1024px-class
///   thumbnail ceiling (which is unsuitable as zoomed full-screen content).
/// * The longest side is capped at [maxDecodeExtent] to bound GPU/RAM cost to
///   a single visible image; eviction is left to the framework `ImageCache`
///   LRU. No whole-list prefetch and no global `ImageCache` changes.
/// * The cache key incorporates the file path and `lastModified` (revision
///   invalidation) plus the computed decode width, and deliberately excludes
///   playback progress, so progress ticks never re-key or re-decode the image.
abstract final class SlideshowImagePolicy {
  /// Zoom headroom matching `ZoomPanViewer(maxScale: 4.0)` in slideshow use.
  static const double zoomHeadroom = 4.0;

  /// Longest-side decode cap bounding per-image memory.
  static const int maxDecodeExtent = 4096;

  /// Smallest decode width requested; avoids pointless tiny decodes when the
  /// viewport reports empty/degenerate sizes (e.g. during layout warm-up).
  static const int minDecodeWidth = 512;

  static int resolveCacheWidth(Size viewport, double devicePixelRatio) {
    if (viewport.isEmpty) return minDecodeWidth;
    final physicalWidth = viewport.width * devicePixelRatio;
    if (!physicalWidth.isFinite || physicalWidth <= 0) {
      return minDecodeWidth;
    }
    final requested = (physicalWidth * zoomHeadroom).ceil();
    return requested.clamp(minDecodeWidth, maxDecodeExtent);
  }
}

/// Structural media host: rebuilds only when
/// [SlideshowStateSelectors.structuralKey] changes (navigation, tag
/// revision, deletion, shuffle, playback toggles). Progress ticks update
/// [SlideshowStateSelectors.progressKey] only, which this widget never
/// selects, so the media content is never rebuilt by ticks.
class _SlideshowMediaHost extends ConsumerWidget {
  const _SlideshowMediaHost({
    required this.mediaList,
    required this.seekNotifier,
    required this.onToggleControls,
    required this.onPlaybackSpeedRejected,
  });

  final List<MediaEntity> mediaList;
  final ValueNotifier<Duration?> seekNotifier;
  final VoidCallback onToggleControls;
  final void Function(double attemptedSpeed, double fallbackSpeed)
  onPlaybackSpeedRejected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Structural subscription: `currentIndex` alone is insufficient (tag
    // revisions, deletions and shuffle reorders keep the index), so the key
    // carries `structureRevision` (see `SlideshowStateSelectors`).
    ref.watch(
      slideshowViewModelProvider(mediaList).select((s) => s.structuralKey),
    );
    final viewModel = ref.read(slideshowViewModelProvider(mediaList).notifier);
    final currentMedia = viewModel.currentMedia;

    if (currentMedia == null) {
      return const Center(
        child: Text(
          'No media to display',
          style: TextStyle(color: Colors.white),
        ),
      );
    }

    return GestureDetector(
      onTap: onToggleControls,
      child: Container(
        color: Colors.black,
        child: Center(child: _buildMediaContent(viewModel, currentMedia)),
      ),
    );
  }

  Widget _buildMediaContent(SlideshowViewModel viewModel, MediaEntity media) {
    if (media.type.isTimeBased) {
      return SlideshowVideoPlayer(
        media: media,
        isPlaying: viewModel.isPlaying,
        isMuted: viewModel.isMuted,
        isVideoLooping: viewModel.isVideoLooping,
        playbackSpeed: viewModel.playbackSpeed,
        onProgress: viewModel.updateProgress,
        onCompleted: viewModel.nextItem,
        seekNotifier: seekNotifier,
        onPositionUpdate: viewModel.updateVideoPosition,
        onDurationUpdate: viewModel.updateVideoDuration,
        onPlaybackSpeedRejected: onPlaybackSpeedRejected,
      );
    }

    return _SlideshowStillImage(media: media);
  }
}

/// Structural overlay host: snapshots the current (structural) state for the
/// overlay shell and hands the family argument down so the overlay's live
/// progress islands can subscribe to
/// [SlideshowStateSelectors.progressKey] independently.
///
/// The snapshot is read (not watched) after the structural select, so this
/// host rebuilds exactly when structural state changes and never on ticks.
/// Progress islands inside [SlideshowOverlay] rebuild on their own.
class _SlideshowOverlayHost extends ConsumerWidget {
  const _SlideshowOverlayHost({
    required this.mediaList,
    required this.onClose,
    required this.onPlayPause,
    required this.onDelete,
  });

  final List<MediaEntity> mediaList;
  final VoidCallback onClose;
  final VoidCallback onPlayPause;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(
      slideshowViewModelProvider(mediaList).select((s) => s.structuralKey),
    );
    final viewModel = ref.read(slideshowViewModelProvider(mediaList).notifier);
    final snapshot = ref.read(slideshowViewModelProvider(mediaList));
    return SlideshowOverlay(
      state: snapshot,
      viewModel: viewModel,
      mediaList: mediaList,
      onClose: onClose,
      onPlayPause: onPlayPause,
      onDelete: onDelete,
    );
  }
}

/// Still-image cell with an explicit decode budget.
///
/// Aspect ratio is preserved via [BoxFit.contain]; load failures render the
/// same grey placeholder as before. The cache identity
/// (`ValueKey` of path + revision + decode width) is stable across progress
/// ticks and invalidates on media replacement/tag-driven revision bumps that
/// change the file (path/`lastModified`), while viewport resizes recompute
/// the width through [SlideshowImagePolicy].
class _SlideshowStillImage extends StatelessWidget {
  const _SlideshowStillImage({required this.media});

  final MediaEntity media;

  @override
  Widget build(BuildContext context) {
    final viewport = MediaQuery.sizeOf(context);
    final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = SlideshowImagePolicy.resolveCacheWidth(
      viewport,
      devicePixelRatio,
    );
    return SizedBox.expand(
      child: ZoomPanViewer(
        minScale: 1.0,
        maxScale: 4.0,
        child: Image.file(
          File(media.path),
          key: ValueKey<String>(
            'slideshow-still:${media.path}:'
            '${media.lastModified.microsecondsSinceEpoch}:$cacheWidth',
          ),
          fit: BoxFit.contain,
          gaplessPlayback: true,
          filterQuality: FilterQuality.high,
          cacheWidth: cacheWidth,
          errorBuilder: (context, error, stackTrace) {
            return Container(
              decoration: BoxDecoration(
                color: Colors.grey[800],
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Center(
                child: Icon(Icons.image, size: 64, color: Colors.white),
              ),
            );
          },
        ),
      ),
    );
  }
}
