import 'dart:async';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../duplicates/domain/entities/duplicate_scan_progress.dart';
import '../../../media_analysis/data/repositories/media_analysis_repository_impl.dart';
import '../../../media_analysis/domain/entities/media_analysis_preparation.dart';
import '../../../media_analysis/domain/entities/media_analysis_request.dart';
import '../../../media_analysis/domain/repositories/media_analysis_repository.dart';
import '../../../../shared/utils/bookmark_resolver.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../../media_library/domain/entities/directory_entity.dart';
import '../../../media_library/domain/repositories/directory_repository.dart';
import '../../../media_library/domain/repositories/media_repository.dart';
import '../../domain/entities/similar_media_descriptor.dart';
import '../../domain/entities/similar_media_history_snapshot.dart';
import '../../domain/entities/similar_media_issue.dart';
import '../../domain/entities/similar_media_match.dart';
import '../../domain/entities/similar_media_mode.dart';
import '../../domain/entities/similar_media_progress.dart';
import '../../domain/entities/similar_media_query.dart';
import '../../domain/entities/similar_media_search_result.dart';
import '../../domain/entities/similar_media_update.dart';
import '../../domain/repositories/similar_media_repository.dart';
import '../services/native_similar_media_bridge.dart';
import '../services/similar_media_cache_store.dart';
import '../services/similar_media_file_metadata_reader.dart';
import '../services/similar_media_history_store.dart';
import '../services/similar_media_scorer.dart';

/// Coordinates enumeration, descriptor reuse, native work, scoring, and
/// incremental result publication for one profile.
class SimilarMediaRepositoryImpl implements SimilarMediaRepository {
  SimilarMediaRepositoryImpl({
    required this.profileId,
    required MediaRepository mediaRepository,
    DirectoryRepository? directoryRepository,
    required SimilarMediaNativeBridge nativeBridge,
    required SimilarMediaCacheStore cacheStore,
    required SimilarMediaHistoryStore historyStore,
    SimilarMediaFileMetadataReader? metadataReader,
    MediaAnalysisRepository? mediaAnalysisRepository,
    SimilarMediaScorer scorer = const SimilarMediaScorer(),
    Uuid uuid = const Uuid(),
  }) : _mediaRepository = mediaRepository,
       _directoryRepository = directoryRepository,
       _nativeBridge = nativeBridge,
       _cacheStore = cacheStore,
       _historyStore = historyStore,
       _mediaAnalysisRepository =
           mediaAnalysisRepository ??
           MediaAnalysisRepositoryImpl(
             nativeBridge: nativeBridge,
             cache: cacheStore,
             metadataReader:
                 metadataReader ?? const LocalSimilarMediaFileMetadataReader(),
           ),
       _scorer = scorer,
       _uuid = uuid;

  final String profileId;
  final MediaRepository _mediaRepository;
  final DirectoryRepository? _directoryRepository;
  final SimilarMediaNativeBridge _nativeBridge;
  final SimilarMediaCacheStore _cacheStore;
  final SimilarMediaHistoryStore _historyStore;
  final MediaAnalysisRepository _mediaAnalysisRepository;
  final SimilarMediaScorer _scorer;
  final Uuid _uuid;

  @override
  String? get storageWarning =>
      _cacheStore.warningFor(profileId) ?? _historyStore.warningFor(profileId);

