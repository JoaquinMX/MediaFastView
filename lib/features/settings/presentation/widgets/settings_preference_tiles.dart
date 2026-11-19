import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/video_frame_lookup_precision.dart';
import '../../../../core/utils/file_size_formatter.dart';
import '../../../../shared/providers/duplicate_providers.dart';
import '../../../sidecar/domain/entities/sidecar_import_preparation.dart';
import '../../../sidecar/domain/entities/sidecar_result.dart';
import '../../../sidecar/presentation/widgets/sidecar_root_mapping_dialog.dart';
import '../../../thumbnails/presentation/thumbnail_batch_controller.dart';
import '../../../thumbnails/presentation/thumbnail_batch_progress_dialog.dart';
import '../../../thumbnails/presentation/thumbnail_providers.dart';
import '../../domain/entities/app_settings.dart';
import '../view_models/settings_view_model.dart';

/// Preference rows for [SettingsScreen].
///
/// Each row that reflects persisted state subscribes to exactly one primitive
/// (or enum/[Duration]) field through `select`, so toggling one preference
/// rebuilds only its own row. Cache-size, maximum-precision-index and
/// thumbnail-progress subscriptions live inside their owning rows as well.
class SettingsSectionHeader extends StatelessWidget {
  const SettingsSectionHeader(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: Colors.grey,
        ),
      ),
    );
  }
}

class ThemeSettingTile extends ConsumerWidget {
  const ThemeSettingTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(
      settingsViewModelProvider.select(
        (settings) => settings.valueOrNull?.themeMode,
      ),
    );
    if (themeMode == null) {
      return const SizedBox.shrink();
    }
    return ListTile(
      title: const Text('Theme'),
      subtitle: Text(_themeModeText(themeMode)),
      trailing: DropdownButton<ThemeMode>(
        value: themeMode,
        onChanged: (ThemeMode? newMode) {
          if (newMode != null) {
            ref
                .read(settingsViewModelProvider.notifier)
                .updateThemeMode(newMode);
          }
        },
        items: ThemeMode.values.map((ThemeMode mode) {
          return DropdownMenuItem<ThemeMode>(
            value: mode,
            child: Text(_themeModeText(mode)),
          );
        }).toList(),
      ),
    );
  }
}

class AutoplayVideosTile extends ConsumerWidget {
  const AutoplayVideosTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isEnabled = ref.watch(
      settingsViewModelProvider.select(
        (settings) => settings.valueOrNull?.playbackSettings.autoplayVideos,
      ),
    );
    if (isEnabled == null) {
      return const SizedBox.shrink();
    }
    return ListTile(
      title: const Text('Autoplay Videos'),
      subtitle: const Text('Automatically start playback when a video loads'),
      trailing: Switch(
        value: isEnabled,
        onChanged: (bool value) {
          ref
              .read(settingsViewModelProvider.notifier)
              .updateAutoplayVideos(value);
        },
      ),
    );
  }
}

class LoopVideosTile extends ConsumerWidget {
  const LoopVideosTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isEnabled = ref.watch(
      settingsViewModelProvider.select(
        (settings) => settings.valueOrNull?.playbackSettings.loopVideos,
      ),
    );
    if (isEnabled == null) {
      return const SizedBox.shrink();
    }
    return ListTile(
      title: const Text('Loop Videos'),
      subtitle: const Text('Repeat videos automatically when they finish'),
      trailing: Switch(
        value: isEnabled,
        onChanged: (bool value) {
          ref.read(settingsViewModelProvider.notifier).updateLoopVideos(value);
        },
      ),
    );
  }
}

class StartMutedTile extends ConsumerWidget {
  const StartMutedTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isEnabled = ref.watch(
      settingsViewModelProvider.select(
        (settings) => settings.valueOrNull?.playbackSettings.startMuted,
      ),
    );
    if (isEnabled == null) {
      return const SizedBox.shrink();
    }
    return ListTile(
      title: const Text('Start Videos Muted'),
      subtitle: const Text('Mute videos by default when they begin playback'),
      trailing: Switch(
        value: isEnabled,
        onChanged: (bool value) {
          ref.read(settingsViewModelProvider.notifier).updateStartMuted(value);
        },
      ),
    );
  }
}

