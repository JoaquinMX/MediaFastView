import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../media_library/domain/entities/media_entity.dart';

import '../../domain/entities/media_analysis_cache_entry.dart';
import '../../domain/entities/media_analysis_description.dart';
import '../../domain/entities/media_analysis_preparation.dart';
import '../../domain/entities/media_analysis_request.dart';
import '../../domain/repositories/media_analysis_cache.dart';
import '../../domain/repositories/media_analysis_file_metadata_reader.dart';
import '../../domain/repositories/media_analysis_native_bridge.dart';
import '../../domain/repositories/media_analysis_repository.dart';
import '../services/media_analysis_inference_scheduler.dart';

/// Coordinates cache reuse, Vision preparation, cancellation, and projections.
class MediaAnalysisRepositoryImpl implements MediaAnalysisRepository {
  static const int _requiredProjectionDeliveryAttempts = 3;
  static const Duration _projectionRetryDelay = Duration(milliseconds: 20);

  MediaAnalysisRepositoryImpl({
    required MediaAnalysisNativeBridge nativeBridge,
    required MediaAnalysisCache cache,
    required MediaAnalysisFileMetadataReader metadataReader,
    MediaAnalysisProjectionSink? projectionSink,
    MediaAnalysisProjectionIdentityResolver? projectionIdentityResolver,
    MediaAnalysisInferenceScheduler? scheduler,
    Uuid uuid = const Uuid(),
  }) : _nativeBridge = nativeBridge,
       _cache = cache,
       _metadataReader = metadataReader,
       _projectionSink = projectionSink,
       _projectionIdentityResolver = projectionIdentityResolver,
       _scheduler = scheduler ?? MediaAnalysisInferenceScheduler.shared,
       _uuid = uuid;

  final MediaAnalysisNativeBridge _nativeBridge;
  final MediaAnalysisCache _cache;
  final MediaAnalysisFileMetadataReader _metadataReader;
  final MediaAnalysisProjectionSink? _projectionSink;
  final MediaAnalysisProjectionIdentityResolver? _projectionIdentityResolver;
  final MediaAnalysisInferenceScheduler _scheduler;
  final Uuid _uuid;
  final Map<_InFlightKey, _SharedPreparation> _inFlight = {};
  final Map<String, _PendingProjection> _pendingProjections = {};
  Future<void>? _pendingProjectionsDrain;

  @override
  String? get storageWarning => _cache.storageWarning;

