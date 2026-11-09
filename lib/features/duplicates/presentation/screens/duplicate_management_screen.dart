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
import '../providers/duplicate_review_providers.dart';
import '../view_models/duplicate_scan_view_model.dart';
import '../widgets/duplicate_group_card.dart';
import '../widgets/sensitivity_selector.dart';
import 'duplicate_comparison_screen.dart';

/// Library-wide review of visually-similar images: scan, tune, and trash.
///
/// Progress/header rows subscribe to narrow `select()`ed providers so a
/// hashing tick never rebuilds unchanged group cards; each card watches only
/// its own signature's group + selection.
class DuplicateManagementScreen extends ConsumerWidget {
  const DuplicateManagementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(duplicateReviewStatusProvider);
    final viewModel = ref.read(duplicateScanViewModelProvider.notifier);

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
          const _SaveMenu(),
          if (status == DuplicateReviewStatus.results) const _KeeperMenu(),
          if (status == DuplicateReviewStatus.results ||
              status == DuplicateReviewStatus.empty)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Rescan library',
              onPressed: () => unawaited(viewModel.scan()),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: switch (status) {
        DuplicateReviewStatus.loading => const Center(
          child: CircularProgressIndicator(),
        ),
        DuplicateReviewStatus.scanning => const _ScanningView(),
        DuplicateReviewStatus.empty => const _EmptyView(),
        DuplicateReviewStatus.error => const _ErrorView(),
        DuplicateReviewStatus.results => const _ResultsView(),
      },
    );
  }
}

class _SaveMenu extends ConsumerWidget {
  const _SaveMenu();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final displayed = ref.watch(duplicateDisplayedCountProvider);
    final marked = ref.watch(duplicateMarkedCountProvider);
    final partial = ref.watch(duplicatePartialResultsProvider);
    final viewModel = ref.read(duplicateScanViewModelProvider.notifier);
    // Resolve actual media only when the user opens the menu action.
    // Deduped by media id (previous behavior): a file appearing in two
    // groups is listed once.
    List<MediaEntity> displayedMedia() {
      final state = ref.read(duplicateScanViewModelProvider);
      final groups = switch (state) {
        DuplicateResults(:final groups) ||
        DuplicateScanning(:final groups) => groups,
        _ => const <DuplicateGroup>[],
      };
      final seen = <String>{};
      return <MediaEntity>[
        for (final group in groups)
          for (final candidate in group.candidates)
            if (seen.add(candidate.media.id)) candidate.media,
      ];
    }

    return PopupMenuButton<bool>(
      icon: const Icon(Icons.create_new_folder_outlined),
      tooltip: 'Save to collection',
      enabled: displayed > 0,
      itemBuilder: (_) => [
        PopupMenuItem(
          value: true,
          child: Text('Save displayed results ($displayed files)'),
        ),
        if (marked > 0)
          PopupMenuItem(
            value: false,
            child: Text('Save marked copies ($marked files)'),
          ),
      ],
      onSelected: (saveDisplayed) => unawaited(
        saveToCollection(
          context,
          ref,
          items: (saveDisplayed ? displayedMedia() : viewModel.selectedMedia())
              .map(CollectionSelectionItem.new),
          source: 'Duplicates',
          displayedResults: saveDisplayed,
          partialResults: partial,
        ),
      ),
    );
  }
}

