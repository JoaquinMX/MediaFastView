import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/people/people_analysis_bridge.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/collection_analysis_setup_dialog.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'fresh supported setup selects both options and starts only on confirm at 320px',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var startCount = 0;
      CollectionAnalysisSelection? startedSelection;
      await _openSetup(
        tester,
        initialSelection: null,
        capabilities: const PeopleAnalysisCapabilities(
          supported: true,
          modelVersion: 'test-model',
          recipe: 'test-recipe',
        ),
        onStart: (selection) async {
          startCount++;
          startedSelection = selection;
        },
      );

      expect(find.text('People in photos'), findsOneWidget);
      expect(find.text('Subjects and scenes'), findsOneWidget);
      expect(
        find.textContaining('Every suggestion stays reviewable'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.widgetWithText(CheckboxListTile, 'Subjects and scenes'),
            )
            .value,
        isTrue,
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.widgetWithText(CheckboxListTile, 'People in photos'),
            )
            .value,
        isTrue,
      );
      expect(startCount, 0);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Enable and start'));
      await tester.pumpAndSettle();

      expect(startCount, 1);
      expect(startedSelection?.subjectsEnabled, isTrue);
      expect(startedSelection?.peopleEnabled, isTrue);
    },
    skip: !Platform.isMacOS,
  );

  testWidgets('saved People opt-out remains unchecked', (tester) async {
    await _openSetup(
      tester,
      initialSelection: const CollectionAnalysisSelection(
        subjectsEnabled: true,
        peopleEnabled: false,
      ),
      capabilities: const PeopleAnalysisCapabilities(
        supported: true,
        modelVersion: 'test-model',
        recipe: 'test-recipe',
      ),
      onStart: (_) async {},
    );

    expect(
      tester
          .widget<CheckboxListTile>(
            find.widgetWithText(CheckboxListTile, 'People in photos'),
          )
          .value,
      isFalse,
    );
  });

  testWidgets('unsupported People analysis is disabled and unchecked', (
    tester,
  ) async {
    await _openSetup(
      tester,
      initialSelection: null,
      capabilities: const PeopleAnalysisCapabilities(
        supported: false,
        modelVersion: '',
        recipe: '',
        unsupportedReason: 'Unavailable for this build.',
      ),
      onStart: (_) async {},
    );

    final peopleOption = tester.widget<CheckboxListTile>(
      find.widgetWithText(CheckboxListTile, 'People in photos'),
    );
    expect(peopleOption.value, isFalse);
    expect(peopleOption.onChanged, isNull);
    expect(find.text('Unavailable for this build.'), findsOneWidget);
  });
}

Future<void> _openSetup(
  WidgetTester tester, {
  required CollectionAnalysisSelection? initialSelection,
  required PeopleAnalysisCapabilities capabilities,
  required Future<void> Function(CollectionAnalysisSelection) onStart,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => CollectionAnalysisSetupDialog(
                  directories: <DirectoryEntity>[
                    DirectoryEntity(
                      id: 'root-1',
                      path: '/media/library',
                      name: 'Library',
                      thumbnailPath: null,
                      tagIds: const <String>[],
                      lastModified: DateTime.utc(2026),
                    ),
                  ],
                  initialSelection: initialSelection,
                  peopleCapabilities: capabilities,
                  allowPeopleAnalysis: true,
                  onStart: onStart,
                ),
              ),
              child: const Text('Open setup'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open setup'));
  await tester.pumpAndSettle();
}
