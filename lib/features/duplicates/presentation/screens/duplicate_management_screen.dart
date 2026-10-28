import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_fast_view/features/collections/presentation/save_to_collection.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

import '../../../../core/utils/file_size_formatter.dart';
import '../../../../shared/providers/media_mutation_bus.dart';
import '../../../../shared/widgets/app_bar.dart';
import '../../../../shared/widgets/delete_media_action.dart';
import '../../domain/entities/duplicate_group.dart';
import '../../domain/entities/duplicate_scan_progress.dart';
import '../../domain/entities/keeper_strategy.dart';
import '../view_models/duplicate_scan_view_model.dart';
import '../widgets/duplicate_group_card.dart';
import '../widgets/sensitivity_selector.dart';
import 'duplicate_comparison_screen.dart';

/// Library-wide review of visually-similar images: scan, tune, and trash.
class DuplicateManagementScreen extends ConsumerWidget {
  const DuplicateManagementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(duplicateScanViewModelProvider);
    final viewModel = ref.read(duplicateScanViewModelProvider.notifier);
    final groups = switch (state) {
      DuplicateResults(:final groups) ||
      DuplicateScanning(:final groups) => groups,
      _ => const <DuplicateGroup>[],
    };
    final selected = state is DuplicateResults
        ? viewModel.selectedMedia()
        : const <MediaEntity>[];
    final displayed = <String, MediaEntity>{
      for (final group in groups)
        for (final candidate in group.candidates)
          candidate.media.id: candidate.media,
    }.values.toList(growable: false);

    // A delete or move on any screen prunes the affected copies from the groups,
    // so the list self-heals without a rescan.
    ref.listen<MediaMutation?>(mediaMutationBusProvider, (previous, next) {
      if (next == null || next.removed.isEmpty) return;
      viewModel.applyRemovedIds({for (final media in next.removed) media.id});
    });