class _KeeperMenu extends ConsumerWidget {
  const _KeeperMenu();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strategy = ref.watch(duplicateKeeperStrategyProvider);
    final viewModel = ref.read(duplicateScanViewModelProvider.notifier);
    return PopupMenuButton<KeeperStrategy>(
      icon: const Icon(Icons.star_outline),
      tooltip: 'Which copy to keep',
      initialValue: strategy,
      onSelected: (value) => unawaited(viewModel.setKeeperStrategy(value)),
      itemBuilder: (context) => [
        for (final s in KeeperStrategy.values)
          CheckedPopupMenuItem<KeeperStrategy>(
            value: s,
            checked: s == strategy,
            child: Text(s.label),
          ),
      ],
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

class _ScanningView extends ConsumerWidget {
  const _ScanningView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(duplicateGroupOrderProvider);
    if (order.isEmpty) {
      return Column(
        children: [
          const _ScanHeader(),
          Expanded(
            child: Center(
              child: Text(
                'Duplicate groups will appear as images are checked.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        const _ScanHeader(),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: order.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final signature = order[index];
              return _ProvisionalGroupRow(
                key: ValueKey('provisional-$signature'),
                signature: signature,
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ScanHeader extends ConsumerWidget {
  const _ScanHeader();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress =
        ref.watch(duplicateScanProgressProvider) ??
        const DuplicateScanProgress.initial();
    final snapshotWarning = ref.watch(duplicateSnapshotWarningProvider);
    final provisionalCount = ref.watch(
      duplicateGroupOrderProvider.select((order) => order.length),
    );
    final viewModel = ref.read(duplicateScanViewModelProvider.notifier);
    final theme = Theme.of(context);
    return Container(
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
                onPressed: progress.isCancelled ? null : viewModel.cancelScan,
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
              snapshotWarning,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
          if (provisionalCount > 0) ...[
            const SizedBox(height: 4),
            Text(
              '$provisionalCount provisional group${provisionalCount == 1 ? '' : 's'} · '
              'Groups may merge as the scan continues',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ProvisionalGroupRow extends ConsumerWidget {
  const _ProvisionalGroupRow({super.key, required this.signature});

  final String signature;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = ref.watch(duplicateGroupProvider(signature));
    if (group == null) return const SizedBox.shrink();
    final selection = ref.watch(duplicateGroupSelectionProvider(signature));
    return DuplicateGroupCard(
      group: group,
      selectedForDeletion: selection,
      onTap: null,
      isProvisional: true,
    );
  }
}

class _EmptyView extends ConsumerWidget {
  const _EmptyView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(duplicateReviewStatusProvider);
    final hasScanned = status == DuplicateReviewStatus.empty
        ? _hasScanned(ref)
        : false;
    final viewModel = ref.read(duplicateScanViewModelProvider.notifier);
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
                    ? 'Nothing matched at this sensitivity. '
                          'Try a looser match, or rescan after adding folders.'
                    : 'Scan your library to group resized, re-exported, and '
                          'duplicated copies of the same image.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () => unawaited(viewModel.scan()),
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

  bool _hasScanned(WidgetRef ref) {
    final state = ref.watch(
      duplicateScanViewModelProvider.select(
        (s) => s is DuplicateEmpty ? s.hasScanned : false,
      ),
    );
    return state;
  }
}

class _ErrorView extends ConsumerWidget {
  const _ErrorView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final message = ref.watch(
      duplicateScanViewModelProvider.select(
        (s) => s is DuplicateScanError ? s.message : '',
      ),
    );
    final viewModel = ref.read(duplicateScanViewModelProvider.notifier);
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
          FilledButton(
            onPressed: () => unawaited(viewModel.scan()),
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }
}

class _ResultsView extends StatelessWidget {
  const _ResultsView();

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _ResultsHeader(),
                      SizedBox(height: 12),
                      _SensitivityRow(),
                      SizedBox(height: 12),
                      _CoverageNote(),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(child: Divider(height: 1)),
              _ResultsSliverList(),
            ],
          ),
        ),
        _GlobalDeleteBar(),
      ],
    );
  }
}

class _ResultsHeader extends ConsumerWidget {
  const _ResultsHeader();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(duplicateHeaderSummaryProvider);
    final theme = Theme.of(context);
    return Text(
      '${summary.groupCount} group${summary.groupCount == 1 ? '' : 's'} · '
      '${summary.extraCopies} extra cop${summary.extraCopies == 1 ? 'y' : 'ies'} · '
      'up to ${formatFileSize(summary.reclaimableBytes)} reclaimable',
      style: theme.textTheme.titleMedium,
    );
  }
}

class _SensitivityRow extends ConsumerWidget {
  const _SensitivityRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(duplicateSensitivityProvider);
    final viewModel = ref.read(duplicateScanViewModelProvider.notifier);
    return SensitivitySelector(
      value: value,
      onChanged: (changed) => unawaited(viewModel.setSensitivity(changed)),
    );
  }
}

class _ResultsSliverList extends ConsumerWidget {
  const _ResultsSliverList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(duplicateGroupOrderProvider);
    return SliverPadding(
      padding: const EdgeInsets.all(16),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate((context, index) {
          if (index.isOdd) {
            return const SizedBox(height: 12);
          }
          final signature = order[index ~/ 2];
          return _ResultGroupRow(
            key: ValueKey('result-$signature'),
            signature: signature,
          );
        }, childCount: order.isEmpty ? 0 : order.length * 2 - 1),
      ),
    );
  }
}

class _ResultGroupRow extends ConsumerWidget {
  const _ResultGroupRow({super.key, required this.signature});

  final String signature;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = ref.watch(duplicateGroupProvider(signature));
    if (group == null) return const SizedBox.shrink();
    final selection = ref.watch(duplicateGroupSelectionProvider(signature));
    return DuplicateGroupCard(
      group: group,
      selectedForDeletion: selection,
      onTap: () => _openComparison(context, group),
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

class _GlobalDeleteBar extends ConsumerWidget {
  const _GlobalDeleteBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final totals = ref.watch(duplicateFooterTotalsProvider);
    final viewModel = ref.read(duplicateScanViewModelProvider.notifier);
    final theme = Theme.of(context);
    final count = totals.count;
    final bytes = totals.bytes;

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
                      : () => unawaited(_deleteAll(context, viewModel)),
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

  Future<void> _deleteAll(
    BuildContext context,
    DuplicateScanViewModel viewModel,
  ) async {
    final media = viewModel.selectedMedia();
    if (media.isEmpty) return;
    // confirmAndDeleteMediaBatch handles the macOS/"Delete From Source" gates,
    // confirmation, progress, Trash, and publishing to the mutation bus — which
    // the screen listens to and prunes the groups from.
    await confirmAndDeleteMediaBatch(context, media);
  }
}