/// Slideshow auto-hide delay with write coalescing.
///
/// Pointer drags update a local preview only; a single rounded and clamped
/// [Duration] is committed through the view model in [onChangeEnd]. Keyboard
/// (and other semantic) adjustments commit one step per action, preserving
/// accessibility. The preview is discarded after the commit settles, so a
/// persistence rollback or an external update is reflected immediately.
class SlideshowControlsHideDelayTile extends ConsumerStatefulWidget {
  const SlideshowControlsHideDelayTile({super.key});

  @override
  ConsumerState<SlideshowControlsHideDelayTile> createState() =>
      _SlideshowControlsHideDelayTileState();
}

class _SlideshowControlsHideDelayTileState
    extends ConsumerState<SlideshowControlsHideDelayTile> {
  double? _previewSeconds;

  @override
  Widget build(BuildContext context) {
    final persisted = ref.watch(
      settingsViewModelProvider.select(
        (settings) => settings.valueOrNull?.slideshowControlsHideDelay,
      ),
    );
    if (persisted == null) {
      return const SizedBox.shrink();
    }
    final persistedSeconds = persisted.inSeconds.toDouble().clamp(
      slideshowControlsHideDelayMinSeconds.toDouble(),
      slideshowControlsHideDelayMaxSeconds.toDouble(),
    );
    final effectiveSeconds = (_previewSeconds ?? persistedSeconds).clamp(
      slideshowControlsHideDelayMinSeconds.toDouble(),
      slideshowControlsHideDelayMaxSeconds.toDouble(),
    );
    final seconds = effectiveSeconds.round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          title: const Text('Slideshow controls auto-hide'),
          subtitle: Text(
            'Hide slideshow controls after $seconds second${seconds == 1 ? '' : 's'} '
            'of inactivity.',
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Slider(
            value: effectiveSeconds,
            min: slideshowControlsHideDelayMinSeconds.toDouble(),
            max: slideshowControlsHideDelayMaxSeconds.toDouble(),
            divisions:
                slideshowControlsHideDelayMaxSeconds -
                slideshowControlsHideDelayMinSeconds,
            label: '$seconds s',
            onChanged: (value) {
              setState(() {
                _previewSeconds = value;
              });
            },
            onChangeEnd: (value) async {
              final commit = value.round().clamp(
                slideshowControlsHideDelayMinSeconds,
                slideshowControlsHideDelayMaxSeconds,
              );
              final committedSeconds = commit.toDouble();
              setState(() {
                _previewSeconds = committedSeconds;
              });
              await ref
                  .read(settingsViewModelProvider.notifier)
                  .updateSlideshowControlsHideDelay(Duration(seconds: commit));
              if (!mounted) {
                return;
              }
              // Reconcile with the store: a failed save rolls back to the
              // previous value and an external update wins over the preview.
              // Only clear when no newer drag has replaced the preview, so a
              // second in-flight drag is not clobbered by this completion.
              if (_previewSeconds == committedSeconds) {
                setState(() {
                  _previewSeconds = null;
                });
              }
            },
          ),
        ),
      ],
    );
  }
}

class VideoFrameLookupPrecisionTile extends ConsumerWidget {
  const VideoFrameLookupPrecisionTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final precision = ref.watch(
      settingsViewModelProvider.select(
        (settings) => settings.valueOrNull?.videoFrameLookupPrecision,
      ),
    );
    if (precision == null) {
      return const SizedBox.shrink();
    }
    return ListTile(
      title: const Text('Maximum precision video-frame search'),
      subtitle: Text(
        precision == VideoFrameLookupPrecision.maximum
            ? 'Search every decoded presentation frame. This takes longer and '
                  'uses additional cache space.'
            : 'Search five representative frames from each video.',
      ),
      trailing: Switch(
        value: precision == VideoFrameLookupPrecision.maximum,
        onChanged: (enabled) {
          ref
              .read(settingsViewModelProvider.notifier)
              .updateVideoFrameLookupPrecision(
                enabled
                    ? VideoFrameLookupPrecision.maximum
                    : VideoFrameLookupPrecision.standard,
              );
        },
      ),
    );
  }
}

