import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:media_fast_view/features/tagging/presentation/widgets/tag_color_picker.dart';

/// Matches the swatch rendered for [color].
Finder _swatch(int color) => find.byWidgetPredicate(
  (widget) =>
      widget is AnimatedContainer &&
      widget.decoration is BoxDecoration &&
      (widget.decoration! as BoxDecoration).color == Color(color),
);

int _swatchCount(WidgetTester tester) =>
    find.byWidgetPredicate((widget) => widget is AnimatedContainer).evaluate().length;

/// The [Icons.check] mark always sits inside its swatch's container.
Color _checkedColor(WidgetTester tester) {
  final container = find.ancestor(
    of: find.byIcon(Icons.check),
    matching: find.byWidgetPredicate((widget) => widget is AnimatedContainer),
  );
  final rendered = tester.widget<AnimatedContainer>(container);
  return (rendered.decoration! as BoxDecoration).color!;
}

/// Stateful host: the picker is stateless, so the selection only moves when
/// the parent rebuilds with the callback's payload.
class _PickerHarness extends StatefulWidget {
  const _PickerHarness({required this.colors, required this.initial});

  final List<int> colors;
  final int initial;

  @override
  State<_PickerHarness> createState() => _PickerHarnessState();
}

class _PickerHarnessState extends State<_PickerHarness> {
  late int selected = widget.initial;
  final List<int> picked = [];

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: TagColorPicker(
          selectedColor: selected,
          colors: widget.colors,
          onColorSelected: (color) {
            picked.add(color);
            setState(() => selected = color);
          },
        ),
      ),
    );
  }
}

void main() {
  const red = 0xFFF44336;
  const green = 0xFF4CAF50;
  const blue = 0xFF2196F3;
  const amber = 0xFFFFC107;

  group('TagColorPicker', () {
    testWidgets('renders the palette with the selected swatch checked', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: TagColorPicker(
              selectedColor: green,
              colors: [red, green, blue],
              onColorSelected: _ignoreColor,
            ),
          ),
        ),
      );

      expect(_swatch(red), findsOneWidget);
      expect(_swatch(green), findsOneWidget);
      expect(_swatch(blue), findsOneWidget);
      expect(_swatch(amber), findsNothing);
      expect(find.byIcon(Icons.check), findsOneWidget);
      expect(_checkedColor(tester), const Color(green));
    });

    testWidgets('falls back to the default palette when colors is null', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: TagColorPicker(
              selectedColor: blue,
              onColorSelected: _ignoreColor,
            ),
          ),
        ),
      );

      // The default palette holds 16 swatches, including the default blue.
      expect(_swatchCount(tester), 16);
      expect(_swatch(blue), findsOneWidget);
      expect(find.byIcon(Icons.check), findsOneWidget);
      expect(_checkedColor(tester), const Color(blue));
    });

    testWidgets('tapping a swatch reports its color and moves the check', (
      tester,
    ) async {
      await tester.pumpWidget(
        const _PickerHarness(colors: [red, green, blue], initial: red),
      );
      expect(_checkedColor(tester), const Color(red));

      await tester.tap(_swatch(green));
      await tester.pumpAndSettle();

      final harness = tester.state<_PickerHarnessState>(
        find.byType(_PickerHarness),
      );
      expect(harness.picked, [green]);
      expect(find.byIcon(Icons.check), findsOneWidget);
      expect(_checkedColor(tester), const Color(green));
    });

    testWidgets('re-reads a changed palette under the same key', (
      tester,
    ) async {
      const key = ValueKey('picker');
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: TagColorPicker(
              key: key,
              selectedColor: red,
              colors: [red, green],
              onColorSelected: _ignoreColor,
            ),
          ),
        ),
      );
      expect(_swatch(red), findsOneWidget);
      expect(_swatch(green), findsOneWidget);

      // Same key, new palette and selection: a picker caching its colors in
      // State would keep showing red/green.
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: TagColorPicker(
              key: key,
              selectedColor: amber,
              colors: [blue, amber],
              onColorSelected: _ignoreColor,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(_swatch(red), findsNothing);
      expect(_swatch(green), findsNothing);
      expect(_swatch(blue), findsOneWidget);
      expect(_swatch(amber), findsOneWidget);
      expect(find.byIcon(Icons.check), findsOneWidget);
      expect(_checkedColor(tester), const Color(amber));
    });

    testWidgets('changed palette still reports taps from the new swatches', (
      tester,
    ) async {
      const key = ValueKey('picker');
      final picked = <int>[];
      Widget frame(List<int> colors, int selected) => MaterialApp(
        home: Scaffold(
          body: TagColorPicker(
            key: key,
            selectedColor: selected,
            colors: colors,
            onColorSelected: picked.add,
          ),
        ),
      );

      await tester.pumpWidget(frame([red, green], red));
      await tester.pumpWidget(frame([blue, amber], blue));
      await tester.pumpAndSettle();

      await tester.tap(_swatch(amber));
      await tester.pumpAndSettle();
      expect(picked, [amber]);
    });

    test('is stateless: no State object per instance', () {
      expect(
        const TagColorPicker(
          selectedColor: red,
          onColorSelected: _ignoreColor,
        ),
        isA<StatelessWidget>(),
      );
    });
  });
}

void _ignoreColor(int _) {}
