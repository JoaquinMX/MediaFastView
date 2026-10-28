import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';

/// Capabilities explicitly selected by a profile owner for analysis.
enum CollectionAnalysisCapability { subjects, people }

/// The user-confirmed roots and analyses for one opt-in scan.
class CollectionAnalysisSelection {
  const CollectionAnalysisSelection({
    this.subjectsEnabled = false,
    this.peopleEnabled = false,
    this.subjectsPaused = false,
    this.peoplePaused = false,
    this.rootDirectoryIds = const <String>[],
  });

  final bool subjectsEnabled;
  final bool peopleEnabled;
  final bool subjectsPaused;
  final bool peoplePaused;
  final List<String> rootDirectoryIds;

  bool get hasEnabledCapability => subjectsEnabled || peopleEnabled;
}

/// Durable per-file counts shown while an analysis job is running.
class CollectionAnalysisCounters {
  const CollectionAnalysisCounters({
    this.scanned = 0,
    this.reused = 0,
    this.failed = 0,
    this.excluded = 0,
    this.noFace = 0,
    this.lowQuality = 0,
  });

  final int scanned;
  final int reused;
  final int failed;
  final int excluded;
  final int noFace;
  final int lowQuality;

  CollectionAnalysisCounters operator +(CollectionAnalysisCounters other) =>
      CollectionAnalysisCounters(
        scanned: scanned + other.scanned,
        reused: reused + other.reused,
        failed: failed + other.failed,
        excluded: excluded + other.excluded,
        noFace: noFace + other.noFace,
        lowQuality: lowQuality + other.lowQuality,
      );
}

/// Progress for one persisted analysis or reconciliation job.
class CollectionAnalysisJobProgress {
  const CollectionAnalysisJobProgress({
    required this.jobId,
    required this.profileId,
    required this.kind,
    required this.status,
    required this.rootDirectoryIds,
    required this.counters,
    this.cursor,
    this.currentPath,
    this.currentStage,
    this.totalEligible,
    this.errorStage,
    this.errorMessage,
  });

  final String jobId;
  final String profileId;
  final CollectionAnalysisJobKind kind;
  final CollectionAnalysisJobStatus status;
  final List<String> rootDirectoryIds;
  final String? cursor;
  final String? currentPath;
  final String? currentStage;
  final int? totalEligible;
  final CollectionAnalysisCounters counters;
  final String? errorStage;
  final String? errorMessage;
}

/// App-scoped progress snapshot for one profile.
class CollectionAnalysisProgress {
  const CollectionAnalysisProgress({
    required this.profileId,
    required this.jobs,
  });

  final String profileId;
  final List<CollectionAnalysisJobProgress> jobs;

  bool get isWorking =>
      jobs.any((job) => job.status == CollectionAnalysisJobStatus.running);

  CollectionAnalysisCounters get totals => jobs.fold(
    const CollectionAnalysisCounters(),
    (total, job) => total + job.counters,
  );
}

/// Coordinates explicit analysis, pause/retry, and restart recovery.
abstract interface class CollectionAnalysisCoordinator {
  /// Publishes immutable profile-scoped job snapshots.
  Stream<CollectionAnalysisProgress> watchProgress(String profileId);

  /// Starts only the capabilities explicitly selected by the user.
  Future<List<String>> start({
    required String profileId,
    required CollectionAnalysisSelection selection,
  });

  /// Loads the profile's explicitly saved capabilities and root selection.
  Future<CollectionAnalysisSelection?> getSelection({
    required String profileId,
  });

  /// Persists opt-in state without starting or resuming any work.
  Future<void> saveSelection({
    required String profileId,
    required CollectionAnalysisSelection selection,
  });

  Future<void> pause({required String profileId, required String jobId});

  Future<void> resume({required String profileId, required String jobId});

  /// Explicitly retries previously suppressed per-file failures.
  Future<void> retryFailed({required String profileId, required String jobId});

  /// Restores persisted work without starting a new scan or resuming user-pause.
  Future<void> restorePersistedJobs({required String profileId});

  /// Cancels and awaits only this profile's active file operation.
  Future<void> cancelProfile({required String profileId});

  /// Clears recomputable data but retains opt-in, organization, and decisions.
  Future<void> clearAnalysis({required String profileId});

  /// Clears derived state and starts a new scan from saved opt-in only.
  Future<List<String>> rebuildAnalysis({required String profileId});

  /// Clears analysis-owned profile data without deleting organization records.
  Future<void> deleteProfile({required String profileId});

  /// Checkpoints and cancels work for the old profile before activating another.
  Future<void> switchProfile(String? profileId);

  /// Coalesces mutations into a follow-up pass for an already opted-in profile.
  Future<void> notifyCatalogChanged({
    required String profileId,
    required CollectionAnalysisSelection selection,
  });

  /// Checkpoints and cancels all in-flight work without deleting job history.
  Future<void> dispose();

  /// Remaps saved roots after directory identity reconciliation.
  ///
  /// Affected running work is checkpointed and held queued until the catalog
  /// publishes the completed directory move. User-selected pause state is
  /// preserved.
  Future<void> remapDirectoryScopeIds(Map<String, String> oldToNewMap);
}