class MaximumPrecisionIndexTile extends ConsumerWidget {
  const MaximumPrecisionIndexTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usage = ref.watch(maximumPrecisionCacheSizeProvider);
    return ListTile(
      title: const Text('Maximum-precision index'),
      subtitle: Text(
        usage.when(
          data: (bytes) => '${formatFileSize(bytes)} currently stored',
          loading: () => 'Calculating index size…',
          error: (_, __) => 'Index size unavailable',
        ),
      ),
      trailing: const Icon(Icons.delete_outline),
      onTap: () => _showClearMaximumPrecisionIndexDialog(context, ref),
    );
  }

  Future<void> _showClearMaximumPrecisionIndexDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear maximum-precision index'),
        content: const Text(
          'Remove every decoded-frame descriptor from the local cache? '
          'Standard five-frame indexes and media files are not affected.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Clear index'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) {
      return;
    }
    try {
      await ref
          .read(settingsViewModelProvider.notifier)
          .clearMaximumPrecisionIndex();
      // No extra invalidate here: the view model already invalidates
      // [maximumPrecisionCacheSizeProvider] after clearing, and a second
      // invalidate would recompute the cache size twice.
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Maximum-precision index cleared')),
      );
    } catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not clear index: $error')));
    }
  }
}

class SiblingNavigationTile extends ConsumerWidget {
  const SiblingNavigationTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isEnabled = ref.watch(
      settingsViewModelProvider.select(
        (settings) => settings.valueOrNull?.autoNavigateSiblingDirectories,
      ),
    );
    if (isEnabled == null) {
      return const SizedBox.shrink();
    }
    return ListTile(
      title: const Text('Auto-Navigate Sibling Directories'),
      subtitle: const Text(
        'Skip confirmation prompts when moving between sibling directories in full-screen view.',
      ),
      trailing: Switch(
        value: isEnabled,
        onChanged: (bool value) {
          ref
              .read(settingsViewModelProvider.notifier)
              .updateAutoNavigateSiblingDirectories(value);
        },
      ),
    );
  }
}

class ShowDirectoryTaggedMediaCountsTile extends ConsumerWidget {
  const ShowDirectoryTaggedMediaCountsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isEnabled = ref.watch(
      settingsViewModelProvider.select(
        (settings) => settings.valueOrNull?.showDirectoryTaggedMediaCounts,
      ),
    );
    if (isEnabled == null) {
      return const SizedBox.shrink();
    }
    return ListTile(
      title: const Text('Show Directory Tagged Media Counts'),
      subtitle: const Text(
        'Display tagged versus total media counts on directory cards.',
      ),
      trailing: Switch(
        value: isEnabled,
        onChanged: (bool value) {
          ref
              .read(settingsViewModelProvider.notifier)
              .updateShowDirectoryTaggedMediaCounts(value);
        },
      ),
    );
  }
}

class ThumbnailDiskCacheTile extends ConsumerWidget {
  const ThumbnailDiskCacheTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isEnabled = ref.watch(
      settingsViewModelProvider.select(
        (settings) => settings.valueOrNull?.thumbnailDiskCacheEnabled,
      ),
    );
    if (isEnabled == null) {
      return const SizedBox.shrink();
    }
    return ListTile(
      title: const Text('Thumbnail Caching'),
      subtitle: const Text(
        'Keep generated image and video previews on disk for faster browsing. '
        'When disabled, previews are temporary and memory-only.',
      ),
      trailing: Switch(
        value: isEnabled,
        onChanged: (bool value) {
          ref
              .read(settingsViewModelProvider.notifier)
              .updateThumbnailDiskCache(value);
        },
      ),
    );
  }
}

class ImageLookupHistoryTile extends ConsumerWidget {
  const ImageLookupHistoryTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isEnabled = ref.watch(
      settingsViewModelProvider.select(
        (settings) => settings.valueOrNull?.imageLookupHistoryEnabled,
      ),
    );
    if (isEnabled == null) {
      return const SizedBox.shrink();
    }
    return ListTile(
      title: const Text('Save Media Lookup History'),
      subtitle: const Text(
        'Save Media Matches and similar-media searches for each profile. '
        'Original local query files are referenced in place and are not copied. '
        'Linked images in Media Matches are retained with saved history for '
        'offline reopening.',
      ),
      trailing: Switch(
        value: isEnabled,
        onChanged: ref
            .read(settingsViewModelProvider.notifier)
            .updateImageLookupHistory,
      ),
    );
  }
}