  @override
  Future<MediaAnalysisPreparation> prepare(
    MediaAnalysisRequest request, {
    MediaAnalysisCancellation? cancellation,
    MediaAnalysisPriority priority = MediaAnalysisPriority.foreground,
  }) async {
    if (request.requireProjectionPersistence && request.timestampMs != null) {
      throw ArgumentError.value(
        request.timestampMs,
        'timestampMs',
        'Required subject projection persistence only supports full-asset '
            'analysis.',
      );
    }
    if ((cancellation?.isCancelled ?? false) ||
        !_isCurrent(request.isStillCurrent)) {
      throw const MediaAnalysisCancelledException();
    }
    final normalizedPath = p.normalize(p.absolute(request.path));
    final key = _inFlightKey(request, normalizedPath);
    final task = _inFlight.putIfAbsent(
      key,
      () => _SharedPreparation(key: key, priority: priority),
    );
    final subscriberId = task.addSubscriber(request.isStillCurrent);
    if (priority == MediaAnalysisPriority.foreground) {
      task.priority = MediaAnalysisPriority.foreground;
    }
    if (!task.isStarted) {
      task.isStarted = true;
      final future = _prepareUnshared(
        request,
        normalizedPath,
        cancellation: task.cancellation,
        priority: () => task.priority,
        isStillCurrent: task.hasCurrentSubscriber,
      );
      task.future = future;
      unawaited(
        future.then<void>(
          (_) {
            task.isCompleted = true;
            _removeCompletedTask(key, task);
          },
          onError: (Object _, StackTrace __) {
            task.isCompleted = true;
            _removeCompletedTask(key, task);
          },
        ),
      );
    }

    final cancelled = Completer<void>();
    var isDetached = false;
    var waitForTaskAfterCancellation = false;
    bool detachSubscriber() {
      if (isDetached) {
        return false;
      }
      isDetached = true;
      final isLastSubscriber = task.removeSubscriber(subscriberId);
      if (isLastSubscriber && !task.isCompleted) {
        task.cancellation.cancel();
        _removeCompletedTask(key, task);
      }
      return isLastSubscriber;
    }

    void cancelSubscriber() {
      waitForTaskAfterCancellation = detachSubscriber() && !task.isCompleted;
      if (!cancelled.isCompleted) {
        cancelled.complete();
      }
    }

    final removeCancellationListener = cancellation?.addListener(
      cancelSubscriber,
    );
    if (cancellation?.isCancelled ?? false) {
      cancelSubscriber();
    }
    try {
      final sharedFuture = task.future!;
      final result = cancellation == null
          ? await sharedFuture
          : await Future.any(<Future<MediaAnalysisPreparation>>[
              sharedFuture,
              cancelled.future.then<MediaAnalysisPreparation>((_) async {
                if (waitForTaskAfterCancellation) {
                  try {
                    await task.future;
                  } catch (_) {
                    // Cancellation remains the outcome for this subscriber.
                  }
                }
                throw const MediaAnalysisCancelledException();
              }),
            ]);
      if ((cancellation?.isCancelled ?? false) ||
          !_isCurrent(request.isStillCurrent)) {
        throw const MediaAnalysisCancelledException();
      }
      // Reuse the shared preparation when this subscriber passed the exact
      // request instance that produced it; otherwise re-key the result to
      // this subscriber's request without copying description/metadata.
      final MediaAnalysisPreparation preparation;
      if (identical(result.request, request)) {
        preparation = result;
      } else {
        preparation = MediaAnalysisPreparation(
          request: request,
          description: result.description,
          metadata: result.metadata,
          fingerprint: result.fingerprint,
          wasCached: result.wasCached,
        );
      }
      bool isSubscriberCurrent() =>
          !(cancellation?.isCancelled ?? false) &&
          _isCurrent(request.isStillCurrent);
      // Frame queries never persist projections: skip projection-only
      // wrappers entirely.
      if (request.timestampMs != null) {
        if (!isSubscriberCurrent()) {
          throw const MediaAnalysisCancelledException();
        }
        return preparation;
      }
      final sink = _projectionSink;
      if (sink == null) {
        // Matches _deliverProjection's absent-sink behavior without building
        // guarded resolver views or touching the source again.
        if (request.requireProjectionPersistence &&
            _hasStableProjectionIdentity(request)) {
          throw const MediaAnalysisProjectionPersistenceException(
            'No subject projection store is available.',
          );
        }
        if (!isSubscriberCurrent()) {
          throw const MediaAnalysisCancelledException();
        }
        return preparation;
      }
      final resolver = _projectionIdentityResolver;
      if (resolver == null) {
        // Request-derived identity path: no guarded request/preparation
        // copies needed; the shared normalized path already covers the
        // identity path check inside the helper.
        await _deliverRequestDerivedProjection(
          preparation,
          normalizedPath,
          isSubscriberCurrent,
        );
        if (!isSubscriberCurrent()) {
          throw const MediaAnalysisCancelledException();
        }
        return preparation;
      }
      final projectionRequest = request.copyWith(
        isStillCurrent: isSubscriberCurrent,
      );
      await _deliverProjection(
        MediaAnalysisPreparation(
          request: projectionRequest,
          description: preparation.description,
          metadata: preparation.metadata,
          fingerprint: preparation.fingerprint,
          wasCached: preparation.wasCached,
        ),
        normalizedPath,
      );
      if (!isSubscriberCurrent()) {
        throw const MediaAnalysisCancelledException();
      }
      return preparation;
    } catch (error, stackTrace) {
      if ((cancellation?.isCancelled ?? false) ||
          !_isCurrent(request.isStillCurrent)) {
        throw const MediaAnalysisCancelledException();
      }
      Error.throwWithStackTrace(error, stackTrace);
    } finally {
      removeCancellationListener?.call();
      detachSubscriber();
    }
  }

