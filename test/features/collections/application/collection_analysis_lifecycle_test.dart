import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/application/collection_analysis_lifecycle.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';

void main() {
  test(
    'launch without opt-in restores only; navigation has no effect',
    () async {
      final coordinator = _Coordinator();
      final media = StreamController<void>.broadcast();
      final scope = StreamController<Set<String>>.broadcast();
      final lifecycle = _lifecycle(coordinator, media, scope);
      addTearDown(lifecycle.dispose);
      addTearDown(media.close);
      addTearDown(scope.close);
      await lifecycle.activate('a');
      media.add(null);
      await _flush();
      expect(coordinator.restored, <String>['a']);
      expect(coordinator.followUps, isEmpty);
      expect(coordinator.started, isEmpty);
    },
  );

  test(
    'opted-in mutations follow recovery and recheck active profile',
    () async {
      final coordinator = _Coordinator()
        ..selections['a'] = const CollectionAnalysisSelection(
          subjectsEnabled: true,
        )
        ..selections['b'] = const CollectionAnalysisSelection(
          peopleEnabled: true,
        );
      final media = StreamController<void>.broadcast();
      final scope = StreamController<Set<String>>.broadcast();
      final visibility = <Set<String>>[];
      final recovered = <String>[];
      final lifecycle = _lifecycle(
        coordinator,
        media,
        scope,
        recovery: (profile) async {
          recovered.add(profile);
          return <String>[];
        },
        refresh: (profiles) async => visibility.add(profiles),
      );
      addTearDown(lifecycle.dispose);
      addTearDown(media.close);
      addTearDown(scope.close);
      await lifecycle.activate('a');
      scope.add(<String>{'a', 'b'});
      await _flush();
      expect(visibility.single, <String>{'a', 'b'});
      expect(coordinator.followUps, <String>['a', 'a']);
      await lifecycle.activate('b');
      media.add(null);
      await _flush();
      expect(recovered, <String>['a', 'b']);
      expect(coordinator.followUps.skip(2), <String>['b', 'b']);
    },
  );

  test(
    'resumes subject bootstrap after move recovery and job restore',
    () async {
      final coordinator = _Coordinator();
      final media = StreamController<void>.broadcast();
      final scope = StreamController<Set<String>>.broadcast();
      final events = <String>[];
      final lifecycle = _lifecycle(
        coordinator,
        media,
        scope,
        recovery: (_) async {
          events.add('moves');
          return <String>[];
        },
        resumeSubjectCandidateBootstraps: (profileId) async {
          expect(profileId, 'a');
          expect(coordinator.restored, <String>['a']);
          events.add('subject-candidates');
        },
      );
      addTearDown(lifecycle.dispose);
      addTearDown(media.close);
      addTearDown(scope.close);

      await lifecycle.activate('a');

      expect(events, <String>['moves', 'subject-candidates']);
      expect((await lifecycle.watchState().first).ready, isTrue);
    },
  );

  test('unresolved move prevents analysis and publishes an issue', () async {
    final coordinator = _Coordinator()
      ..selections['a'] = const CollectionAnalysisSelection(
        subjectsEnabled: true,
      );
    final media = StreamController<void>.broadcast();
    final scope = StreamController<Set<String>>.broadcast();
    final lifecycle = _lifecycle(
      coordinator,
      media,
      scope,
      recovery: (_) async => <String>['Unverified directory move'],
    );
    addTearDown(lifecycle.dispose);
    addTearDown(media.close);
    addTearDown(scope.close);
    await lifecycle.activate('a');
    final state = await lifecycle.watchState().first;
    expect(state.ready, isFalse);
    expect(state.issues.single, contains('Unverified'));
    expect(coordinator.restored, isEmpty);
    expect(coordinator.followUps, isEmpty);
  });

  test(
    'late recovery cannot restore a profile after rapid switching',
    () async {
      final coordinator = _Coordinator();
      final media = StreamController<void>.broadcast();
      final scope = StreamController<Set<String>>.broadcast();
      final firstRecovery = Completer<List<String>>();
      final enteredRecovery = Completer<void>();
      final lifecycle = _lifecycle(
        coordinator,
        media,
        scope,
        recovery: (profile) async {
          if (profile == 'a') {
            enteredRecovery.complete();
            return firstRecovery.future;
          }
          return <String>[];
        },
      );
      addTearDown(lifecycle.dispose);
      addTearDown(media.close);
      addTearDown(scope.close);
      final first = lifecycle.activate('a');
      await enteredRecovery.future;
      final second = lifecycle.activate('b');
      firstRecovery.complete(<String>[]);
      await Future.wait<void>(<Future<void>>[first, second]);
      expect(coordinator.restored, <String>['b']);
      expect((await lifecycle.watchState().first).profileId, 'b');
    },
  );
}

CollectionAnalysisLifecycle _lifecycle(
  _Coordinator coordinator,
  StreamController<void> media,
  StreamController<Set<String>> scope, {
  Future<List<String>> Function(String)? recovery,
  Future<void> Function(Set<String>)? refresh,
  Future<void> Function(String profileId)? resumeSubjectCandidateBootstraps,
}) => CollectionAnalysisLifecycle(
  coordinator: coordinator,
  recoverMoves: recovery ?? (_) async => <String>[],
  refreshVisibility: refresh ?? (_) async {},
  catalogStreams: () async => <Stream<void>>[media.stream],
  scopeChanges: scope.stream,
  resumeSubjectCandidateBootstraps: resumeSubjectCandidateBootstraps,
);

Future<void> _flush() async {
  for (var turn = 0; turn < 4; turn++) {
    await Future<void>.delayed(Duration.zero);
  }
}

final class _Coordinator extends Fake implements CollectionAnalysisCoordinator {
  final Map<String, CollectionAnalysisSelection> selections =
      <String, CollectionAnalysisSelection>{};
  final List<String> restored = <String>[];
  final List<String> followUps = <String>[];
  final List<String> started = <String>[];

  @override
  Future<void> switchProfile(String? profileId) async {}

  @override
  Future<void> restorePersistedJobs({required String profileId}) async {
    restored.add(profileId);
  }

  @override
  Future<CollectionAnalysisSelection?> getSelection({
    required String profileId,
  }) async => selections[profileId];

  @override
  Future<void> notifyCatalogChanged({
    required String profileId,
    required CollectionAnalysisSelection selection,
  }) async {
    followUps.add(profileId);
  }

  @override
  Future<List<String>> start({
    required String profileId,
    required CollectionAnalysisSelection selection,
  }) async {
    started.add(profileId);
    return <String>[];
  }
}