class GenerateThumbnailsTile extends ConsumerWidget {
  const GenerateThumbnailsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cacheEnabled =
        ref.watch(
          settingsViewModelProvider.select(
            (settings) => settings.valueOrNull?.thumbnailDiskCacheEnabled,
          ),
        ) ??
        const AppSettings.initial().thumbnailDiskCacheEnabled;
    final progress = ref.watch(thumbnailBatchControllerProvider);
    return ListTile(
      enabled: cacheEnabled,
      title: const Text('Pre-generate Thumbnails'),
      subtitle: Text(
        !cacheEnabled
            ? 'Enable thumbnail caching to generate previews in advance.'
            : progress.isActive
            ? '${progress.completed} of ${progress.total} processed'
            : 'Generate image and video previews for the active library.',
      ),
      trailing: progress.isActive
          ? SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(value: progress.fraction),
            )
          : const Icon(Icons.photo_library_outlined),
      onTap: cacheEnabled
          ? () => _showGenerateThumbnailsDialog(context, ref)
          : null,
    );
  }

  Future<void> _showGenerateThumbnailsDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final controller = ref.read(thumbnailBatchControllerProvider.notifier);
    final current = ref.read(thumbnailBatchControllerProvider);
    if (!current.isActive) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Pre-generate Thumbnails'),
          content: const Text(
            'Generate standard-size previews for every image and video in the '
            'active library? Browsing remains available and visible thumbnails '
            'take priority. You can cancel at any time.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Generate'),
            ),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) {
        return;
      }
      unawaited(controller.start());
    }

    if (!context.mounted) {
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const ThumbnailBatchProgressDialog(),
    );
  }
}

class ThumbnailCacheTile extends ConsumerWidget {
  const ThumbnailCacheTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usage = ref.watch(thumbnailCacheUsageProvider);
    return ListTile(
      title: const Text('Clear Thumbnail Cache'),
      subtitle: Text(
        usage.when(
          data: (bytes) => '${formatFileSize(bytes)} currently stored',
          loading: () => 'Calculating cache usage…',
          error: (_, __) => 'Cache usage unavailable',
        ),
      ),
      trailing: const Icon(Icons.delete_outline),
      onTap: () => _showClearThumbnailCacheDialog(context, ref),
    );
  }

  Future<void> _showClearThumbnailCacheDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear Thumbnail Cache'),
        content: const Text(
          'Remove all generated image and video previews? Original media is not '
          'changed, and previews will be generated again as needed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) {
      return;
    }

    final cleared = await ref
        .read(thumbnailBatchControllerProvider.notifier)
        .clearCache();
    if (!context.mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          cleared
              ? 'Thumbnail cache cleared.'
              : 'Could not clear the thumbnail cache while generation is active.',
        ),
      ),
    );
  }
}

class DeleteFromSourceTile extends ConsumerWidget {
  const DeleteFromSourceTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isEnabled = ref.watch(
      settingsViewModelProvider.select(
        (settings) => settings.valueOrNull?.deleteFromSourceEnabled,
      ),
    );
    if (isEnabled == null) {
      return const SizedBox.shrink();
    }
    return ListTile(
      title: const Text('Delete From Source'),
      subtitle: const Text(
        'When enabled, delete operations remove the original files or directories '
        'from disk. When disabled, files remain on disk.',
      ),
      trailing: Switch(
        value: isEnabled,
        onChanged: (bool value) {
          ref
              .read(settingsViewModelProvider.notifier)
              .updateDeleteFromSource(value);
        },
      ),
    );
  }
}

class NavigateToSiblingAfterDirectoryDeleteTile extends ConsumerWidget {
  const NavigateToSiblingAfterDirectoryDeleteTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isEnabled = ref.watch(
      settingsViewModelProvider.select(
        (settings) =>
            settings.valueOrNull?.navigateToSiblingAfterDirectoryDelete,
      ),
    );
    if (isEnabled == null) {
      return const SizedBox.shrink();
    }
    return ListTile(
      title: const Text('Open Next Folder After Delete'),
      subtitle: const Text(
        'After deleting the folder you are viewing, open the next sibling '
        'folder (or the previous one) instead of going back. Falls back to '
        'going back when there are no sibling folders.',
      ),
      trailing: Switch(
        value: isEnabled,
        onChanged: (bool value) {
          ref
              .read(settingsViewModelProvider.notifier)
              .updateNavigateToSiblingAfterDirectoryDelete(value);
        },
      ),
    );
  }
}

class ExportSidecarsTile extends ConsumerWidget {
  const ExportSidecarsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      title: const Text('Save Tags & Favorites to Disk'),
      subtitle: const Text(
        'Choose a backup file for the current profile\'s tags and favorites.',
      ),
      trailing: const Icon(Icons.save_alt),
      onTap: () => _showExportSidecarsDialog(context, ref),
    );
  }
}