  @override
  Future<SimilarMediaSearchResult> search(
    SimilarMediaQuery query, {
    List<MediaEntity>? candidates,
    bool retryFailed = false,
    DuplicateScanCancellation? cancellation,
    void Function(SimilarMediaUpdate update)? onUpdate,
  }) async {
    if (cancellation?.isCancelled ?? false) {
      return _cancelledResult(query, 0);
    }
    if (query.source.media.cachedAssetId != null) {
      return _operationFailure(
        query,
        const SimilarMediaIssue(
          kind: SimilarMediaIssueKind.sourceUnavailable,
          message:
              'This linked source is no longer retained by this search. Choose a saved local media file.',
          retryable: false,
        ),
      );
    }

    final sourcePath = p.normalize(p.absolute(query.source.path));
    if (query.source.media.mediaType != MediaType.image &&
        query.source.media.mediaType != MediaType.video) {
      return _operationFailure(
        query,
        const SimilarMediaIssue(
          kind: SimilarMediaIssueKind.sourceUnavailable,
          message: 'Only image and video sources can be compared.',
          retryable: false,
        ),
      );
    }

    List<MediaEntity> library;
    try {
      library = candidates ?? await _mediaRepository.getAllMedia();
    } catch (error) {
      if (cancellation?.isCancelled ?? false) {
        return _cancelledResult(query, 0);
      }
      return _operationFailure(
        query,
        SimilarMediaIssue(
          kind: SimilarMediaIssueKind.enumerationFailure,
          message: 'Could not enumerate the media library: $error',
        ),
      );
    }
    if (cancellation?.isCancelled ?? false) {
      return _cancelledResult(query, 0);
    }

    final eligible = library
        .where(
          (media) =>
              (media.type == MediaType.image ||
                  media.type == MediaType.video) &&
              query.mediaTypes.contains(media.type) &&
              p.normalize(p.absolute(media.path)) != sourcePath,
        )
        .toList(growable: false);
    final directories = <DirectoryEntity>[];
    if (_directoryRepository != null) {
      try {
        directories.addAll(await _directoryRepository.getDirectories());
      } catch (error) {
        if (cancellation?.isCancelled ?? false) {
          return _cancelledResult(query, eligible.length);
        }
        return _operationFailure(
          query,
          SimilarMediaIssue(
            kind: SimilarMediaIssueKind.enumerationFailure,
            message: 'Could not enumerate library access grants: $error',
          ),
        );
      }
    }
    if (cancellation?.isCancelled ?? false) {
      return _cancelledResult(query, eligible.length);
    }
    final sourceBookmark =
        query.source.media.bookmarkData ??
        resolveBookmarkForPath(query.source.path, directories);
    if (sourceBookmark != query.source.media.bookmarkData) {
      query = query.copyWith(
        source: query.source.copyWith(
          media: query.source.media.copyWith(bookmarkData: sourceBookmark),
        ),
      );
    }
    final matches = <SimilarMediaMatch>[];
    final issues = <SimilarMediaIssue>[];
    final generation = _cacheStore.generationFor(profileId);
    var processed = 0;
    var cancelled = false;
    var operationFailed = false;

    SimilarMediaDescriptor sourceDescription;
    try {
      final preparedSource = await _descriptionForSource(
        query,
        bookmarkData: sourceBookmark,
        recipe: query.mode.recipe,
        generation: generation,
        retryFailed: retryFailed,
        cancellation: cancellation,
      );
      sourceDescription = preparedSource.descriptor;
      query = query.copyWith(
        source: query.source.copyWith(
          media: query.source.media.copyWith(
            size: preparedSource.metadata.size,
            lastModified: preparedSource.metadata.lastModified,
          ),
        ),
      );
    } on _SimilarMediaFileUnavailable catch (error) {
      return _operationFailure(
        query,
        SimilarMediaIssue(
          kind: SimilarMediaIssueKind.sourceUnavailable,
          message: error.message,
          mediaPath: error.path,
          retryable: true,
          stage: 'opening',
          createdAt: DateTime.now(),
        ),
      );
    } on _SuppressedFailure catch (error) {
      return _operationFailure(
        query,
        _suppressedIssue(error, mediaPath: query.source.path),
      );
    } on SimilarMediaNativeCancelledException {
      return _cancelledResult(query, eligible.length);
    } catch (error) {
      return _operationFailure(
        query,
        _nativeIssue(
          error,
          message: 'Could not describe the source: $error',
          mediaPath: query.source.path,
        ),
      );
    }

    if (cancellation?.isCancelled ?? false) {
      return _cancelledResult(query, eligible.length);
    }
    if (query.mode == SimilarMediaMode.subject &&
        !_scorer.hasConfidentSubject(sourceDescription)) {
      return _operationFailure(
        query,
        const SimilarMediaIssue(
          kind: SimilarMediaIssueKind.noConcept,
          message:
              'Vision did not recognize a confident subject or scene in the source.',
          retryable: false,
        ),
      );
    }

    for (final media in eligible) {
      if (cancellation?.isCancelled ?? false) {
        cancelled = true;
        break;
      }
      SimilarMediaMatch? match;
      SimilarMediaIssue? issue;
      var comparisonStarted = false;
      final resolvedCandidateBookmark =
          media.bookmarkData ?? resolveBookmarkForPath(media.path, directories);
      onUpdate?.call(
        SimilarMediaUpdate(
          progress: SimilarMediaProgress(
            processed: processed,
            total: eligible.length,
            currentMediaId: media.id,
            currentMediaName: media.name,
            currentMediaPath: media.path,
          ),
          matches: List<SimilarMediaMatch>.unmodifiable(matches),
          issues: List<SimilarMediaIssue>.unmodifiable(issues),
        ),
      );
      try {
        final preparedCandidate = await _descriptionForMedia(
          media,
          bookmarkData: resolvedCandidateBookmark,
          recipe: query.mode.recipe,
          timestampMs: null,
          generation: generation,
          retryFailed: retryFailed,
          cancellation: cancellation,
        );
        final resultMedia = media.copyWith(
          size: preparedCandidate.metadata.size,
          lastModified: preparedCandidate.metadata.lastModified,
          bookmarkData: resolvedCandidateBookmark,
        );
        final candidate = preparedCandidate.descriptor;
        if (query.mode == SimilarMediaMode.visual) {
          comparisonStarted = true;
          match = await _visualMatch(
            query,
            resultMedia,
            sourceDescription,
            candidate,
            cancellation,
          );
        } else {
          match = _subjectMatch(
            resultMedia,
            query,
            sourceDescription,
            candidate,
          );
        }
        if (cancellation?.isCancelled ?? false) {
          throw const SimilarMediaNativeCancelledException();
        }
      } on _SimilarMediaFileUnavailable catch (error) {
        issue = SimilarMediaIssue(
          kind: SimilarMediaIssueKind.sourceUnavailable,
          message: error.message,
          mediaId: media.id,
          mediaPath: error.path,
          retryable: true,
          stage: 'opening',
          createdAt: DateTime.now(),
        );
      } on _SuppressedFailure catch (error) {
        issue = _suppressedIssue(
          error,
          mediaId: media.id,
          mediaPath: media.path,
        );
      } on SimilarMediaNativeCancelledException {
        cancelled = true;
        break;
      } catch (error) {
        if (cancellation?.isCancelled ?? false) {
          cancelled = true;
          break;
        }
        if (comparisonStarted) {
          operationFailed = true;
          issue = _nativeIssue(
            error,
            message: 'Could not compare visual descriptors: $error',
          );
        } else {
          issue = _nativeIssue(
            error,
            message: 'Could not describe ${media.name}: $error',
            mediaId: media.id,
            mediaPath: media.path,
          );
        }
      }

      processed++;
      if (match != null) {
        matches.add(match);
        matches.sort(
          (first, second) => first.distance.compareTo(second.distance),
        );
        if (matches.length > query.resultLimit) {
          matches.removeRange(query.resultLimit, matches.length);
        }
      }
      if (issue != null) {
        issues.add(issue);
      }
      final progress = SimilarMediaProgress(
        processed: processed,
        total: eligible.length,
        currentMediaId: media.id,
        currentMediaName: media.name,
        currentMediaPath: media.path,
        storageWarning: storageWarning,
      );
      onUpdate?.call(
        SimilarMediaUpdate(
          progress: progress,
          matches: List<SimilarMediaMatch>.unmodifiable(matches),
          issues: List<SimilarMediaIssue>.unmodifiable(issues),
          match: match,
          issue: issue,
        ),
      );
      if (operationFailed) {
        break;
      }
    }

    final progress = SimilarMediaProgress(
      processed: processed,
      total: eligible.length,
      isComplete: !cancelled,
      isCancelled: cancelled,
      storageWarning: storageWarning,
    );
    return SimilarMediaSearchResult(
      query: query,
      matches: matches,
      issues: issues,
      progress: progress,
    );
  }

