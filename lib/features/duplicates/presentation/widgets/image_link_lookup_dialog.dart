import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../domain/entities/image_lookup_source.dart';
import '../controllers/image_link_import_controller.dart';

/// A links-only draft editor. Adding a link never starts a lookup.
class ImageLinkLookupDialog extends StatefulWidget {
  const ImageLinkLookupDialog({
    super.key,
    required this.controller,
    required this.onSearch,
  });

  final ImageLinkImportController controller;
  final Future<void> Function(List<ImageLookupSource> sources) onSearch;

  @override
  State<ImageLinkLookupDialog> createState() => _ImageLinkLookupDialogState();
}

class _ImageLinkLookupDialogState extends State<ImageLinkLookupDialog> {
  late final TextEditingController _urlController;
  late final FocusNode _urlFocusNode;
  String? _message;
  bool _isSearching = false;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController();
    _urlFocusNode = FocusNode();
  }

  @override
  void dispose() {
    _urlController.dispose();
    _urlFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        return AlertDialog(
          title: const Text('Add image links'),
          content: SizedBox(
            width: 620,
            height: MediaQuery.sizeOf(context).height * 0.62,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Text(
                  'Add direct HTTP(S) image URLs one at a time. The links are '
                  'downloaded only for this lookup and stay out of your library.',
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        controller: _urlController,
                        focusNode: _urlFocusNode,
                        autofocus: true,
                        enabled: !_isSearching,
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.done,
                        decoration: InputDecoration(
                          labelText: 'Image URL',
                          hintText: 'https://example.com/image.jpg',
                          errorText: _message,
                          border: const OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => _addUrl(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      onPressed: _isSearching ? null : _addUrl,
                      icon: const Icon(Icons.add),
                      label: const Text('Add'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '${controller.items.length}/20 links · Two downloads at a time',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (controller.items.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Expanded(
                    child: ListView.separated(
                      itemCount: controller.items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) => _ImageLinkImportRow(
                        item: controller.items[index],
                        enabled: !_isSearching,
                        onRetry: () =>
                            controller.retry(controller.items[index].id),
                        onRemove: () =>
                            controller.remove(controller.items[index].id),
                      ),
                    ),
                  ),
                ] else
                  const Expanded(
                    child: Center(
                      child: Text(
                        'No links added yet.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                if (controller.excludedFailureCount > 0 &&
                    !controller.hasPending)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${controller.excludedFailureCount} failed '
                      '${controller.excludedFailureCount == 1 ? 'image is' : 'images are'} '
                      'excluded from this search.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: _isSearching ? null : _close,
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: !_isSearching && controller.canSearch ? _search : null,
              icon: _isSearching
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.search),
              label: Text(
                controller.readyCount == 0
                    ? 'Search images'
                    : 'Search ${controller.readyCount} image${controller.readyCount == 1 ? '' : 's'}',
              ),
            ),
          ],
        );
      },
    );
  }

  void _addUrl() {
    final value = _urlController.text;
    final item = widget.controller.addUrl(value);
    if (item == null) {
      final normalized = normalizeImageLinkUrl(value);
      setState(() {
        _message = normalized == null
            ? 'Enter a valid HTTP(S) image URL.'
            : widget.controller.items.any((row) => row.url == normalized)
            ? 'That link is already in this draft.'
            : widget.controller.items.length >= 20
            ? 'You can add up to 20 links.'
            : 'Could not add that link.';
      });
      return;
    }
    setState(() {
      _urlController.clear();
      _message = null;
    });
    _urlFocusNode.requestFocus();
  }

  Future<void> _search() async {
    if (_isSearching || !widget.controller.canSearch) {
      return;
    }
    setState(() => _isSearching = true);
    try {
      final sources = await widget.controller.transferReadySources();
      if (sources.isEmpty) {
        if (mounted) {
          setState(() => _isSearching = false);
        }
        return;
      }
      if (!mounted || widget.controller.isClosed) {
        return;
      }
      // The callback hands ownership to the route-independent lookup model.
      // Do not keep this draft modal open while native preparation or matching
      // runs; errors are reported by the callback's own lifecycle owner.
      unawaited(_notifySearchStarted(sources));
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() {
          _isSearching = false;
          _message = 'Could not start the image search: $error';
        });
      }
    }
  }

  Future<void> _notifySearchStarted(List<ImageLookupSource> sources) async {
    try {
      await widget.onSearch(sources);
    } catch (error) {
      // A route may have closed before an integration callback reports an
      // error. Keep that failure local instead of creating an unhandled
      // future; active lookup callers surface their own errors after close.
      if (mounted) {
        setState(() {
          _isSearching = false;
          _message = 'Could not start the image search: $error';
        });
      }
    }
  }

  void _close() {
    unawaited(widget.controller.discard());
    Navigator.of(context).pop();
  }
}

