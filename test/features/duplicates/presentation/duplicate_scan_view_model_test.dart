import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_group.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_scan_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_sensitivity.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/keeper_strategy.dart';
import 'package:media_fast_view/features/duplicates/domain/repositories/duplicate_repository.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/dismiss_duplicate_group_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/load_duplicate_groups_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/scan_for_duplicates_use_case.dart';
import 'package:media_fast_view/features/duplicates/presentation/view_models/duplicate_scan_view_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

import '../duplicate_test_helpers.dart';

class _NoopRepository implements DuplicateRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _ControlledScanUseCase extends ScanForDuplicatesUseCase {
  _ControlledScanUseCase(this.streams) : super(_NoopRepository());

  final List<Stream<DuplicateScanProgress>> streams;
  final List<DuplicateScanCancellation?> cancellations =
      <DuplicateScanCancellation?>[];
  var calls = 0;

  @override
  Stream<DuplicateScanProgress> call({
    DuplicateScanCancellation? cancellation,
    Set<MediaType> mediaTypes = const <MediaType>{MediaType.image},
    bool retryFailed = false,
    bool trackVideoPreparation = false,
    bool incremental = false,
  }) {
    cancellations.add(cancellation);
    return streams[calls++];
  }
}

class _ControlledLoadUseCase extends LoadDuplicateGroupsUseCase {
  _ControlledLoadUseCase(this.loader) : super(_NoopRepository());

  final Future<List<DuplicateGroup>> Function() loader;
  var calls = 0;

  @override
  Future<List<DuplicateGroup>> call({
    required DuplicateSensitivity sensitivity,
    required KeeperStrategy keeperStrategy,
  }) {
    calls++;
    return loader();
  }
}

DuplicateGroup _group(String prefix) {
  return DuplicateGroup(
    candidates: [
      buildCandidate('$prefix-keeper', 0),
      buildCandidate('$prefix-copy', 0),
    ],
    keeperId: '$prefix-keeper',
  );
}