class ImportSidecarsTile extends ConsumerWidget {
  const ImportSidecarsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      title: const Text('Load Tags & Favorites from Disk'),
      subtitle: const Text(
        'Choose a Media Fast View backup and merge it into the current profile.',
      ),
      trailing: const Icon(Icons.file_download_outlined),
      onTap: () => _showImportSidecarsDialog(context, ref),
    );
  }
}

class RescanLibraryTile extends ConsumerWidget {
  const RescanLibraryTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      title: const Text('Rescan Library'),
      subtitle: const Text(
        'Re-read every folder from disk to pick up files added, changed, or '
        'removed outside the app. Tags and favorites are kept for everything '
        'still present.',
      ),
      trailing: const Icon(Icons.refresh),
      onTap: () => _showRescanLibraryDialog(context, ref),
    );
  }
}

class ClearMediaCacheTile extends ConsumerWidget {
  const ClearMediaCacheTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      title: const Text('Clean Cached Media'),
      subtitle: const Text(
        'Remove entries for files and folders that no longer exist on disk, so '
        'they stop appearing in tag filters. Tags and favorites are kept for '
        'everything still present.',
      ),
      trailing: const Icon(Icons.cleaning_services),
      onTap: () => _showClearMediaCacheDialog(context, ref),
    );
  }
}

class ClearDirectoryCacheTile extends ConsumerWidget {
  const ClearDirectoryCacheTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      title: const Text('Clear Directory Cache'),
      subtitle: const Text('Remove all stored directory data and bookmarks'),
      trailing: const Icon(Icons.delete_forever, color: Colors.red),
      onTap: () => _showClearCacheDialog(context, ref),
    );
  }
}

class ClearFavoritesTile extends ConsumerWidget {
  const ClearFavoritesTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      title: const Text('Clear All Favorites'),
      subtitle: const Text('Remove all favorited media items'),
      trailing: const Icon(Icons.favorite_border, color: Colors.red),
      onTap: () => _showClearFavoritesDialog(context, ref),
    );
  }
}

class ClearTagAssignmentsTile extends ConsumerWidget {
  const ClearTagAssignmentsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      title: const Text('Clear All Assigned Tags'),
      subtitle: const Text(
        'Remove tag assignments from all media and directories',
      ),
      trailing: const Icon(Icons.label_off, color: Colors.red),
      onTap: () => _showClearTagAssignmentsDialog(context, ref),
    );
  }
}

class ClearTagsTile extends ConsumerWidget {
  const ClearTagsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      title: const Text('Clear All Tags'),
      subtitle: const Text('Delete all tags and their assignments'),
      trailing: const Icon(Icons.delete_sweep, color: Colors.red),
      onTap: () => _showClearTagsDialog(context, ref),
    );
  }
}

class AboutTile extends StatelessWidget {
  const AboutTile({super.key});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: const Text('About Media Fast View'),
      subtitle: const Text('Version 1.0.0'),
      onTap: () => _showAboutDialog(context),
    );
  }
}

Future<void> _showExportSidecarsDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final viewModel = ref.read(settingsViewModelProvider.notifier);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Save Tags & Favorites to Disk'),
      content: const Text(
        'This creates one portable JSON backup containing the current '
        'profile\'s tags and favorites. It never copies or changes your '
        'media files.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Save'),
        ),
      ],
    ),
  );

  if (confirmed != true || !context.mounted) {
    return;
  }

  final rootNavigator = Navigator.of(context, rootNavigator: true);
  final messenger = ScaffoldMessenger.of(context);
  final progress = ValueNotifier<double?>(null);
  _showSidecarProgressDialog(context, 'Saving tags & favorites…', progress);

  SidecarExportResult? result;
  Object? failure;
  try {
    result = await viewModel.exportSidecars(
      onProgress: (done, total) {
        progress.value = total > 0 ? done / total : null;
      },
    );
  } catch (error) {
    failure = error;
  } finally {
    rootNavigator.pop();
    progress.dispose();
  }

  if (result == null && failure == null) {
    return;
  }
  _showSidecarSummary(
    messenger,
    failure == null
        ? result!.describe()
        : 'Failed to save tags & favorites: '
              '${_sidecarErrorMessage(failure)}',
    isError: failure != null || result!.hasFailures,
  );
}

