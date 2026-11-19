import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media_library/domain/entities/media_entity.dart';
import '../../../tagging/domain/entities/tag_entity.dart';
import '../../../../core/services/file_transfer_result.dart';
import '../../../../shared/widgets/favorite_toggle_button.dart';
import '../../../../shared/widgets/media_playback_controls.dart';
import '../../../../shared/widgets/media_progress_indicator.dart';
import '../../../../shared/widgets/tag_overlay.dart';
import '../../../../shared/widgets/video_bottom_controls.dart';
import '../../../../shared/utils/playback_speed_policy.dart';
import '../../domain/entities/viewer_state_entity.dart';
import '../view_models/full_screen_view_model.dart';

/// Full-screen-local overlay split into narrowly-selected subtrees.
///
/// The screen renders this widget (instead of one `BaseMediaViewerOverlay`
/// fed by a full-state watch) when controls are visible. It composes two
/// independent [Consumer] subtrees:
///
/// * [_FullScreenMetadataBar] — header actions, tags, and the item counter.
///   Selects identity/tags/favorite/counter fields only, so playback
///   position ticks never rebuild it.
/// * [_FullScreenTimelineBar] — playback controls and the video bottom
///   controls. Selects timeline + playback-setting fields only, so
///   position-only updates rebuild just this subtree.
///
/// [activeMediaId] names the media item the shared player should currently
/// drive. `null` (the default) is a no-op that drives the on-screen media;
/// a non-null value gates only the playing indicator to the active item, so
/// an off-screen player's state never renders as playing here. All other
/// timeline affordances still reflect the on-screen media.
class FullScreenControlsOverlay extends StatelessWidget {
  const FullScreenControlsOverlay({
    super.key,
    required this.onClose,
    required this.onHelp,
    required this.onToggleFavorite,
    required this.onEditTags,
    required this.onRemoveMembership,
    required this.onTransfer,
    required this.onDelete,
    required this.onTagTapped,
    required this.onNext,
    required this.onPrevious,
    required this.onSeek,
    this.removingMembership = false,
    this.activeMediaId,
  });

  final VoidCallback onClose;
  final VoidCallback onHelp;
  final FavoriteToggleCallback onToggleFavorite;
  final ValueChanged<MediaEntity> onEditTags;
  final VoidCallback onRemoveMembership;
  final ValueChanged<TransferMode> onTransfer;
  final ValueChanged<MediaEntity> onDelete;
  final ValueChanged<TagEntity> onTagTapped;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final ValueChanged<Duration> onSeek;
  final bool removingMembership;

  /// Active-player input. Optional; `null` drives the on-screen media.
  final String? activeMediaId;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        _FullScreenMetadataBar(
          onClose: onClose,
          onHelp: onHelp,
          onToggleFavorite: onToggleFavorite,
          onEditTags: onEditTags,
          onRemoveMembership: onRemoveMembership,
          onTransfer: onTransfer,
          onDelete: onDelete,
          onTagTapped: onTagTapped,
          removingMembership: removingMembership,
        ),
        _FullScreenTimelineBar(
          onNext: onNext,
          onPrevious: onPrevious,
          onSeek: onSeek,
          activeMediaId: activeMediaId,
        ),
      ],
    );
  }
}

/// Top overlay: actions, tags, counter. Never subscribes to timeline fields.
class _FullScreenMetadataBar extends ConsumerWidget {
  const _FullScreenMetadataBar({
    required this.onClose,
    required this.onHelp,
    required this.onToggleFavorite,
    required this.onEditTags,
    required this.onRemoveMembership,
    required this.onTransfer,
    required this.onDelete,
    required this.onTagTapped,
    required this.removingMembership,
  });