  Future<_PreparedDescription> _descriptionForSource(
    SimilarMediaQuery query, {
    String? bookmarkData,
    required String recipe,
    required int generation,
    required bool retryFailed,
    required DuplicateScanCancellation? cancellation,
  }) {
    final source = query.source.media;
    return _descriptionForPath(
      path: source.path,
      mediaType: source.mediaType,
      bookmarkData: bookmarkData ?? source.bookmarkData,
      recipe: recipe,
      timestampMs: query.source.timestampMs,
      generation: generation,
      retryFailed: retryFailed,
      cancellation: cancellation,
    );
  }

  Future<_PreparedDescription> _descriptionForMedia(
    MediaEntity media, {
    String? bookmarkData,
    required String recipe,
    required int? timestampMs,
    required int generation,
    required bool retryFailed,
    required DuplicateScanCancellation? cancellation,
  }) {
    return _descriptionForPath(
      path: media.path,
      mediaType: media.type,
      bookmarkData: bookmarkData ?? media.bookmarkData,
      recipe: recipe,
      timestampMs: timestampMs,
      generation: generation,
      retryFailed: retryFailed,
      cancellation: cancellation,
    );
  }

  Future<_PreparedDescription> _descriptionForPath({
    required String path,
    required MediaType mediaType,
    required String? bookmarkData,
    required String recipe,
    required int? timestampMs,
    required int generation,
    required bool retryFailed,
    required DuplicateScanCancellation? cancellation,
  }) async {
    try {
      final preparation = await _mediaAnalysisRepository.prepare(
        MediaAnalysisRequest(
          profileId: profileId,
          path: path,
          mediaType: mediaType,
          bookmarkData: bookmarkData,
          recipe: recipe,
          timestampMs: timestampMs,
          retryFailed: retryFailed,
          cacheGeneration: generation,
        ),
        cancellation: cancellation == null
            ? null
            : _SimilarMediaCancellationAdapter(cancellation),
      );
      return _PreparedDescription(
        preparation.description,
        SimilarMediaFileMetadata(
          size: preparation.metadata.size,
          lastModified: preparation.metadata.lastModified,
        ),
      );
    } on MediaAnalysisFileUnavailableException catch (error) {
      throw _SimilarMediaFileUnavailable(error.path, error.message);
    } on MediaAnalysisSuppressedFailureException catch (error) {
      throw _SuppressedFailure(error.failure);
    } on MediaAnalysisCancelledException {
      throw const SimilarMediaNativeCancelledException();
    } catch (error) {
      if (cancellation?.isCancelled ?? false) {
        throw const SimilarMediaNativeCancelledException();
      }
      rethrow;
    }
  }