  @override
  Future<MediaAnalysisReconciliationResult> reconcilePage(
    Iterable<MediaAnalysisRequest> requests, {
    MediaAnalysisCancellation? cancellation,
  }) async {
    var processed = 0;
    var cancelled = false;
    final failures = <Object>[];
    for (final request in requests) {
      if (cancellation?.isCancelled ?? false) {
        cancelled = true;
        break;
      }
      try {
        await prepare(
          request,
          cancellation: cancellation,
          priority: MediaAnalysisPriority.background,
        );
      } on MediaAnalysisCancelledException {
        cancelled = true;
        break;
      } on MediaAnalysisNativeCancelled {
        cancelled = true;
        break;
      } catch (error) {
        failures.add(error);
      }
      processed++;
    }
    return MediaAnalysisReconciliationResult(
      processed: processed,
      failures: List<Object>.unmodifiable(failures),
      isCancelled: cancelled,
    );
  }

  // Best effort: a joiner that waited on an in-flight drain runs at most one
  // extra bounded drain pass for entries inserted after that drain's snapshot.
  @override
  Future<void> retryPendingProjections() async {
    final ongoing = _pendingProjectionsDrain;
    if (ongoing != null) {
      await ongoing;
      if (_pendingProjections.isEmpty) {
        return;
      }
      final next = _pendingProjectionsDrain;
      if (next != null) {
        await next;
        return;
      }
      final followUp = _drainPendingProjections();
      _pendingProjectionsDrain = followUp;
      try {
        await followUp;
      } finally {
        if (identical(_pendingProjectionsDrain, followUp)) {
          _pendingProjectionsDrain = null;
        }
      }
      return;
    }
    final drain = _drainPendingProjections();
    _pendingProjectionsDrain = drain;
    try {
      await drain;
    } finally {
      if (identical(_pendingProjectionsDrain, drain)) {
        _pendingProjectionsDrain = null;
      }
    }
  }

  Future<void> _drainPendingProjections() async {
    final sink = _projectionSink;
    if (sink == null || _pendingProjections.isEmpty) {
      return;
    }
    for (final entry in _pendingProjections.entries.toList()) {
      try {
        if (!_isCurrent(entry.value.isStillCurrent)) {
          if (identical(_pendingProjections[entry.key], entry.value)) {
            _pendingProjections.remove(entry.key);
          }
          continue;
        }
        await sink.upsert(entry.value.projection);
        if (identical(
          _pendingProjections[entry.key]?.projection,
          entry.value.projection,
        )) {
          _pendingProjections.remove(entry.key);
        }
      } catch (_) {
        // The cache remains the restart source for the next catalog page.
      }
    }
  }