  final VoidCallback onClose;
  final VoidCallback onHelp;
  final FavoriteToggleCallback onToggleFavorite;
  final ValueChanged<MediaEntity> onEditTags;
  final VoidCallback onRemoveMembership;
  final ValueChanged<TransferMode> onTransfer;
  final ValueChanged<MediaEntity> onDelete;
  final ValueChanged<TagEntity> onTagTapped;
  final bool removingMembership;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Narrow selection: identity (id/path/type/tag-list instance),
    // favorite, counter, and tag-list identities — NOT position/duration/
    // playback settings. Same-id path or tag changes still rebuild: path
    // swaps the value and every tag mutation installs a new tagIds list
    // instance, while position-only updates reuse the identical list via
    // copyWith (identity equality), so no per-tick join allocation.
    final selection = ref.watch(
      fullScreenViewModelProvider.select(
        (state) => state is FullScreenLoaded
            ? (
                index: state.currentIndex,
                total: state.mediaList.length,
                id: state.currentMedia.id,
                path: state.currentMedia.path,
                type: state.currentMedia.type,
                tagIds: state.currentMedia.tagIds,
                isFavorite: state.isFavorite,
                allTags: state.allTags,
                currentTags: state.currentMediaTags,
              )
            : null,
      ),
    );
    if (selection == null) {
      return const SizedBox.shrink();
    }

    final viewModel = ref.read(fullScreenViewModelProvider.notifier);
    final state = ref.read(fullScreenViewModelProvider);
    if (state is! FullScreenLoaded) {
      return const SizedBox.shrink();
    }
    final media = state.currentMedia;
    // Guard against a stale selection racing a navigation.
    if (media.id != selection.id || media.path != selection.path) {
      return const SizedBox.shrink();
    }
    final assetAvailable = viewModel.currentAssetAvailable;
    final colorScheme = Theme.of(context).colorScheme;

    final trailingActions = <Widget>[
      IconButton(
        onPressed: onHelp,
        icon: Icon(Icons.help_outline, color: colorScheme.onSurface),
        tooltip: 'Keyboard shortcuts (?)',
      ),
      if (assetAvailable)
        FavoriteToggleButton(
          isFavorite: selection.isFavorite,
          onToggle: onToggleFavorite,
          iconSize: 28,
          favoriteColor: colorScheme.error,
          idleColor: colorScheme.onSurface,
        ),
      if (assetAvailable)
        IconButton.filledTonal(
          onPressed: () => onEditTags(media),
          icon: const Icon(Icons.add),
          tooltip: 'Add or edit tags',
          style: IconButton.styleFrom(
            foregroundColor: colorScheme.onSurface,
            backgroundColor: colorScheme.primary.withValues(alpha: 0.2),
          ),
        ),
      if (viewModel.canRemoveCurrentMembership)
        IconButton(
          onPressed: removingMembership ? null : onRemoveMembership,
          icon: const Icon(Icons.remove_circle_outline),
          tooltip: 'Remove from collection (original stays)',
        )
      else if (Platform.isMacOS && assetAvailable)
        PopupMenuButton<TransferMode>(
          icon: Icon(
            Icons.drive_file_move_outline,
            color: colorScheme.onSurface,
          ),
          tooltip: 'Move (⌘M) or copy (⌘D)',
          onSelected: onTransfer,
          itemBuilder: (context) => const [
            PopupMenuItem(value: TransferMode.move, child: Text('Move to…')),
            PopupMenuItem(value: TransferMode.copy, child: Text('Copy to…')),
          ],
        ),
      if (Platform.isMacOS && assetAvailable)
        IconButton(
          onPressed: () => onDelete(media),
          icon: Icon(Icons.delete_outline, color: colorScheme.error),
          tooltip: 'Move to Trash (Del)',
        ),
    ];

