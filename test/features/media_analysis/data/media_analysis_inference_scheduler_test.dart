import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_analysis/data/services/media_analysis_inference_scheduler.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_preparation.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_request.dart';

void main() {
  test('foreground is the minimal priority index (early-stop invariant)', () {
    // The dispatch scan stops at the first foreground task; that early
    // stop is only correct while foreground remains the minimal enum
    // value. Pin the invariant here so reordering the enum fails fast.
    expect(MediaAnalysisPriority.foreground.index, 0);
    expect(MediaAnalysisPriority.values, <MediaAnalysisPriority>[
      MediaAnalysisPriority.foreground,
      MediaAnalysisPriority.background,
    ]);
    expect(
      MediaAnalysisPriority.values.map((priority) => priority.index).toList(),
      <int>[0, 1],
    );
  });

  test('foreground runs before background even when enqueued later', () async {
    final scheduler = MediaAnalysisInferenceScheduler();
    final gate = Completer<void>();
    final order = <String>[];
    final gateFuture = scheduler.run<int>(
      priority: () => MediaAnalysisPriority.background,
      cancellation: _FakeCancellation(),
      action: () async {
        order.add('gate');
        await gate.future;
        return 0;
      },
    );
    final backgroundFuture = scheduler.run<int>(
      priority: () => MediaAnalysisPriority.background,
      cancellation: _FakeCancellation(),
      action: () async {
        order.add('background');
        return 1;
      },
    );
    final foregroundFuture = scheduler.run<int>(
      priority: () => MediaAnalysisPriority.foreground,
      cancellation: _FakeCancellation(),
      action: () async {
        order.add('foreground');
        return 2;
      },
    );
    gate.complete();
    final results = await Future.wait(<Future<int>>[
      gateFuture,
      backgroundFuture,
      foregroundFuture,
    ]);

    expect(order, <String>['gate', 'foreground', 'background']);
    expect(results, <int>[0, 1, 2]);
  });

  test('fifo within equal priorities', () async {
    final scheduler = MediaAnalysisInferenceScheduler();
    final gate = Completer<void>();
    final order = <String>[];
    final gateFuture = scheduler.run<int>(
      priority: () => MediaAnalysisPriority.background,
      cancellation: _FakeCancellation(),
      action: () async {
        await gate.future;
        return -1;
      },
    );
    final futures = <Future<int>>[];
    for (var i = 0; i < 3; i++) {
      futures.add(
        scheduler.run<int>(
          priority: () => MediaAnalysisPriority.background,
          cancellation: _FakeCancellation(),
          action: () async {
            order.add('task-$i');
            return i;
          },
        ),
      );
    }
    gate.complete();
    final results = await Future.wait(<Future<int>>[gateFuture, ...futures]);

    expect(order, <String>['task-0', 'task-1', 'task-2']);
    expect(results.sublist(1), <int>[0, 1, 2]);
  });

  test('priority change while queued affects next dispatch order', () async {
    final scheduler = MediaAnalysisInferenceScheduler();
    final gate = Completer<void>();
    final order = <String>[];
    var promotedPriority = MediaAnalysisPriority.background;
    var promotedEvaluations = 0;
    var otherEvaluations = 0;
    final gateFuture = scheduler.run<int>(
      priority: () => MediaAnalysisPriority.background,
      cancellation: _FakeCancellation(),
      action: () async {
        await gate.future;
        return -1;
      },
    );
    final promotedFuture = scheduler.run<int>(
      priority: () {
        promotedEvaluations++;
        return promotedPriority;
      },
      cancellation: _FakeCancellation(),
      action: () async {
        order.add('promoted');
        return 1;
      },
    );
    final otherFuture = scheduler.run<int>(
      priority: () {
        otherEvaluations++;
        return MediaAnalysisPriority.background;
      },
      cancellation: _FakeCancellation(),
      action: () async {
        order.add('other');
        return 2;
      },
    );
    // Dynamic promotion: shared work gains a foreground subscriber while
    // queued, and the next dispatch must observe the new priority.
    promotedPriority = MediaAnalysisPriority.foreground;
    gate.complete();
    await Future.wait(<Future<int>>[gateFuture, promotedFuture, otherFuture]);

    expect(order, <String>['promoted', 'other']);
    // Single linear dispatch scan: the two queued tasks are evaluated once
    // in the first dispatch and the survivor once in the second.
    expect(promotedEvaluations + otherEvaluations, lessThanOrEqualTo(3));
    expect(promotedEvaluations, greaterThanOrEqualTo(1));
    expect(otherEvaluations, greaterThanOrEqualTo(1));
  });

  test('at most one simultaneous action', () async {
    final scheduler = MediaAnalysisInferenceScheduler();
    var current = 0;
    var peak = 0;
    Future<int> trackedAction(int value) async {
      current++;
      if (current > peak) {
        peak = current;
      }
      await Future<void>.delayed(const Duration(milliseconds: 1));
      current--;
      return value;
    }

    final futures = <Future<int>>[
      for (var i = 0; i < 10; i++)
        scheduler.run<int>(
          priority: () => i.isEven
              ? MediaAnalysisPriority.foreground
              : MediaAnalysisPriority.background,
          cancellation: _FakeCancellation(),
          action: () => trackedAction(i),
        ),
    ];
    final results = await Future.wait(futures);

    expect(peak, 1);
    expect(current, 0);
    expect(results, <int>[for (var i = 0; i < 10; i++) i]);
  });

  test('cancelling a running action does not hijack its result', () async {
    final scheduler = MediaAnalysisInferenceScheduler();
    final gate = Completer<String>();
    var started = false;
    final cancellation = _FakeCancellation();
    final running = scheduler.run<String>(
      priority: () => MediaAnalysisPriority.background,
      cancellation: cancellation,
      action: () {
        started = true;
        return gate.future;
      },
    );
    expect(started, isTrue);
    cancellation.cancel();
    var settled = false;
    unawaited(running.then((_) => settled = true));
    await Future<void>.delayed(Duration.zero);
    // The running action has not settled, so cancellation must leave it
    // alone (running-action path unchanged).
    expect(settled, isFalse);
    gate.complete('done');

    expect(await running, 'done');
  });

  test('pre-cancelled action never executes', () async {
    final scheduler = MediaAnalysisInferenceScheduler();
    final cancellation = _FakeCancellation()..cancel();
    var executed = false;
    final future = scheduler.run<int>(
      priority: () => MediaAnalysisPriority.foreground,
      cancellation: cancellation,
      action: () async {
        executed = true;
        return 1;
      },
    );

    await expectLater(future, throwsA(isA<MediaAnalysisCancelledException>()));
    expect(executed, isFalse);
  });

  test('queued-cancelled action never executes and queue drains', () async {
    final scheduler = MediaAnalysisInferenceScheduler();
    final gate = Completer<void>();
    final gateFuture = scheduler.run<int>(
      priority: () => MediaAnalysisPriority.background,
      cancellation: _FakeCancellation(),
      action: () async {
        await gate.future;
        return 0;
      },
    );
    var victimExecuted = false;
    final victimCancellation = _FakeCancellation();
    final victim = scheduler.run<int>(
      priority: () => MediaAnalysisPriority.foreground,
      cancellation: victimCancellation,
      action: () async {
        victimExecuted = true;
        return 1;
      },
    );
    var laterExecuted = false;
    final later = scheduler.run<int>(
      priority: () => MediaAnalysisPriority.background,
      cancellation: _FakeCancellation(),
      action: () async {
        laterExecuted = true;
        return 2;
      },
    );
    victimCancellation.cancel();
    gate.complete();

    await expectLater(victim, throwsA(isA<MediaAnalysisCancelledException>()));
    expect(victimExecuted, isFalse);
    expect(await later, 2);
    expect(laterExecuted, isTrue);
    expect(await gateFuture, 0);
  });

  test('results propagate to the caller', () async {
    final scheduler = MediaAnalysisInferenceScheduler();
    final result = await scheduler.run<int>(
      priority: () => MediaAnalysisPriority.foreground,
      cancellation: _FakeCancellation(),
      action: () async => 42,
    );

    expect(result, 42);
  });

  test('errors and stacktraces propagate and later tasks continue', () async {
    final scheduler = MediaAnalysisInferenceScheduler();
    final expectedTrace = StackTrace.fromString('expected-trace');
    Object? seenError;
    StackTrace? seenTrace;
    final failing = scheduler.run<int>(
      priority: () => MediaAnalysisPriority.foreground,
      cancellation: _FakeCancellation(),
      action: () =>
          Error.throwWithStackTrace(StateError('boom'), expectedTrace),
    );
    final succeeding = scheduler.run<int>(
      priority: () => MediaAnalysisPriority.foreground,
      cancellation: _FakeCancellation(),
      action: () async => 7,
    );
    try {
      await failing;
    } catch (error, stackTrace) {
      seenError = error;
      seenTrace = stackTrace;
    }

    expect(seenError, isStateError);
    expect(seenTrace.toString(), contains('expected-trace'));
    // A failure must not stall the serialized queue.
    expect(await succeeding, 7);
  });

  test('listeners are removed after completion', () async {
    final scheduler = MediaAnalysisInferenceScheduler();
    final successCancellation = _FakeCancellation();
    final failureCancellation = _FakeCancellation();
    final success = scheduler.run<int>(
      priority: () => MediaAnalysisPriority.foreground,
      cancellation: successCancellation,
      action: () async => 1,
    );
    final failure = scheduler.run<int>(
      priority: () => MediaAnalysisPriority.foreground,
      cancellation: failureCancellation,
      action: () async => throw StateError('boom'),
    );

    expect(await success, 1);
    await expectLater(failure, throwsStateError);
    // Flush the whenComplete listener-removal microtasks.
    await Future<void>.delayed(Duration.zero);
    expect(successCancellation.liveListeners, 0);
    expect(failureCancellation.liveListeners, 0);
  });

  test('finite foreground workload drains then background runs', () async {
    final scheduler = MediaAnalysisInferenceScheduler();
    final gate = Completer<void>();
    final order = <String>[];
    final gateFuture = scheduler.run<int>(
      priority: () => MediaAnalysisPriority.background,
      cancellation: _FakeCancellation(),
      action: () async {
        order.add('gate');
        await gate.future;
        return -1;
      },
    );
    final backgroundFuture = scheduler.run<int>(
      priority: () => MediaAnalysisPriority.background,
      cancellation: _FakeCancellation(),
      action: () async {
        order.add('background');
        return 0;
      },
    );
    final foregroundFutures = <Future<int>>[
      for (var i = 0; i < 3; i++)
        scheduler.run<int>(
          priority: () => MediaAnalysisPriority.foreground,
          cancellation: _FakeCancellation(),
          action: () async {
            order.add('foreground-$i');
            return i + 1;
          },
        ),
    ];
    gate.complete();
    final foregroundResults = await Future.wait(foregroundFutures);

    // Foreground demand is finite, so the queued background task must still
    // run afterwards instead of starving.
    expect(await backgroundFuture, 0);
    expect(foregroundResults, <int>[1, 2, 3]);
    expect(order, <String>[
      'gate',
      'foreground-0',
      'foreground-1',
      'foreground-2',
      'background',
    ]);
    await gateFuture;
  });

  test(
    'all-foreground burst early-stop scan evaluates once per task',
    () async {
      // Exact-count note: this pins the early-stop scan implementation (the
      // first foreground in insertion order wins each dispatch, so each
      // dispatch evaluates exactly one callback). Order + results are
      // asserted here; the scan-cost range is pinned by the parameterized
      // alternating-burst test below.
      const taskCount = 16;
      final scheduler = MediaAnalysisInferenceScheduler();
      final gate = Completer<void>();
      var evaluations = 0;
      final order = <int>[];
      final gateFuture = scheduler.run<int>(
        priority: () => MediaAnalysisPriority.background,
        cancellation: _FakeCancellation(),
        action: () async {
          await gate.future;
          return -1;
        },
      );
      final futures = <Future<int>>[
        for (var i = 0; i < taskCount; i++)
          scheduler.run<int>(
            priority: () {
              evaluations++;
              return MediaAnalysisPriority.foreground;
            },
            cancellation: _FakeCancellation(),
            action: () async {
              order.add(i);
              return i;
            },
          ),
      ];
      gate.complete();
      final results = await Future.wait(<Future<int>>[gateFuture, ...futures]);

      expect(results.first, -1);
      expect(results.sublist(1), <int>[for (var i = 0; i < taskCount; i++) i]);
      expect(order, <int>[for (var i = 0; i < taskCount; i++) i]);
      // Early stop: the first foreground in insertion order wins each
      // dispatch, so each dispatch evaluates exactly one callback.
      expect(evaluations, taskCount);
    },
  );

  test('alternating burst stops at first foreground', () async {
    const shapes = <int, int>{16: 72, 64: 1056, 256: 16512};
    const fullScan = <int, int>{16: 136, 64: 2080, 256: 32896};
    for (final entry in shapes.entries) {
      final taskCount = entry.key;
      final bound = entry.value;
      final scheduler = MediaAnalysisInferenceScheduler();
      final gate = Completer<void>();
      var evaluations = 0;
      final order = <int>[];
      final gateFuture = scheduler.run<int>(
        priority: () => MediaAnalysisPriority.background,
        cancellation: _FakeCancellation(),
        action: () async {
          await gate.future;
          return -1;
        },
      );
      final futures = <Future<int>>[
        for (var i = 0; i < taskCount; i++)
          scheduler.run<int>(
            priority: () {
              evaluations++;
              return i.isEven
                  ? MediaAnalysisPriority.foreground
                  : MediaAnalysisPriority.background;
            },
            cancellation: _FakeCancellation(),
            action: () async {
              await Future<void>.delayed(Duration.zero);
              order.add(i);
              return i;
            },
          ),
      ];
      gate.complete();
      final results = await Future.wait(<Future<int>>[gateFuture, ...futures]);

      expect(results.first, -1);
      for (var i = 0; i < taskCount; i++) {
        expect(results[i + 1], i);
      }
      // Every foreground index dispatches before any background index.
      var lastForegroundPosition = -1;
      var firstBackgroundPosition = order.length;
      for (var position = 0; position < order.length; position++) {
        if (order[position].isEven) {
          lastForegroundPosition = position;
        } else if (firstBackgroundPosition == order.length) {
          firstBackgroundPosition = position;
        }
      }
      expect(lastForegroundPosition, greaterThanOrEqualTo(0));
      expect(firstBackgroundPosition, greaterThanOrEqualTo(0));
      expect(lastForegroundPosition, lessThan(firstBackgroundPosition));
      expect(evaluations, lessThanOrEqualTo(bound));
      expect(evaluations, lessThan(fullScan[taskCount]!));
      expect(evaluations, greaterThanOrEqualTo(taskCount));
    }
  });

  test(
    'later queued foreground wins over earlier background (scan invariant)',
    () async {
      // Exact-count note: `3` pins the early-stop scan implementation (first
      // dispatch visits both tasks, second visits the survivor). Order +
      // results are asserted here; the scan-cost range is pinned by the
      // parameterized alternating-burst test.
      final scheduler = MediaAnalysisInferenceScheduler();
      final gate = Completer<void>();
      final order = <String>[];
      var evaluations = 0;
      final gateFuture = scheduler.run<int>(
        priority: () => MediaAnalysisPriority.background,
        cancellation: _FakeCancellation(),
        action: () async {
          await gate.future;
          return -1;
        },
      );
      final earlyFuture = scheduler.run<int>(
        priority: () {
          evaluations++;
          return MediaAnalysisPriority.background;
        },
        cancellation: _FakeCancellation(),
        action: () async {
          order.add('early-background');
          return 0;
        },
      );
      final lateFuture = scheduler.run<int>(
        priority: () {
          evaluations++;
          return MediaAnalysisPriority.foreground;
        },
        cancellation: _FakeCancellation(),
        action: () async {
          order.add('late-foreground');
          return 1;
        },
      );
      gate.complete();
      final results = await Future.wait(<Future<int>>[
        gateFuture,
        earlyFuture,
        lateFuture,
      ]);

      // The scan must look past the earlier background to find the later
      // foreground: first dispatch visits both, second visits the survivor.
      expect(order, <String>['late-foreground', 'early-background']);
      expect(results, <int>[-1, 0, 1]);
      // Dispatch 1 visits both; dispatch 2 visits the survivor.
      expect(evaluations, 3);
    },
  );

  test(
    'promotion after an earlier dispatch promotes a later queued task (scan invariant)',
    () async {
      // Exact-count note: `4` pins the early-stop scan implementation
      // (dispatch 1 visits one, dispatch 2 visits two, dispatch 3 visits
      // one). Order + results are asserted here; the scan-cost range
      // (full scan without the early stop would cost 3 + 2 + 1 = 6) is
      // pinned by the parameterized alternating-burst test.
      final scheduler = MediaAnalysisInferenceScheduler();
      final gate = Completer<void>();
      final order = <String>[];
      var evaluations = 0;
      var mutablePriority = MediaAnalysisPriority.background;
      final gateFuture = scheduler.run<int>(
        priority: () => MediaAnalysisPriority.background,
        cancellation: _FakeCancellation(),
        action: () async {
          await gate.future;
          return -1;
        },
      );
      final firstFuture = scheduler.run<int>(
        priority: () {
          evaluations++;
          return MediaAnalysisPriority.foreground;
        },
        cancellation: _FakeCancellation(),
        action: () async {
          order.add('first-foreground');
          // Promote the later queued task while this foreground task runs;
          // the next dispatch must reevaluate and observe it.
          mutablePriority = MediaAnalysisPriority.foreground;
          return 0;
        },
      );
      final backgroundFuture = scheduler.run<int>(
        priority: () {
          evaluations++;
          return MediaAnalysisPriority.background;
        },
        cancellation: _FakeCancellation(),
        action: () async {
          order.add('background');
          return 1;
        },
      );
      final mutableFuture = scheduler.run<int>(
        priority: () {
          evaluations++;
          return mutablePriority;
        },
        cancellation: _FakeCancellation(),
        action: () async {
          order.add('promoted');
          return 2;
        },
      );
      gate.complete();
      final results = await Future.wait(<Future<int>>[
        gateFuture,
        firstFuture,
        backgroundFuture,
        mutableFuture,
      ]);

      expect(order, <String>['first-foreground', 'promoted', 'background']);
      expect(results, <int>[-1, 0, 1, 2]);
      // Dispatch 1 visits only the first foreground; dispatch 2 visits the
      // earlier background then stops at the promoted foreground; dispatch 3
      // visits the survivor.
      expect(evaluations, 4);
    },
  );
}

class _FakeCancellation implements MediaAnalysisCancellation {
  bool _isCancelled = false;
  final Set<void Function()> _listeners = <void Function()>{};

  @override
  bool get isCancelled => _isCancelled;

  int get liveListeners => _listeners.length;

  @override
  void Function() addListener(void Function() listener) {
    if (_isCancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  void cancel() {
    if (_isCancelled) {
      return;
    }
    _isCancelled = true;
    final listeners = List<void Function()>.from(_listeners);
    _listeners.clear();
    for (final listener in listeners) {
      listener();
    }
  }
}