  Future<MediaAnalysisPreparation> _prepareUnshared(
    MediaAnalysisRequest request,
    String normalizedPath, {
    required _AnalysisCancellation cancellation,
    required MediaAnalysisPriority Function() priority,
    required bool Function() isStillCurrent,
  }) async {
    _checkPreparationCurrent(cancellation, isStillCurrent);
    MediaAnalysisFileMetadata? metadata;
    try {
      metadata = await _metadataReader.read(
        path: normalizedPath,
        bookmarkData: request.bookmarkData,
      );
    } catch (error) {
      _checkPreparationCurrent(cancellation, isStillCurrent);
      throw MediaAnalysisFileUnavailableException(
        request.path,
        'Could not access "${request.path}" to verify its current contents: $error',
      );
    }
    _checkPreparationCurrent(cancellation, isStillCurrent);
    if (metadata == null) {
      throw MediaAnalysisFileUnavailableException(
        request.path,
        'The media file is no longer available at "${request.path}". Choose the file again.',
      );
    }
    final fingerprint = mediaAnalysisFingerprint(
      size: metadata.size,
      lastModified: metadata.lastModified,
      timestampMs: request.timestampMs,
    );
    final cached = await _cache.readDescription(
      profileId: request.profileId,
      path: normalizedPath,
      fingerprint: fingerprint,
      timestampMs: request.timestampMs,
      recipe: request.recipe,
    );
    _checkPreparationCurrent(cancellation, isStillCurrent);
    if (cached != null) {
      return MediaAnalysisPreparation(
        request: request,
        description: cached.descriptor,
        metadata: metadata,
        fingerprint: fingerprint,
        wasCached: true,
      );
    }
    if (!request.retryFailed) {
      final previousFailure = await _cache.readFailure(
        profileId: request.profileId,
        path: normalizedPath,
        fingerprint: fingerprint,
        timestampMs: request.timestampMs,
        recipe: request.recipe,
      );
      _checkPreparationCurrent(cancellation, isStillCurrent);
      if (previousFailure != null) {
        throw MediaAnalysisSuppressedFailureException(previousFailure);
      }
    }

    final requestId = 'analysis-${_uuid.v4()}';
    try {
      final description = await _scheduler.run<MediaAnalysisDescription>(
        priority: priority,
        cancellation: cancellation,
        action: () => _describe(
          requestId: requestId,
          request: request,
          path: normalizedPath,
          cancellation: cancellation,
        ),
      );
      _checkPreparationCurrent(cancellation, isStillCurrent);
      _validateDescription(description);
      await _ensureCurrentSource(
        normalizedPath: normalizedPath,
        request: request,
        metadata: metadata,
        cancellation: cancellation,
        isStillCurrent: isStillCurrent,
      );
      await _cache.writeDescription(
        profileId: request.profileId,
        description: MediaAnalysisCachedDescription(
          path: normalizedPath,
          fingerprint: fingerprint,
          recipe: request.recipe,
          timestampMs: request.timestampMs,
          descriptor: description,
        ),
        expectedGeneration: request.cacheGeneration,
        isStillValid: () => !cancellation.isCancelled && isStillCurrent(),
      );
      _checkPreparationCurrent(cancellation, isStillCurrent);
      return MediaAnalysisPreparation(
        request: request,
        description: description,
        metadata: metadata,
        fingerprint: fingerprint,
        wasCached: false,
      );
    } catch (error) {
      if (error is MediaAnalysisNativeCancelled ||
          error is MediaAnalysisCancelledException ||
          cancellation.isCancelled) {
        unawaited(_cancelNative(requestId));
        throw const MediaAnalysisCancelledException();
      }
      if (error is MediaAnalysisFileUnavailableException) {
        rethrow;
      }
      final native = error is MediaAnalysisNativeFailure ? error : null;
      try {
        await _cache.writeFailure(
          profileId: request.profileId,
          failure: MediaAnalysisCachedFailure(
            path: normalizedPath,
            fingerprint: fingerprint,
            message: error.toString(),
            attemptedAt: DateTime.now(),
            recipe: request.recipe,
            timestampMs: request.timestampMs,
            stage: native?.stage,
            nativeErrorDomain: native?.nativeErrorDomain,
            nativeErrorCode: native?.nativeErrorCode,
            diagnosticDetails: native?.diagnosticDetails,
          ),
          expectedGeneration: request.cacheGeneration,
          isStillValid: () => !cancellation.isCancelled && isStillCurrent(),
        );
      } catch (_) {
        // Preserve the native error even when the disk cache cannot write.
      }
      _checkPreparationCurrent(cancellation, isStillCurrent);
      rethrow;
    }
  }

  Future<MediaAnalysisDescription> _describe({
    required String requestId,
    required MediaAnalysisRequest request,
    required String path,
    required _AnalysisCancellation cancellation,
  }) async {
    _checkCancelled(cancellation);
    final removeCancellationListener = cancellation.addListener(
      () => unawaited(_cancelNative(requestId)),
    );
    try {
      final description = await _nativeBridge.describeMedia(
        requestId: requestId,
        path: path,
        bookmarkData: request.bookmarkData,
        mediaType: request.mediaType,
        timestampMs: request.timestampMs,
      );
      _checkCancelled(cancellation);
      if (description.recipe != request.recipe) {
        throw FormatException(
          'Native recipe ${description.recipe} does not match the requested '
          'recipe ${request.recipe}.',
        );
      }
      return description;
    } finally {
      removeCancellationListener();
    }
  }

