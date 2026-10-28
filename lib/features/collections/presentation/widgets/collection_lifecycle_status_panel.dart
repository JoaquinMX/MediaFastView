import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collection_lifecycle_providers.dart';

/// Shows move-recovery readiness and keeps failures actionable across routes.
class CollectionLifecycleStatusPanel extends ConsumerWidget {
  const CollectionLifecycleStatusPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProfileId = ref.watch(activeProfileIdProvider);
    final status = ref.watch(collectionLifecycleStatusProvider);
    return status.when(
      data: (state) {
        if (state.profileId == activeProfileId && state.ready) {
          return const SizedBox.shrink();
        }
        if (state.profileId != null && state.profileId != activeProfileId) {
          return const _LifecycleNotice(
            icon: Icons.sync,
            message: 'Switching collection profile…',
          );
        }
        if (state.issues.isNotEmpty) {
          return _LifecycleFailure(
            message: state.issues.join('\n'),
            onRetry: () => _activate(ref, activeProfileId),
          );
        }
        if (state.error != null) {
          return _LifecycleFailure(
            message: 'Collection recovery could not finish: ${state.error}',
            onRetry: () => _activate(ref, activeProfileId),
          );
        }
        return const _LifecycleNotice(
          icon: Icons.sync,
          message: 'Recovering pending collection file operations…',
        );
      },
      loading: () => const _LifecycleNotice(
        icon: Icons.sync,
        message: 'Checking collection file operations…',
      ),
      error: (error, _) => _LifecycleFailure(
        message: 'Could not check collection recovery: $error',
        onRetry: () => _activate(ref, activeProfileId),
      ),
    );
  }

  Future<void> _activate(WidgetRef ref, String profileId) async {
    try {
      await ref.read(collectionAnalysisLifecycleProvider).activate(profileId);
    } catch (_) {
      // The stream state retains the detailed error for the next build.
    }
  }
}

class _LifecycleNotice extends StatelessWidget {
  const _LifecycleNotice({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: <Widget>[
            SizedBox.square(dimension: 20, child: Icon(icon, size: 18)),
            const SizedBox(width: 10),
            Expanded(child: Text(message)),
            const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ],
        ),
      ),
    ),
  );
}

class _LifecycleFailure extends StatelessWidget {
  const _LifecycleFailure({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
    child: MaterialBanner(
      content: Text(message, maxLines: 4, overflow: TextOverflow.ellipsis),
      leading: const Icon(Icons.warning_amber_outlined),
      actions: <Widget>[
        TextButton(onPressed: onRetry, child: const Text('Retry recovery')),
      ],
    ),
  );
}