void main() {
  test('only a complete error-free scan clears partial provenance', () async {
    final group = _group('complete');
    final scan = _ControlledScanUseCase(<Stream<DuplicateScanProgress>>[
      Stream<DuplicateScanProgress>.value(
        const DuplicateScanProgress(processed: 2, total: 2, isComplete: true),
      ),
      Stream<DuplicateScanProgress>.value(
        const DuplicateScanProgress(
          processed: 2,
          total: 2,
          failed: 1,
          isComplete: true,
        ),
      ),
    ]);
    final viewModel = DuplicateScanViewModel(
      scanUseCase: scan,
      loadUseCase: _ControlledLoadUseCase(() async => <DuplicateGroup>[group]),
      dismissUseCase: DismissDuplicateGroupUseCase(_NoopRepository()),
    );
    addTearDown(viewModel.dispose);
    await Future<void>.delayed(Duration.zero);
    expect((viewModel.state as DuplicateResults).partialResults, isTrue);
    await viewModel.scan();
    expect((viewModel.state as DuplicateResults).partialResults, isFalse);
    await viewModel.setKeeperStrategy(KeeperStrategy.largestFile);
    expect((viewModel.state as DuplicateResults).partialResults, isFalse);
    await viewModel.scan();
    expect((viewModel.state as DuplicateResults).partialResults, isTrue);
  });

  test('shows provisional groups before the scan stream completes', () async {
    final scanController = StreamController<DuplicateScanProgress>();
    final group = _group('live');
    final scanUseCase = _ControlledScanUseCase([scanController.stream]);
    final loadUseCase = _ControlledLoadUseCase(() async => [group]);
    final viewModel = DuplicateScanViewModel(
      scanUseCase: scanUseCase,
      loadUseCase: loadUseCase,
      dismissUseCase: DismissDuplicateGroupUseCase(_NoopRepository()),
    );
    addTearDown(() async {
      viewModel.dispose();
      await scanController.close();
    });

    final scan = viewModel.scan();
    scanController.add(const DuplicateScanProgress(processed: 1, total: 2));
    await Future<void>.delayed(const Duration(milliseconds: 100));

    final state = viewModel.state;
    expect(state, isA<DuplicateScanning>());
    expect(
      (state as DuplicateScanning).groups.single.signature,
      group.signature,
    );

    await scanController.close();
    await scan;
    expect(viewModel.state, isA<DuplicateResults>());
  });

  test(
    'cancelScan cancels the stream token and keeps partial groups',
    () async {
      final controller = StreamController<DuplicateScanProgress>();
      final group = _group('cancelled');
      final scanUseCase = _ControlledScanUseCase([controller.stream]);
      final viewModel = DuplicateScanViewModel(
        scanUseCase: scanUseCase,
        loadUseCase: _ControlledLoadUseCase(() async => [group]),
        dismissUseCase: DismissDuplicateGroupUseCase(_NoopRepository()),
      );
      addTearDown(() async {
        viewModel.dispose();
        await controller.close();
      });

      final scan = viewModel.scan();
      controller.add(const DuplicateScanProgress(processed: 1, total: 2));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      viewModel.cancelScan();

      expect(scanUseCase.cancellations.single?.isCancelled, isTrue);
      controller.add(
        const DuplicateScanProgress(processed: 1, total: 2, isCancelled: true),
      );
      await controller.close();
      await scan;

      expect(viewModel.state, isA<DuplicateResults>());
      expect((viewModel.state as DuplicateResults).partialResults, isTrue);
      expect(
        (viewModel.state as DuplicateResults).groups.single.signature,
        group.signature,
      );
    },
  );

  test('a provisional load failure keeps scanning and cancellable', () async {
    final controller = StreamController<DuplicateScanProgress>();
    final group = _group('warning');
    var loadCalls = 0;
    final loadUseCase = _ControlledLoadUseCase(() {
      loadCalls++;
      return loadCalls == 2
          ? Future<List<DuplicateGroup>>.error(
              StateError('snapshot unavailable'),
            )
          : Future.value([group]);
    });
    final scanUseCase = _ControlledScanUseCase([controller.stream]);
    final viewModel = DuplicateScanViewModel(
      scanUseCase: scanUseCase,
      loadUseCase: loadUseCase,
      dismissUseCase: DismissDuplicateGroupUseCase(_NoopRepository()),
    );
    addTearDown(() async {
      viewModel.dispose();
      await controller.close();
    });

    await Future<void>.delayed(Duration.zero);
    final scan = viewModel.scan();
    controller.add(const DuplicateScanProgress(processed: 1, total: 2));
    await Future<void>.delayed(const Duration(milliseconds: 100));

    final scanning = viewModel.state as DuplicateScanning;
    expect(scanning.groups.single.signature, group.signature);
    expect(scanning.snapshotWarning, isNotNull);
    expect(loadCalls, greaterThanOrEqualTo(2));

    viewModel.cancelScan();
    expect(scanUseCase.cancellations.single?.isCancelled, isTrue);
    controller.add(
      const DuplicateScanProgress(processed: 1, total: 2, isCancelled: true),
    );
    await controller.close();
    await scan;
    expect(viewModel.state, isA<DuplicateResults>());
  });

  test(
    'constructor load cannot overwrite a scan that starts immediately',
    () async {
      final initialLoad = Completer<List<DuplicateGroup>>();
      final controller = StreamController<DuplicateScanProgress>();
      final group = _group('scan-wins');
      var loadCalls = 0;
      final loadUseCase = _ControlledLoadUseCase(() {
        loadCalls++;
        return loadCalls == 1 ? initialLoad.future : Future.value([group]);
      });
      final viewModel = DuplicateScanViewModel(
        scanUseCase: _ControlledScanUseCase([controller.stream]),
        loadUseCase: loadUseCase,
        dismissUseCase: DismissDuplicateGroupUseCase(_NoopRepository()),
      );
      addTearDown(() async {
        viewModel.dispose();
        await controller.close();
      });

      final scan = viewModel.scan();
      await controller.close();
      await scan;
      initialLoad.complete(const []);
      await Future<void>.delayed(Duration.zero);

      expect(viewModel.state, isA<DuplicateResults>());
      expect(
        (viewModel.state as DuplicateResults).groups.single.signature,
        group.signature,
      );
    },
  );

  test('keeps scanning state between provisional and final loads', () async {
    final controller = StreamController<DuplicateScanProgress>();
    final provisionalLoad = Completer<List<DuplicateGroup>>();
    final finalLoad = Completer<List<DuplicateGroup>>();
    final group = _group('final');
    var loadCalls = 0;
    final loadUseCase = _ControlledLoadUseCase(() {
      loadCalls++;
      return switch (loadCalls) {
        1 => Future.value(const <DuplicateGroup>[]),
        2 => provisionalLoad.future,
        _ => finalLoad.future,
      };
    });
    final viewModel = DuplicateScanViewModel(
      scanUseCase: _ControlledScanUseCase([controller.stream]),
      loadUseCase: loadUseCase,
      dismissUseCase: DismissDuplicateGroupUseCase(_NoopRepository()),
    );
    addTearDown(() async {
      viewModel.dispose();
      await controller.close();
    });

    final scan = viewModel.scan();
    controller.add(const DuplicateScanProgress(processed: 1, total: 2));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    controller.close();
    provisionalLoad.complete([group]);
    await Future<void>.delayed(Duration.zero);

    expect(viewModel.state, isA<DuplicateScanning>());
    final finalizingState = viewModel.state as DuplicateScanning;
    expect(finalizingState.groups.single.signature, group.signature);
    expect(loadCalls, greaterThanOrEqualTo(3));

    finalLoad.complete([group]);
    await scan;
    expect(viewModel.state, isA<DuplicateResults>());
  });

  test('a restarted scan cannot be overwritten by an older snapshot', () async {
    final firstController = StreamController<DuplicateScanProgress>();
    final secondController = StreamController<DuplicateScanProgress>();
    final firstLoad = Completer<List<DuplicateGroup>>();
    final groups = <List<DuplicateGroup>>[
      [_group('old')],
      [_group('new')],
    ];
    final scanUseCase = _ControlledScanUseCase([
      firstController.stream,
      secondController.stream,
    ]);
    var loadCalls = 0;
    final loadUseCase = _ControlledLoadUseCase(() {
      loadCalls++;
      if (loadCalls == 2) {
        return firstLoad.future;
      }
      return Future.value(groups.last);
    });
    final viewModel = DuplicateScanViewModel(
      scanUseCase: scanUseCase,
      loadUseCase: loadUseCase,
      dismissUseCase: DismissDuplicateGroupUseCase(_NoopRepository()),
    );
    addTearDown(() async {
      viewModel.dispose();
      await firstController.close();
      await secondController.close();
    });

    final firstScan = viewModel.scan();
    firstController.add(const DuplicateScanProgress(processed: 1, total: 2));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final secondScan = viewModel.scan();
    secondController.close();
    await secondScan;
    firstLoad.complete(groups.first);
    await firstController.close();
    await firstScan;

    final state = viewModel.state as DuplicateResults;
    expect(state.groups.single.signature, groups.last.single.signature);
  });

  test('a previous final load cannot overwrite a restarted scan', () async {
    final firstController = StreamController<DuplicateScanProgress>();
    final secondController = StreamController<DuplicateScanProgress>();
    final oldFinalLoad = Completer<List<DuplicateGroup>>();
    final oldGroup = _group('old-final');
    final newGroup = _group('new-final');
    var loadCalls = 0;
    final loadUseCase = _ControlledLoadUseCase(() {
      loadCalls++;
      return switch (loadCalls) {
        1 => Future.value(const <DuplicateGroup>[]),
        2 => oldFinalLoad.future,
        _ => Future.value([newGroup]),
      };
    });
    final viewModel = DuplicateScanViewModel(
      scanUseCase: _ControlledScanUseCase([
        firstController.stream,
        secondController.stream,
      ]),
      loadUseCase: loadUseCase,
      dismissUseCase: DismissDuplicateGroupUseCase(_NoopRepository()),
    );
    addTearDown(() async {
      viewModel.dispose();
      await firstController.close();
      await secondController.close();
    });

    final firstScan = viewModel.scan();
    await firstController.close();
    await Future<void>.delayed(Duration.zero);
    expect(loadCalls, greaterThanOrEqualTo(2));

    final secondScan = viewModel.scan();
    await secondController.close();
    await secondScan;
    expect(
      (viewModel.state as DuplicateResults).groups.single.signature,
      newGroup.signature,
    );

    oldFinalLoad.complete([oldGroup]);
    await firstScan;
    expect(
      (viewModel.state as DuplicateResults).groups.single.signature,
      newGroup.signature,
    );
  });

  test('disposing during a scan ignores later stream events', () async {
    final controller = StreamController<DuplicateScanProgress>();
    final scanUseCase = _ControlledScanUseCase([controller.stream]);
    final viewModel = DuplicateScanViewModel(
      scanUseCase: scanUseCase,
      loadUseCase: _ControlledLoadUseCase(() async => const []),
      dismissUseCase: DismissDuplicateGroupUseCase(_NoopRepository()),
    );

    final scan = viewModel.scan();
    viewModel.dispose();
    controller.add(const DuplicateScanProgress(processed: 1, total: 1));
    await controller.close();
    await scan;
  });
}