Future<void> _showImportSidecarsDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final viewModel = ref.read(settingsViewModelProvider.notifier);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Load Tags & Favorites from Disk'),
      content: const Text(
        'Choose a Media Fast View backup to merge into the current profile. '
        'Existing tags and favorites are never deleted.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Load'),
        ),
      ],
    ),
  );

  if (confirmed != true || !context.mounted) {
    return;
  }

  final messenger = ScaffoldMessenger.of(context);
  SidecarImportPreparation? preparation;
  try {
    preparation = await viewModel.prepareSidecarImport();
  } catch (error) {
    _showSidecarSummary(
      messenger,
      'Failed to load tags & favorites: ${_sidecarErrorMessage(error)}',
      isError: true,
    );
    return;
  }
  if (preparation == null || !context.mounted) {
    return;
  }
  if (!preparation.hasTrackedRoots && preparation.backup.roots.isNotEmpty) {
    _showSidecarSummary(
      messenger,
      'Add your media folders to the library before loading this backup.',
      isError: true,
    );
    return;
  }

  final rootMappings = await showSidecarRootMappingDialog(context, preparation);
  if (rootMappings == null || !context.mounted) {
    return;
  }

  final rootNavigator = Navigator.of(context, rootNavigator: true);
  final progress = ValueNotifier<double?>(null);
  _showSidecarProgressDialog(context, 'Loading tags & favorites…', progress);

  SidecarImportResult? result;
  Object? failure;
  try {
    result = await viewModel.importSidecars(
      preparation: preparation,
      rootMappings: rootMappings,
      onProgress: (done, total) {
        progress.value = total > 0 ? done / total : null;
      },
    );
  } catch (error) {
    failure = error;
  } finally {
    rootNavigator.pop();
    progress.dispose();
  }

  _showSidecarSummary(
    messenger,
    failure == null
        ? result!.describe()
        : 'Failed to load tags & favorites: '
              '${_sidecarErrorMessage(failure)}',
    isError: failure != null || result!.hasFailures,
  );
}

void _showSidecarProgressDialog(
  BuildContext context,
  String label,
  ValueNotifier<double?> progress,
) {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      content: Row(
        children: [
          SizedBox(
            width: 32,
            height: 32,
            child: ValueListenableBuilder<double?>(
              valueListenable: progress,
              builder: (context, value, _) =>
                  CircularProgressIndicator(value: value),
            ),
          ),
          const SizedBox(width: 20),
          Expanded(child: Text(label)),
        ],
      ),
    ),
  );
}

void _showSidecarSummary(
  ScaffoldMessengerState messenger,
  String message, {
  required bool isError,
}) {
  messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: isError ? Colors.red : Colors.green,
      duration: const Duration(seconds: 5),
    ),
  );
}

String _sidecarErrorMessage(Object error) {
  if (error case FormatException(:final message)) {
    return message;
  }
  return '$error';
}

Future<void> _showRescanLibraryDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final viewModel = ref.read(settingsViewModelProvider.notifier);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Rescan Library'),
      content: const Text(
        'This re-reads every folder in your library from disk. It can take a '
        'while on a large library, and nothing on disk is changed — your tags '
        'and favorites are kept for every file that is still there.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Rescan'),
        ),
      ],
    ),
  );

  if (confirmed != true || !context.mounted) {
    return;
  }

  final rootNavigator = Navigator.of(context, rootNavigator: true);
  final messenger = ScaffoldMessenger.of(context);
  final progress = ValueNotifier<double?>(null);
  _showSidecarProgressDialog(context, 'Rescanning library…', progress);

  final folders = await viewModel.rescanLibrary(
    onProgress: (done, total) {
      progress.value = total > 0 ? done / total : null;
    },
  );

  rootNavigator.pop();
  progress.dispose();

  messenger.showSnackBar(
    SnackBar(
      content: Text(
        folders == null
            ? 'Failed to rescan the library.'
            : 'Rescanned $folders '
                  '${folders == 1 ? 'folder' : 'folders'} from disk.',
      ),
      backgroundColor: folders == null ? Colors.red : Colors.green,
      duration: const Duration(seconds: 5),
    ),
  );
}

