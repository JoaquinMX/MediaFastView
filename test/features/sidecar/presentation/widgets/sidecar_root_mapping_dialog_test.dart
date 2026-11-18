import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_backup.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_import_preparation.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_manifest.dart';
import 'package:media_fast_view/features/sidecar/presentation/widgets/sidecar_root_mapping_dialog.dart';
import 'package:visibility_detector/visibility_detector.dart';

DirectoryEntity _currentRoot() => DirectoryEntity(
  id: 'current-root',
  path: '/new/photos',
  name: 'photos',
  thumbnailPath: null,
  tagIds: const <String>[],
  lastModified: DateTime(2026),
);

SidecarImportPreparation _preparation() {
  final savedRoot = const SidecarBackupRoot(
    originalPath: '/old/photos',
    name: 'photos',
    manifestsByRelativeFolder: <String, SidecarManifest>{},
  );
  return SidecarImportPreparation(
    backup: SidecarBackup(
      generatedAt: DateTime(2026),
      roots: <SidecarBackupRoot>[savedRoot],
    ),
    currentRoots: <DirectoryEntity>[_currentRoot()],
    automaticRootMappings: const <String, String>{},
    unmatchedRoots: <SidecarBackupRoot>[savedRoot],
  );
}

DirectoryEntity _trackedRoot(String id, String path, String name) =>
    DirectoryEntity(
      id: id,
      path: path,
      name: name,
      thumbnailPath: null,
      tagIds: const <String>[],
      lastModified: DateTime(2026),
    );

SidecarBackupRoot _savedRoot(String originalPath, String name) =>
    SidecarBackupRoot(
      originalPath: originalPath,
      name: name,
      manifestsByRelativeFolder: const <String, SidecarManifest>{},
    );

SidecarImportPreparation _multiPreparation({
  required List<SidecarBackupRoot> unmatched,
  required List<DirectoryEntity> currents,
  Map<String, String> automatic = const <String, String>{},
}) {
  return SidecarImportPreparation(
    backup: SidecarBackup(
      generatedAt: DateTime(2026),
      roots: <SidecarBackupRoot>[...unmatched],
    ),
    currentRoots: currents,
    automaticRootMappings: automatic,
    unmatchedRoots: unmatched,
  );
}

String _label(DirectoryEntity root) => '${root.name} — ${root.path}';

Key _fieldKey(String savedPath) =>
    ValueKey<String>('sidecar-root-mapping-$savedPath');

DropdownButton<String> _mappingField(WidgetTester tester, String savedPath) {
  // DropdownButtonFormField does not expose its items; the inner
  // DropdownButton built by the form field carries the actual production
  // item list, so inspect that descendant.
  return tester.widget<DropdownButton<String>>(
    find.descendant(
      of: find.byKey(_fieldKey(savedPath)),
      matching: find.byType(DropdownButton<String>),
    ),
  );
}

List<String?> _optionValues(WidgetTester tester, String savedPath) {
  return _mappingField(
    tester,
    savedPath,
  ).items!.map((item) => item.value).toList();
}

/// Bounded pump sequence: fixed ticks only, never pumpAndSettle.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _selectMappingOption(
  WidgetTester tester,
  String savedPath,
  String optionLabel,
) async {
  await tester.ensureVisible(find.byKey(_fieldKey(savedPath)));
  await _settle(tester);
  await tester.tap(find.byKey(_fieldKey(savedPath)));
  await _settle(tester);
  await tester.tap(find.text(optionLabel).last);
  await _settle(tester);
}

Future<void> _scrollToRow(
  WidgetTester tester,
  String savedPath, [
  double delta = 1000,
]) async {
  await tester.scrollUntilVisible(
    find.byKey(_fieldKey(savedPath)),
    delta,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 200,
    duration: const Duration(milliseconds: 50),
  );
  await _settle(tester);
}

int _builtFieldCount(WidgetTester tester) {
  return find.byType(DropdownButtonFormField<String>).evaluate().length;
}

