import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_library/presentation/view_models/directory_selection_view_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer createContainer() {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    return container;
  }

  DirectorySelectionViewModel notifierOf(ProviderContainer container) =>
      container.read(directorySelectionViewModelProvider.notifier);

  test('starts idle', () {
    final container = createContainer();
    expect(
      container.read(directorySelectionViewModelProvider),
      isA<DirectorySelectionIdle>(),
    );
    expect(container.read(directoryMarqueeActiveProvider), isFalse);
    expect(container.read(directoryMarqueeRectProvider), isNull);
    expect(container.read(directoryMarqueeSelectionProvider), isEmpty);
  });

  test('startMarquee captures base selection and geometry', () {
    final container = createContainer();
    final notifier = notifierOf(container);
    final rects = <String, Rect>{
      'a': const Rect.fromLTWH(0, 0, 10, 10),
      'b': const Rect.fromLTWH(20, 20, 10, 10),
    };

    notifier.startMarquee(
      baseSelection: const {'a'},
      dragStart: Offset.zero,
      appendMode: true,
      cachedItemRects: rects,
    );

    final state = container.read(directorySelectionViewModelProvider);
    expect(state, isA<DirectorySelectionActive>());
    final active = state as DirectorySelectionActive;
    expect(active.marqueeBaseSelection, {'a'});
    expect(active.appendMode, isTrue);
    expect(active.dragStart, Offset.zero);
    expect(identical(active.cachedItemRects, rects), isTrue);
    expect(container.read(directoryMarqueeActiveProvider), isTrue);
    expect(
      container.read(directoryMarqueeRectProvider),
      Rect.fromPoints(Offset.zero, Offset.zero),
    );
  });

  test('marquee rect updates are isolated from selection updates', () {
    final container = createContainer();
    final notifier = notifierOf(container);
    final firstRects = <String, Rect>{
      'a': const Rect.fromLTWH(0, 0, 10, 10),
    };
    notifier.startMarquee(
      baseSelection: const <String>{},
      dragStart: Offset.zero,
      appendMode: false,
      cachedItemRects: firstRects,
    );
    final idleRect = container.read(directoryMarqueeRectProvider);
    final idleSelection = container.read(directoryMarqueeSelectionProvider);

    // Same rect + identical geometry instance: no state change at all.
    final beforeNoop = container.read(directorySelectionViewModelProvider);
    notifier.updateMarqueeDrag(
      currentPosition: Offset.zero,
      cachedItemRects: firstRects,
    );
    expect(
      identical(
        container.read(directorySelectionViewModelProvider),
        beforeNoop,
      ),
      isTrue,
    );
    expect(
      identical(container.read(directoryMarqueeRectProvider), idleRect),
      isTrue,
    );

    // New position changes the rect but leaves the selection untouched.
    notifier.updateMarqueeDrag(
      currentPosition: const Offset(5, 5),
      cachedItemRects: firstRects,
    );
    final movedRect = container.read(directoryMarqueeRectProvider);
    expect(movedRect, Rect.fromPoints(Offset.zero, const Offset(5, 5)));
    expect(identical(movedRect, idleRect), isFalse);
    expect(
      identical(
        container.read(directoryMarqueeSelectionProvider),
        idleSelection,
      ),
      isTrue,
    );

    // Same desired selection: no state change.
    final beforeSelectionNoop =
        container.read(directorySelectionViewModelProvider);
    notifier.updateMarqueeSelection(desiredSelection: const <String>{});
    expect(
      identical(
        container.read(directorySelectionViewModelProvider),
        beforeSelectionNoop,
      ),
      isTrue,
    );

    // Selection content updates without touching the rect.
    notifier.updateMarqueeSelection(
      desiredSelection: const {'a', 'b'},
    );
    expect(
      container.read(directoryMarqueeSelectionProvider),
      {'a', 'b'},
    );
    expect(
      identical(container.read(directoryMarqueeRectProvider), movedRect),
      isTrue,
    );
  });

  test('pruneCachedRects unregisters disposed keys only', () {
    final container = createContainer();
    final notifier = notifierOf(container);
    notifier.startMarquee(
      baseSelection: const <String>{},
      dragStart: Offset.zero,
      appendMode: false,
      cachedItemRects: <String, Rect>{
        'a': const Rect.fromLTWH(0, 0, 10, 10),
        'stale': const Rect.fromLTWH(50, 50, 10, 10),
      },
    );
    final before =
        container.read(directorySelectionViewModelProvider)
            as DirectorySelectionActive;

    // All valid: identical state, no rebuild.
    notifier.pruneCachedRects({'a', 'stale'});
    final untouched =
        container.read(directorySelectionViewModelProvider)
            as DirectorySelectionActive;
    expect(identical(before, untouched), isTrue);

    // Disposed key is dropped while the live tile geometry is kept.
    notifier.pruneCachedRects({'a'});
    final pruned =
        container.read(directorySelectionViewModelProvider)
            as DirectorySelectionActive;
    expect(pruned.cachedItemRects.keys, ['a']);
    expect(identical(before, pruned), isFalse);
  });

  test('endMarquee and reset return to idle', () {
    final container = createContainer();
    final notifier = notifierOf(container);
    notifier.startMarquee(
      baseSelection: const {'x'},
      dragStart: Offset.zero,
      appendMode: false,
      cachedItemRects: const <String, Rect>{},
    );
    expect(container.read(directoryMarqueeActiveProvider), isTrue);

    notifier.endMarquee();
    expect(
      container.read(directorySelectionViewModelProvider),
      isA<DirectorySelectionIdle>(),
    );
    expect(container.read(directoryMarqueeActiveProvider), isFalse);

    notifier.startMarquee(
      baseSelection: const {'x'},
      dragStart: Offset.zero,
      appendMode: false,
      cachedItemRects: const <String, Rect>{},
    );
    notifier.reset();
    expect(
      container.read(directorySelectionViewModelProvider),
      isA<DirectorySelectionIdle>(),
    );
  });

  test('updates while idle are ignored', () {
    final container = createContainer();
    final notifier = notifierOf(container);

    notifier.updateMarqueeDrag(
      currentPosition: const Offset(9, 9),
      cachedItemRects: const <String, Rect>{},
    );
    notifier.updateMarqueeSelection(desiredSelection: const {'a'});
    notifier.pruneCachedRects(const {'a'});

    expect(
      container.read(directorySelectionViewModelProvider),
      isA<DirectorySelectionIdle>(),
    );
  });
}
