import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Sealed class representing the state of directory marquee/multi-select UI.
sealed class DirectorySelectionState {
  const DirectorySelectionState();
}

/// Idle state - no marquee operation in progress.
class DirectorySelectionIdle extends DirectorySelectionState {
  const DirectorySelectionIdle();
}

/// Active marquee selection state.
class DirectorySelectionActive extends DirectorySelectionState {
  const DirectorySelectionActive({
    required this.selectionRect,
    required this.dragStart,
    required this.appendMode,
    required this.marqueeBaseSelection,
    required this.lastMarqueeSelection,
    required this.cachedItemRects,
  });

  final Rect selectionRect;
  final Offset dragStart;
  final bool appendMode;
  final Set<String> marqueeBaseSelection;
  final Set<String> lastMarqueeSelection;
  final Map<String, Rect> cachedItemRects;

  DirectorySelectionActive copyWith({
    Rect? selectionRect,
    Offset? dragStart,
    bool? appendMode,
    Set<String>? marqueeBaseSelection,
    Set<String>? lastMarqueeSelection,
    Map<String, Rect>? cachedItemRects,
  }) {
    return DirectorySelectionActive(
      selectionRect: selectionRect ?? this.selectionRect,
      dragStart: dragStart ?? this.dragStart,
      appendMode: appendMode ?? this.appendMode,
      marqueeBaseSelection: marqueeBaseSelection ?? this.marqueeBaseSelection,
      lastMarqueeSelection: lastMarqueeSelection ?? this.lastMarqueeSelection,
      cachedItemRects: cachedItemRects ?? this.cachedItemRects,
    );
  }
}

/// ViewModel for managing directory marquee selection state.
class DirectorySelectionViewModel
    extends StateNotifier<DirectorySelectionState> {
  DirectorySelectionViewModel() : super(const DirectorySelectionIdle());

  /// Starts a marquee drag operation with the given parameters.
  void startMarquee({
    required Set<String> baseSelection,
    required Offset dragStart,
    required bool appendMode,
    required Map<String, Rect> cachedItemRects,
  }) {
    state = DirectorySelectionActive(
      selectionRect: Rect.fromPoints(dragStart, dragStart),
      dragStart: dragStart,
      appendMode: appendMode,
      marqueeBaseSelection: Set<String>.from(baseSelection),
      lastMarqueeSelection: Set<String>.from(baseSelection),
      cachedItemRects: cachedItemRects,
    );
  }

  /// Updates the marquee selection rect and cached item rects during drag.
  ///
  /// Emits only when the rect or the geometry instance actually changes so
  /// per-frame pointer moves that resolve to the same rect stay quiet.
  void updateMarqueeDrag({
    required Offset currentPosition,
    required Map<String, Rect> cachedItemRects,
  }) {
    if (state is! DirectorySelectionActive) {
      return;
    }
    final active = state as DirectorySelectionActive;
    final nextRect = Rect.fromPoints(active.dragStart, currentPosition);
    if (nextRect == active.selectionRect &&
        identical(cachedItemRects, active.cachedItemRects)) {
      return;
    }
    state = active.copyWith(
      selectionRect: nextRect,
      cachedItemRects: cachedItemRects,
    );
  }

  /// Updates the marquee selection based on intersecting items.
  ///
  /// Emits only when the desired selection differs from the last emitted one
  /// so the directory grid is not rebuilt for no-op moves.
  void updateMarqueeSelection({required Set<String> desiredSelection}) {
    if (state is! DirectorySelectionActive) {
      return;
    }
    final active = state as DirectorySelectionActive;
    if (setEquals(desiredSelection, active.lastMarqueeSelection)) {
      return;
    }
    state = active.copyWith(
      lastMarqueeSelection: Set<String>.unmodifiable(desiredSelection),
    );
  }

  /// Drops cached geometry for tiles that no longer exist.
  ///
  /// Screens call this when the directory list, columns, or layout change so
  /// disposed keys never linger in the marquee geometry cache.
  void pruneCachedRects(Set<String> validIds) {
    if (state is! DirectorySelectionActive) {
      return;
    }
    final active = state as DirectorySelectionActive;
    if (active.cachedItemRects.keys.every(validIds.contains)) {
      return;
    }
    final pruned = <String, Rect>{
      for (final entry in active.cachedItemRects.entries)
        if (validIds.contains(entry.key)) entry.key: entry.value,
    };
    state = active.copyWith(cachedItemRects: pruned);
  }

  /// Ends the marquee selection operation, returning to idle state.
  void endMarquee() {
    state = const DirectorySelectionIdle();
  }

  /// Resets to idle state (useful for cancel operations).
  void reset() {
    state = const DirectorySelectionIdle();
  }
}

/// Provider for DirectorySelectionViewModel with auto-dispose.
final directorySelectionViewModelProvider =
    StateNotifierProvider.autoDispose<
      DirectorySelectionViewModel,
      DirectorySelectionState
    >((ref) => DirectorySelectionViewModel());

/// Whether a marquee drag is currently active, via `select`.
final directoryMarqueeActiveProvider = Provider.autoDispose<bool>((ref) {
  return ref.watch(
    directorySelectionViewModelProvider.select(
      (state) => state is DirectorySelectionActive,
    ),
  );
});

/// Current marquee rect, or null when idle, via `select`.
///
/// Watching only the rect isolates the overlay from selection-set updates so
/// grid tiles are not rebuilt on every pointer move.
final directoryMarqueeRectProvider = Provider.autoDispose<Rect?>((ref) {
  return ref.watch(
    directorySelectionViewModelProvider.select(
      (state) => switch (state) {
        DirectorySelectionActive(:final selectionRect) => selectionRect,
        _ => null,
      },
    ),
  );
});

/// Last emitted marquee selection, via `select`.
final directoryMarqueeSelectionProvider = Provider.autoDispose<Set<String>>((
  ref,
) {
  return ref.watch(
    directorySelectionViewModelProvider.select(
      (state) => switch (state) {
        DirectorySelectionActive(:final lastMarqueeSelection) =>
          lastMarqueeSelection,
        _ => const <String>{},
      },
    ),
  );
});