    return Scaffold(
      appBar: CustomAppBar(
        title: 'Duplicates',
        actions: [
          PopupMenuButton<bool>(
            icon: const Icon(Icons.create_new_folder_outlined),
            tooltip: 'Save to collection',
            enabled: displayed.isNotEmpty,
            itemBuilder: (_) => [
              PopupMenuItem(
                value: true,
                child: Text(
                  'Save displayed results (${displayed.length} files)',
                ),
              ),
              if (selected.isNotEmpty)
                PopupMenuItem(
                  value: false,
                  child: Text('Save marked copies (${selected.length} files)'),
                ),
            ],
            onSelected: (saveDisplayed) => unawaited(
              saveToCollection(
                context,
                ref,
                items: (saveDisplayed ? displayed : selected).map(
                  CollectionSelectionItem.new,
                ),
                source: 'Duplicates',
                displayedResults: saveDisplayed,
                partialResults:
                    state is DuplicateScanning ||
                    (state is DuplicateResults && state.partialResults),
              ),
            ),
          ),
          if (state is DuplicateResults)
            PopupMenuButton<KeeperStrategy>(
              icon: const Icon(Icons.star_outline),
              tooltip: 'Which copy to keep',
              initialValue: state.keeperStrategy,
              onSelected: (value) =>
                  unawaited(viewModel.setKeeperStrategy(value)),
              itemBuilder: (context) => [
                for (final strategy in KeeperStrategy.values)
                  CheckedPopupMenuItem<KeeperStrategy>(
                    value: strategy,
                    checked: strategy == state.keeperStrategy,
                    child: Text(strategy.label),
                  ),
              ],
            ),
          if (state is DuplicateResults || state is DuplicateEmpty)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Rescan library',
              onPressed: () => unawaited(viewModel.scan()),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: switch (state) {
        DuplicateLoading() => const Center(child: CircularProgressIndicator()),
        DuplicateScanning(:final progress, :final snapshotWarning) =>
          _ScanningView(
            progress: progress,
            groups: state.groups,
            selection: state.selection,
            snapshotWarning: snapshotWarning,
            onCancel: viewModel.cancelScan,
          ),
        DuplicateEmpty(:final hasScanned) => _EmptyView(
          hasScanned: hasScanned,
          onScan: () => unawaited(viewModel.scan()),
        ),
        DuplicateScanError(:final message) => _ErrorView(
          message: message,
          onRetry: () => unawaited(viewModel.scan()),
        ),
        DuplicateResults() => _ResultsView(state: state, viewModel: viewModel),
      },
    );
  }
}

class _CoverageNote extends StatelessWidget {
  const _CoverageNote();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(
          Icons.info_outline,
          size: 16,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            'Similarity matching covers images already indexed in your '
            'library. Video and audio are not compared.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

class _ScanningView extends StatelessWidget {
  const _ScanningView({
    required this.progress,
    required this.groups,
    required this.selection,
    required this.snapshotWarning,
    required this.onCancel,
  });

  final DuplicateScanProgress progress;
  final List<DuplicateGroup> groups;
  final Map<String, Set<String>> selection;
  final String? snapshotWarning;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
          color: theme.colorScheme.surfaceContainerLow,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final title = Row(
                    children: [
                      Icon(
                        Icons.difference_outlined,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Finding duplicate groups',
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                    ],
                  );
                  final cancel = OutlinedButton.icon(
                    onPressed: progress.isCancelled ? null : onCancel,
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: const Text('Cancel'),
                  );
                  if (constraints.maxWidth < 420) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title,
                        const SizedBox(height: 8),
                        Align(alignment: Alignment.centerRight, child: cancel),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: title),
                      cancel,
                    ],
                  );
                },
              ),
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: progress.total == 0 ? null : progress.fraction,
              ),
              const SizedBox(height: 8),
              Text(
                progress.total == 0
                    ? 'Checking indexed images…'
                    : progress.isCancelled
                    ? 'Scan stopped · saving groups found so far…'
                    : progress.processed >= progress.total
                    ? 'Finalizing groups…'
                    : 'Hashing ${progress.processed} of ${progress.total} images'
                          '${progress.reused > 0 ? ' · ${progress.reused} reused from cache' : ''}',
                style: theme.textTheme.bodyMedium,
              ),
              if (snapshotWarning != null) ...[
                const SizedBox(height: 4),
                Text(
                  snapshotWarning!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
              if (groups.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  '${groups.length} provisional group${groups.length == 1 ? '' : 's'} · '
                  'Groups may merge as the scan continues',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: groups.isEmpty
              ? Center(
                  child: Text(
                    'Duplicate groups will appear as images are checked.',
                    style: theme.textTheme.bodyMedium,
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: groups.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final group = groups[index];
                    return DuplicateGroupCard(
                      group: group,
                      selectedForDeletion:
                          selection[group.signature] ?? const <String>{},
                      onTap: null,
                      isProvisional: true,
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _EmptyView extends StatelessWidget {
  const _EmptyView({required this.hasScanned, required this.onScan});

  final bool hasScanned;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                hasScanned ? Icons.done_all : Icons.difference_outlined,
                size: 64,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                hasScanned
                    ? 'No visually similar images found'
                    : 'Find duplicate photos',
                style: theme.textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                hasScanned
                    ? 'Nothing matched at this sensitivity. Try a looser match, '
                          'or rescan after adding folders.'
                    : 'Scan your library to group resized, re-exported, and '
                          'duplicated copies of the same image.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: onScan,
                icon: const Icon(Icons.search),
                label: Text(hasScanned ? 'Scan again' : 'Scan library'),
              ),
              const SizedBox(height: 24),
              const _CoverageNote(),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline, size: 56, color: theme.colorScheme.error),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(message, textAlign: TextAlign.center),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}

class _ResultsView extends StatelessWidget {
  const _ResultsView({required this.state, required this.viewModel});

  final DuplicateResults state;
  final DuplicateScanViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final groups = state.groups;
    final extraCopies = groups.fold<int>(
      0,
      (sum, group) => sum + group.copyCount - 1,
    );
    final reclaimable = groups.fold<int>(
      0,
      (sum, group) => sum + group.reclaimableBytes,
    );

    return Column(
      children: [
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${groups.length} group${groups.length == 1 ? '' : 's'} · '
                        '$extraCopies extra cop${extraCopies == 1 ? 'y' : 'ies'} · '
                        'up to ${formatFileSize(reclaimable)} reclaimable',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      SensitivitySelector(
                        value: state.sensitivity,
                        onChanged: (value) =>
                            unawaited(viewModel.setSensitivity(value)),
                      ),
                      const SizedBox(height: 12),
                      const _CoverageNote(),
                    ],
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: Divider(height: 1)),
              SliverPadding(
                padding: const EdgeInsets.all(16),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    if (index.isOdd) {
                      return const SizedBox(height: 12);
                    }
                    final group = groups[index ~/ 2];
                    return DuplicateGroupCard(
                      group: group,
                      selectedForDeletion:
                          state.selection[group.signature] ?? const <String>{},
                      onTap: () => _openComparison(context, group),
                    );
                  }, childCount: groups.length * 2 - 1),
                ),
              ),
            ],
          ),
        ),
        _GlobalDeleteBar(viewModel: viewModel),
      ],
    );
  }

  void _openComparison(BuildContext context, DuplicateGroup group) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
            DuplicateComparisonScreen(signature: group.signature),
      ),
    );
  }
}

class _GlobalDeleteBar extends StatelessWidget {
  const _GlobalDeleteBar({required this.viewModel});

  final DuplicateScanViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = viewModel.selectedCount;
    final bytes = viewModel.selectedBytes;

    return Material(
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: SizedBox(
          height: 48,
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    count == 0
                        ? 'Marked copies across all groups will show here'
                        : '$count marked · ${formatFileSize(bytes)} to reclaim',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                FilledButton.icon(
                  onPressed: count == 0
                      ? null
                      : () => unawaited(_deleteAll(context)),
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.colorScheme.error,
                    foregroundColor: theme.colorScheme.onError,
                  ),
                  icon: const Icon(Icons.delete_outline),
                  label: Text('Move $count to Trash'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _deleteAll(BuildContext context) async {
    final media = viewModel.selectedMedia();
    if (media.isEmpty) return;
    // confirmAndDeleteMediaBatch handles the macOS/"Delete From Source" gates,
    // confirmation, progress, Trash, and publishing to the mutation bus — which
    // the screen listens to and prunes the groups from.
    await confirmAndDeleteMediaBatch(context, media);
  }
}