  Future<void> _deliverProjection(
    MediaAnalysisPreparation preparation,
    String normalizedRequestPath,
  ) async {
    final request = preparation.request;
    if (request.timestampMs != null) {
      return;
    }
    final requiresPersistence =
        request.requireProjectionPersistence &&
        _hasStableProjectionIdentity(request);
    final sink = _projectionSink;
    if (sink == null) {
      if (requiresPersistence) {
        throw const MediaAnalysisProjectionPersistenceException(
          'No subject projection store is available.',
        );
      }
      return;
    }
    final resolver = _projectionIdentityResolver;
    MediaAnalysisProjectionIdentity? identity;
    Object? identityError;
    final identityAttempts = requiresPersistence
        ? _requiredProjectionDeliveryAttempts
        : 1;
    for (var attempt = 0; attempt < identityAttempts; attempt++) {
      if (!_isCurrent(request.isStillCurrent)) {
        return;
      }
      try {
        identity = resolver == null
            ? _identityFromRequest(request)
            : await resolver(request, preparation);
        identityError = null;
        break;
      } catch (error) {
        identityError = error;
        if (!_isCurrent(request.isStillCurrent)) {
          break;
        }
        if (attempt + 1 < identityAttempts) {
          await Future<void>.delayed(_projectionRetryDelay);
        }
      }
    }
    if (identityError != null) {
      if (requiresPersistence && _isCurrent(request.isStillCurrent)) {
        throw MediaAnalysisProjectionPersistenceException(
          'Could not resolve the indexed subject projection identity: '
          '$identityError',
        );
      }
      // Catalog lookup can recover on a later page without Vision inference.
      return;
    }
    if (identity == null ||
        identity.assetId.isEmpty ||
        identity.mediaId.isEmpty ||
        identity.revision.isEmpty ||
        (request.revision != null && request.revision != identity.revision) ||
        (identity.path != request.path &&
            p.normalize(p.absolute(identity.path)) != normalizedRequestPath)) {
      return;
    }
    bool isStillCurrent() =>
        _isCurrent(request.isStillCurrent) &&
        _isCurrent(identity!.isStillCurrent);
    if (!isStillCurrent()) {
      return;
    }
    final projection = MediaAnalysisProjection(
      profileId: request.profileId,
      assetId: identity.assetId,
      mediaId: identity.mediaId,
      revision: identity.revision,
      path: request.path,
      fingerprint: preparation.fingerprint,
      recipe: request.recipe,
      description: preparation.description,
    );
    await _persistProjection(
      projection: projection,
      requiresPersistence: requiresPersistence,
      preparation: preparation,
      normalizedRequestPath: normalizedRequestPath,
      isStillCurrent: isStillCurrent,
    );
  }

