import 'dart:async';
import 'dart:collection';

import '../../domain/entities/media_analysis_preparation.dart';
import '../../domain/entities/media_analysis_request.dart';

/// Serializes native Vision inference and promotes foreground files in queue.
class MediaAnalysisInferenceScheduler {
  MediaAnalysisInferenceScheduler();

  static final MediaAnalysisInferenceScheduler shared =
      MediaAnalysisInferenceScheduler();

  /// Insertion-ordered queue keyed by [order]. [LinkedHashMap.remove] is
  /// expected-O(1), so both cancellation removal and winner removal avoid
  /// linear scans.
  final LinkedHashMap<int, _ScheduledInference<Object?>> _queue =
      LinkedHashMap<int, _ScheduledInference<Object?>>();
  bool _isRunning = false;
  int _nextOrder = 0;

  Future<T> run<T>({
    required MediaAnalysisPriority Function() priority,
    required MediaAnalysisCancellation cancellation,
    required Future<T> Function() action,
  }) {
    final task = _ScheduledInference<T>(
      order: _nextOrder++,
      priority: priority,
      cancellation: cancellation,
      action: action,
    );
    final removeCancellationListener = cancellation.addListener(() {
      if (task.isRunning || task.completer.isCompleted) {
        return;
      }
      // Expected-O(1) removal via entry handle; no linear scan.
      _queue.remove(task.order);
      task.completer.completeError(const MediaAnalysisCancelledException());
      _pump();
    });
    task.removeCancellationListener = removeCancellationListener;
    _queue[task.order] = task as _ScheduledInference<Object?>;
    _pump();
    return task.completer.future.whenComplete(() {
      task.removeCancellationListener?.call();
    });
  }

  void _pump() {
    if (_isRunning) {
      return;
    }
    while (_queue.isNotEmpty) {
      // Scan in insertion order and stop at the first foreground task: no
      // later task can outrank it (foreground index 0 is minimal) or win
      // its FIFO tie (later insertion order loses). Each visited callback
      // is reevaluated on every dispatch so queued work promotes
      // dynamically. Foreground (index 0) beats background (index 1); ties
      // keep insertion order.
      _ScheduledInference<Object?>? best;
      int bestPriorityIndex = MediaAnalysisPriority.values.length;
      for (final task in _queue.values) {
        final priorityIndex = task.priority().index;
        if (best == null ||
            priorityIndex < bestPriorityIndex ||
            (priorityIndex == bestPriorityIndex && task.order < best.order)) {
          best = task;
          bestPriorityIndex = priorityIndex;
          if (bestPriorityIndex == MediaAnalysisPriority.foreground.index) {
            break;
          }
        }
      }
      // Expected-O(1) winner removal via key handle.
      _queue.remove(best!.order);
      final task = best;
      if (task.cancellation.isCancelled) {
        if (!task.completer.isCompleted) {
          task.completer.completeError(const MediaAnalysisCancelledException());
        }
        continue;
      }
      task.isRunning = true;
      _isRunning = true;
      unawaited(_runTask(task));
      return;
    }
  }

  Future<void> _runTask(_ScheduledInference<Object?> task) async {
    try {
      final result = await task.action();
      if (!task.completer.isCompleted) {
        task.completer.complete(result);
      }
    } catch (error, stackTrace) {
      if (!task.completer.isCompleted) {
        task.completer.completeError(error, stackTrace);
      }
    } finally {
      task.removeCancellationListener?.call();
      _isRunning = false;
      _pump();
    }
  }
}

class _ScheduledInference<T> {
  _ScheduledInference({
    required this.order,
    required this.priority,
    required this.cancellation,
    required this.action,
  });

  final int order;
  final MediaAnalysisPriority Function() priority;
  final MediaAnalysisCancellation cancellation;
  final Future<T> Function() action;
  final Completer<T> completer = Completer<T>();
  void Function()? removeCancellationListener;
  bool isRunning = false;
}
