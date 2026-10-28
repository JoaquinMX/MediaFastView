import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_group.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_candidate.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_scan_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_sensitivity.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/keeper_strategy.dart';
import 'package:media_fast_view/features/duplicates/domain/repositories/duplicate_repository.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/dismiss_duplicate_group_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/load_duplicate_groups_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/scan_for_duplicates_use_case.dart';
import 'package:media_fast_view/features/duplicates/presentation/screens/duplicate_management_screen.dart';
import 'package:media_fast_view/features/duplicates/presentation/view_models/duplicate_scan_view_model.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_result.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_providers.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

import '../duplicate_test_helpers.dart';

class _ControlledRepository
    implements DuplicateRepository, IncrementalDuplicateRepository {
  _ControlledRepository(
    this.controller,
    this.groups, {
    this.failSecondLoad = false,
  });

  final StreamController<DuplicateScanProgress> controller;
  final List<DuplicateGroup> groups;
  final bool failSecondLoad;
  DuplicateScanCancellation? cancellation;
  var loadCalls = 0;

  @override
  Stream<DuplicateScanProgress> hashLibraryIncremental({
    DuplicateScanCancellation? cancellation,
    Set<MediaType> mediaTypes = const <MediaType>{MediaType.image},
    bool retryFailed = false,
    bool trackVideoPreparation = false,
  }) {
    this.cancellation = cancellation;
    return controller.stream;
  }

  @override
  Future<List<DuplicateGroup>> loadGroups({
    required DuplicateSensitivity sensitivity,
    required KeeperStrategy keeperStrategy,
  }) async {
    loadCalls++;
    if (failSecondLoad && loadCalls == 2) {
      throw StateError('snapshot unavailable');
    }
    return groups;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

DuplicateGroup _groupWithCopies(int count, {String prefix = 'screen'}) {
  final candidates = <DuplicateCandidate>[
    for (var index = 0; index < count; index++)
      buildCandidate('$prefix-$index', 0, width: 1000 + index),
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

void main() {
  testWidgets('shows live groups and keeps them after cancelling the scan', (
    tester,
  ) async {
    final controller = StreamController<DuplicateScanProgress>();
    final group = _groupWithCopies(6);
    final repository = _ControlledRepository(controller, [group]);
    final viewModel = _viewModel(repository);

    await tester.pumpWidget(_subject(viewModel));
    await tester.pump();
    final scan = viewModel.scan();
    controller.add(const DuplicateScanProgress(processed: 1, total: 3));
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.text('Finding duplicate groups'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('6 similar images · updating'), findsOneWidget);
    expect(find.text('Match sensitivity'), findsNothing);
    expect(find.byTooltip('Which copy to keep'), findsNothing);
    expect(find.textContaining('Move '), findsNothing);

    await tester.tap(find.text('Cancel'));
    expect(repository.cancellation?.isCancelled, isTrue);
    controller.add(
      const DuplicateScanProgress(processed: 1, total: 3, isCancelled: true),
    );
    await controller.close();
    await scan;
    await tester.pump();

    expect(find.text('6 similar images'), findsOneWidget);
    expect(find.text('Match sensitivity'), findsOneWidget);
    expect(find.byTooltip('Which copy to keep'), findsOneWidget);
    expect(find.text('Move 5 to Trash'), findsOneWidget);
    await tester.tap(find.byTooltip('Save to collection'));
    await tester.pumpAndSettle();
    expect(find.text('Save displayed results (6 files)'), findsOneWidget);
    expect(find.text('Save marked copies (5 files)'), findsOneWidget);
  });

  testWidgets('snapshot warning keeps Cancel available during a scan', (
    tester,
  ) async {
    final controller = StreamController<DuplicateScanProgress>();
    final repository = _ControlledRepository(controller, [
      _groupWithCopies(3),
    ], failSecondLoad: true);
    final viewModel = _viewModel(repository);

    await tester.pumpWidget(_subject(viewModel));
    await tester.pump();
    final scan = viewModel.scan();
    controller.add(const DuplicateScanProgress(processed: 1, total: 3));
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.textContaining('Refreshing groups'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    expect(repository.cancellation?.isCancelled, isTrue);
    controller.add(
      const DuplicateScanProgress(processed: 1, total: 3, isCancelled: true),
    );
    await controller.close();
    await scan;
    await tester.pump();

    expect(find.text('3 similar images'), findsOneWidget);
  });

  testWidgets('renders four-copy results without overflow at 320px', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = StreamController<DuplicateScanProgress>();
    final repository = _ControlledRepository(controller, [_groupWithCopies(4)]);
    final viewModel = _viewModel(repository);

    await tester.pumpWidget(_subject(viewModel));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('4 similar images'), findsOneWidget);
    expect(find.text('Match sensitivity'), findsOneWidget);
    expect(find.byTooltip('Which copy to keep'), findsOneWidget);
    expect(find.text('Move 3 to Trash'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders six-copy results without overflow at 320px', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = StreamController<DuplicateScanProgress>();
    final repository = _ControlledRepository(controller, [_groupWithCopies(6)]);
    final viewModel = _viewModel(repository);

    await tester.pumpWidget(_subject(viewModel));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('6 similar images'), findsOneWidget);
    expect(find.text('Match sensitivity'), findsOneWidget);
    expect(find.byTooltip('Which copy to keep'), findsOneWidget);
    expect(find.text('Move 5 to Trash'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps the bulk delete footer visible with many groups', (
    tester,
  ) async {
    final controller = StreamController<DuplicateScanProgress>();
    final groups = [
      for (var index = 0; index < 20; index++)
        _groupWithCopies(2, prefix: 'many-$index'),
    ];
    final repository = _ControlledRepository(controller, groups);
    final viewModel = _viewModel(repository);

    await tester.pumpWidget(_subject(viewModel));
    await tester.pump();

    expect(find.text('Move 20 to Trash'), findsOneWidget);
    expect(find.byType(CustomScrollView), findsOneWidget);
  });
}