  /// Request-derived projection path for the common no-resolver case.
  ///
  /// Mirrors [_deliverProjection]'s resolver-null behavior without guarded
  /// request/preparation copies and without re-normalizing the identity
  /// path: [_identityFromRequest] reuses `request.path` by construction, so
  /// the shared [normalizedRequestPath] already covers the path check.
  /// The subscriber [isStillCurrent] guard already implies the
  /// request-derived identity guard (same callback plus cancellation).
  Future<void> _deliverRequestDerivedProjection(
    MediaAnalysisPreparation preparation,
    String normalizedRequestPath,
    bool Function() isStillCurrent,
  ) async {
    final request = preparation.request;
    // Parity with [_deliverProjection]: frame queries never persist
    // projections. Unreachable today (prepare returns before dispatching
    // timestamped requests), but kept so the two entry guards cannot drift.
    if (request.timestampMs != null) {
      return;
    }
    final requiresPersistence =
        request.requireProjectionPersistence &&
        _hasStableProjectionIdentity(request);
    final sink = _projectionSink;
    if (sink == null) {
      if (requiresPersistence) {
        throw const MediaAnalysisProjectionPersistenceException(
          'No subject projection store is available.',
        );
      }
      return;
    }
    if (!isStillCurrent()) {
      return;
    }
    final identity = _identityFromRequest(request);
    if (identity == null ||
        identity.assetId.isEmpty ||
        identity.mediaId.isEmpty ||
        identity.revision.isEmpty ||
        (request.revision != null && request.revision != identity.revision)) {
      return;
    }
    if (!isStillCurrent()) {
      return;
    }
    final projection = MediaAnalysisProjection(
      profileId: request.profileId,
      assetId: identity.assetId,
      mediaId: identity.mediaId,
      revision: identity.revision,
      path: request.path,
      fingerprint: preparation.fingerprint,
      recipe: request.recipe,
      description: preparation.description,
    );
    await _persistProjection(
      projection: projection,
      requiresPersistence: requiresPersistence,
      preparation: preparation,
      normalizedRequestPath: normalizedRequestPath,
      isStillCurrent: isStillCurrent,
    );
  }

  /// Shared persistence section for both projection delivery paths.
  ///
  /// [_deliverProjection] (resolver path) and
  /// [_deliverRequestDerivedProjection] (request-derived path) share this one
  /// helper so the 3-attempt budget, previous/stale supersede-removal,
  /// pending-map fallback, and throw-before-stale ordering cannot drift
  /// apart. Callers perform their own sink-null and identity checks first;
  /// the sink re-read below is only defensive.
  Future<void> _persistProjection({
    required MediaAnalysisProjection projection,
    required bool requiresPersistence,
    required MediaAnalysisPreparation preparation,
    required String normalizedRequestPath,
    required bool Function() isStillCurrent,
  }) async {
    final sink = _projectionSink;
    if (sink == null) {
      if (requiresPersistence) {
        throw const MediaAnalysisProjectionPersistenceException(
          'No subject projection store is available.',
        );
      }
      return;
    }
    final key = projection.idempotencyKey;
    final previous = _pendingProjections[key];
    Object? persistenceError;
    final persistenceAttempts = requiresPersistence
        ? _requiredProjectionDeliveryAttempts
        : 1;
    for (var attempt = 0; attempt < persistenceAttempts; attempt++) {
      if (!isStillCurrent() ||
          !await _sourceStillMatches(
            preparation,
            isStillCurrent,
            normalizedRequestPath,
          )) {
        return;
      }
      try {
        await sink.upsert(projection);
        // The fresh projection supersedes a pre-existing stale entry.
        // Drop it only when it has not been replaced concurrently.
        if (previous != null && identical(_pendingProjections[key], previous)) {
          _pendingProjections.remove(key);
        }
        return;
      } catch (error) {
        persistenceError = error;
        if (attempt + 1 < persistenceAttempts && isStillCurrent()) {
          await Future<void>.delayed(_projectionRetryDelay);
        }
      }
    }
    if (requiresPersistence) {
      // Required mode must throw, never silently populate-or-drop via the
      // pending map: the throw precedes the stale-scope early return below.
      throw MediaAnalysisProjectionPersistenceException(
        'Could not persist the indexed subject projection after '
        '$persistenceAttempts attempts: $persistenceError',
      );
    }
    if (!isStillCurrent()) {
      return;
    }
    _pendingProjections[key] = _PendingProjection(
      projection: projection,
      isStillCurrent: isStillCurrent,
    );
  }

  bool _hasStableProjectionIdentity(MediaAnalysisRequest request) =>
      request.assetId?.isNotEmpty == true &&
      request.mediaId?.isNotEmpty == true &&
      request.revision?.isNotEmpty == true;

  MediaAnalysisProjectionIdentity? _identityFromRequest(
    MediaAnalysisRequest request,
  ) {
    final assetId = request.assetId;
    final mediaId = request.mediaId;
    final revision = request.revision;
    if (assetId == null || mediaId == null || revision == null) {
      return null;
    }
    return MediaAnalysisProjectionIdentity(
      assetId: assetId,
      mediaId: mediaId,
      revision: revision,
      path: request.path,
      isStillCurrent: request.isStillCurrent,
    );
  }