  Future<SimilarMediaMatch> _visualMatch(
    SimilarMediaQuery query,
    MediaEntity media,
    SimilarMediaDescriptor source,
    SimilarMediaDescriptor candidate,
    DuplicateScanCancellation? cancellation,
  ) async {
    if (cancellation?.isCancelled ?? false) {
      throw const SimilarMediaNativeCancelledException();
    }
    final requestId = 'similar-compare-${_uuid.v4()}';
    final removeCancellationListener = cancellation?.addListener(
      () => _cancelNative(requestId),
    );
    try {
      if (cancellation?.isCancelled ?? false) {
        throw const SimilarMediaNativeCancelledException();
      }
      final comparison = await _nativeBridge.compareVisualDescriptors(
        requestId: requestId,
        sourceDescriptors: source.visualDescriptors,
        candidateDescriptors: candidate.visualDescriptors,
      );
      if (cancellation?.isCancelled ?? false) {
        throw const SimilarMediaNativeCancelledException();
      }
      return SimilarMediaMatch(
        media: media,
        distance: comparison.bestDistance,
        sourceTimestampMs:
            _timestampAt(source, comparison.sourceIndex) ??
            query.source.timestampMs,
        candidateTimestampMs: _timestampAt(
          candidate,
          comparison.candidateIndex,
        ),
        sourceDurationMs: source.durationMs,
        candidateDurationMs: candidate.durationMs,
      );
    } finally {
      removeCancellationListener?.call();
    }
  }

  SimilarMediaMatch? _subjectMatch(
    MediaEntity media,
    SimilarMediaQuery query,
    SimilarMediaDescriptor source,
    SimilarMediaDescriptor candidate,
  ) {
    final score = _scorer.subjectScore(source, candidate);
    if (score == null) {
      return null;
    }
    return SimilarMediaMatch(
      media: media,
      distance: score.distance,
      score: score.similarity,
      sourceTimestampMs:
          _timestampAt(source, score.sourceFrameIndex) ??
          query.source.timestampMs,
      candidateTimestampMs: _timestampAt(candidate, score.candidateFrameIndex),
      sourceDurationMs: source.durationMs,
      candidateDurationMs: candidate.durationMs,
      sharedSubjects: score.sharedSubjects,
    );
  }

