import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/app_bar.dart';
import '../view_models/settings_view_model.dart';
import '../widgets/collection_analysis_settings.dart';
import '../widgets/settings_preference_tiles.dart';

/// Screen for displaying application settings.
///
/// The shell subscribes once to the loading, value-presence, and error
/// signals, so ordinary preference changes never rebuild it: the loaded
/// subtree below stays stable and each preference row rebuilds itself
/// through its own `select`. A background reload keeps the loaded list
/// (and its scroll position) instead of tearing the whole subtree down;
/// the spinner only covers the initial load, when there is nothing to show.
/// A failed reload still surfaces the error page.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(
      settingsViewModelProvider.select(
        (settings) => (
          isLoading: settings.isLoading,
          hasValue: settings.hasValue,
          loadError: settings.error,
        ),
      ),
    );
    if (snapshot.isLoading && !snapshot.hasValue) {
      return const Scaffold(
        appBar: CustomAppBar(title: 'Settings'),
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final loadError = snapshot.loadError;
    if (loadError != null) {
      return Scaffold(
        appBar: const CustomAppBar(title: 'Settings'),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Failed to load settings'),
              const SizedBox(height: 8),
              Text('$loadError'),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => ref
                    .read(settingsViewModelProvider.notifier)
                    .refreshSettings(),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }
    return const _SettingsLoadedBody();
  }
}

class _SettingsLoadedBody extends StatelessWidget {
  const _SettingsLoadedBody();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const CustomAppBar(title: 'Settings'),
      body: ListView(
        children: [
          const SizedBox(height: 16),
          const SettingsSectionHeader('Appearance'),
          const ThemeSettingTile(),
          const Divider(),
          const SettingsSectionHeader('Playback'),
          const AutoplayVideosTile(),
          const LoopVideosTile(),
          const StartMutedTile(),
          const SlideshowControlsHideDelayTile(),
          const Divider(),
          const SettingsSectionHeader('Media Lookup'),
          const VideoFrameLookupPrecisionTile(),
          const MaximumPrecisionIndexTile(),
          const Divider(),
          const SettingsSectionHeader('Navigation'),
          const SiblingNavigationTile(),
          const ShowDirectoryTaggedMediaCountsTile(),
          const Divider(),
          const SettingsSectionHeader('Data Management'),
          const CollectionAnalysisSettings(),
          const ThumbnailDiskCacheTile(),
          const ImageLookupHistoryTile(),
          const GenerateThumbnailsTile(),
          const ThumbnailCacheTile(),
          const DeleteFromSourceTile(),
          const NavigateToSiblingAfterDirectoryDeleteTile(),
          if (Platform.isMacOS || Platform.isIOS) ...[
            const ExportSidecarsTile(),
            const ImportSidecarsTile(),
          ],
          const RescanLibraryTile(),
          const ClearMediaCacheTile(),
          const ClearDirectoryCacheTile(),
          const ClearFavoritesTile(),
          const ClearTagAssignmentsTile(),
          const ClearTagsTile(),
          const Divider(),
          const SettingsSectionHeader('About'),
          const AboutTile(),
        ],
      ),
    );
  }
}