  Future<void> _ensureCurrentSource({
    required String normalizedPath,
    required MediaAnalysisRequest request,
    required MediaAnalysisFileMetadata metadata,
    required _AnalysisCancellation cancellation,
    required bool Function() isStillCurrent,
  }) async {
    _checkPreparationCurrent(cancellation, isStillCurrent);
    final current = await _metadataReader.read(
      path: normalizedPath,
      bookmarkData: request.bookmarkData,
    );
    _checkPreparationCurrent(cancellation, isStillCurrent);
    // Every input of mediaAnalysisFingerprint (size, lastModified
    // microseconds, timestampMs which is request-constant here) must stay
    // covered by this comparison.
    if (current == null ||
        current.size != metadata.size ||
        current.lastModified != metadata.lastModified) {
      throw MediaAnalysisFileUnavailableException(
        request.path,
        'The media file changed during analysis. Retry the preparation.',
      );
    }
  }

  /// Revalidates the source file before a projection upsert.
  ///
  /// Derivation invariant: [mediaAnalysisFingerprint] is fully determined by
  /// `(size, lastModified, timestampMs)`. `timestampMs` is request-constant
  /// (it participates in the in-flight key, so it cannot change under a
  /// shared preparation), which leaves `size` and `lastModified` as the only
  /// file-varying inputs. Comparing just those two against
  /// [preparation.metadata] is therefore equivalent to re-deriving and
  /// comparing the fingerprint string, without rebuilding it on every
  /// persistence attempt.
  Future<bool> _sourceStillMatches(
    MediaAnalysisPreparation preparation,
    bool Function() isStillCurrent,
    String normalizedPath,
  ) async {
    final request = preparation.request;
    if (!isStillCurrent()) {
      return false;
    }
    try {
      final current = await _metadataReader.read(
        path: normalizedPath,
        bookmarkData: request.bookmarkData,
      );
      return current != null &&
          current.size == preparation.metadata.size &&
          current.lastModified == preparation.metadata.lastModified &&
          isStillCurrent();
    } catch (_) {
      return false;
    }
  }

  void _validateDescription(MediaAnalysisDescription description) {
    if (description.visualDescriptors.isEmpty ||
        description.visualDescriptors.length > 12 ||
        description.frameTimestampsMs.length !=
            description.visualDescriptors.length ||
        description.frameSubjects.length !=
            description.visualDescriptors.length ||
        description.visualDescriptors.any((descriptor) => descriptor.isEmpty)) {
      throw const FormatException('Native media description was incomplete.');
    }
    bool validSubjects(Map<String, double> subjects) => subjects.entries.every(
      (entry) =>
          entry.key.isNotEmpty &&
          entry.value.isFinite &&
          entry.value >= 0 &&
          entry.value <= 1,
    );

    if (!validSubjects(description.subjects) ||
        description.frameSubjects.any((subjects) => !validSubjects(subjects)) ||
        description.frameTimestampsMs.any(
          (timestamp) => timestamp != null && timestamp < 0,
        )) {
      throw const FormatException('Native media description was invalid.');
    }
  }

  Future<void> _cancelNative(String requestId) async {
    try {
      await _nativeBridge.cancel(requestId);
    } catch (_) {
      // Native cancellation is best effort after the request has started.
    }
  }

  void _checkPreparationCurrent(
    _AnalysisCancellation cancellation,
    bool Function() isStillCurrent,
  ) {
    if (cancellation.isCancelled || !isStillCurrent()) {
      throw const MediaAnalysisCancelledException();
    }
  }

  void _checkCancelled(_AnalysisCancellation cancellation) {
    if (cancellation.isCancelled) {
      throw const MediaAnalysisCancelledException();
    }
  }