  int? _timestampAt(SimilarMediaDescriptor descriptor, int index) {
    if (index < 0 || index >= descriptor.frameTimestampsMs.length) {
      return null;
    }
    return descriptor.frameTimestampsMs[index];
  }

  void _cancelNative(String requestId) {
    unawaited(_cancelNativeRequest(requestId));
  }

  Future<void> _cancelNativeRequest(String requestId) async {
    try {
      await _nativeBridge.cancel(requestId);
    } catch (_) {
      // Cancellation is best effort and must not replace the original result.
    }
  }

  SimilarMediaIssue _nativeIssue(
    Object error, {
    required String message,
    String? mediaId,
    String? mediaPath,
  }) {
    final native = error is SimilarMediaNativeException ? error : null;
    return SimilarMediaIssue(
      kind: SimilarMediaIssueKind.nativeFailure,
      message: message,
      mediaId: mediaId,
      mediaPath: mediaPath,
      createdAt: DateTime.now(),
      stage: native?.stage,
      nativeErrorDomain: native?.nativeErrorDomain,
      nativeErrorCode: native?.nativeErrorCode,
      diagnosticDetails: native?.diagnosticDetails,
    );
  }

  SimilarMediaIssue _suppressedIssue(
    _SuppressedFailure failure, {
    String? mediaId,
    String? mediaPath,
  }) {
    final cached = failure.failure;
    return SimilarMediaIssue(
      kind: SimilarMediaIssueKind.nativeFailure,
      message: cached.message,
      mediaId: mediaId,
      mediaPath: mediaPath,
      wasPreviouslySuppressed: true,
      isNew: false,
      createdAt: cached.attemptedAt,
      stage: cached.stage,
      nativeErrorDomain: cached.nativeErrorDomain,
      nativeErrorCode: cached.nativeErrorCode,
      diagnosticDetails: cached.diagnosticDetails,
    );
  }

  SimilarMediaSearchResult _operationFailure(
    SimilarMediaQuery query,
    SimilarMediaIssue issue,
  ) {
    return SimilarMediaSearchResult(
      query: query,
      matches: const <SimilarMediaMatch>[],
      issues: <SimilarMediaIssue>[issue],
      progress: SimilarMediaProgress(
        processed: 0,
        total: 0,
        isComplete: true,
        storageWarning: storageWarning,
      ),
    );
  }

  SimilarMediaSearchResult _cancelledResult(
    SimilarMediaQuery query,
    int total,
  ) {
    return SimilarMediaSearchResult(
      query: query,
      matches: const <SimilarMediaMatch>[],
      issues: const <SimilarMediaIssue>[],
      progress: SimilarMediaProgress(
        processed: 0,
        total: total,
        isCancelled: true,
        storageWarning: storageWarning,
      ),
    );
  }

  @override
  Future<List<SimilarMediaHistorySnapshot>> loadHistory(String profileId) {
    return _historyStore.load(profileId);
  }

  @override
  Future<void> saveHistory(
    SimilarMediaHistorySnapshot snapshot, {
    int limit = 20,
  }) {
    return _historyStore.save(snapshot, limit: limit);
  }

  @override
  Future<void> clearHistory(String profileId) => _historyStore.clear(profileId);

  @override
  Future<SimilarMediaMode?> loadLastMode(String profileId) =>
      _historyStore.loadLastMode(profileId);

  @override
  Future<void> saveLastMode(String profileId, SimilarMediaMode mode) =>
      _historyStore.saveLastMode(profileId, mode);
}

class _SuppressedFailure implements Exception {
  const _SuppressedFailure(this.failure);

  final SimilarMediaCachedFailure failure;
}

class _SimilarMediaFileUnavailable implements Exception {
  const _SimilarMediaFileUnavailable(this.path, this.message);

  final String path;
  final String message;
}

class _PreparedDescription {
  const _PreparedDescription(this.descriptor, this.metadata);

  final SimilarMediaDescriptor descriptor;
  final SimilarMediaFileMetadata metadata;
}

class _SimilarMediaCancellationAdapter implements MediaAnalysisCancellation {
  const _SimilarMediaCancellationAdapter(this.cancellation);

  final DuplicateScanCancellation cancellation;

  @override
  bool get isCancelled => cancellation.isCancelled;

  @override
  void Function() addListener(void Function() listener) =>
      cancellation.addListener(listener);
}