Future<void> _showClearMediaCacheDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final viewModel = ref.read(settingsViewModelProvider.notifier);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Clean Cached Media'),
      content: const Text(
        'This checks your library against disk and removes cached entries '
        'whose file or folder is gone. Anything still on disk keeps its tags '
        'and favorites, and nothing is deleted from disk.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Clean'),
        ),
      ],
    ),
  );

  if (confirmed != true || !context.mounted) {
    return;
  }

  final messenger = ScaffoldMessenger.of(context);
  final removed = await viewModel.clearMediaCache();

  final String message;
  if (removed == null) {
    message = 'Failed to clean media cache.';
  } else if (removed == 0) {
    message = 'Everything in the cache is still on disk — nothing to clean.';
  } else {
    message =
        'Removed $removed stale '
        '${removed == 1 ? 'entry' : 'entries'} for files no longer on disk.';
  }

  messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: removed == null ? Colors.red : Colors.green,
      duration: const Duration(seconds: 5),
    ),
  );
}

void _showClearCacheDialog(BuildContext context, WidgetRef ref) {
  showDialog(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Clear Directory Cache'),
      content: const Text(
        'This will remove all stored directory data and bookmarks. '
        'You will need to re-add your directories after clearing the cache. '
        'This action cannot be undone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () async {
            Navigator.of(dialogContext).pop();
            final success = await ref
                .read(settingsViewModelProvider.notifier)
                .clearDirectoryCache();
            if (!context.mounted) {
              return;
            }
            _showOperationResult(
              context,
              success,
              successMessage: 'Directory cache cleared successfully',
              failurePrefix: 'Failed to clear cache',
            );
          },
          child: const Text('Clear', style: TextStyle(color: Colors.red)),
        ),
      ],
    ),
  );
}

void _showClearFavoritesDialog(BuildContext context, WidgetRef ref) {
  showDialog(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Clear All Favorites'),
      content: const Text(
        'This will remove all favorited media items. '
        'You can re-favorite items after clearing. '
        'This action cannot be undone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () async {
            Navigator.of(dialogContext).pop();
            final success = await ref
                .read(settingsViewModelProvider.notifier)
                .clearFavorites();
            if (!context.mounted) {
              return;
            }
            _showOperationResult(
              context,
              success,
              successMessage: 'All favorites cleared successfully',
              failurePrefix: 'Failed to clear favorites',
            );
          },
          child: const Text('Clear', style: TextStyle(color: Colors.red)),
        ),
      ],
    ),
  );
}

void _showClearTagAssignmentsDialog(BuildContext context, WidgetRef ref) {
  showDialog(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Clear All Assigned Tags'),
      content: const Text(
        'This will remove tag assignments from all media items and '
        'directories while keeping your tags. This action cannot be undone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () async {
            Navigator.of(dialogContext).pop();
            final success = await ref
                .read(settingsViewModelProvider.notifier)
                .clearTagAssignments();
            if (!context.mounted) {
              return;
            }
            _showOperationResult(
              context,
              success,
              successMessage: 'All tag assignments cleared successfully',
              failurePrefix: 'Failed to clear tag assignments',
            );
          },
          child: const Text('Clear', style: TextStyle(color: Colors.red)),
        ),
      ],
    ),
  );
}

void _showClearTagsDialog(BuildContext context, WidgetRef ref) {
  showDialog(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Clear All Tags'),
      content: const Text(
        'This will delete all tags and remove their assignments from your '
        'library. This action cannot be undone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () async {
            Navigator.of(dialogContext).pop();
            final success = await ref
                .read(settingsViewModelProvider.notifier)
                .clearTags();
            if (!context.mounted) {
              return;
            }
            _showOperationResult(
              context,
              success,
              successMessage: 'All tags cleared successfully',
              failurePrefix: 'Failed to clear tags',
            );
          },
          child: const Text('Clear', style: TextStyle(color: Colors.red)),
        ),
      ],
    ),
  );
}

void _showOperationResult(
  BuildContext context,
  bool success, {
  required String successMessage,
  required String failurePrefix,
}) {
  if (!context.mounted) {
    return;
  }

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(success ? successMessage : '$failurePrefix.'),
      backgroundColor: success ? Colors.green : Colors.red,
    ),
  );
}

void _showAboutDialog(BuildContext context) {
  showDialog(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('About Media Fast View'),
      content: const Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Version: 1.0.0'),
          SizedBox(height: 8),
          Text('A fast and efficient media viewer for your local files.'),
          SizedBox(height: 8),
          Text('Built with Flutter and Riverpod.'),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

String _themeModeText(ThemeMode mode) {
  return switch (mode) {
    ThemeMode.system => 'System',
    ThemeMode.light => 'Light',
    ThemeMode.dark => 'Dark',
  };
}
