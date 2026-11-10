import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:media_fast_view/features/media_library/domain/entities/tag_entity.dart';
import 'package:media_fast_view/features/tagging/presentation/states/tag_state.dart';
import 'package:media_fast_view/features/tagging/presentation/view_models/tag_management_view_model.dart';
import 'package:media_fast_view/features/tagging/presentation/widgets/selectable_tag_chip_strip.dart';
import 'package:media_fast_view/features/tagging/presentation/widgets/tag_chip.dart';
import 'package:media_fast_view/features/tagging/presentation/widgets/tag_filter_chips.dart';

import '../tag_view_model_fakes.dart';

/// No-op selection callback for tests that don't care about selection events
/// (e.g. loading-state assertions).
void _ignoreSelection(List<String> _) {}

/// Stateful host: TagFilterChips takes the selection as input, so the harness
/// feeds each callback payload back in — exactly like production use.
class _FilterHarness extends StatefulWidget {
  const _FilterHarness({required this.tags, this.maxChipsToShow});

  final List<TagEntity> tags;
  final int? maxChipsToShow;

  @override
  State<_FilterHarness> createState() => _FilterHarnessState();
}

class _FilterHarnessState extends State<_FilterHarness> {
  List<String> selection = const [];
  final List<List<String>> events = [];

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        tagViewModelProvider.overrideWith(
          (ref) => _FakeTagViewModel(TagLoaded(widget.tags)),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: TagFilterChips(
            selectedTagIds: selection,
            onSelectionChanged: (next) {
              events.add(List<String>.of(next));
              setState(() => selection = next);
            },
            maxChipsToShow: widget.maxChipsToShow,
          ),
        ),
      ),
    );
  }
}

bool _chipSelected(WidgetTester tester, String label) {
  return tester
      .widget<TagChip>(
        find.ancestor(
          of: find.text(label),
          matching: find.byType(TagChip),
        ),
      )
      .selected;
}

typedef _FakeTagViewModel = FakeTagViewModel;

void main() {
  final tags = [
    TagEntity(
      id: 'tag-1',
      name: 'Tag One',
      color: 0xFF00FF00,
      createdAt: DateTime(2024, 1, 1),
    ),
    TagEntity(
      id: 'tag-2',
      name: 'Tag Two',
      color: 0xFF0000FF,
      createdAt: DateTime(2024, 1, 2),
    ),
  ];

  testWidgets('TagFilterChips wires overflow and selection through the strip',
      (tester) async {
    await tester.pumpWidget(
      _FilterHarness(tags: tags, maxChipsToShow: 1),
    );
    await tester.pumpAndSettle();

    // Two tags with one shown inline: TagFilterChips must pass the cap
    // through and arm the overflow chip (the strip-level overflow mechanics
    // already live in selectable_tag_chip_strip_test).
    expect(find.text('Tag One'), findsOneWidget);
    expect(find.text('Tag Two'), findsNothing);
    expect(find.text('+1'), findsOneWidget);

    // Tapping the overflow chip opens the all-tags dialog TagFilterChips
    // wires up — the FilterChips-specific half of the overflow path.
    await tester.tap(find.text('+1'));
    await tester.pumpAndSettle();
    expect(find.text('Filter by Tags'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Filter by Tags'), findsNothing);

    // The visible chip still selects through the FilterChips callback path.
    await tester.tap(find.text('Tag One'));
    await tester.pumpAndSettle();

    final harness = tester.state<_FilterHarnessState>(
      find.byType(_FilterHarness),
    );
    expect(harness.events, [
      ['tag-1'],
    ]);
    expect(_chipSelected(tester, 'Tag One'), isTrue);
  });

  testWidgets('TagFilterChips handles loading state',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tagViewModelProvider.overrideWith(
            (ref) => _FakeTagViewModel(const TagLoading()),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: TagFilterChips(
              selectedTagIds: const [],
              onSelectionChanged: _ignoreSelection,
            ),
          ),
        ),
      ),
    );

    // Should show loading indicator
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(SelectableTagChipStrip), findsNothing);
  });

  testWidgets('TagFilterChips selects and deselects with ordered callbacks',
      (tester) async {
    await tester.pumpWidget(_FilterHarness(tags: tags));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tag One'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tag Two'));
    await tester.pumpAndSettle();
    // Deselecting Tag One leaves Tag Two, in place.
    await tester.tap(find.text('Tag One'));
    await tester.pumpAndSettle();

    final harness = tester.state<_FilterHarnessState>(
      find.byType(_FilterHarness),
    );
    expect(harness.events, [
      ['tag-1'],
      ['tag-1', 'tag-2'],
      ['tag-2'],
    ]);
    expect(_chipSelected(tester, 'Tag One'), isFalse);
    expect(_chipSelected(tester, 'Tag Two'), isTrue);
  });

  testWidgets('TagFilterChips All chip clears the selection', (tester) async {
    await tester.pumpWidget(_FilterHarness(tags: tags));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tag One'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();

    final harness = tester.state<_FilterHarnessState>(
      find.byType(_FilterHarness),
    );
    expect(harness.events, [
      ['tag-1'],
      <String>[],
    ]);
    expect(_chipSelected(tester, 'Tag One'), isFalse);
    expect(_chipSelected(tester, 'All'), isTrue);
  });
}
