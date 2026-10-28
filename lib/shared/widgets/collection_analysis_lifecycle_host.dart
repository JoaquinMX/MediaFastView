import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collection_lifecycle_providers.dart';

/// Eagerly restores explicitly enabled analysis independently of navigation.
final class CollectionAnalysisLifecycleHost extends ConsumerStatefulWidget {
  const CollectionAnalysisLifecycleHost({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<CollectionAnalysisLifecycleHost> createState() =>
      _CollectionAnalysisLifecycleHostState();
}

final class _CollectionAnalysisLifecycleHostState
    extends ConsumerState<CollectionAnalysisLifecycleHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref
            .read(collectionAnalysisLifecycleProvider)
            .activate(ref.read(activeProfileIdProvider));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(collectionLifecycleStatusProvider);
    ref.listen<String>(activeProfileIdProvider, (previous, next) {
      if (previous != next) {
        ref.read(collectionAnalysisLifecycleProvider).activate(next);
      }
    });
    return widget.child;
  }
}
