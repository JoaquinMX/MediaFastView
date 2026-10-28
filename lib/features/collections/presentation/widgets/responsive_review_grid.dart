import 'package:flutter/material.dart';

import 'package:media_fast_view/core/constants/ui_constants.dart';

/// Builds the shared responsive grid delegate used by Suggestions and People.
SliverGridDelegateWithFixedCrossAxisCount responsiveReviewGridDelegate({
  required BuildContext context,
  required double availableWidth,
  required int preferredColumns,
}) {
  final widthForCards = availableWidth - UiSpacing.gridPadding.horizontal;
  final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
  final minimumCardWidth = 180 * textScale.clamp(1, 2.5);
  final maximumFittingColumns =
      ((widthForCards + UiGrid.crossAxisSpacing) /
              (minimumCardWidth + UiGrid.crossAxisSpacing))
          .floor()
          .clamp(1, 12);
  final effectiveColumns = preferredColumns < maximumFittingColumns
      ? preferredColumns
      : maximumFittingColumns;
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: effectiveColumns,
    childAspectRatio: UiGrid.childAspectRatio,
    crossAxisSpacing: UiGrid.crossAxisSpacing,
    mainAxisSpacing: UiGrid.mainAxisSpacing,
  );
}
