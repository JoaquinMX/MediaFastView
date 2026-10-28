import 'dart:async';

import '../../domain/entities/media_analysis_preparation.dart';
import '../../domain/entities/media_analysis_request.dart';

/// Serializes native Vision inference and promotes foreground files in queue.
class MediaAnalysisInferenceScheduler {
  MediaAnalysisInferenceScheduler();

  static final MediaAnalysisInferenceScheduler shared =
      MediaAnalysisInferenceScheduler();

  final List<_ScheduledInference<Object?>> _queue =
      <_ScheduledInference<Object?>>[];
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
      _queue.remove(task);
      task.completer.completeError(const MediaAnalysisCancelledException());
      _pump();
    });
    task.removeCancellationListener = removeCancellationListener;
    _queue.add(task as _ScheduledInference<Object?>);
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
      _queue.sort((first, second) {
        final priorityOrder = first.priority().index.compareTo(
          second.priority().index,
        );
        return priorityOrder == 0
            ? first.order.compareTo(second.order)
            : priorityOrder;
      });
      final task = _queue.removeAt(0);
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
