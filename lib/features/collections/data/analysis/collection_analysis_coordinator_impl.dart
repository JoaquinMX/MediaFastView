import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_cleanup_repository.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_issue.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_issue_repository.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_preferences_repository.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_scope_remapper.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_grouping_service.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_suggestion_engine.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/people/people_analysis_bridge.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_preparation.dart'
    show
        MediaAnalysisPreparation,
        MediaAnalysisCancelledException,
        MediaAnalysisFileUnavailableException,
        MediaAnalysisNativeFailure,
        MediaAnalysisProjectionPersistenceException,
        MediaAnalysisSuppressedFailureException;
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_request.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_repository.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_mode.dart';

/// App-scoped serial coordinator for explicitly enabled collection analysis.
final class CollectionAnalysisCoordinatorImpl
    implements CollectionAnalysisCoordinator {
  CollectionAnalysisCoordinatorImpl({
    required CollectionAnalysisRepository analysisRepository,
    required CollectionsRepository collectionsRepository,
    required LibraryMediaCatalog catalog,
    required MediaAnalysisRepository mediaAnalysis,
    required SubjectSuggestionEngine subjectEngine,
    required CollectionAnalysisIssueRepository issues,
    required CollectionAnalysisPreferencesRepository preferences,
    required CollectionAnalysisScopeRemapper scopeRemapper,
    required CollectionAnalysisCleanupRepository cleanup,
    required PeopleGroupingService peopleGrouping,
    Uuid uuid = const Uuid(),
    DateTime Function()? clock,
    Duration catalogChangeDebounce = const Duration(milliseconds: 250),
    Future<void> Function(String profileId)? clearSharedVisionCache,
    Future<String?> Function()? subjectCapabilityFailure,
  }) : _analysisRepository = analysisRepository,
       _collectionsRepository = collectionsRepository,
       _catalog = catalog,
       _mediaAnalysis = mediaAnalysis,
       _subjectEngine = subjectEngine,
       _issues = issues,
       _preferences = preferences,
       _scopeRemapper = scopeRemapper,
       _cleanup = cleanup,
       _peopleGrouping = peopleGrouping,
       _uuid = uuid,
       _clock = clock ?? DateTime.now,
       _catalogChangeDebounce = catalogChangeDebounce,
       _clearSharedVisionCache = clearSharedVisionCache,
       _subjectCapabilityFailure = subjectCapabilityFailure;

  static const int _catalogPageSize = 256;
  static const int _subjectProjectionPageSize = 256;

  final CollectionAnalysisRepository _analysisRepository;
  final CollectionsRepository _collectionsRepository;
  final LibraryMediaCatalog _catalog;
  final MediaAnalysisRepository _mediaAnalysis;
  final SubjectSuggestionEngine _subjectEngine;
  final CollectionAnalysisIssueRepository _issues;
  final CollectionAnalysisPreferencesRepository _preferences;
  final CollectionAnalysisScopeRemapper _scopeRemapper;
  final CollectionAnalysisCleanupRepository _cleanup;
  final PeopleGroupingService _peopleGrouping;
  final Uuid _uuid;
  final DateTime Function() _clock;
  final Duration _catalogChangeDebounce;
  final Future<void> Function(String profileId)? _clearSharedVisionCache;
  final Future<String?> Function()? _subjectCapabilityFailure;
  final Map<String, CollectionAnalysisJob> _jobs = {};
  final Map<String, CollectionAnalysisJob> _reportedJobs =
      <String, CollectionAnalysisJob>{};
  final Map<String, Future<void>> _pendingJobWrites = <String, Future<void>>{};
  final Map<String, int> _jobWriteVersions = <String, int>{};
  final Map<String, CollectionAnalysisSelection> _selections = {};
  final Map<String, StreamController<CollectionAnalysisProgress>> _progress =
      {};
  final Map<String, _CoordinatorCancellation> _cancellations = {};
  final Map<String, _JobRuntimeProgress> _runtimeProgress = {};
  final Map<String, Completer<void>> _settledJobs = {};
  final Map<String, Timer> _catalogChangeTimers = {};
  final List<String> _queue = <String>[];
  final Set<String> _cancelledProfiles = <String>{};
  Future<void> _reservationTail = Future<void>.value();
  String? _activeProfileId;
  String? _runningJobId;
  int _directoryScopeRevision = 0;
  bool _workerRunning = false;
  bool _disposed = false;

  @override
  Stream<CollectionAnalysisProgress> watchProgress(String profileId) {
    final updates = _progressController(profileId).stream;
    return Stream<CollectionAnalysisProgress>.multi((controller) {
      controller.add(_snapshot(profileId));
      final subscription = updates.listen(
        controller.add,
        onError: controller.addError,
        onDone: controller.close,
      );
      controller.onCancel = subscription.cancel;
    });
  }

  @override
  Future<List<String>> start({
    required String profileId,
    required CollectionAnalysisSelection selection,
  }) => _withReservation(() async {
    _ensureNotDisposed();
    if (!selection.hasEnabledCapability) {
      throw ArgumentError('At least one analysis capability must be selected.');
    }
    await _activateProfile(profileId);
    _cancelledProfiles.remove(profileId);
    final normalized = CollectionAnalysisSelection(
      subjectsEnabled: selection.subjectsEnabled,
      peopleEnabled: selection.peopleEnabled,
      subjectsPaused: selection.subjectsPaused,
      peoplePaused: selection.peoplePaused,
      rootDirectoryIds: _canonicalRoots(selection.rootDirectoryIds),
    );
    await saveSelection(profileId: profileId, selection: normalized);
    final created = await _createJobs(profileId, normalized);
    _emit(profileId);
    _pump();
    return created;
  });

  Future<List<String>> _createJobs(
    String profileId,
    CollectionAnalysisSelection selection,
  ) async {
    final created = <String>[];
    final persisted = await _analysisRepository.getActiveAnalysisJobs(
      profileId: profileId,
    );
    final allJobs = <String, CollectionAnalysisJob>{
      for (final job in persisted) job.id: job,
      for (final job in _jobs.values)
        if (job.profileId == profileId) job.id: job,
    };
    final activeJobs = <String, CollectionAnalysisJob>{
      for (final job in allJobs.values)
        if (!_isTerminal(job.status)) job.id: job,
    };
    for (final (capability, kind) in <(bool, CollectionAnalysisJobKind)>[
      (selection.subjectsEnabled, CollectionAnalysisJobKind.subjects),
      (selection.peopleEnabled, CollectionAnalysisJobKind.people),
    ]) {
      if (!capability || _isCapabilityPaused(selection, kind)) {
        continue;
      }
      final equivalent =
          activeJobs.values
              .where(
                (job) =>
                    job.kind == kind &&
                    _sameRoots(
                      job.rootDirectoryIds,
                      selection.rootDirectoryIds,
                    ),
              )
              .toList(growable: false)
            ..sort(_compareRecoveryCheckpoint);
      if (equivalent.isNotEmpty) {
        var representative = equivalent.first;
        final duplicateIds = equivalent
            .skip(1)
            .map((job) => job.id)
            .toList(growable: false);
        if (duplicateIds.isNotEmpty) {
          await _retireDuplicateJobs(profileId, duplicateIds);
        }
        final recoveredStatus =
            representative.status == CollectionAnalysisJobStatus.paused ||
                (representative.status == CollectionAnalysisJobStatus.running &&
                    representative.id != _runningJobId)
            ? CollectionAnalysisJobStatus.queued
            : representative.status;
        final normalizedRoots = _canonicalRoots(
          representative.rootDirectoryIds,
        );
        if (recoveredStatus != representative.status ||
            !_sameValues(normalizedRoots, representative.rootDirectoryIds)) {
          representative = _copyJob(
            representative,
            status: recoveredStatus,
            rootDirectoryIds: normalizedRoots,
            updatedAt: _clock(),
          );
          await _saveJob(representative);
        } else {
          _jobs[representative.id] = representative;
          _reportedJobs[representative.id] = representative;
        }
        if (representative.status == CollectionAnalysisJobStatus.queued) {
          _enqueue(representative.id);
        }
        created.add(representative.id);
        continue;
      }
      final now = _clock();
      final job = CollectionAnalysisJob(
        id: _uuid.v4(),
        profileId: profileId,
        kind: kind,
        status: CollectionAnalysisJobStatus.queued,
        rootDirectoryIds: selection.rootDirectoryIds,
        createdAt: now,
        updatedAt: now,
      );
      _jobs[job.id] = job;
      try {
        await _analysisRepository.saveAnalysisJob(job);
      } catch (_) {
        _jobs.remove(job.id);
        rethrow;
      }
      _reportedJobs[job.id] = job;
      _queue.add(job.id);
      created.add(job.id);
      activeJobs[job.id] = job;
    }
    return List<String>.unmodifiable(created);
  }

  @override
  Future<CollectionAnalysisSelection?> getSelection({
    required String profileId,
  }) async {
    final selection = await _preferences.getSelection(profileId: profileId);
    if (selection == null) {
      _selections.remove(profileId);
      return null;
    }
    final normalized = CollectionAnalysisSelection(
      subjectsEnabled: selection.subjectsEnabled,
      peopleEnabled: selection.peopleEnabled,
      subjectsPaused: selection.subjectsPaused,
      peoplePaused: selection.peoplePaused,
      rootDirectoryIds: _canonicalRoots(selection.rootDirectoryIds),
    );
    _selections[profileId] = normalized;
    return normalized;
  }

  @override
  Future<void> saveSelection({
    required String profileId,
    required CollectionAnalysisSelection selection,
  }) async {
    _ensureNotDisposed();
    final normalized = CollectionAnalysisSelection(
      subjectsEnabled: selection.subjectsEnabled,
      peopleEnabled: selection.peopleEnabled,
      subjectsPaused: selection.subjectsPaused,
      peoplePaused: selection.peoplePaused,
      rootDirectoryIds: _canonicalRoots(selection.rootDirectoryIds),
    );
    await _preferences.saveSelection(
      profileId: profileId,
      selection: normalized,
    );
    _selections[profileId] = normalized;
  }

  @override
  Future<void> pause({required String profileId, required String jobId}) =>
      _withReservation(() async {
        final job = await _loadJob(profileId, jobId);
        if (job == null || _isTerminal(job.status)) {
          return;
        }
        final capabilityJobs = await _activeJobsForCapability(
          profileId,
          job.kind,
        );
        final running = <Future<void>>[];
        for (final capabilityJob in capabilityJobs) {
          _queue.remove(capabilityJob.id);
          final isRunning = _runningJobId == capabilityJob.id;
          if (isRunning) {
            _cancellations[capabilityJob.id]?.cancel();
          }
          if (capabilityJob.status != CollectionAnalysisJobStatus.paused) {
            await _saveJob(
              _copyJob(
                capabilityJob,
                status: CollectionAnalysisJobStatus.paused,
                updatedAt: _clock(),
              ),
            );
          }
          final settled = _settledJobs[capabilityJob.id];
          if (isRunning && settled != null) {
            running.add(settled.future);
          }
        }
        await _persistCapabilityPaused(
          profileId: profileId,
          kind: job.kind,
          paused: true,
          fallbackRoots: job.rootDirectoryIds,
        );
        if (running.isNotEmpty) {
          await Future.wait(running);
        }
      });

  @override
  Future<void> resume({required String profileId, required String jobId}) =>
      _withReservation(() async {
        final job = await _loadJob(profileId, jobId);
        if (job == null || _isTerminal(job.status)) {
          return;
        }
        await _activateProfile(profileId);
        _cancelledProfiles.remove(profileId);
        final capabilityJobs = await _activeJobsForCapability(
          profileId,
          job.kind,
        );
        await _persistCapabilityPaused(
          profileId: profileId,
          kind: job.kind,
          paused: false,
          fallbackRoots: job.rootDirectoryIds,
        );
        for (final capabilityJob in capabilityJobs) {
          if (capabilityJob.status != CollectionAnalysisJobStatus.paused &&
              !(capabilityJob.id == jobId &&
                  capabilityJob.status == CollectionAnalysisJobStatus.queued)) {
            continue;
          }
          await _saveJob(
            _copyJob(
              capabilityJob,
              status: CollectionAnalysisJobStatus.queued,
              updatedAt: _clock(),
              errorStage: null,
              errorMessage: null,
              clearErrorStage: true,
              clearErrorMessage: true,
            ),
          );
          _enqueue(capabilityJob.id);
        }
        _pump();
      });

  @override
  Future<void> retryFailed({
    required String profileId,
    required String jobId,
  }) => _withReservation(() async {
    final job = await _loadJob(profileId, jobId);
    if (job == null ||
        (job.failedCount == 0 &&
            job.status != CollectionAnalysisJobStatus.failed) ||
        job.status == CollectionAnalysisJobStatus.paused ||
        job.status == CollectionAnalysisJobStatus.running) {
      return;
    }
    final capabilityJobs = await _activeJobsForCapability(profileId, job.kind);
    if (capabilityJobs.any(
      (activeJob) =>
          activeJob.id != jobId &&
          _sameRoots(activeJob.rootDirectoryIds, job.rootDirectoryIds),
    )) {
      throw StateError(
        'Analysis for this scope is already active. '
        'Retry failures after it finishes.',
      );
    }
    await _activateProfile(profileId);
    _cancelledProfiles.remove(profileId);
    await _persistCapabilityPaused(
      profileId: profileId,
      kind: job.kind,
      paused: false,
      fallbackRoots: job.rootDirectoryIds,
    );
    for (final capabilityJob in capabilityJobs) {
      if (capabilityJob.id == jobId) {
        continue;
      }
      if (capabilityJob.status == CollectionAnalysisJobStatus.paused) {
        final resumed = _copyJob(
          capabilityJob,
          status: CollectionAnalysisJobStatus.queued,
          updatedAt: _clock(),
          errorStage: null,
          errorMessage: null,
          clearErrorStage: true,
          clearErrorMessage: true,
        );
        await _saveJob(resumed);
        _enqueue(resumed.id);
      }
    }
    final retried = _copyJob(
      job,
      status: CollectionAnalysisJobStatus.queued,
      cursor: null,
      clearCursor: true,
      scannedCount: 0,
      reusedCount: 0,
      retryFailed: true,
      failedCount: 0,
      excludedCount: 0,
      noFaceCount: 0,
      lowQualityCount: 0,
      errorStage: null,
      errorMessage: null,
      clearErrorStage: true,
      clearErrorMessage: true,
      updatedAt: _clock(),
    );
    await _saveJob(retried);
    _enqueue(jobId);
    _pump();
  });

  @override
  Future<void> restorePersistedJobs({
    required String profileId,
  }) => _withReservation(() async {
    _ensureNotDisposed();
    _cancelledProfiles.remove(profileId);
    await _activateProfile(profileId);
    final persistedSelection = await _preferences.getSelection(
      profileId: profileId,
    );
    if (persistedSelection != null) {
      _selections[profileId] = CollectionAnalysisSelection(
        subjectsEnabled: persistedSelection.subjectsEnabled,
        peopleEnabled: persistedSelection.peopleEnabled,
        subjectsPaused: persistedSelection.subjectsPaused,
        peoplePaused: persistedSelection.peoplePaused,
        rootDirectoryIds: _canonicalRoots(persistedSelection.rootDirectoryIds),
      );
    }
    final active = await _analysisRepository.getActiveAnalysisJobs(
      profileId: profileId,
    );
    if (persistedSelection == null && active.isEmpty) {
      _selections.remove(profileId);
      _emit(profileId);
      return;
    }
    final selectionBeforePauseRecovery = _selections[profileId];
    final recoveredSelection = CollectionAnalysisSelection(
      subjectsEnabled:
          selectionBeforePauseRecovery?.subjectsEnabled ??
          active.any((job) => job.kind == CollectionAnalysisJobKind.subjects),
      peopleEnabled:
          selectionBeforePauseRecovery?.peopleEnabled ??
          active.any((job) => job.kind == CollectionAnalysisJobKind.people),
      subjectsPaused:
          (selectionBeforePauseRecovery?.subjectsPaused ?? false) ||
          active.any(
            (job) =>
                job.kind == CollectionAnalysisJobKind.subjects &&
                job.status == CollectionAnalysisJobStatus.paused,
          ),
      peoplePaused:
          (selectionBeforePauseRecovery?.peoplePaused ?? false) ||
          active.any(
            (job) =>
                job.kind == CollectionAnalysisJobKind.people &&
                job.status == CollectionAnalysisJobStatus.paused,
          ),
      rootDirectoryIds:
          selectionBeforePauseRecovery?.rootDirectoryIds ??
          active.expand((job) => job.rootDirectoryIds).toSet().toList(),
    );
    _selections[profileId] = recoveredSelection;
    if (persistedSelection == null ||
        selectionBeforePauseRecovery?.subjectsPaused !=
            recoveredSelection.subjectsPaused ||
        selectionBeforePauseRecovery?.peoplePaused !=
            recoveredSelection.peoplePaused) {
      await _preferences.saveSelection(
        profileId: profileId,
        selection: recoveredSelection,
      );
    }
    final normalizedJobs = <CollectionAnalysisJob>[];
    for (final persisted in active) {
      final capabilityPaused = _isCapabilityPaused(
        recoveredSelection,
        persisted.kind,
      );
      final CollectionAnalysisJobStatus recoveredStatus = capabilityPaused
          ? CollectionAnalysisJobStatus.paused
          : persisted.status == CollectionAnalysisJobStatus.running
          ? CollectionAnalysisJobStatus.queued
          : persisted.status;
      final normalizedRoots = _canonicalRoots(persisted.rootDirectoryIds);
      final normalized =
          recoveredStatus == persisted.status &&
              _sameValues(normalizedRoots, persisted.rootDirectoryIds)
          ? persisted
          : _copyJob(
              persisted,
              status: recoveredStatus,
              rootDirectoryIds: normalizedRoots,
              updatedAt: _clock(),
            );
      _jobs[normalized.id] = normalized;
      _reportedJobs[normalized.id] = normalized;
      normalizedJobs.add(normalized);
      if (normalized != persisted) {
        await _saveJob(normalized);
      }
    }
    final jobsByScope = <String, List<CollectionAnalysisJob>>{};
    for (final job in normalizedJobs) {
      final scopeKey = jsonEncode(<Object>[
        job.kind.name,
        job.rootDirectoryIds,
      ]);
      jobsByScope
          .putIfAbsent(scopeKey, () => <CollectionAnalysisJob>[])
          .add(job);
    }
    for (final scopedJobs in jobsByScope.values) {
      scopedJobs.sort(_compareRecoveryCheckpoint);
      final representative = scopedJobs.first;
      if (scopedJobs.length > 1) {
        await _retireDuplicateJobs(
          profileId,
          scopedJobs.skip(1).map((job) => job.id).toList(growable: false),
        );
      }
      if (representative.status == CollectionAnalysisJobStatus.queued) {
        _enqueue(representative.id);
      }
    }
    _emit(profileId);
    _pump();
  });

  @override
  Future<void> cancelProfile({required String profileId}) async {
    _cancelledProfiles.add(profileId);
    await _pauseEnabledCapabilities(profileId);
    await _cancelJobsForProfile(profileId);
  }

  @override
  Future<void> clearAnalysis({required String profileId}) async {
    await _pauseEnabledCapabilities(profileId);
    await _cancelJobsForProfile(profileId);
    await _removeDerivedData(profileId);
  }

  @override
  Future<List<String>> rebuildAnalysis({required String profileId}) async {
    final selection = await getSelection(profileId: profileId);
    await clearAnalysis(profileId: profileId);
    if (selection == null || !selection.hasEnabledCapability) {
      return const <String>[];
    }
    _cancelledProfiles.remove(profileId);
    return start(
      profileId: profileId,
      selection: CollectionAnalysisSelection(
        subjectsEnabled: selection.subjectsEnabled,
        peopleEnabled: selection.peopleEnabled,
        rootDirectoryIds: selection.rootDirectoryIds,
      ),
    );
  }

  @override
  Future<void> deleteProfile({required String profileId}) async {
    await cancelProfile(profileId: profileId);
    await _removeDerivedData(profileId);
    await _peopleGrouping.deleteProfile(profileId: profileId);
    await _preferences.deleteProfile(profileId: profileId);
    _selections.remove(profileId);
    if (_activeProfileId == profileId) {
      _activeProfileId = null;
    }
    _emit(profileId);
  }

  @override
  Future<void> switchProfile(String? profileId) => _withReservation(() async {
    await _activateProfile(profileId);
  });

  @override
  Future<void> notifyCatalogChanged({
    required String profileId,
    required CollectionAnalysisSelection selection,
  }) async {
    if (_disposed ||
        _cancelledProfiles.contains(profileId) ||
        !selection.hasEnabledCapability) {
      return;
    }
    final previous = _selections[profileId];
    if (previous == null || _activeProfileId != profileId) {
      return;
    }
    final remapRevision = _directoryScopeRevision;
    _catalogChangeTimers.remove(profileId)?.cancel();
    _catalogChangeTimers[profileId] = Timer(_catalogChangeDebounce, () {
      if (_disposed ||
          _activeProfileId != profileId ||
          remapRevision != _directoryScopeRevision) {
        return;
      }
      final selected = CollectionAnalysisSelection(
        subjectsEnabled: previous.subjectsEnabled && selection.subjectsEnabled,
        peopleEnabled: previous.peopleEnabled && selection.peopleEnabled,
        subjectsPaused: previous.subjectsPaused || selection.subjectsPaused,
        peoplePaused: previous.peoplePaused || selection.peoplePaused,
        rootDirectoryIds: _canonicalRoots(selection.rootDirectoryIds),
      );
      if (selected.hasEnabledCapability) {
        unawaited(
          _enqueueCatalogFollowups(
            profileId,
            selected,
            remapRevision: remapRevision,
          ),
        );
      }
    });
  }

  Future<void> _enqueueCatalogFollowups(
    String profileId,
    CollectionAnalysisSelection selection, {
    required int remapRevision,
  }) => _withReservation(() async {
    if (_disposed ||
        _cancelledProfiles.contains(profileId) ||
        _activeProfileId != profileId ||
        remapRevision != _directoryScopeRevision) {
      return;
    }
    try {
      if (remapRevision != _directoryScopeRevision) {
        return;
      }
      await saveSelection(profileId: profileId, selection: selection);
      if (remapRevision != _directoryScopeRevision) {
        return;
      }
      final persistedJobs = await _analysisRepository.getActiveAnalysisJobs(
        profileId: profileId,
      );
      if (remapRevision != _directoryScopeRevision) {
        return;
      }
      final knownJobs = <String, CollectionAnalysisJob>{
        for (final job in persistedJobs) job.id: job,
        for (final job in _jobs.values)
          if (job.profileId == profileId) job.id: job,
      };
      for (final (enabled, kind) in <(bool, CollectionAnalysisJobKind)>[
        (selection.subjectsEnabled, CollectionAnalysisJobKind.subjects),
        (selection.peopleEnabled, CollectionAnalysisJobKind.people),
      ]) {
        if (!enabled || _isCapabilityPaused(selection, kind)) {
          continue;
        }
        final relevant = knownJobs.values
            .where(
              (job) =>
                  job.kind == kind &&
                  _sameRoots(job.rootDirectoryIds, selection.rootDirectoryIds),
            )
            .toList(growable: false);
        if (relevant.any(
          (job) => job.status == CollectionAnalysisJobStatus.paused,
        )) {
          continue;
        }
        final activeEquivalent =
            relevant
                .where(
                  (job) =>
                      job.status == CollectionAnalysisJobStatus.queued ||
                      job.status == CollectionAnalysisJobStatus.running,
                )
                .toList(growable: false)
              ..sort(_compareRecoveryCheckpoint);
        if (activeEquivalent.isNotEmpty) {
          final representative = activeEquivalent.first;
          if (activeEquivalent.length > 1) {
            await _retireDuplicateJobs(
              profileId,
              activeEquivalent
                  .skip(1)
                  .map((job) => job.id)
                  .toList(growable: false),
            );
          }
          if (representative.status == CollectionAnalysisJobStatus.queued) {
            _enqueue(representative.id);
          }
          // A running pass observes catalog generations and rewinds its
          // checkpoint when a mutation arrives before completion.
          continue;
        }
        final created = await _createJobs(
          profileId,
          CollectionAnalysisSelection(
            subjectsEnabled: kind == CollectionAnalysisJobKind.subjects,
            peopleEnabled: kind == CollectionAnalysisJobKind.people,
            rootDirectoryIds: selection.rootDirectoryIds,
          ),
        );
        for (final id in created) {
          knownJobs[id] = _jobs[id]!;
        }
      }
      _emit(profileId);
      _pump();
    } catch (error) {
      for (final (enabled, kind) in <(bool, CollectionAnalysisJobKind)>[
        (selection.subjectsEnabled, CollectionAnalysisJobKind.subjects),
        (selection.peopleEnabled, CollectionAnalysisJobKind.people),
      ]) {
        if (!enabled) {
          continue;
        }
        final id = sha256
            .convert(
              utf8.encode('catalog-followup\u0000$profileId\u0000${kind.name}'),
            )
            .toString();
        await _issues.upsertIssue(
          CollectionAnalysisIssue(
            id: id,
            profileId: profileId,
            jobKind: kind,
            stage: 'catalog_followup',
            message: error.toString(),
            retryable: true,
            updatedAt: _clock(),
          ),
        );
      }
    }
  });

  @override
  Future<void> remapDirectoryScopeIds(Map<String, String> oldToNewMap) async {
    _ensureNotDisposed();
    final remaps = <String, String>{
      for (final entry in oldToNewMap.entries)
        if (entry.key.isNotEmpty && entry.value.isNotEmpty)
          entry.key: entry.value,
    }..removeWhere((oldId, newId) => oldId == newId);
    if (remaps.isEmpty) {
      return;
    }
    _directoryScopeRevision++;
    for (final timer in _catalogChangeTimers.values) {
      timer.cancel();
    }
    _catalogChangeTimers.clear();

    bool touchesOldScope(List<String> roots) => roots.any(remaps.containsKey);

    final affected = _jobs.values
        .where((job) => touchesOldScope(job.rootDirectoryIds))
        .toList(growable: false);
    final affectedIds = affected.map((job) => job.id).toSet();
    _queue.removeWhere(affectedIds.contains);
    final settling = <Future<void>>[];
    for (final job in affected) {
      if (job.status != CollectionAnalysisJobStatus.running) {
        continue;
      }
      _setRuntimeProgress(
        jobId: job.id,
        stage: 'directory_scope_changed',
        clearCurrentPath: true,
      );
      await _saveJob(
        _copyJob(
          job,
          status: CollectionAnalysisJobStatus.queued,
          updatedAt: _clock(),
        ),
      );
      _cancellations[job.id]?.cancel();
      final settled = _settledJobs[job.id];
      if (settled != null) {
        settling.add(settled.future);
      }
    }
    if (settling.isNotEmpty) {
      await Future.wait(settling);
    }

    await _scopeRemapper.remapDirectoryScopeIds(remaps);

    for (final job in _jobs.values.toList(growable: false)) {
      final roots = _canonicalRoots(
        job.rootDirectoryIds.map((root) => remaps[root] ?? root).toList(),
      );
      if (roots.length != job.rootDirectoryIds.length ||
          !_sameValues(roots, job.rootDirectoryIds)) {
        _jobs[job.id] = _copyJob(
          job,
          rootDirectoryIds: roots,
          updatedAt: _clock(),
        );
        _reportedJobs[job.id] = _jobs[job.id]!;
        _emit(job.profileId);
      }
    }
    for (final entry in _selections.entries.toList(growable: false)) {
      final selection = entry.value;
      final roots = _canonicalRoots(
        selection.rootDirectoryIds.map((root) => remaps[root] ?? root).toList(),
      );
      if (!_sameValues(roots, selection.rootDirectoryIds)) {
        _selections[entry.key] = CollectionAnalysisSelection(
          subjectsEnabled: selection.subjectsEnabled,
          peopleEnabled: selection.peopleEnabled,
          subjectsPaused: selection.subjectsPaused,
          peoplePaused: selection.peoplePaused,
          rootDirectoryIds: roots,
        );
        _emit(entry.key);
      }
    }
  }

  bool _sameValues(List<String> first, List<String> second) {
    if (first.length != second.length) {
      return false;
    }
    for (var index = 0; index < first.length; index++) {
      if (first[index] != second[index]) {
        return false;
      }
    }
    return true;
  }

  bool _sameRoots(List<String> first, List<String> second) =>
      _sameValues(_canonicalRoots(first), _canonicalRoots(second));

  Future<T> _withReservation<T>(Future<T> Function() operation) {
    final previous = _reservationTail;
    final release = Completer<void>();
    _reservationTail = release.future;
    return () async {
      try {
        await previous;
      } catch (_) {
        // A failed operation must not prevent later queue reservations.
      }
      try {
        return await operation();
      } finally {
        release.complete();
      }
    }();
  }

  int _compareRecoveryCheckpoint(
    CollectionAnalysisJob first,
    CollectionAnalysisJob second,
  ) {
    final firstRunning = first.id == _runningJobId;
    final secondRunning = second.id == _runningJobId;
    if (firstRunning != secondRunning) {
      return firstRunning ? -1 : 1;
    }

    final firstCursor = _recoveryCursor(first);
    final secondCursor = _recoveryCursor(second);
    final cursorValidity = secondCursor.validity.compareTo(
      firstCursor.validity,
    );
    if (cursorValidity != 0) {
      return cursorValidity;
    }
    final cursorPosition = secondCursor.position.compareTo(
      firstCursor.position,
    );
    if (cursorPosition != 0) {
      return cursorPosition;
    }
    final progress = _durableProgress(
      second,
    ).compareTo(_durableProgress(first));
    if (progress != 0) {
      return progress;
    }
    final updated = second.updatedAt.compareTo(first.updatedAt);
    return updated != 0 ? updated : first.id.compareTo(second.id);
  }

  ({int validity, int position}) _recoveryCursor(CollectionAnalysisJob job) {
    final cursor = job.cursor;
    if (cursor == null) {
      return (validity: 1, position: 0);
    }
    if (cursor.startsWith('c:')) {
      final decoded = _decodeCatalogCursor(cursor);
      if (decoded.$1 == null || decoded.$2 == null) {
        return (validity: 0, position: 0);
      }
      if (decoded.$1 != _catalog.generation) {
        return (validity: 0, position: 0);
      }
      return (validity: 3, position: decoded.$2!.isarId);
    }
    if (cursor.startsWith('s:')) {
      final projectionId = cursor.substring(2);
      return (validity: 2, position: int.tryParse(projectionId) ?? 0);
    }
    return (validity: 1, position: 0);
  }

  int _durableProgress(CollectionAnalysisJob job) {
    if (job.cursor?.startsWith('c:') == true &&
        _recoveryCursor(job).validity == 0) {
      return 0;
    }
    return job.completedCount +
        job.scannedCount +
        job.reusedCount +
        job.failedCount +
        job.excludedCount +
        job.noFaceCount +
        job.lowQualityCount;
  }

  Future<void> _retireDuplicateJobs(
    String profileId,
    List<String> duplicateIds,
  ) async {
    final safeIds = duplicateIds
        .where((id) => id != _runningJobId)
        .toSet()
        .toList(growable: false);
    if (safeIds.isEmpty) {
      return;
    }
    await _analysisRepository.deleteAnalysisJobsByIds(
      profileId: profileId,
      jobIds: safeIds,
    );
    final retired = safeIds.toSet();
    _queue.removeWhere(retired.contains);
    _jobs.removeWhere(
      (id, job) => retired.contains(id) && job.profileId == profileId,
    );
    _reportedJobs.removeWhere(
      (id, job) => retired.contains(id) && job.profileId == profileId,
    );
    _runtimeProgress.removeWhere((id, _) => retired.contains(id));
    _emit(profileId);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    for (final cancellation in _cancellations.values) {
      cancellation.cancel();
    }
    for (final timer in _catalogChangeTimers.values) {
      timer.cancel();
    }
    for (final controller in _progress.values) {
      await controller.close();
    }
    _progress.clear();
  }

  Future<void> _activateProfile(String? profileId) async {
    if (_activeProfileId == profileId) {
      return;
    }
    final previousProfile = _activeProfileId;
    final runningId = _runningJobId;
    if (runningId != null) {
      _cancellations[runningId]?.cancel();
      final activeJob = _jobs[runningId];
      if (activeJob != null &&
          activeJob.status == CollectionAnalysisJobStatus.running) {
        await _saveJob(
          _copyJob(
            activeJob,
            status: CollectionAnalysisJobStatus.queued,
            updatedAt: _clock(),
          ),
        );
        _enqueue(runningId);
      }
    }
    _activeProfileId = profileId;
    if (previousProfile != null) {
      _emit(previousProfile);
    }
  }

  void _pump() {
    if (_workerRunning || _disposed) {
      return;
    }
    _workerRunning = true;
    unawaited(_runQueue());
  }

  Future<void> _runQueue() async {
    try {
      while (!_disposed) {
        final nextId = _queue.cast<String?>().firstWhere(
          (id) =>
              id != null &&
              _jobs[id]?.status == CollectionAnalysisJobStatus.queued,
          orElse: () => null,
        );
        if (nextId == null) {
          return;
        }
        _queue.remove(nextId);
        final job = _jobs[nextId];
        if (job == null || job.profileId != _activeProfileId) {
          continue;
        }
        _runningJobId = nextId;
        final cancellation = _CoordinatorCancellation();
        _cancellations[nextId] = cancellation;
        final settled = Completer<void>();
        _settledJobs[nextId] = settled;
        try {
          await _runJob(job, cancellation);
        } finally {
          _cancellations.remove(nextId);
          _runningJobId = null;
          _settledJobs.remove(nextId);
          if (!settled.isCompleted) {
            settled.complete();
          }
        }
      }
    } finally {
      _workerRunning = false;
      if (_queue.isNotEmpty && !_disposed) {
        _pump();
      }
    }
  }

  Future<void> _runJob(
    CollectionAnalysisJob initial,
    _CoordinatorCancellation cancellation,
  ) async {
    _setRuntimeProgress(jobId: initial.id, stage: 'starting');
    var job = _copyJob(
      initial,
      status: CollectionAnalysisJobStatus.running,
      updatedAt: _clock(),
      errorStage: null,
      errorMessage: null,
      clearErrorStage: true,
      clearErrorMessage: true,
    );
    await _saveJob(job);
    int? catalogGeneration;
    if (job.kind == CollectionAnalysisJobKind.subjects) {
      String? capabilityFailure;
      try {
        capabilityFailure = await _subjectCapabilityFailure?.call();
      } catch (error) {
        await _failOperation(
          job,
          stage: 'subject_capability',
          message: error.toString(),
        );
        return;
      }
      if (capabilityFailure != null) {
        await _failOperation(
          job,
          stage: 'subject_capability',
          message: capabilityFailure,
        );
        return;
      }
      if (_mediaAnalysis.storageWarning != null) {
        await _failOperation(
          job,
          stage: 'vision_storage',
          message: _mediaAnalysis.storageWarning!,
        );
        return;
      }
    }
    if (job.kind == CollectionAnalysisJobKind.people) {
      String? capabilityFailure;
      try {
        capabilityFailure = await _peopleGrouping.capabilityFailure();
      } catch (error) {
        await _failOperation(
          job,
          stage: 'people_capability',
          message: error.toString(),
        );
        return;
      }
      if (capabilityFailure != null) {
        await _failOperation(
          job,
          stage: 'people_capability',
          message: capabilityFailure,
        );
        return;
      }
      try {
        await _peopleGrouping.beginJob(
          profileId: job.profileId,
          rootDirectoryIds: job.rootDirectoryIds,
          cancellation: cancellation,
          isStillCurrent: () => _isCurrentJob(job, cancellation),
        );
      } catch (error) {
        if (error is MediaAnalysisCancelledException ||
            !_isCurrentJob(job, cancellation)) {
          await _checkpointInterruptedJob(job);
          return;
        }
        await _failOperation(
          job,
          stage: 'people_index',
          message: error.toString(),
        );
        return;
      }
    }

    _setRuntimeProgress(jobId: job.id, stage: 'counting');
    int? totalEligible;
    try {
      totalEligible = await _countEligibleAssets(job, cancellation);
    } catch (error) {
      await _failOperation(job, stage: 'catalog', message: error.toString());
      return;
    }
    _setRuntimeProgress(
      jobId: job.id,
      stage: 'preparing',
      clearCurrentPath: true,
      totalEligible: totalEligible,
    );

    try {
      var cursor = job.cursor;
      while (!cancellation.isCancelled &&
          _activeProfileId == job.profileId &&
          !_disposed) {
        if (job.kind == CollectionAnalysisJobKind.subjects &&
            cursor?.startsWith('s:') == true) {
          final projectionCursor = cursor!.substring(2);
          final reconciled = await _subjectEngine.reconcilePage(
            profileId: job.profileId,
            rootDirectoryIds: job.rootDirectoryIds,
            afterProjectionId: projectionCursor.isEmpty
                ? null
                : projectionCursor,
            limit: _subjectProjectionPageSize,
          );
          if (!_isCurrentJob(job, cancellation)) {
            await _checkpointInterruptedJob(job);
            return;
          }
          if (_catalog.generation != catalogGeneration) {
            job = _copyJobWithCounters(
              job,
              const CollectionAnalysisCounters(),
              clearCursor: true,
              updatedAt: _clock(),
            );
            cursor = null;
            await _saveJob(job);
            continue;
          }
          job = _copyJob(
            job,
            cursor: reconciled.hasMore
                ? 's:${reconciled.nextProjectionId ?? ''}'
                : null,
            clearCursor: !reconciled.hasMore,
            failedCount: job.failedCount + reconciled.failed,
            updatedAt: _clock(),
          );
          await _saveJob(job);
          if (!reconciled.hasMore) {
            if (!_isCurrentJob(job, cancellation)) {
              await _checkpointInterruptedJob(job);
              return;
            }
            await _complete(job);
            return;
          }
          cursor = job.cursor;
          continue;
        }

        final decodedCursor = _decodeCatalogCursor(cursor);
        final expectedGeneration = decodedCursor.$1;
        final pageCursor =
            expectedGeneration != null &&
                expectedGeneration == _catalog.generation
            ? decodedCursor.$2
            : null;
        final page = await _catalog.pageVisibleMedia(
          profileId: job.profileId,
          rootDirectoryIds: job.rootDirectoryIds,
          after: pageCursor,
          limit: _catalogPageSize,
        );
        catalogGeneration = page.generation;
        final cursorGenerationChanged =
            cursor?.startsWith('c:') == true &&
            expectedGeneration != page.generation;
        var counters = cursorGenerationChanged
            ? const CollectionAnalysisCounters()
            : _countersFor(job);
        if (cursorGenerationChanged) {
          job = _copyJobWithCounters(
            job,
            counters,
            clearCursor: true,
            updatedAt: _clock(),
          );
          cursor = null;
          await _saveJob(job);
          if (pageCursor != null) {
            continue;
          }
        }
        var interrupted = false;
        for (final media in page.assets) {
          if (cancellation.isCancelled ||
              _activeProfileId != job.profileId ||
              _disposed) {
            interrupted = true;
            break;
          }
          _setRuntimeProgress(
            jobId: job.id,
            currentPath: media.path,
            stage: job.kind == CollectionAnalysisJobKind.people
                ? 'people'
                : 'vision',
          );
          final countersBeforeAsset = counters;
          if (job.kind == CollectionAnalysisJobKind.people &&
              media.type != MediaType.image) {
            counters = _withExcluded(counters);
          } else {
            CollectionAssetRef? assetReference;
            try {
              final reference = await _collectionsRepository.ensureAsset(
                profileId: job.profileId,
                asset: _toCollectionAsset(media),
              );
              assetReference = reference;
              if (job.kind == CollectionAnalysisJobKind.subjects) {
                final prepared = await _mediaAnalysis.prepare(
                  MediaAnalysisRequest(
                    profileId: job.profileId,
                    path: media.path,
                    mediaType: media.type,
                    recipe: similarMediaVisionRecipe,
                    bookmarkData: media.bookmarkData,
                    assetId: reference.assetId,
                    mediaId: media.mediaId,
                    revision: media.revision,
                    retryFailed: job.retryFailed,
                    requireProjectionPersistence: true,
                    isStillCurrent: () =>
                        _isCurrentJob(job, cancellation) &&
                        _catalog.generation == page.generation,
                  ),
                  cancellation: cancellation,
                  priority: MediaAnalysisPriority.background,
                );
                counters = _withPreparation(counters, prepared);
                await _issues.resolveIssue(
                  profileId: job.profileId,
                  jobKind: job.kind,
                  assetId: reference.assetId,
                  revision: media.revision,
                  stage: 'vision',
                );
                await _issues.resolveIssue(
                  profileId: job.profileId,
                  jobKind: job.kind,
                  assetId: reference.assetId,
                  revision: media.revision,
                  stage: 'projection',
                );
              } else if (job.kind == CollectionAnalysisJobKind.people) {
                final outcome = await _peopleGrouping.analyzeAsset(
                  profileId: job.profileId,
                  media: media,
                  reference: reference,
                  cancellation: cancellation,
                  isStillCurrent: () =>
                      _isCurrentJob(job, cancellation) &&
                      _catalog.generation == page.generation,
                );
                counters = CollectionAnalysisCounters(
                  scanned: counters.scanned + (outcome.wasCached ? 0 : 1),
                  reused: counters.reused + (outcome.wasCached ? 1 : 0),
                  failed: counters.failed,
                  excluded: counters.excluded,
                  noFace: counters.noFace + (outcome.noFace ? 1 : 0),
                  lowQuality: counters.lowQuality + outcome.lowQuality,
                );
                await _issues.resolveIssue(
                  profileId: job.profileId,
                  jobKind: job.kind,
                  assetId: reference.assetId,
                  revision: media.revision,
                  stage: 'people',
                );
              }
            } on MediaAnalysisCancelledException {
              counters = countersBeforeAsset;
              interrupted = true;
              break;
            } catch (error) {
              if (error is MediaAnalysisCancelledException) {
                counters = countersBeforeAsset;
                interrupted = true;
                break;
              }
              if (cancellation.isCancelled ||
                  _activeProfileId != job.profileId ||
                  !_isCurrentJob(job, cancellation) ||
                  _catalog.generation != page.generation) {
                counters = countersBeforeAsset;
                interrupted = true;
                break;
              }
              if (error is MediaAnalysisProjectionPersistenceException) {
                counters = _withFailure(countersBeforeAsset);
                job = _copyJobWithCounters(job, counters, updatedAt: _clock());
                try {
                  await _saveJob(job);
                } catch (_) {
                  // The operation failure below still records the stage.
                }
                var perFileIssueRecorded = false;
                try {
                  final issueAsset =
                      assetReference ??
                      await _collectionsRepository.ensureAsset(
                        profileId: job.profileId,
                        asset: _toCollectionAsset(media),
                      );
                  await _issues.upsertIssue(
                    CollectionAnalysisIssue(
                      id: _issueId(
                        job,
                        issueAsset.assetId,
                        media.revision,
                        'projection',
                      ),
                      profileId: job.profileId,
                      jobKind: job.kind,
                      stage: 'projection',
                      message: error.toString(),
                      retryable: true,
                      assetId: issueAsset.assetId,
                      mediaId: media.mediaId,
                      revision: media.revision,
                      path: media.path,
                      updatedAt: _clock(),
                    ),
                  );
                  perFileIssueRecorded = true;
                } catch (_) {
                  // A storage outage can also prevent writing the file issue.
                }
                throw _OperationWideAnalysisFailure(
                  'projection',
                  error.toString(),
                  writeIssue: !perFileIssueRecorded,
                );
              }
              if (_isOperationWideFailure(error)) {
                throw _OperationWideAnalysisFailure(
                  _issueStage(error, job.kind),
                  error.toString(),
                );
              }
              counters = _withFailure(counters);
              final stage = _issueStage(error, job.kind);
              final issueAsset = await _collectionsRepository.ensureAsset(
                profileId: job.profileId,
                asset: _toCollectionAsset(media),
              );
              if (!_isCurrentJob(job, cancellation) ||
                  _catalog.generation != page.generation) {
                counters = countersBeforeAsset;
                interrupted = true;
                break;
              }
              await _issues.upsertIssue(
                CollectionAnalysisIssue(
                  id: _issueId(job, issueAsset.assetId, media.revision, stage),
                  profileId: job.profileId,
                  jobKind: job.kind,
                  stage: stage,
                  message: error.toString(),
                  retryable: true,
                  assetId: issueAsset.assetId,
                  mediaId: media.mediaId,
                  revision: media.revision,
                  path: media.path,
                  updatedAt: _clock(),
                ),
              );
            }
          }
          if (!_isCurrentJob(job, cancellation) ||
              _catalog.generation != page.generation) {
            counters = countersBeforeAsset;
            interrupted = true;
            break;
          }
          final assetCursor = media.cursor;
          if (assetCursor != null) {
            job = _copyJobWithCounters(
              job,
              counters,
              cursor: _encodeCatalogCursor(page.generation, assetCursor),
              updatedAt: _clock(),
            );
            cursor = job.cursor;
            await _saveJob(job);
          }
        }

        final next = page.hasMore && page.nextCursor != null
            ? _encodeCatalogCursor(page.generation, page.nextCursor!)
            : job.kind == CollectionAnalysisJobKind.subjects
            ? 's:'
            : null;
        _setRuntimeProgress(
          jobId: job.id,
          stage: job.kind == CollectionAnalysisJobKind.people
              ? 'indexing'
              : job.kind == CollectionAnalysisJobKind.subjects
              ? 'reconciling'
              : 'finishing',
          clearCurrentPath: true,
        );
        if (!interrupted &&
            _isCurrentJob(job, cancellation) &&
            _catalog.generation == page.generation &&
            job.kind == CollectionAnalysisJobKind.people) {
          await _peopleGrouping.finishPage(profileId: job.profileId);
        }
        if (_catalog.generation != page.generation) {
          counters = const CollectionAnalysisCounters();
          final latest = await _loadJob(job.profileId, job.id) ?? job;
          job = _copyJobWithCounters(
            latest,
            counters,
            clearCursor: true,
            updatedAt: _clock(),
          );
          cursor = null;
          await _saveJob(job);
        } else if (interrupted) {
          counters = _countersFor(job);
        } else {
          final bool hasDurablePageCursor =
              page.nextCursor != null ||
              page.assets.isEmpty ||
              page.assets.every((asset) => asset.cursor != null);
          final CollectionAnalysisCounters checkpointCounters =
              next == null &&
                  job.kind != CollectionAnalysisJobKind.subjects &&
                  !hasDurablePageCursor
              ? _countersFor(job)
              : counters;
          final pageCursor = page.nextCursor == null
              ? job.cursor
              : _encodeCatalogCursor(page.generation, page.nextCursor!);
          final checkpointCursor = next ?? pageCursor;
          job = _copyJobWithCounters(
            job,
            checkpointCounters,
            cursor: checkpointCursor,
            clearCursor: checkpointCursor == null,
            updatedAt: _clock(),
          );
          cursor = job.cursor;
        }
        if (interrupted) {
          final latest = await _loadJob(job.profileId, job.id);
          final stillPaused =
              latest?.status == CollectionAnalysisJobStatus.paused;
          job = _copyJob(
            latest ?? job,
            status: stillPaused
                ? CollectionAnalysisJobStatus.paused
                : CollectionAnalysisJobStatus.queued,
            cursor: job.cursor,
            clearCursor: job.cursor == null,
            scannedCount: job.scannedCount,
            reusedCount: job.reusedCount,
            failedCount: job.failedCount,
            excludedCount: job.excludedCount,
            noFaceCount: job.noFaceCount,
            lowQualityCount: job.lowQualityCount,
            updatedAt: _clock(),
          );
          await _saveJob(job);
          if (!stillPaused && _activeProfileId == job.profileId && !_disposed) {
            _enqueue(job.id);
          }
          return;
        }
        await _saveJob(job);
        if (next == null && job.kind != CollectionAnalysisJobKind.subjects) {
          if (job.kind == CollectionAnalysisJobKind.people) {
            await _peopleGrouping.finishJob(
              profileId: job.profileId,
              cancellation: cancellation,
              isStillCurrent: () =>
                  _isCurrentJob(job, cancellation) &&
                  (catalogGeneration == null ||
                      _catalog.generation == catalogGeneration),
            );
          }
          if (!_isCurrentJob(job, cancellation)) {
            await _checkpointInterruptedJob(job);
            return;
          }
          if (_catalog.generation != catalogGeneration) {
            counters = const CollectionAnalysisCounters();
            job = _copyJobWithCounters(
              job,
              counters,
              clearCursor: true,
              updatedAt: _clock(),
            );
            cursor = null;
            await _saveJob(job);
            continue;
          }
          await _complete(
            _copyJobWithCounters(
              job,
              counters,
              clearCursor: true,
              updatedAt: _clock(),
            ),
          );
          return;
        }
        cursor = job.cursor;
      }
    } on MediaAnalysisCancelledException {
      // Profile switching or pause is handled from the durable job state.
    } on _OperationWideAnalysisFailure catch (error) {
      if (_isCurrentJob(job, cancellation)) {
        await _failOperation(
          job,
          stage: error.stage,
          message: error.message,
          writeIssue: error.writeIssue,
        );
      } else {
        await _checkpointInterruptedJob(job);
      }
    } catch (error) {
      if (_isCurrentJob(job, cancellation)) {
        await _failOperation(job, stage: 'analysis', message: error.toString());
      } else {
        await _checkpointInterruptedJob(job);
      }
    }
    final persisted = await _loadJob(job.profileId, job.id);
    if (persisted?.status == CollectionAnalysisJobStatus.running) {
      await _saveJob(
        _copyJob(
          persisted!,
          status: CollectionAnalysisJobStatus.queued,
          updatedAt: _clock(),
        ),
      );
      if (_activeProfileId == persisted.profileId && !_disposed) {
        _enqueue(persisted.id);
      }
    }
  }

  bool _isCurrentJob(
    CollectionAnalysisJob job,
    _CoordinatorCancellation cancellation,
  ) =>
      !_disposed &&
      !cancellation.isCancelled &&
      _activeProfileId == job.profileId &&
      _jobs[job.id]?.status == CollectionAnalysisJobStatus.running;

  Future<void> _checkpointInterruptedJob(CollectionAnalysisJob job) async {
    final latest = await _loadJob(job.profileId, job.id);
    if (latest == null) {
      return;
    }
    final isPaused = latest.status == CollectionAnalysisJobStatus.paused;
    if (!isPaused && latest.status == CollectionAnalysisJobStatus.running) {
      await _saveJob(
        _copyJob(
          latest,
          status: CollectionAnalysisJobStatus.queued,
          updatedAt: _clock(),
        ),
      );
    }
    if (!isPaused && _activeProfileId == latest.profileId && !_disposed) {
      _enqueue(latest.id);
    }
  }

  Future<void> _failOperation(
    CollectionAnalysisJob job, {
    required String stage,
    required String message,
    bool writeIssue = true,
  }) async {
    _setRuntimeProgress(jobId: job.id, stage: 'failed', clearCurrentPath: true);
    await _saveJob(
      _copyJob(
        job,
        status: CollectionAnalysisJobStatus.failed,
        errorStage: stage,
        errorMessage: message,
        updatedAt: _clock(),
      ),
    );
    if (!writeIssue) {
      return;
    }
    await _issues.upsertIssue(
      CollectionAnalysisIssue(
        id: _issueId(job, null, null, stage),
        profileId: job.profileId,
        jobKind: job.kind,
        stage: stage,
        message: message,
        retryable: true,
        updatedAt: _clock(),
      ),
    );
  }

  Future<void> _complete(CollectionAnalysisJob job) async {
    _setRuntimeProgress(
      jobId: job.id,
      stage: 'completed',
      clearCurrentPath: true,
    );
    await _saveJob(
      _copyJob(
        job,
        status: CollectionAnalysisJobStatus.completed,
        cursor: null,
        clearCursor: true,
        updatedAt: _clock(),
      ),
    );
  }

  Future<void> _saveJob(CollectionAnalysisJob job) async {
    _jobs[job.id] = job;
    final int writeVersion = (_jobWriteVersions[job.id] ?? 0) + 1;
    _jobWriteVersions[job.id] = writeVersion;
    final Future<void>? previousWrite = _pendingJobWrites[job.id];
    late final Future<void> write;
    write = () async {
      if (previousWrite != null) {
        try {
          await previousWrite;
        } catch (_) {
          // A later checkpoint must still have a chance to reach storage.
        }
      }
      await _analysisRepository.saveAnalysisJob(job);
      if (_jobWriteVersions[job.id] == writeVersion) {
        _jobs[job.id] = job;
        _reportedJobs[job.id] = job;
        _emit(job.profileId);
      }
    }();
    _pendingJobWrites[job.id] = write;
    try {
      await write;
    } finally {
      if (identical(_pendingJobWrites[job.id], write)) {
        _pendingJobWrites.remove(job.id);
      }
    }
  }

  Future<void> _cancelJobsForProfile(String profileId) async {
    _catalogChangeTimers.remove(profileId)?.cancel();
    final persisted = await _analysisRepository.getActiveAnalysisJobs(
      profileId: profileId,
    );
    final jobs = <String, CollectionAnalysisJob>{
      for (final job in persisted) job.id: job,
      for (final job in _jobs.values)
        if (job.profileId == profileId && !_isTerminal(job.status)) job.id: job,
    };
    final runningSettles = <Future<void>>[];
    for (final job in jobs.values) {
      _queue.remove(job.id);
      final isRunning = _runningJobId == job.id;
      if (isRunning) {
        _cancellations[job.id]?.cancel();
      }
      if (job.status != CollectionAnalysisJobStatus.paused) {
        await _saveJob(
          _copyJob(
            job,
            status: CollectionAnalysisJobStatus.paused,
            updatedAt: _clock(),
          ),
        );
      }
      final settled = _settledJobs[job.id];
      if (isRunning && settled != null) {
        runningSettles.add(settled.future);
      }
    }
    if (runningSettles.isNotEmpty) {
      await Future.wait(runningSettles);
    }
  }

  Future<List<CollectionAnalysisJob>> _activeJobsForCapability(
    String profileId,
    CollectionAnalysisJobKind kind,
  ) async {
    final allJobs = <String, CollectionAnalysisJob>{
      for (final job in await _analysisRepository.getActiveAnalysisJobs(
        profileId: profileId,
      ))
        if (job.kind == kind) job.id: job,
      for (final job in _jobs.values)
        if (job.profileId == profileId && job.kind == kind) job.id: job,
    };
    final jobs = <String, CollectionAnalysisJob>{
      for (final job in allJobs.values)
        if (!_isTerminal(job.status)) job.id: job,
    };
    final jobsByScope = <String, List<CollectionAnalysisJob>>{};
    for (final job in jobs.values) {
      final scopeKey = jsonEncode(<Object>[
        job.kind.name,
        _canonicalRoots(job.rootDirectoryIds),
      ]);
      jobsByScope
          .putIfAbsent(scopeKey, () => <CollectionAnalysisJob>[])
          .add(job);
    }
    final result = <CollectionAnalysisJob>[];
    for (final scopedJobs in jobsByScope.values) {
      scopedJobs.sort(_compareRecoveryCheckpoint);
      result.add(scopedJobs.first);
      if (scopedJobs.length > 1) {
        await _retireDuplicateJobs(
          profileId,
          scopedJobs.skip(1).map((job) => job.id).toList(growable: false),
        );
      }
    }
    result.sort((first, second) {
      final firstRoots = jsonEncode(_canonicalRoots(first.rootDirectoryIds));
      final secondRoots = jsonEncode(_canonicalRoots(second.rootDirectoryIds));
      final scopeOrder = firstRoots.compareTo(secondRoots);
      return scopeOrder != 0
          ? scopeOrder
          : _compareRecoveryCheckpoint(first, second);
    });
    return result;
  }

  Future<void> _removeDerivedData(String profileId) async {
    await _peopleGrouping.clearAnalysis(profileId: profileId);
    await _clearSharedVisionCache?.call(profileId);
    await _cleanup.clearProfile(profileId: profileId);
    final removedJobIds = _jobs.values
        .where((job) => job.profileId == profileId)
        .map((job) => job.id)
        .toSet();
    _jobs.removeWhere((_, job) => job.profileId == profileId);
    _runtimeProgress.removeWhere((jobId, _) => removedJobIds.contains(jobId));
    _queue.removeWhere(removedJobIds.contains);
    _emit(profileId);
  }

  Future<void> _pauseEnabledCapabilities(String profileId) async {
    final current = await getSelection(profileId: profileId);
    final active = await _analysisRepository.getActiveAnalysisJobs(
      profileId: profileId,
    );
    if (current == null && active.isEmpty) {
      return;
    }
    final CollectionAnalysisSelection base =
        current ??
        CollectionAnalysisSelection(
          subjectsEnabled: active.any(
            (job) => job.kind == CollectionAnalysisJobKind.subjects,
          ),
          peopleEnabled: active.any(
            (job) => job.kind == CollectionAnalysisJobKind.people,
          ),
          rootDirectoryIds: active
              .expand((job) => job.rootDirectoryIds)
              .toSet()
              .toList(),
        );
    await saveSelection(
      profileId: profileId,
      selection: CollectionAnalysisSelection(
        subjectsEnabled: base.subjectsEnabled,
        peopleEnabled: base.peopleEnabled,
        subjectsPaused: base.subjectsPaused || base.subjectsEnabled,
        peoplePaused: base.peoplePaused || base.peopleEnabled,
        rootDirectoryIds: base.rootDirectoryIds,
      ),
    );
  }

  Future<void> _persistCapabilityPaused({
    required String profileId,
    required CollectionAnalysisJobKind kind,
    required bool paused,
    required List<String> fallbackRoots,
  }) async {
    final current = await getSelection(profileId: profileId);
    final active = await _analysisRepository.getActiveAnalysisJobs(
      profileId: profileId,
    );
    final CollectionAnalysisSelection base =
        current ??
        CollectionAnalysisSelection(
          subjectsEnabled:
              kind == CollectionAnalysisJobKind.subjects ||
              active.any(
                (job) => job.kind == CollectionAnalysisJobKind.subjects,
              ),
          peopleEnabled:
              kind == CollectionAnalysisJobKind.people ||
              active.any((job) => job.kind == CollectionAnalysisJobKind.people),
          rootDirectoryIds: fallbackRoots,
        );
    await saveSelection(
      profileId: profileId,
      selection: CollectionAnalysisSelection(
        subjectsEnabled: base.subjectsEnabled,
        peopleEnabled: base.peopleEnabled,
        subjectsPaused: kind == CollectionAnalysisJobKind.subjects
            ? paused
            : base.subjectsPaused,
        peoplePaused: kind == CollectionAnalysisJobKind.people
            ? paused
            : base.peoplePaused,
        rootDirectoryIds: base.rootDirectoryIds.isEmpty
            ? fallbackRoots
            : base.rootDirectoryIds,
      ),
    );
  }

  bool _isCapabilityPaused(
    CollectionAnalysisSelection selection,
    CollectionAnalysisJobKind kind,
  ) => switch (kind) {
    CollectionAnalysisJobKind.subjects => selection.subjectsPaused,
    CollectionAnalysisJobKind.people => selection.peoplePaused,
    CollectionAnalysisJobKind.reconciliation => false,
  };

  Future<CollectionAnalysisJob?> _loadJob(
    String profileId,
    String jobId,
  ) async {
    final cached = _jobs[jobId];
    if (cached != null) {
      return cached.profileId == profileId ? cached : null;
    }
    final loaded = await _analysisRepository.getAnalysisJob(
      profileId: profileId,
      jobId: jobId,
    );
    if (loaded != null) {
      _jobs[jobId] = loaded;
      _reportedJobs[jobId] = loaded;
    }
    return loaded;
  }

  StreamController<CollectionAnalysisProgress> _progressController(
    String profileId,
  ) => _progress.putIfAbsent(
    profileId,
    () => StreamController<CollectionAnalysisProgress>.broadcast(),
  );

  CollectionAnalysisProgress _snapshot(String profileId) =>
      CollectionAnalysisProgress(
        profileId: profileId,
        jobs: _visibleJobs(profileId).map(_toProgress).toList(growable: false),
      );

  List<CollectionAnalysisJob> _visibleJobs(String profileId) {
    final visibleByScope = <String, CollectionAnalysisJob>{};
    for (final job in _reportedJobs.values) {
      if (job.profileId != profileId) {
        continue;
      }
      final scopeKey = jsonEncode(<Object>[
        job.kind.name,
        _canonicalRoots(job.rootDirectoryIds),
      ]);
      final current = visibleByScope[scopeKey];
      if (current == null || _compareVisibleProgress(job, current) <= 0) {
        // Later inserted rows win exact ties when successive passes share a
        // timestamp due to clock or persistence precision.
        visibleByScope[scopeKey] = job;
      }
    }
    final visible = visibleByScope.values.toList();
    visible.sort((first, second) {
      final kindOrder = first.kind.name.compareTo(second.kind.name);
      if (kindOrder != 0) {
        return kindOrder;
      }
      final firstRoots = jsonEncode(_canonicalRoots(first.rootDirectoryIds));
      final secondRoots = jsonEncode(_canonicalRoots(second.rootDirectoryIds));
      return firstRoots.compareTo(secondRoots);
    });
    return visible;
  }

  int _compareVisibleProgress(
    CollectionAnalysisJob first,
    CollectionAnalysisJob second,
  ) {
    int rank(CollectionAnalysisJob job) {
      if (job.id == _runningJobId) {
        return 5;
      }
      if (_queue.contains(job.id)) {
        return 4;
      }
      return switch (job.status) {
        CollectionAnalysisJobStatus.running => 3,
        CollectionAnalysisJobStatus.queued => 2,
        CollectionAnalysisJobStatus.paused => 1,
        CollectionAnalysisJobStatus.completed ||
        CollectionAnalysisJobStatus.failed => 0,
      };
    }

    final rankOrder = rank(second).compareTo(rank(first));
    if (rankOrder != 0) {
      return rankOrder;
    }
    final updated = second.updatedAt.compareTo(first.updatedAt);
    if (updated != 0) {
      return updated;
    }
    final created = second.createdAt.compareTo(first.createdAt);
    if (created != 0) {
      return created;
    }
    if (rank(first) == 0 && rank(second) == 0) {
      return 0;
    }
    return _compareRecoveryCheckpoint(first, second);
  }

  void _emit(String profileId) {
    final controller = _progress[profileId];
    if (controller != null && !controller.isClosed) {
      controller.add(_snapshot(profileId));
    }
  }

  CollectionAnalysisJobProgress _toProgress(CollectionAnalysisJob job) =>
      CollectionAnalysisJobProgress(
        jobId: job.id,
        profileId: job.profileId,
        kind: job.kind,
        status: job.status,
        rootDirectoryIds: job.rootDirectoryIds,
        cursor: job.cursor,
        counters: _countersFor(job),
        currentPath: _runtimeProgress[job.id]?.currentPath,
        currentStage: _runtimeProgress[job.id]?.stage,
        totalEligible: _runtimeProgress[job.id]?.totalEligible,
        errorStage: job.errorStage,
        errorMessage: job.errorMessage,
      );

  void _setRuntimeProgress({
    required String jobId,
    String? currentPath,
    String? stage,
    int? totalEligible,
    bool clearCurrentPath = false,
  }) {
    final previous = _runtimeProgress[jobId];
    _runtimeProgress[jobId] = _JobRuntimeProgress(
      currentPath: clearCurrentPath
          ? null
          : currentPath ?? previous?.currentPath,
      stage: stage ?? previous?.stage,
      totalEligible: totalEligible ?? previous?.totalEligible,
    );
    final job = _jobs[jobId];
    if (job != null) {
      _emit(job.profileId);
    }
  }

  Future<int?> _countEligibleAssets(
    CollectionAnalysisJob job,
    _CoordinatorCancellation cancellation,
  ) async {
    var generation = _catalog.generation;
    var total = 0;
    LibraryCatalogCursor? cursor;
    while (!cancellation.isCancelled &&
        _activeProfileId == job.profileId &&
        !_disposed) {
      final page = await _catalog.pageVisibleMedia(
        profileId: job.profileId,
        rootDirectoryIds: job.rootDirectoryIds,
        after: cursor,
        limit: _catalogPageSize,
      );
      if (page.generation != generation) {
        generation = page.generation;
        total = 0;
        cursor = null;
        continue;
      }
      total += page.assets.where((asset) {
        return job.kind != CollectionAnalysisJobKind.people ||
            asset.type == MediaType.image;
      }).length;
      if (!page.hasMore || page.nextCursor == null) {
        return total;
      }
      cursor = page.nextCursor;
    }
    return null;
  }

  CollectionAnalysisCounters _countersFor(CollectionAnalysisJob job) =>
      CollectionAnalysisCounters(
        scanned: job.scannedCount,
        reused: job.reusedCount,
        failed: job.failedCount,
        excluded: job.excludedCount,
        noFace: job.noFaceCount,
        lowQuality: job.lowQualityCount,
      );

  CollectionAnalysisJob _copyJobWithCounters(
    CollectionAnalysisJob job,
    CollectionAnalysisCounters counters, {
    String? cursor,
    bool clearCursor = false,
    DateTime? updatedAt,
  }) => _copyJob(
    job,
    cursor: cursor,
    clearCursor: clearCursor,
    scannedCount: counters.scanned,
    reusedCount: counters.reused,
    failedCount: counters.failed,
    excludedCount: counters.excluded,
    noFaceCount: counters.noFace,
    lowQualityCount: counters.lowQuality,
    updatedAt: updatedAt,
  );

  CollectionAnalysisCounters _withPreparation(
    CollectionAnalysisCounters counters,
    MediaAnalysisPreparation preparation,
  ) => CollectionAnalysisCounters(
    scanned: counters.scanned + (preparation.wasCached ? 0 : 1),
    reused: counters.reused + (preparation.wasCached ? 1 : 0),
    failed: counters.failed,
    excluded: counters.excluded,
    noFace: counters.noFace,
    lowQuality: counters.lowQuality,
  );

  CollectionAnalysisCounters _withExcluded(
    CollectionAnalysisCounters counters,
  ) => CollectionAnalysisCounters(
    scanned: counters.scanned,
    reused: counters.reused,
    failed: counters.failed,
    excluded: counters.excluded + 1,
    noFace: counters.noFace,
    lowQuality: counters.lowQuality,
  );

  CollectionAnalysisCounters _withFailure(
    CollectionAnalysisCounters counters,
  ) => CollectionAnalysisCounters(
    scanned: counters.scanned,
    reused: counters.reused,
    failed: counters.failed + 1,
    excluded: counters.excluded,
    noFace: counters.noFace,
    lowQuality: counters.lowQuality,
  );

  CollectionAsset _toCollectionAsset(LibraryCatalogAsset media) =>
      CollectionAsset(
        mediaId: media.mediaId,
        path: media.path,
        revision: media.revision,
        type: media.type,
        size: media.size,
        lastModified: media.lastModified,
        directoryId: media.directoryId,
        tagIds: media.tagIds,
        bookmarkData: media.bookmarkData,
      );

  (int?, LibraryCatalogCursor?) _decodeCatalogCursor(String? cursor) {
    if (cursor == null || !cursor.startsWith('c:')) {
      return (null, null);
    }
    final parts = cursor.split(':');
    if (parts.length != 3) {
      return (null, null);
    }
    final generation = int.tryParse(parts[1]);
    final id = int.tryParse(parts[2]);
    if (generation == null || id == null) {
      return (null, null);
    }
    return (generation, LibraryCatalogCursor(id));
  }

  String _encodeCatalogCursor(int generation, LibraryCatalogCursor cursor) =>
      'c:$generation:${cursor.isarId}';

  String _issueStage(Object error, CollectionAnalysisJobKind kind) {
    if (error is MediaAnalysisProjectionPersistenceException) {
      return 'projection';
    }
    if (error is PeopleAnalysisException) {
      final code = error.code.toLowerCase();
      if (code.contains('model') || code.contains('unsupported')) {
        return 'people_capability';
      }
      if (code.contains('database') || code.contains('storage')) {
        return 'people_storage';
      }
      if (code.contains('index')) {
        return 'people_index';
      }
      return 'people';
    }
    if (error is MediaAnalysisSuppressedFailureException ||
        error is MediaAnalysisNativeFailure) {
      return 'vision';
    }
    if (error is MediaAnalysisFileUnavailableException) {
      return 'source';
    }
    return kind == CollectionAnalysisJobKind.people ? 'people' : 'vision';
  }

  bool _isOperationWideFailure(Object error) {
    if (error is PeopleAnalysisException) {
      final code = error.code.toLowerCase();
      return code.contains('model') ||
          code.contains('unsupported') ||
          code.contains('database') ||
          code.contains('storage') ||
          code.contains('index') ||
          code.contains('capability');
    }
    if (error is! MediaAnalysisNativeFailure) {
      return false;
    }
    final stage = error.stage?.toLowerCase() ?? '';
    return stage.contains('model') ||
        stage.contains('database') ||
        stage.contains('storage') ||
        stage.contains('index');
  }

  String _issueId(
    CollectionAnalysisJob job,
    String? assetId,
    String? revision,
    String stage,
  ) => sha256
      .convert(
        utf8.encode(
          '${job.profileId}\u0000${job.kind.name}\u0000$stage'
          '\u0000${assetId ?? ''}\u0000${revision ?? ''}',
        ),
      )
      .toString();

  List<String> _canonicalRoots(List<String> roots) =>
      roots.toSet().toList()..sort();

  bool _isTerminal(CollectionAnalysisJobStatus status) =>
      status == CollectionAnalysisJobStatus.completed ||
      status == CollectionAnalysisJobStatus.failed;

  void _enqueue(String jobId) {
    if (!_queue.contains(jobId)) {
      _queue.add(jobId);
    }
  }

  void _ensureNotDisposed() {
    if (_disposed) {
      throw StateError('Collection analysis coordinator is disposed.');
    }
  }

  CollectionAnalysisJob _copyJob(
    CollectionAnalysisJob job, {
    CollectionAnalysisJobStatus? status,
    List<String>? rootDirectoryIds,
    String? cursor,
    bool clearCursor = false,
    int? scannedCount,
    int? reusedCount,
    int? failedCount,
    int? excludedCount,
    int? noFaceCount,
    int? lowQualityCount,
    bool? retryFailed,
    String? errorStage,
    bool clearErrorStage = false,
    String? errorMessage,
    bool clearErrorMessage = false,
    DateTime? updatedAt,
  }) => CollectionAnalysisJob(
    id: job.id,
    profileId: job.profileId,
    kind: job.kind,
    status: status ?? job.status,
    rootDirectoryIds: rootDirectoryIds ?? job.rootDirectoryIds,
    cursor: clearCursor ? null : cursor ?? job.cursor,
    completedCount: job.completedCount,
    scannedCount: scannedCount ?? job.scannedCount,
    reusedCount: reusedCount ?? job.reusedCount,
    failedCount: failedCount ?? job.failedCount,
    excludedCount: excludedCount ?? job.excludedCount,
    noFaceCount: noFaceCount ?? job.noFaceCount,
    lowQualityCount: lowQualityCount ?? job.lowQualityCount,
    retryFailed: retryFailed ?? job.retryFailed,
    errorStage: clearErrorStage ? null : errorStage ?? job.errorStage,
    errorMessage: clearErrorMessage ? null : errorMessage ?? job.errorMessage,
    createdAt: job.createdAt,
    updatedAt: updatedAt ?? job.updatedAt,
  );
}

final class _CoordinatorCancellation implements MediaAnalysisCancellation {
  bool _cancelled = false;
  final Set<void Function()> _listeners = <void Function()>{};

  @override
  bool get isCancelled => _cancelled;

  @override
  void Function() addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  void cancel() {
    if (_cancelled) {
      return;
    }
    _cancelled = true;
    for (final listener in _listeners.toList(growable: false)) {
      listener();
    }
    _listeners.clear();
  }
}

final class _JobRuntimeProgress {
  const _JobRuntimeProgress({
    required this.currentPath,
    required this.stage,
    required this.totalEligible,
  });

  final String? currentPath;
  final String? stage;
  final int? totalEligible;
}

final class _OperationWideAnalysisFailure implements Exception {
  const _OperationWideAnalysisFailure(
    this.stage,
    this.message, {
    this.writeIssue = true,
  });

  final String stage;
  final String message;
  final bool writeIssue;
}
