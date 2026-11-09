import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_candidate.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_group.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_scan_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_sensitivity.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/keeper_strategy.dart';
import 'package:media_fast_view/features/duplicates/domain/repositories/duplicate_repository.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/dismiss_duplicate_group_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/load_duplicate_groups_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/scan_for_duplicates_use_case.dart';
import 'package:media_fast_view/features/duplicates/presentation/providers/duplicate_review_providers.dart';
import 'package:media_fast_view/features/duplicates/presentation/screens/duplicate_comparison_screen.dart';
import 'package:media_fast_view/features/duplicates/presentation/screens/duplicate_management_screen.dart';
import 'package:media_fast_view/features/duplicates/presentation/view_models/duplicate_scan_view_model.dart';
import 'package:media_fast_view/features/duplicates/presentation/widgets/duplicate_group_card.dart';
import 'package:media_fast_view/features/duplicates/presentation/widgets/duplicate_thumbnail.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_result.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_providers.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';

import '../duplicate_test_helpers.dart';

class _ControlledRepository
    implements DuplicateRepository, IncrementalDuplicateRepository {
  _ControlledRepository(this.controller, this.groups);

  final StreamController<DuplicateScanProgress> controller;
  List<DuplicateGroup> groups;

  @override
  Stream<DuplicateScanProgress> hashLibraryIncremental({
    DuplicateScanCancellation? cancellation,
    Set<MediaType> mediaTypes = const <MediaType>{MediaType.image},
    bool retryFailed = false,
    bool trackVideoPreparation = false,
  }) {
    return controller.stream;
  }

  @override
  Future<List<DuplicateGroup>> loadGroups({
    required DuplicateSensitivity sensitivity,
    required KeeperStrategy keeperStrategy,
  }) async {
    return groups;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

DuplicateGroup _group(String prefix, {int copies = 2}) {
  final candidates = <DuplicateCandidate>[
    for (var i = 0; i < copies; i++) buildCandidate('$prefix-$i', i),
  ];
  return DuplicateGroup(candidates: candidates, keeperId: candidates.first.id);
}

Widget _subject(DuplicateScanViewModel viewModel) {
  final transparentPixel = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
    '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );
  return ProviderScope(
    overrides: [
      duplicateScanViewModelProvider.overrideWith((ref) => viewModel),
      thumbnailDiskCacheEnabledProvider.overrideWithValue(false),
      thumbnailLibraryDirectoriesProvider.overrideWith((ref) async => const []),
      thumbnailProvider.overrideWith(
        (ref, request) async => ThumbnailResult(
          payload: MemoryThumbnailPayload(transparentPixel),
          isCacheHit: true,
        ),
      ),
    ],
    child: const MaterialApp(home: DuplicateManagementScreen()),
  );
}

DuplicateScanViewModel _viewModel(_ControlledRepository repository) {
  return DuplicateScanViewModel(
    scanUseCase: ScanForDuplicatesUseCase(repository),
    loadUseCase: LoadDuplicateGroupsUseCase(repository),
    dismissUseCase: DismissDuplicateGroupUseCase(repository),
  );
}

/// Bounded settle: [pumpAndSettle] never terminates while thumbnail
/// placeholders spin, so advance a fixed number of frames instead.
Future<void> _settle(WidgetTester tester, {int frames = 20}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('progress updates preserve unchanged group rows', (tester) async {
    final controller = StreamController<DuplicateScanProgress>();
    final groups = [_group('pg-0'), _group('pg-1'), _group('pg-2')];
    final repository = _ControlledRepository(controller, groups);
    final viewModel = _viewModel(repository);
    // The ProviderScope owns the injected view model; only close the stream.
    addTearDown(() async {
      if (!controller.isClosed) {
        // NOTE: awaiting close() here deadlocks testWidgets' FakeAsync
        // (close-completion microtask never flushes after the last pump).
        unawaited(controller.close());
      }
    });

    await tester.pumpWidget(_subject(viewModel));
    await tester.pump();
    expect(find.textContaining('3 groups'), findsOneWidget);
    expect(find.text('Move 3 to Trash'), findsOneWidget);

    final before = (viewModel.state as DuplicateResults).groups;
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DuplicateManagementScreen)),
    );
    final groupNotifications = <String, int>{
      for (final g in before) g.signature: 0,
    };
    final subs = <ProviderSubscription>[];
    for (final g in before) {
      subs.add(
        container.listen<DuplicateGroup?>(duplicateGroupProvider(g.signature), (
          _,
          _,
        ) {
          groupNotifications[g.signature] =
              (groupNotifications[g.signature] ?? 0) + 1;
        }, fireImmediately: false),
      );
    }
    var orderNotifications = 0;
    subs.add(
      container.listen<String>(duplicateGroupOrderKeyProvider, (_, _) {
        orderNotifications++;
      }, fireImmediately: false),
    );

    final scan = viewModel.scan();
    for (var i = 1; i <= 5; i++) {
      controller.add(DuplicateScanProgress(processed: i, total: 10));
      // Advance past the 80ms snapshot-coalescing timer so provisional
      // reloads really run; group object identity must survive them.
      await tester.pump(const Duration(milliseconds: 120));
    }

    expect(find.text('Finding duplicate groups'), findsOneWidget);
    // Provisional rows keep the same membership text while scanning.
    expect(find.textContaining('updating'), findsWidgets);
    expect(find.text('Cancel'), findsOneWidget);

    final scanning = viewModel.state;
    expect(scanning, isA<DuplicateScanning>());
    final during = (scanning as DuplicateScanning).groups;
    expect(during, hasLength(3));
    for (var i = 0; i < 3; i++) {
      expect(identical(during[i], before[i]), isTrue);
    }
    expect(groupNotifications.values.every((c) => c == 0), isTrue);
    expect(orderNotifications, 0);

    controller.add(
      const DuplicateScanProgress(processed: 10, total: 10, isCancelled: true),
    );
    await controller.close();
    await scan;
    await tester.pump();

    expect(find.textContaining('3 groups'), findsOneWidget);
    expect(find.text('Move 3 to Trash'), findsOneWidget);
    for (final s in subs) {
      s.close();
    }
  });

  testWidgets('selection updates only its group and aggregate controls', (
    tester,
  ) async {
    // Tall viewport so all three cards build without scrolling.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = StreamController<DuplicateScanProgress>();
    final groups = [
      _group('sel-0', copies: 3),
      _group('sel-1', copies: 3),
      _group('sel-2', copies: 3),
    ];
    final repository = _ControlledRepository(controller, groups);
    final viewModel = _viewModel(repository);
    // The ProviderScope owns the injected view model; only close the stream.
    addTearDown(() async {
      if (!controller.isClosed) {
        // NOTE: awaiting close() here deadlocks testWidgets' FakeAsync
        // (close-completion microtask never flushes after the last pump).
        unawaited(controller.close());
      }
    });

    await tester.pumpWidget(_subject(viewModel));
    await tester.pump();
    // Each 3-copy group pre-marks 2 copies: 6 total.
    expect(find.text('Move 6 to Trash'), findsOneWidget);
    expect(find.textContaining('3 groups'), findsOneWidget);

    final results = viewModel.state as DuplicateResults;
    final sig0 = results.groups[0].signature;
    final sig1 = results.groups[1].signature;
    final sig2 = results.groups[2].signature;
    final groupsBefore = results.groups;

    final container = ProviderScope.containerOf(
      tester.element(find.byType(DuplicateManagementScreen)),
    );
    final selectionCounts = <String, int>{sig0: 0, sig1: 0, sig2: 0};
    final groupCounts = <String, int>{sig0: 0, sig1: 0, sig2: 0};
    final subs = <ProviderSubscription>[];
    for (final sig in [sig0, sig1, sig2]) {
      subs.add(
        container.listen<Set<String>>(duplicateGroupSelectionProvider(sig), (
          _,
          _,
        ) {
          selectionCounts[sig] = (selectionCounts[sig] ?? 0) + 1;
        }, fireImmediately: false),
      );
      subs.add(
        container.listen<DuplicateGroup?>(duplicateGroupProvider(sig), (_, _) {
          groupCounts[sig] = (groupCounts[sig] ?? 0) + 1;
        }, fireImmediately: false),
      );
    }
    var footerNotes = 0;
    subs.add(
      container.listen<({int bytes, int count})>(
        duplicateFooterTotalsProvider,
        (_, _) {
          footerNotes++;
        },
        fireImmediately: false,
      ),
    );
    var headerNotes = 0;
    subs.add(
      container
          .listen<({int extraCopies, int groupCount, int reclaimableBytes})>(
            duplicateHeaderSummaryProvider,
            (_, _) {
              headerNotes++;
            },
            fireImmediately: false,
          ),
    );

    // Uncheck one copy in group 0 (real prod path, not canned UI state).
    final removableId = results.groups[0].removable.first.id;
    viewModel.toggleDeletion(sig0, removableId, false);
    await tester.pump();

    // Footer aggregate drops 6 -> 5; header group summary is untouched.
    expect(find.text('Move 5 to Trash'), findsOneWidget);
    expect(find.textContaining('3 groups'), findsOneWidget);
    // Only the edited card shows a reduced badge.
    expect(find.textContaining('1 marked to delete'), findsOneWidget);
    expect(find.textContaining('2 marked to delete'), findsNWidgets(2));

    expect(selectionCounts[sig0], 1);
    expect(selectionCounts[sig1], 0);
    expect(selectionCounts[sig2], 0);
    expect(groupCounts.values.every((c) => c == 0), isTrue);
    expect(footerNotes, 1);
    expect(headerNotes, 0);

    final after = (viewModel.state as DuplicateResults).groups;
    for (var i = 0; i < 3; i++) {
      expect(identical(after[i], groupsBefore[i]), isTrue);
    }
    for (final s in subs) {
      s.close();
    }
  });

  testWidgets(
    'comparison observes keeper changes and closes when its group disappears',
    (tester) async {
      final controller = StreamController<DuplicateScanProgress>();
      final groups = [_group('cmp-0'), _group('cmp-1')];
      final repository = _ControlledRepository(controller, groups);
      final viewModel = _viewModel(repository);
      // The ProviderScope owns the injected view model; only close the stream.
      addTearDown(() async {
        if (!controller.isClosed) {
          // NOTE: awaiting close() here deadlocks testWidgets' FakeAsync.
          unawaited(controller.close());
        }
      });

      await tester.pumpWidget(_subject(viewModel));
      await tester.pump();
      expect(find.textContaining('2 groups'), findsOneWidget);

      // Open the first group via the real results-list tap path.
      await tester.tap(find.byType(DuplicateGroupCard).first);
      await _settle(tester);
      expect(find.byType(DuplicateComparisonScreen), findsOneWidget);
      expect(find.text('Keeper'), findsWidgets);

      final sig0 = (viewModel.state as DuplicateResults).groups[0].signature;
      final sig1 = (viewModel.state as DuplicateResults).groups[1].signature;
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DuplicateComparisonScreen)),
      );
      var otherGroupNotes = 0;
      final sub = container.listen<DuplicateGroup?>(
        duplicateGroupProvider(sig1),
        (_, _) {
          otherGroupNotes++;
        },
        fireImmediately: false,
      );

      // Keeper swap on the open group is observed live (real prod path).
      final open = (viewModel.state as DuplicateResults).groups.firstWhere(
        (g) => g.signature == sig0,
      );
      final newKeeper = open.removable.first.id;
      viewModel.setKeeper(sig0, newKeeper);
      await _settle(tester);
      expect(find.byType(DuplicateComparisonScreen), findsOneWidget);
      final updated = (viewModel.state as DuplicateResults).groups.firstWhere(
        (g) => g.signature == sig0,
      );
      expect(updated.keeperId, newKeeper);
      expect(find.text('Keeper'), findsWidgets);
      expect(otherGroupNotes, 0);

      // Removing the open group pops back to the results list.
      viewModel.applyRemovedSignature(sig0);
      await _settle(tester);
      expect(find.byType(DuplicateComparisonScreen), findsNothing);
      expect(find.textContaining('1 group'), findsOneWidget);
      expect(find.text('Move 1 to Trash'), findsOneWidget);
      sub.close();
    },
  );

  testWidgets('large groups render only the visible thumbnail prefix', (
    tester,
  ) async {
    final controller = StreamController<DuplicateScanProgress>();
    const memberCount = 10000;
    final candidates = <DuplicateCandidate>[
      for (var i = 0; i < memberCount; i++)
        buildCandidate('big-$i', i, width: 100 + (i % 50), height: 100),
    ];
    final bigGroup = DuplicateGroup(
      candidates: candidates,
      keeperId: candidates.first.id,
    );
    final repository = _ControlledRepository(controller, [bigGroup]);
    final viewModel = _viewModel(repository);
    // The ProviderScope owns the injected view model; only close the stream.
    addTearDown(() async {
      if (!controller.isClosed) {
        // NOTE: awaiting close() here deadlocks testWidgets' FakeAsync
        // (close-completion microtask never flushes after the last pump).
        unawaited(controller.close());
      }
    });

    await tester.pumpWidget(_subject(viewModel));
    await tester.pump();

    expect(find.text('10000 similar images'), findsOneWidget);
    // Keeper-first with a 5-thumbnail cap: 10000 - 5 visible.
    expect(find.text('+9995'), findsOneWidget);

    final card = tester.widget<DuplicateGroupCard>(
      find.byType(DuplicateGroupCard),
    );
    expect(card.group.keeperId, candidates.first.id);
    expect(card.group.copyCount, memberCount);

    final thumbs = find.descendant(
      of: find.byType(DuplicateGroupCard),
      matching: find.byType(DuplicateThumbnail),
    );
    expect(thumbs.evaluate().length, lessThanOrEqualTo(5));
    expect(thumbs.evaluate().length, greaterThan(0));

    // Keeper-first ordering holds on the bounded prefix helper too.
    final ordered = card.orderedCandidatesForTest();
    expect(ordered, hasLength(memberCount));
    expect(ordered.first.id, card.group.keeperId);
    expect(
      ordered.where((c) => c.id == card.group.keeperId),
      hasLength(1),
      reason: 'keeper appears exactly once, first',
    );
  });
}
