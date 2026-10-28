import 'dart:async';

import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';

/// Whether recovery settled before the active profile may analyze its library.
final class CollectionLifecycleState {
  const CollectionLifecycleState({
    this.profileId,
    this.ready = false,
    this.issues = const <String>[],
    this.error,
  });

  final String? profileId;
  final bool ready;
  final List<String> issues;
  final Object? error;
}

/// Keeps opt-in work alive across routes and gates it behind move recovery.
///
/// Construction never starts work. [activate] is called by the app lifecycle,
/// not by a collection route, and restores only explicitly enabled profiles.
final class CollectionAnalysisLifecycle {
  CollectionAnalysisLifecycle({
    required CollectionAnalysisCoordinator coordinator,
    required Future<List<String>> Function(String profileId) recoverMoves,
    required Future<void> Function(Set<String> profileIds) refreshVisibility,
    required Future<List<Stream<void>>> Function() catalogStreams,
    required Stream<Set<String>> scopeChanges,
    Future<void> Function(String profileId)? resumeSubjectCandidateBootstraps,
  }) : _coordinator = coordinator,
       _recoverMoves = recoverMoves,
       _refreshVisibility = refreshVisibility,
       _catalogStreams = catalogStreams,
       _scopeChanges = scopeChanges,
       _resumeSubjectCandidateBootstraps = resumeSubjectCandidateBootstraps;

  final CollectionAnalysisCoordinator _coordinator;
  final Future<List<String>> Function(String profileId) _recoverMoves;
  final Future<void> Function(Set<String> profileIds) _refreshVisibility;
  final Future<List<Stream<void>>> Function() _catalogStreams;
  final Stream<Set<String>> _scopeChanges;
  final Future<void> Function(String profileId)?
  _resumeSubjectCandidateBootstraps;
  final StreamController<CollectionLifecycleState> _states =
      StreamController<CollectionLifecycleState>.broadcast();
  final List<StreamSubscription<Object?>> _subscriptions =
      <StreamSubscription<Object?>>[];
  CollectionLifecycleState _state = const CollectionLifecycleState();
  Future<void>? _listening;
  Future<void> _activationTail = Future<void>.value();
  Future<void> _mutationTail = Future<void>.value();
  int _generation = 0;
  bool _disposed = false;

  Stream<CollectionLifecycleState> watchState() =>
      Stream<CollectionLifecycleState>.multi((controller) {
        controller.add(_state);
        final subscription = _states.stream.listen(
          controller.add,
          onError: controller.addError,
          onDone: controller.close,
        );
        controller.onCancel = subscription.cancel;
      });

  Future<void> activate(String profileId) {
    if (_disposed) {
      return Future<void>.value();
    }
    final generation = ++_generation;
    _publish(CollectionLifecycleState(profileId: profileId));
    // Cancellation is requested immediately, before waiting for older recovery.
    final cancellation = _coordinator.switchProfile(null);
    _activationTail = _activationTail.then((_) async {
      try {
        await cancellation;
        await (_listening ??= _listen());
        if (!_isCurrent(profileId, generation)) {
          return;
        }
        final issues = await _recoverMoves(profileId);
        if (!_isCurrent(profileId, generation)) {
          return;
        }
        if (issues.isNotEmpty) {
          _publish(
            CollectionLifecycleState(
              profileId: profileId,
              issues: List<String>.unmodifiable(issues),
            ),
          );
          return;
        }
        await _coordinator.switchProfile(profileId);
        if (!_isCurrent(profileId, generation)) {
          return;
        }
        await _coordinator.restorePersistedJobs(profileId: profileId);
        if (!_isCurrent(profileId, generation)) {
          return;
        }
        try {
          await _resumeSubjectCandidateBootstraps?.call(profileId);
        } catch (_) {
          // Subject-candidate seeding is recoverable derived work and must not
          // prevent the profile from becoming available for ordinary review.
        }
        if (!_isCurrent(profileId, generation)) {
          return;
        }
        _publish(CollectionLifecycleState(profileId: profileId, ready: true));
        // This is only a reconciliation hint for a durable opt-in. A new
        // installation/profile does not acquire an opt-in merely by launching.
        await _scheduleFollowUp(profileId, generation);
      } catch (error) {
        if (_isCurrent(profileId, generation)) {
          _publish(
            CollectionLifecycleState(profileId: profileId, error: error),
          );
        }
      }
    });
    return _activationTail;
  }

  Future<void> _listen() async {
    for (final stream in await _catalogStreams()) {
      if (_disposed) {
        return;
      }
      _subscriptions.add(stream.listen((_) => _queueMutation()));
    }
    if (!_disposed) {
      _subscriptions.add(_scopeChanges.listen(_queueMutation));
    }
  }

  void _queueMutation([Set<String>? affectedProfiles]) {
    final profileId = _state.profileId;
    final generation = _generation;
    _mutationTail = _mutationTail.then((_) async {
      try {
        if (_disposed) {
          return;
        }
        if (affectedProfiles != null) {
          await _refreshVisibility(affectedProfiles);
        }
        if (profileId != null &&
            _state.ready &&
            _isCurrent(profileId, generation)) {
          await _scheduleFollowUp(profileId, generation);
        }
      } catch (error) {
        if (profileId != null && _isCurrent(profileId, generation)) {
          _publish(
            CollectionLifecycleState(profileId: profileId, error: error),
          );
        }
      }
    });
  }

  Future<void> _scheduleFollowUp(String profileId, int generation) async {
    final selection = await _coordinator.getSelection(profileId: profileId);
    if (selection != null &&
        selection.hasEnabledCapability &&
        _state.ready &&
        _isCurrent(profileId, generation)) {
      await _coordinator.notifyCatalogChanged(
        profileId: profileId,
        selection: selection,
      );
    }
  }

  bool _isCurrent(String profileId, int generation) =>
      !_disposed && _generation == generation && _state.profileId == profileId;

  void _publish(CollectionLifecycleState state) {
    if (!_disposed) {
      _state = state;
      _states.add(state);
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    ++_generation;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _states.close();
  }
}
