import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/favorite_toggle_button.dart' as shared;
import '../../../media_library/domain/entities/media_entity.dart';
import '../view_models/favorites_view_model.dart';

/// A heart-shaped button for toggling favorite status of media items.
///
/// Watches only this item's membership ([isMediaFavoriteProvider]) plus its
/// own busy state ([isFavoriteBusyProvider]), so another item's membership
/// change does not rebuild this button. Reports the committed outcome via
/// [onToggle]; failures and no-ops never invoke [onToggle], so callers never
/// see an assumed successful inversion.
class FavoriteToggleButton extends ConsumerWidget {
  const FavoriteToggleButton({super.key, required this.media, this.onToggle});

  final MediaEntity media;
  final ValueChanged<bool>? onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFavorite = ref.watch(isMediaFavoriteProvider(media.id));
    final isBusy = ref.watch(isFavoriteBusyProvider(media.id));

    return shared.FavoriteToggleButton(
      isFavorite: isFavorite,
      onToggle: () async {
        final viewModel = ref.read(favoritesViewModelProvider.notifier);
        final result = await viewModel.toggleFavoritesForMedia(<MediaEntity>[
          media,
        ]);
        if (!context.mounted) {
          return;
        }
        if (result.added == 0 && result.removed == 0) {
          // Failure or no-op: do not report an assumed inversion.
          return;
        }
        onToggle?.call(result.added > 0);
      },
      isBusy: isBusy,
      showBusyIndicator: true,
      backgroundColor: Colors.black.withValues(alpha: 0.5),
      favoriteColor: Colors.red,
      idleColor: Colors.white,
    );
  }
}