  _InFlightKey _inFlightKey(
    MediaAnalysisRequest request,
    String normalizedPath,
  ) => _InFlightKey(
    profileId: request.profileId,
    revision: request.revision,
    normalizedPath: normalizedPath,
    mediaType: request.mediaType,
    bookmarkData: request.bookmarkData,
    recipe: request.recipe,
    timestampMs: request.timestampMs,
    cacheGeneration: request.cacheGeneration,
    retryFailed: request.retryFailed,
  );

  bool _isCurrent(bool Function()? isStillCurrent) {
    try {
      return isStillCurrent?.call() ?? true;
    } catch (_) {
      return false;
    }
  }

  void _removeCompletedTask(_InFlightKey key, _SharedPreparation task) {
    if (identical(_inFlight[key], task)) {
      _inFlight.remove(key);
    }
  }
}

/// Builds the persistent file fingerprint used by the cache identity.
String mediaAnalysisFingerprint({
  required int size,
  required DateTime lastModified,
  int? timestampMs,
}) => '$size:${lastModified.microsecondsSinceEpoch}:${timestampMs ?? 'all'}';

// _InFlightKey retains raw bookmark grants (opaque credentials) and must
// never be logged or printed.
@immutable
final class _InFlightKey {
  const _InFlightKey({
    required this.profileId,
    required this.revision,
    required this.normalizedPath,
    required this.mediaType,
    required this.bookmarkData,
    required this.recipe,
    required this.timestampMs,
    required this.cacheGeneration,
    required this.retryFailed,
  });

  final String profileId;
  final String? revision;
  final String normalizedPath;
  final MediaType mediaType;
  final String? bookmarkData;
  final String recipe;
  final int? timestampMs;
  final int? cacheGeneration;
  final bool retryFailed;

  @override
  String toString() =>
      '_InFlightKey(profileId: $profileId, revision: $revision, '
      'normalizedPath: $normalizedPath, mediaType: $mediaType, '
      'bookmarkData: <redacted>, recipe: $recipe, '
      'timestampMs: $timestampMs, cacheGeneration: $cacheGeneration, '
      'retryFailed: $retryFailed)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _InFlightKey &&
          profileId == other.profileId &&
          revision == other.revision &&
          normalizedPath == other.normalizedPath &&
          mediaType == other.mediaType &&
          bookmarkData == other.bookmarkData &&
          recipe == other.recipe &&
          timestampMs == other.timestampMs &&
          cacheGeneration == other.cacheGeneration &&
          retryFailed == other.retryFailed;

  @override
  int get hashCode => Object.hash(
    profileId,
    revision,
    normalizedPath,
    mediaType,
    bookmarkData,
    recipe,
    timestampMs,
    cacheGeneration,
    retryFailed,
  );
}

class _SharedPreparation {
  _SharedPreparation({required this.key, required this.priority});

  final _InFlightKey key;
  final _AnalysisCancellation cancellation = _AnalysisCancellation();
  MediaAnalysisPriority priority;
  Future<MediaAnalysisPreparation>? future;
  bool isStarted = false;
  bool isCompleted = false;
  int _nextSubscriberId = 0;
  final Map<int, bool Function()?> _subscribers = {};

  int addSubscriber(bool Function()? isStillCurrent) {
    final subscriberId = _nextSubscriberId++;
    _subscribers[subscriberId] = isStillCurrent;
    return subscriberId;
  }

  bool removeSubscriber(int subscriberId) {
    _subscribers.remove(subscriberId);
    return _subscribers.isEmpty;
  }

  bool hasCurrentSubscriber() {
    for (final isStillCurrent in _subscribers.values) {
      try {
        if (isStillCurrent?.call() ?? true) {
          return true;
        }
      } catch (_) {
        // A failed caller-specific guard must not invalidate other callers.
      }
    }
    return false;
  }
}

class _PendingProjection {
  const _PendingProjection({
    required this.projection,
    required this.isStillCurrent,
  });

  final MediaAnalysisProjection projection;
  final bool Function()? isStillCurrent;
}

class _AnalysisCancellation implements MediaAnalysisCancellation {
  bool _isCancelled = false;
  final Set<void Function()> _listeners = <void Function()>{};

  @override
  bool get isCancelled => _isCancelled;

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
