import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collection_analysis_providers.dart';
import 'package:media_fast_view/shared/providers/collection_lifecycle_providers.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';

/// Separates disposable analysis from durable organization and search history.
final class CollectionAnalysisSettings extends ConsumerStatefulWidget {
  const CollectionAnalysisSettings({super.key});

  @override
  ConsumerState<CollectionAnalysisSettings> createState() =>
      _CollectionAnalysisSettingsState();
}

final class _CollectionAnalysisSettingsState
    extends ConsumerState<CollectionAnalysisSettings> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) => Column(
    children: <Widget>[
      ListTile(
        leading: const Icon(Icons.cleaning_services_outlined),
        title: const Text('Clear collection analysis'),
        subtitle: const Text(
          'Pause suggestions and clear derived data. Collections, names, memberships, and corrections stay saved.',
        ),
        enabled: !_busy,
        onTap: () => _confirm(rebuild: false),
      ),
      ListTile(
        leading: const Icon(Icons.refresh),
        title: const Text('Rebuild collection analysis'),
        subtitle: const Text(
          'Re-analyze enabled scopes using your existing confirmations and corrections.',
        ),
        enabled: !_busy,
        onTap: () => _confirm(rebuild: true),
      ),
      if (_busy) const LinearProgressIndicator(),
    ],
  );

  Future<void> _confirm({required bool rebuild}) async {
    final profileId = ref.read(activeProfileIdProvider);
    final coordinator = ref.read(collectionAnalysisCoordinatorProvider);
    final title = rebuild ? 'Rebuild analysis?' : 'Clear analysis?';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(
          rebuild
              ? 'Derived results will be regenerated for the enabled analysis scope. Saved collections and corrections remain unchanged.'
              : 'Derived results will be cleared and suggestions paused. Saved collections and corrections remain unchanged. Search history is separate.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(rebuild ? 'Rebuild' : 'Clear analysis'),
          ),
        ],
      ),
    );
    if (!mounted ||
        confirmed != true ||
        ref.read(activeProfileIdProvider) != profileId) {
      return;
    }
    setState(() => _busy = true);
    try {
      if (rebuild) {
        final lifecycle = ref
            .read(collectionLifecycleStatusProvider)
            .valueOrNull;
        if (lifecycle?.profileId != profileId || lifecycle?.ready != true) {
          throw StateError(
            'Resolve collection move-recovery issues before rebuilding analysis.',
          );
        }
        await coordinator.rebuildAnalysis(profileId: profileId);
      } else {
        await coordinator.clearAnalysis(profileId: profileId);
      }
      if (mounted && ref.read(activeProfileIdProvider) == profileId) {
        ref.read(collectionsRevisionProvider.notifier).state++;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              rebuild
                  ? 'Rebuild started for enabled analysis.'
                  : 'Analysis cleared. Your collections and corrections are preserved.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not change analysis: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }
}