/// Opens the links-only dialog and discards an unsubmitted draft on close.
Future<void> showImageLinkLookupDialog({
  required BuildContext context,
  required ImageLinkImportController controller,
  required Future<void> Function(List<ImageLookupSource> sources) onSearch,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        ImageLinkLookupDialog(controller: controller, onSearch: onSearch),
  ).whenComplete(() {
    // Search marks ownership transferred. Otherwise this also covers platform
    // dialog dismissal and profile changes outside the Cancel button.
    if (controller.items.isNotEmpty) {
      unawaited(controller.discard());
    }
  });
}

class _ImageLinkImportRow extends StatelessWidget {
  const _ImageLinkImportRow({
    required this.item,
    required this.enabled,
    required this.onRetry,
    required this.onRemove,
  });

  final ImageLinkImportItem item;
  final bool enabled;
  final VoidCallback onRetry;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final source = item.source;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          children: <Widget>[
            SizedBox.square(
              dimension: 64,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: source == null
                    ? ColoredBox(
                        color: theme.colorScheme.surfaceContainerHighest,
                        child: Icon(_statusIcon(item.status)),
                      )
                    : Image.file(
                        File(source.path),
                        fit: BoxFit.cover,
                        cacheWidth: 256,
                        errorBuilder: (_, __, ___) => ColoredBox(
                          color: theme.colorScheme.surfaceContainerHighest,
                          child: const Icon(Icons.broken_image_outlined),
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    item.url,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _statusText(item),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: item.status == ImageLinkImportStatus.failed
                          ? theme.colorScheme.error
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (item.status == ImageLinkImportStatus.downloading ||
                      item.status == ImageLinkImportStatus.checking) ...[
                    const SizedBox(height: 5),
                    LinearProgressIndicator(
                      value: _progressValue(item.progress),
                    ),
                  ],
                ],
              ),
            ),
            if (item.status == ImageLinkImportStatus.failed)
              IconButton(
                tooltip: 'Retry download',
                onPressed: enabled ? onRetry : null,
                icon: const Icon(Icons.refresh),
              ),
            IconButton(
              tooltip: 'Remove link',
              onPressed: enabled ? onRemove : null,
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      ),
    );
  }
}

IconData _statusIcon(ImageLinkImportStatus status) {
  return switch (status) {
    ImageLinkImportStatus.queued => Icons.schedule,
    ImageLinkImportStatus.downloading => Icons.download,
    ImageLinkImportStatus.checking => Icons.image_search,
    ImageLinkImportStatus.ready => Icons.check_circle_outline,
    ImageLinkImportStatus.failed => Icons.error_outline,
  };
}

String _statusText(ImageLinkImportItem item) {
  return switch (item.status) {
    ImageLinkImportStatus.queued => 'Queued',
    ImageLinkImportStatus.downloading => _downloadProgressText(item.progress),
    ImageLinkImportStatus.checking => 'Checking image…',
    ImageLinkImportStatus.ready => 'Ready',
    ImageLinkImportStatus.failed => item.errorMessage ?? 'Import failed',
  };
}

double? _progressValue(ImageLinkImportProgress progress) {
  final total = progress.totalBytes;
  if (total == null || total <= 0) {
    return null;
  }
  return (progress.bytesReceived / total).clamp(0, 1).toDouble();
}

String _downloadProgressText(ImageLinkImportProgress progress) {
  final total = progress.totalBytes;
  if (total == null || total <= 0) {
    return 'Downloading · ${_formatBytes(progress.bytesReceived)}';
  }
  return 'Downloading · ${_formatBytes(progress.bytesReceived)} of '
      '${_formatBytes(total)}';
}

String _formatBytes(int bytes) {
  if (bytes < 1024) {
    return '$bytes B';
  }
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