    return Align(
      alignment: Alignment.topCenter,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.black.withValues(alpha: 0.7), Colors.transparent],
          ),
        ),
        child: SafeArea(
          top: true,
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: onClose,
                      icon: Platform.isMacOS
                          ? Icon(Icons.arrow_back, color: colorScheme.onSurface)
                          : Icon(Icons.close, color: colorScheme.onSurface),
                    ),
                    const Spacer(),
                    ...trailingActions,
                  ],
                ),
                const SizedBox(height: 12),
                TagOverlay(
                  tags: selection.allTags,
                  selectedTagIds: assetAvailable
                      ? media.tagIds.toSet()
                      : const <String>{},
                  onTagTapped: assetAvailable ? onTagTapped : null,
                ),
                const SizedBox(height: 12),
                MediaProgressIndicator(
                  currentIndex: selection.index,
                  totalItems: selection.total,
                  showProgressBar: false,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Bottom overlay: playback + video controls. Rebuilds on timeline updates
/// without touching the media surface or the metadata bar above.
class _FullScreenTimelineBar extends ConsumerWidget {
  const _FullScreenTimelineBar({
    required this.onNext,
    required this.onPrevious,
    required this.onSeek,
    this.activeMediaId,
  });

  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final ValueChanged<Duration> onSeek;

  /// Active-player input. Optional; `null` drives the on-screen media.
  final String? activeMediaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Narrow selection: timeline values plus the playback settings that the
    // timeline visualizes. Position-only updates change just the millisecond
    // fields and rebuild only this subtree.
    final selection = ref.watch(
      fullScreenViewModelProvider.select(
        (state) => state is FullScreenLoaded
            ? (
                id: state.currentMedia.id,
                isTimeBased: state.currentMedia.type.isTimeBased,
                positionMs: state.currentPosition.inMilliseconds,
                durationMs: state.totalDuration.inMilliseconds,
                isPlaying: state.isPlaying,
                isMuted: state.isMuted,
                isLooping: state.isLooping,
                playbackSpeed: state.playbackSpeed,
              )
            : null,
      ),
    );
    if (selection == null) {
      return const SizedBox.shrink();
    }

    final viewModel = ref.read(fullScreenViewModelProvider.notifier);
    final isActive = activeMediaId == null || activeMediaId == selection.id;

    final progress = selection.durationMs > 0
        ? selection.positionMs / selection.durationMs
        : 0.0;
    final totalDuration = Duration(milliseconds: selection.durationMs);

    if (selection.isTimeBased) {
      return Align(
        alignment: Alignment.bottomCenter,
        child: VideoBottomControls(
          config: VideoBottomControlsConfig(
            showRow1: false,
            showRow2: true,
            showRow3: true,
            showRow4: true,
            showShuffleInRow4: false,
            showVideoLoopInRow4: false,
            isFullScreen: true,
            currentIndex: 0,
            totalItems: 1,
            videoProgress: progress,
            onSeek: onSeek,
            totalDuration: totalDuration,
            isPlaying: isActive && selection.isPlaying,
            onPlayPause: viewModel.togglePlayPause,
            onNext: onNext,
            onPrevious: onPrevious,
            isLooping: selection.isLooping,
            onToggleLoop: viewModel.toggleLoop,
            isMuted: selection.isMuted,
            onToggleMute: viewModel.toggleMute,
            isShuffleEnabled: false,
            onToggleShuffle: () {},
            isVideoLooping: false,
            onToggleVideoLoop: () {},
            playbackSpeed: selection.playbackSpeed,
            onPlaybackSpeedSelected: viewModel.setPlaybackSpeed,
            playbackSpeedOptions: PlaybackSpeedPolicy.presets,
          ),
        ),
      );
    }

    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [Colors.black.withValues(alpha: 0.8), Colors.transparent],
          ),
        ),
        child: SafeArea(
          top: false,
          bottom: true,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: MediaPlaybackControls(
              isPlaying: selection.isPlaying,
              isLooping: selection.isLooping,
              isShuffleEnabled: false,
              isMuted: selection.isMuted,
              playbackSpeed: selection.playbackSpeed,
              playbackSpeedOptions: PlaybackSpeedPolicy.presets,
              progress: progress,
              totalDuration: totalDuration,
              onPlayPause: viewModel.togglePlayPause,
              onNext: onNext,
              onPrevious: onPrevious,
              onToggleLoop: viewModel.toggleLoop,
              onToggleShuffle: () {},
              onToggleMute: viewModel.toggleMute,
              onToggleVideoLoop: () {},
              onDurationSelected: (_) {},
              onPlaybackSpeedSelected: viewModel.setPlaybackSpeed,
              onSeek: null,
              visibility: const MediaPlaybackControlVisibility(
                showPrevious: true,
                showNext: true,
                showPlayPause: false,
                showLoop: false,
                showMute: false,
                showShuffle: false,
                showDurationSlider: false,
                showProgressBar: false,
                showVideoLoop: false,
                showPlaybackSpeed: false,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
