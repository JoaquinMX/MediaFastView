import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_batch_progress.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_batch_controller.dart';

class ThumbnailBatchProgressDialog extends ConsumerWidget {
  const ThumbnailBatchProgressDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Watch only the status up here so per-item progress ticks (completed /
    // currentName / counts) do not rebuild the dialog shell, PopScope guard,
    // or title. Fine-grained slices live in the focused consumers below.
    final status = ref.watch(
      thumbnailBatchControllerProvider.select((progress) => progress.status),
    );

    return PopScope(
      canPop: status != ThumbnailBatchStatus.running &&
          status != ThumbnailBatchStatus.cancelling,
      child: AlertDialog(
        title: Text(_title(status)),
        content: const SizedBox(width: 420, child: _ProgressContent()),
        actions: const [_BatchDialogAction()],
      ),
    );
  }

  String _title(ThumbnailBatchStatus status) {
    return switch (status) {
      ThumbnailBatchStatus.idle ||
      ThumbnailBatchStatus.running => 'Generating Thumbnails',
      ThumbnailBatchStatus.cancelling => 'Cancelling…',
      ThumbnailBatchStatus.completed => 'Thumbnails Ready',
      ThumbnailBatchStatus.cancelled => 'Generation Cancelled',
      ThumbnailBatchStatus.failed => 'Generation Failed',
    };
  }
}

class _ProgressContent extends StatelessWidget {
  const _ProgressContent();

  @override
  Widget build(BuildContext context) {
    return const Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ActiveProgressBar(),
        _ProcessedLabel(),
        _CurrentNameLabel(),
        SizedBox(height: 12),
        _SummaryLabel(),
        _ErrorLabel(),
      ],
    );
  }
}

class _ActiveProgressBar extends ConsumerWidget {
  const _ActiveProgressBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isActive = ref.watch(
      thumbnailBatchControllerProvider.select((progress) => progress.isActive),
    );
    if (!isActive) {
      return const SizedBox.shrink();
    }
    final fraction = ref.watch(
      thumbnailBatchControllerProvider.select((progress) => progress.fraction),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinearProgressIndicator(value: fraction),
        const SizedBox(height: 16),
      ],
    );
  }
}

class _ProcessedLabel extends ConsumerWidget {
  const _ProcessedLabel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final processed = ref.watch(
      thumbnailBatchControllerProvider.select(
        (progress) => (progress.completed, progress.total),
      ),
    );
    return Text('${processed.$1} of ${processed.$2} processed');
  }
}

class _CurrentNameLabel extends ConsumerWidget {
  const _CurrentNameLabel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentName = ref.watch(
      thumbnailBatchControllerProvider.select(
        (progress) => progress.currentName,
      ),
    );
    if (currentName == null) {
      return const SizedBox.shrink();
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Text(currentName, maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
    );
  }
}

class _SummaryLabel extends ConsumerWidget {
  const _SummaryLabel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(
      thumbnailBatchControllerProvider.select(
        (progress) => (
          progress.generated,
          progress.cacheHits,
          progress.failed,
        ),
      ),
    );
    return Text(
      '${summary.$1} generated · '
      '${summary.$2} already cached · '
      '${summary.$3} failed',
    );
  }
}

class _ErrorLabel extends ConsumerWidget {
  const _ErrorLabel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final errorMessage = ref.watch(
      thumbnailBatchControllerProvider.select(
        (progress) => progress.errorMessage,
      ),
    );
    if (errorMessage == null) {
      return const SizedBox.shrink();
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text(
          errorMessage,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ],
    );
  }
}

class _BatchDialogAction extends ConsumerWidget {
  const _BatchDialogAction();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(
      thumbnailBatchControllerProvider.select((progress) => progress.status),
    );
    final isActive = status == ThumbnailBatchStatus.running ||
        status == ThumbnailBatchStatus.cancelling;
    if (!isActive) {
      return TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Close'),
      );
    }
    final isCancelling = status == ThumbnailBatchStatus.cancelling;
    return TextButton(
      onPressed: isCancelling
          ? null
          : ref.read(thumbnailBatchControllerProvider.notifier).cancel,
      child: Text(isCancelling ? 'Cancelling…' : 'Cancel'),
    );
  }
}