Future<void> _pumpDialog(
  WidgetTester tester,
  SidecarImportPreparation preparation,
  void Function(Map<String, String?>? result) onResult,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => ElevatedButton(
          onPressed: () async {
            onResult(await showSidecarRootMappingDialog(context, preparation));
          },
          child: const Text('Open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await _settle(tester);
}

/// Sets a real logical surface size for the test view.
/// (WidgetTesterBinding.setSurfaceSize is a no-op in this Flutter version:
/// it only affects the implicit view, which the tester does not use —
/// verified empirically. Setting physicalSize directly takes effect.)
void _setSurfaceSize(WidgetTester tester, Size logical) {
  final dpr = tester.view.devicePixelRatio;
  tester.view.physicalSize = Size(
    logical.width * dpr,
    logical.height * dpr,
  );
  addTearDown(tester.view.resetPhysicalSize);
}

void main() {
  late Duration previousInterval;
  setUp(() {
    previousInterval = VisibilityDetectorController.instance.updateInterval;
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });
  tearDown(() {
    VisibilityDetectorController.instance.updateInterval = previousInterval;
  });

  testWidgets('maps a moved saved root to a current tracked root', (
    tester,
  ) async {
    Map<String, String?>? result;
    final preparation = _preparation();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await showSidecarRootMappingDialog(context, preparation);
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await _settle(tester);
    await tester.tap(find.text('Skip this folder'));
    await _settle(tester);
    await tester.tap(find.text('photos — /new/photos').last);
    await _settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Load'));
    await _settle(tester);

    expect(result, <String, String?>{'/old/photos': 'current-root'});
  });

  testWidgets('allows an unmatched saved root to be skipped', (tester) async {
    Map<String, String?>? result;
    final preparation = _preparation();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await showSidecarRootMappingDialog(context, preparation);
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await _settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Load'));
    await _settle(tester);

    expect(result, <String, String?>{'/old/photos': null});
  });

  testWidgets('prevents the same current root from mapping twice', (
    tester,
  ) async {
    final photoRoot = _trackedRoot('c-photos', '/cur/photos', 'Photos');
    final videoRoot = _trackedRoot('c-videos', '/cur/videos', 'Videos');
    final preparation = _multiPreparation(
      unmatched: [_savedRoot('/old/a', 'A'), _savedRoot('/old/b', 'B')],
      currents: [photoRoot, videoRoot],
    );
    Map<String, String?>? result;
    await _pumpDialog(tester, preparation, (value) => result = value);

    await _selectMappingOption(tester, '/old/a', _label(photoRoot));

    // The taken root disappears from the other row but is retained in its own.
    expect(_optionValues(tester, '/old/b'), contains('c-videos'));
    expect(_optionValues(tester, '/old/b'), isNot(contains('c-photos')));
    expect(_optionValues(tester, '/old/a'), contains('c-photos'));

    await tester.tap(find.widgetWithText(FilledButton, 'Load'));
    await _settle(tester);

    expect(result, <String, String?>{'/old/a': 'c-photos', '/old/b': null});
  });

  testWidgets('retains the selected option in its own dropdown menu', (
    tester,
  ) async {
    final photoRoot = _trackedRoot('c-photos', '/cur/photos', 'Photos');
    final videoRoot = _trackedRoot('c-videos', '/cur/videos', 'Videos');
    final preparation = _multiPreparation(
      unmatched: [_savedRoot('/old/a', 'A'), _savedRoot('/old/b', 'B')],
      currents: [photoRoot, videoRoot],
    );
    Map<String, String?>? result;
    await _pumpDialog(tester, preparation, (value) => result = value);

    await _selectMappingOption(tester, '/old/a', _label(photoRoot));

    // Reopen the same row: its own selection must still be offered in the
    // popup menu (closed display + menu entry), not filtered away.
    await tester.tap(find.byKey(_fieldKey('/old/a')));
    await _settle(tester);
    expect(
      find.text(_label(photoRoot)).evaluate().length,
      greaterThanOrEqualTo(2),
    );
    // Re-select the same option through the real menu interaction.
    await tester.tap(find.text(_label(photoRoot)).last);
    await _settle(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Load'));
    await _settle(tester);
    expect(result?['/old/a'], 'c-photos');
  });

  testWidgets('releases a root after changing or skipping the selection', (
    tester,
  ) async {
    final photoRoot = _trackedRoot('c-photos', '/cur/photos', 'Photos');
    final videoRoot = _trackedRoot('c-videos', '/cur/videos', 'Videos');
    final preparation = _multiPreparation(
      unmatched: [_savedRoot('/old/a', 'A'), _savedRoot('/old/b', 'B')],
      currents: [photoRoot, videoRoot],
    );
    Map<String, String?>? result;
    await _pumpDialog(tester, preparation, (value) => result = value);

    await _selectMappingOption(tester, '/old/a', _label(photoRoot));
    expect(_optionValues(tester, '/old/b'), isNot(contains('c-photos')));

    // Changing A to Videos releases Photos back to B.
    await _selectMappingOption(tester, '/old/a', _label(videoRoot));
    expect(_optionValues(tester, '/old/b'), contains('c-photos'));
    expect(_optionValues(tester, '/old/b'), isNot(contains('c-videos')));

    // Skipping A releases Videos as well.
    await _selectMappingOption(tester, '/old/a', 'Skip this folder');
    expect(_optionValues(tester, '/old/b'), contains('c-photos'));
    expect(_optionValues(tester, '/old/b'), contains('c-videos'));

    // Take the released root from the other row to prove it is usable.
    await _selectMappingOption(tester, '/old/b', _label(photoRoot));
    await tester.tap(find.widgetWithText(FilledButton, 'Load'));
    await _settle(tester);

    expect(result, <String, String?>{'/old/a': null, '/old/b': 'c-photos'});
  });

  testWidgets('hides automatically mapped roots and merges them on Load', (
    tester,
  ) async {
    final autoRoot = _trackedRoot('c-auto', '/cur/auto', 'Auto');
    final photoRoot = _trackedRoot('c-photos', '/cur/photos', 'Photos');
    final videoRoot = _trackedRoot('c-videos', '/cur/videos', 'Videos');
    final preparation = _multiPreparation(
      unmatched: [_savedRoot('/old/x', 'X'), _savedRoot('/old/y', 'Y')],
      currents: [autoRoot, photoRoot, videoRoot],
      automatic: const <String, String>{'/auto/matched': 'c-auto'},
    );
    Map<String, String?>? result;
    await _pumpDialog(tester, preparation, (value) => result = value);

    // The automatically reserved root is not offered in any manual row.
    expect(_optionValues(tester, '/old/x'), isNot(contains('c-auto')));
    expect(_optionValues(tester, '/old/y'), isNot(contains('c-auto')));
    expect(_optionValues(tester, '/old/x'), contains('c-photos'));

    await _selectMappingOption(tester, '/old/x', _label(photoRoot));
    await tester.tap(find.widgetWithText(FilledButton, 'Load'));
    await _settle(tester);

    expect(result, <String, String?>{
      '/auto/matched': 'c-auto',
      '/old/x': 'c-photos',
      '/old/y': null,
    });
  });

  testWidgets('returns null when cancelled', (tester) async {
    final preparation = _multiPreparation(
      unmatched: [_savedRoot('/old/a', 'A')],
      currents: [_trackedRoot('c-photos', '/cur/photos', 'Photos')],
    );
    Map<String, String?>? result = <String, String?>{'sentinel': 'x'};
    var completed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await showSidecarRootMappingDialog(context, preparation);
              completed = true;
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await _settle(tester);
    expect(find.text('Map Library Folders'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await _settle(tester);

    expect(completed, isTrue);
    expect(result, isNull);
    expect(find.text('Map Library Folders'), findsNothing);
  });

  testWidgets('returns automatic mappings without a dialog when unmatched', (
    tester,
  ) async {
    final preparation = SidecarImportPreparation(
      backup: SidecarBackup(
        generatedAt: DateTime(2026),
        roots: const <SidecarBackupRoot>[],
      ),
      currentRoots: <DirectoryEntity>[
        _trackedRoot('c-photos', '/cur/photos', 'Photos'),
      ],
      automaticRootMappings: const <String, String>{'/old/a': 'c-photos'},
      unmatchedRoots: const <SidecarBackupRoot>[],
    );
    Map<String, String?>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await showSidecarRootMappingDialog(context, preparation);
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();

    expect(result, <String, String?>{'/old/a': 'c-photos'});
    expect(find.text('Map Library Folders'), findsNothing);
  });

  testWidgets('scrolls many unmatched roots without layout exceptions', (
    tester,
  ) async {
    final unmatched = <SidecarBackupRoot>[
      for (var i = 0; i < 20; i++) _savedRoot('/old/$i', 'Folder $i'),
    ];
    final currents = <DirectoryEntity>[
      _trackedRoot('c-0', '/cur/0', 'Zero'),
      _trackedRoot('c-1', '/cur/1', 'One'),
      _trackedRoot('c-2', '/cur/2', 'Two'),
    ];
    final preparation = _multiPreparation(
      unmatched: unmatched,
      currents: currents,
    );
    Map<String, String?>? result;
    await _pumpDialog(tester, preparation, (value) => result = value);

    expect(tester.takeException(), isNull);
    // First row is visible immediately.
    expect(find.byKey(_fieldKey('/old/0')), findsOneWidget);
    // Scroll the last row into view; this must not throw or overflow.
    await _scrollToRow(tester, '/old/19');
    expect(tester.takeException(), isNull);
    expect(find.byKey(_fieldKey('/old/19')), findsOneWidget);

    await _selectMappingOption(tester, '/old/19', _label(currents[2]));
    await tester.tap(find.widgetWithText(FilledButton, 'Load'));
    await _settle(tester);

    expect(result?.length, 20);
    expect(result?['/old/19'], 'c-2');
    expect(result?['/old/0'], isNull);
  });

  testWidgets('reuses cached menu item widgets across rows and rebuilds', (
    tester,
  ) async {
    final photoRoot = _trackedRoot('c-photos', '/cur/photos', 'Photos');
    final videoRoot = _trackedRoot('c-videos', '/cur/videos', 'Videos');
    final musicRoot = _trackedRoot('c-music', '/cur/music', 'Music');
    final preparation = _multiPreparation(
      unmatched: [_savedRoot('/old/a', 'A'), _savedRoot('/old/b', 'B')],
      currents: [photoRoot, videoRoot, musicRoot],
    );
    await _pumpDialog(tester, preparation, (_) {});

    DropdownMenuItem<String> itemFor(String savedPath, String value) {
      return _mappingField(
        tester,
        savedPath,
      ).items!.firstWhere((item) => item.value == value);
    }

    // Same current root offered in two rows reuses one cached widget.
    final musicInA = itemFor('/old/a', 'c-music');
    final musicInB = itemFor('/old/b', 'c-music');
    expect(identical(musicInA, musicInB), isTrue);
    final photosBefore = itemFor('/old/a', 'c-photos');

    // Trigger a selection rebuild via a real dropdown interaction.
    await _selectMappingOption(tester, '/old/a', _label(photoRoot));

    // The cache survives rebuilds: unaffected rows keep identical instances,
    // and the selected row retains its own cached instance.
    expect(identical(itemFor('/old/b', 'c-music'), musicInB), isTrue);
    expect(identical(itemFor('/old/a', 'c-music'), musicInA), isTrue);
    expect(identical(itemFor('/old/a', 'c-photos'), photosBefore), isTrue);
  });

  testWidgets(
    'lazy viewport instantiates a bounded number of rows for hundreds of roots',
    (tester) async {
      final unmatched = <SidecarBackupRoot>[
        for (var i = 0; i < 300; i++) _savedRoot('/old/$i', 'Folder $i'),
      ];
      final currents = <DirectoryEntity>[
        _trackedRoot('c-0', '/cur/0', 'Zero'),
        _trackedRoot('c-1', '/cur/1', 'One'),
        _trackedRoot('c-2', '/cur/2', 'Two'),
      ];
      final preparation = _multiPreparation(
        unmatched: unmatched,
        currents: currents,
      );
      await _pumpDialog(tester, preparation, (_) {});
      expect(tester.takeException(), isNull);

      // The first row is built, but the final row has no initial element:
      // a lazy viewport must not eagerly construct all 300 rows.
      expect(find.byKey(_fieldKey('/old/0')), findsOneWidget);
      expect(find.byKey(_fieldKey('/old/299')), findsNothing);

      // Bounded evidence through the production widget tree: only the
      // instantiated viewport rows exist, far fewer than the 300 unmatched.
      final built = _builtFieldCount(tester);
      expect(built, greaterThan(0));
      expect(built, lessThan(300));
      expect(built, lessThan(50));

      // Real async passes while the lazy dialog stays mounted.
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      });
      expect(find.text('Map Library Folders'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('persists a lazy-row selection across scroll away and back', (
    tester,
  ) async {
    final unmatched = <SidecarBackupRoot>[
      for (var i = 0; i < 300; i++) _savedRoot('/old/$i', 'Folder $i'),
    ];
    final currents = <DirectoryEntity>[
      _trackedRoot('c-0', '/cur/0', 'Zero'),
      _trackedRoot('c-1', '/cur/1', 'One'),
      _trackedRoot('c-2', '/cur/2', 'Two'),
    ];
    final preparation = _multiPreparation(
      unmatched: unmatched,
      currents: currents,
    );
    Map<String, String?>? result;
    await _pumpDialog(tester, preparation, (value) => result = value);

    // Final row starts unbuilt; scroll it into view, then select through
    // its real dropdown menu.
    expect(find.byKey(_fieldKey('/old/299')), findsNothing);
    await _scrollToRow(tester, '/old/299');
    expect(find.byKey(_fieldKey('/old/299')), findsOneWidget);
    await _selectMappingOption(tester, '/old/299', _label(currents[2]));
    expect(_optionValues(tester, '/old/299'), contains('c-2'));

    // Scroll far away so the edited row is disposed, then scroll back:
    // dialog-lifetime state must restore the selection.
    await _scrollToRow(tester, '/old/0', -1000);
    expect(find.byKey(_fieldKey('/old/299')), findsNothing);
    await _scrollToRow(tester, '/old/299');
    expect(find.byKey(_fieldKey('/old/299')), findsOneWidget);
    expect(_optionValues(tester, '/old/299'), contains('c-2'));

    await tester.tap(find.widgetWithText(FilledButton, 'Load'));
    await _settle(tester);
    expect(result?['/old/299'], 'c-2');
    expect(result?.length, 300);
  });

  testWidgets(
    'offscreen lazy selections reserve roots and releasing restores them',
    (tester) async {
      final unmatched = <SidecarBackupRoot>[
        for (var i = 0; i < 300; i++) _savedRoot('/old/$i', 'Folder $i'),
      ];
      final currents = <DirectoryEntity>[
        _trackedRoot('c-0', '/cur/0', 'Zero'),
        _trackedRoot('c-1', '/cur/1', 'One'),
        _trackedRoot('c-2', '/cur/2', 'Two'),
      ];
      final preparation = _multiPreparation(
        unmatched: unmatched,
        currents: currents,
      );
      await _pumpDialog(tester, preparation, (_) {});

      // Take Zero from the offscreen final row.
      await _scrollToRow(tester, '/old/299');
      await _selectMappingOption(tester, '/old/299', _label(currents[0]));

      // Back at the first row, the offscreen reservation applies: Zero is
      // hidden there while the other roots remain offered.
      await _scrollToRow(tester, '/old/0', -1000);
      expect(_optionValues(tester, '/old/0'), isNot(contains('c-0')));
      expect(_optionValues(tester, '/old/0'), contains('c-1'));
      expect(_optionValues(tester, '/old/0'), contains('c-2'));

      // Release the offscreen root by skipping the final row; the first row
      // must offer it again through the production widget tree.
      await _scrollToRow(tester, '/old/299');
      await _selectMappingOption(tester, '/old/299', 'Skip this folder');
      await _scrollToRow(tester, '/old/0', -1000);
      expect(_optionValues(tester, '/old/0'), contains('c-0'));
      expect(_optionValues(tester, '/old/0'), contains('c-1'));
      expect(_optionValues(tester, '/old/0'), contains('c-2'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Load includes never-built unmatched paths as null plus automatic mappings',
    (tester) async {
      final unmatched = <SidecarBackupRoot>[
        for (var i = 0; i < 300; i++) _savedRoot('/old/$i', 'Folder $i'),
      ];
      final currents = <DirectoryEntity>[
        _trackedRoot('c-0', '/cur/0', 'Zero'),
        _trackedRoot('c-1', '/cur/1', 'One'),
        _trackedRoot('c-2', '/cur/2', 'Two'),
      ];
      final preparation = _multiPreparation(
        unmatched: unmatched,
        currents: currents,
        automatic: const <String, String>{'/auto/matched': 'c-0'},
      );
      Map<String, String?>? result;
      await _pumpDialog(tester, preparation, (value) => result = value);

      // Only the final row is ever built/edited; every other path stays null.
      await _scrollToRow(tester, '/old/299');
      await _selectMappingOption(tester, '/old/299', _label(currents[1]));
      await tester.tap(find.widgetWithText(FilledButton, 'Load'));
      await _settle(tester);

      expect(result?.length, 301);
      expect(result?['/auto/matched'], 'c-0');
      expect(result?['/old/299'], 'c-1');
      expect(result?['/old/0'], isNull);
      expect(result?['/old/150'], isNull);
      expect(result?['/old/298'], isNull);
    },
  );

  testWidgets('fits hundreds of lazy rows on a small screen', (tester) async {
    _setSurfaceSize(tester, const Size(360, 520));

    final unmatched = <SidecarBackupRoot>[
      for (var i = 0; i < 100; i++) _savedRoot('/old/$i', 'Folder $i'),
    ];
    final currents = <DirectoryEntity>[
      _trackedRoot('c-0', '/cur/0', 'Zero'),
      _trackedRoot('c-1', '/cur/1', 'One'),
    ];
    final preparation = _multiPreparation(
      unmatched: unmatched,
      currents: currents,
    );
    Map<String, String?>? result;
    await _pumpDialog(tester, preparation, (value) => result = value);
    expect(tester.takeException(), isNull);

    // The bounded lazy viewport scrolls without overflow or
    // intrinsic-viewport exceptions on the small surface.
    await _scrollToRow(tester, '/old/99');
    expect(tester.takeException(), isNull);
    expect(find.byKey(_fieldKey('/old/99')), findsOneWidget);
    expect(_builtFieldCount(tester), lessThan(100));

    await _selectMappingOption(tester, '/old/99', _label(currents[1]));
    await tester.tap(find.widgetWithText(FilledButton, 'Load'));
    await _settle(tester);
    expect(result?['/old/99'], 'c-1');
    expect(result?['/old/0'], isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits a short landscape surface without overflow',
      (tester) async {
    // 800x360: 60% of the height alone would overflow once title, actions,
    // and dialog padding are added, so the viewport reserves chrome space.
    _setSurfaceSize(tester, const Size(800, 360));

    final unmatched = <SidecarBackupRoot>[
      _savedRoot('/old/a', 'Folder A'),
      _savedRoot('/old/b', 'Folder B'),
      _savedRoot('/old/c', 'Folder C'),
    ];
    final currents = <DirectoryEntity>[
      _trackedRoot('c-0', '/cur/0', 'Zero'),
      _trackedRoot('c-1', '/cur/1', 'One'),
    ];
    final preparation = _multiPreparation(
      unmatched: unmatched,
      currents: currents,
    );
    Map<String, String?>? result;
    await _pumpDialog(tester, preparation, (value) => result = value);
    expect(tester.takeException(), isNull);

    // Only the first row is instantiated in the short viewport; scroll the
    // target row into view with small drags (one big jump would clamp at
    // the end and skip the middle row's visibility window) before
    // selecting through its dropdown.
    await _scrollToRow(tester, '/old/b', 50);
    expect(tester.takeException(), isNull);
    await _selectMappingOption(tester, '/old/b', _label(currents[0]));
    await tester.tap(find.widgetWithText(FilledButton, 'Load'));
    await _settle(tester);
    expect(result?['/old/b'], 'c-0');
    expect(result?['/old/a'], isNull);
    expect(result?['/old/c'], isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits a very short landscape surface without overflow',
      (tester) async {
    // 800x300 exercises the clamp floor: the dialog itself must fit
    // without overflow. (Opening a dropdown menu on a surface this
    // short can overflow the framework menu overlay itself; menu
    // interaction on short screens is covered by the 800x360 test.)
    _setSurfaceSize(tester, const Size(800, 300));

    final unmatched = <SidecarBackupRoot>[
      _savedRoot('/old/a', 'Folder A'),
      _savedRoot('/old/b', 'Folder B'),
    ];
    final currents = <DirectoryEntity>[
      _trackedRoot('c-0', '/cur/0', 'Zero'),
    ];
    final preparation = _multiPreparation(
      unmatched: unmatched,
      currents: currents,
    );
    Map<String, String?>? result;
    await _pumpDialog(tester, preparation, (value) => result = value);
    expect(tester.takeException(), isNull);

    // Load with default skips: no dropdown interaction needed.
    await tester.tap(find.widgetWithText(FilledButton, 'Load'));
    await _settle(tester);
    expect(result?['/old/a'], isNull);
    expect(result?['/old/b'], isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits large accessibility text without overflow',
      (tester) async {
    // textScaler 2.0 roughly doubles chrome and the explainer paragraph,
    // so the reserve scales with it (800x800 -> a 368px box that still
    // fits the 2x explainer plus rows). Sub-500px surfaces at 2x remain
    // beyond what the fixed box can fit; the scrollable dialog keeps
    // those from crashing, with debug-only overflow rendering.
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(
      () => tester.platformDispatcher.clearTextScaleFactorTestValue(),
    );
    _setSurfaceSize(tester, const Size(800, 800));

    final unmatched = <SidecarBackupRoot>[
      _savedRoot('/old/a', 'Folder A'),
      _savedRoot('/old/b', 'Folder B'),
    ];
    final currents = <DirectoryEntity>[
      _trackedRoot('c-0', '/cur/0', 'Zero'),
    ];
    final preparation = _multiPreparation(
      unmatched: unmatched,
      currents: currents,
    );
    Map<String, String?>? result;
    await _pumpDialog(tester, preparation, (value) => result = value);
    expect(tester.takeException(), isNull);

    await tester.tap(find.widgetWithText(FilledButton, 'Load'));
    await _settle(tester);
    expect(result?['/old/a'], isNull);
    expect(result?['/old/b'], isNull);
    expect(tester.takeException(), isNull);
  });

  test('reconcileRootSelections keeps only live, unreserved selections',
      () {
    final currents = <DirectoryEntity>[
      _trackedRoot('c-0', '/cur/0', 'Zero'),
      _trackedRoot('c-1', '/cur/1', 'One'),
    ];
    List<SidecarBackupRoot> unmatched(List<String> paths) =>
        <SidecarBackupRoot>[
          for (final path in paths) _savedRoot(path, 'Folder'),
        ];

    final reconciled = reconcileRootSelections(
      previous: <String, String?>{
        '/old/keep': 'c-0', // live root, not auto-mapped: retained.
        '/old/gone': 'c-9', // target root vanished: reset.
        '/old/auto': 'c-1', // target became auto-mapped: reset.
        '/old/dropped': 'c-0', // path no longer unmatched: gone.
      },
      unmatchedRoots: unmatched(
        <String>['/old/keep', '/old/gone', '/old/auto'],
      ),
      currentRoots: currents,
      automaticRootMappings: <String, String?>{'/lib/old': 'c-1'},
    );

    expect(
      reconciled,
      <String, String?>{
        '/old/keep': 'c-0',
        '/old/gone': null,
        '/old/auto': null,
      },
    );
  });
}
