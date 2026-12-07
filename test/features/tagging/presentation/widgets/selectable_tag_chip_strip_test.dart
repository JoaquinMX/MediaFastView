import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:media_fast_view/features/media_library/domain/entities/tag_entity.dart';
import 'package:media_fast_view/features/tagging/presentation/widgets/selectable_tag_chip_strip.dart';
import 'package:media_fast_view/features/tagging/presentation/widgets/tag_chip.dart';

TagEntity _tag(String id, String name) => TagEntity(
  id: id,
  name: name,
  color: 0xFF2196F3,
  createdAt: DateTime(2024, 1, 1),
);

/// Stateful host: the strip is stateless, so selection only moves when the
/// parent rebuilds with the callback's payload — exactly like production use.
class _StripHarness extends StatefulWidget {
  const _StripHarness({
    required this.tags,
    this.maxChipsToShow,
    this.showAllChip = true,
    this.useCustomTap = false,
    this.onOverflowPressed,
  });

  final List<TagEntity> tags;
  final int? maxChipsToShow;
  final bool showAllChip;
  final bool useCustomTap;
  final VoidCallback? onOverflowPressed;

  @override
  State<_StripHarness> createState() => _StripHarnessState();
}

class _StripHarnessState extends State<_StripHarness> {
  List<String> selection = [];
  final List<List<String>> events = [];
  final List<({String id, bool isSelected})> taps = [];

  Future<void> _customTap(TagEntity tag, bool isSelected) async {
    taps.add((id: tag.id, isSelected: isSelected));
    setState(() {
      selection = isSelected
          ? selection.where((id) => id != tag.id).toList()
          : [...selection, tag.id];
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: SelectableTagChipStrip(
          tags: widget.tags,
          selectedTagIds: selection,
          onSelectionChanged: (next) {
            events.add(List<String>.of(next));
            setState(() => selection = next);
          },
          onTagTapped: widget.useCustomTap ? _customTap : null,
          maxChipsToShow: widget.maxChipsToShow,
          showAllChip: widget.showAllChip,
          onOverflowPressed: widget.onOverflowPressed,
        ),
      ),
    );
  }
}

TagChip _chipOf(WidgetTester tester, String label) {
  return tester.widget<TagChip>(
    find.ancestor(of: find.text(label), matching: find.byType(TagChip)),
  );
}

_StripHarnessState _harnessOf(WidgetTester tester) =>
    tester.state<_StripHarnessState>(find.byType(_StripHarness));

void main() {
  final tags = [
    _tag('t1', 'Tag One'),
    _tag('t2', 'Tag Two'),
    _tag('t3', 'Tag Three'),
  ];

  Future<void> pumpHarness(
    WidgetTester tester, {
    int? maxChipsToShow,
    bool showAllChip = true,
    bool useCustomTap = false,
    VoidCallback? onOverflowPressed,
  }) {
    return tester.pumpWidget(
      _StripHarness(
        tags: tags,
        maxChipsToShow: maxChipsToShow,
        showAllChip: showAllChip,
        useCustomTap: useCustomTap,
        onOverflowPressed: onOverflowPressed,
      ),
    );
  }

  group('SelectableTagChipStrip', () {
    testWidgets('toggles chips through ordered list callbacks', (tester) async {
      await pumpHarness(tester);

      await tester.tap(find.text('Tag Two'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tag One'));
      await tester.pumpAndSettle();

      // Order follows tap order: appended, never sorted or deduped.
      expect(_harnessOf(tester).events, [
        ['t2'],
        ['t2', 't1'],
      ]);
      expect(_chipOf(tester, 'Tag Two').selected, isTrue);
      expect(_chipOf(tester, 'Tag One').selected, isTrue);
      expect(_chipOf(tester, 'Tag Three').selected, isFalse);
    });

    testWidgets('deselecting keeps the remaining order', (tester) async {
      await pumpHarness(tester);

      await tester.tap(find.text('Tag Two'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tag One'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tag Two'));
      await tester.pumpAndSettle();

      expect(_harnessOf(tester).events, [
        ['t2'],
        ['t2', 't1'],
        ['t1'],
      ]);
      expect(_chipOf(tester, 'Tag Two').selected, isFalse);
      expect(_chipOf(tester, 'Tag One').selected, isTrue);
    });

    testWidgets('All chip clears the whole selection', (tester) async {
      await pumpHarness(tester);

      await tester.tap(find.text('Tag One'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tag Two'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();

      final events = _harnessOf(tester).events;
      expect(events.last, isEmpty);
      expect(_chipOf(tester, 'Tag One').selected, isFalse);
      expect(_chipOf(tester, 'Tag Two').selected, isFalse);
      // With nothing selected, All reads as selected.
      expect(_chipOf(tester, 'All').selected, isTrue);
    });

    testWidgets('custom onTagTapped receives membership and owns toggling', (
      tester,
    ) async {
      await pumpHarness(tester, useCustomTap: true);

      await tester.tap(find.text('Tag One'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tag Two'));
      await tester.pumpAndSettle();
      // Second tap on an already-selected chip reports isSelected: true.
      await tester.tap(find.text('Tag One'));
      await tester.pumpAndSettle();

      final harness = _harnessOf(tester);
      expect(harness.taps, [
        (id: 't1', isSelected: false),
        (id: 't2', isSelected: false),
        (id: 't1', isSelected: true),
      ]);
      // The internal toggle path stays out of the way: no selection callbacks.
      expect(harness.events, isEmpty);
      expect(_chipOf(tester, 'Tag One').selected, isFalse);
      expect(_chipOf(tester, 'Tag Two').selected, isTrue);
    });

    testWidgets('overflow hides extra tags and reports overflow taps', (
      tester,
    ) async {
      var overflowTapped = false;
      await pumpHarness(
        tester,
        maxChipsToShow: 1,
        onOverflowPressed: () => overflowTapped = true,
      );

      expect(find.text('+2'), findsOneWidget);
      expect(find.text('Tag One'), findsOneWidget);
      expect(find.text('Tag Two'), findsNothing);
      expect(find.text('Tag Three'), findsNothing);

      await tester.tap(find.text('+2'));
      await tester.pumpAndSettle();
      expect(overflowTapped, isTrue);

      await tester.tap(find.text('Tag One'));
      await tester.pumpAndSettle();
      expect(_harnessOf(tester).events, [
        ['t1'],
      ]);
    });

    testWidgets('hides the All chip when showAllChip is false', (tester) async {
      await pumpHarness(tester, showAllChip: false);

      expect(find.text('All'), findsNothing);

      await tester.tap(find.text('Tag One'));
      await tester.pumpAndSettle();
      expect(_harnessOf(tester).events, [
        ['t1'],
      ]);
    });
  });
}
