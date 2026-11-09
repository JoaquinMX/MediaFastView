import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
import 'package:media_fast_view/features/duplicates/presentation/view_models/duplicate_scan_view_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_result.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_providers.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';

import '../duplicate_test_helpers.dart';

class _ControlledRepository
    implements DuplicateRepository, IncrementalDuplicateRepository {
  _ControlledRepository(this.controller, this.groups);

  final StreamController<DuplicateScanProgress> controller;
  final List<DuplicateGroup> groups;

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

DuplicateGroup _group(String prefix) {
  return DuplicateGroup(
    candidates: [
      buildCandidate('$prefix-keeper', 0, width: 200, height: 200),
      buildCandidate('$prefix-copy', 1, width: 100, height: 100),
    ],
    keeperId: '$prefix-keeper',
  );
}

Widget _comparisonSubject(DuplicateScanViewModel viewModel, String signature) {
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
    child: MaterialApp(home: DuplicateComparisonScreen(signature: signature)),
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
  testWidgets('comparison shows keeper and per-copy actions', (tester) async {
    final controller = StreamController<DuplicateScanProgress>();
    final group = _group('one');
    final repository = _ControlledRepository(controller, [group]);
    final viewModel = _viewModel(repository);
    // The ProviderScope owns the injected view model; only close the stream.
    addTearDown(() async {
      if (!controller.isClosed) {
        // NOTE: awaiting close() here deadlocks testWidgets' FakeAsync
        // (close-completion microtask never flushes after the last pump).
        unawaited(controller.close());
      }
    });

    await tester.pumpWidget(_comparisonSubject(viewModel, group.signature));
    await tester.pump();

    expect(find.text('2 similar images'), findsOneWidget);
    expect(find.text('Keeper'), findsWidgets);
    expect(find.text('Keep'), findsOneWidget);
    expect(find.byType(Checkbox), findsOneWidget);
    // Zoom affordance keeps the full-resolution file preview path.
    expect(find.textContaining('Reclaims up to'), findsOneWidget);
  });

  testWidgets('comparison updates keeper without touching other groups', (
    tester,
  ) async {
    final controller = StreamController<DuplicateScanProgress>();
    final first = _group('k-0');
    final second = _group('k-1');
    final repository = _ControlledRepository(controller, [first, second]);
    final viewModel = _viewModel(repository);
    // The ProviderScope owns the injected view model; only close the stream.
    addTearDown(() async {
      if (!controller.isClosed) {
        // NOTE: awaiting close() here deadlocks testWidgets' FakeAsync
        // (close-completion microtask never flushes after the last pump).
        unawaited(controller.close());
      }
    });

    await tester.pumpWidget(_comparisonSubject(viewModel, first.signature));
    await tester.pump();
    expect(find.text('Keeper'), findsWidgets);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(DuplicateComparisonScreen)),
    );
    var otherNotes = 0;
    final sub = container.listen<DuplicateGroup?>(
      duplicateGroupProvider(second.signature),
      (_, _) {
        otherNotes++;
      },
      fireImmediately: false,
    );

    viewModel.setKeeper(first.signature, '${'k-0'}-copy');
    await tester.pump();
    expect(find.byType(DuplicateComparisonScreen), findsOneWidget);
    expect(find.text('Keeper'), findsWidgets);
    expect(otherNotes, 0);
    sub.close();
  });
}
