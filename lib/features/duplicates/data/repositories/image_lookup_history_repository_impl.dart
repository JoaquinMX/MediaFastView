import 'dart:async';

import '../../domain/entities/image_lookup_session.dart';
import '../../domain/entities/image_lookup_result.dart';
import '../../domain/repositories/image_lookup_history_repository.dart';
import '../data_sources/image_lookup_history_data_source.dart';
import '../isar/image_lookup_history_collection.dart';
import '../services/image_lookup_asset_store.dart';
import '../services/image_lookup_session_serializer.dart';

/// Isar-backed history repository with a ten-session cap per profile.
class ImageLookupHistoryRepositoryImpl
    implements ImageLookupHistoryRepository, ImageLookupProfileHistoryCleanup {
  ImageLookupHistoryRepositoryImpl(
    this._dataSource, {
    ImageLookupSessionSerializer serializer =
        const ImageLookupSessionSerializer(),
    ImageLookupAssetStore? assetStore,
    Future<ImageLookupAssetStore>? assetStoreFuture,
  }) : _serializer = serializer,
       _assetStore = assetStore,
       _assetStoreFuture = assetStoreFuture {
    final future = _assetStoreFuture;
    if (future != null) {
      // A local-only history operation may never need this future. Observe it
      // anyway so a background initialization failure is not unhandled while
      // linked history paths can still await and report the original error.
      unawaited(_observeAssetStoreFuture(future));
    }
  }

  static const int maximumSessions = 10;

  final ImageLookupHistoryDataSource _dataSource;
  final ImageLookupSessionSerializer _serializer;
  final ImageLookupAssetStore? _assetStore;
  final Future<ImageLookupAssetStore>? _assetStoreFuture;
  ImageLookupAssetStore? _resolvedAssetStore;
  final Map<String, ImageLookupSession> _sessionCache =
      <String, ImageLookupSession>{};
  final Set<String> _deletedProfiles = <String>{};
  Future<void> _mutationTail = Future<void>.value();

  @override
  Future<List<ImageLookupSession>> load(String profileId) async {
    final rows = await _dataSource.getForProfile(profileId);
    final sessions = <ImageLookupSession>[];
    for (final row in rows) {
      try {
        sessions.add(_serializer.decode(row.payloadJson));
      } catch (_) {
        // A corrupt history row should not make the lookup screen unusable.
      }
    }
    for (final session in sessions) {
      _sessionCache[session.id] = session;
    }
    if (!sessions.any((session) => _assetIds(session).isNotEmpty)) {
      return List<ImageLookupSession>.unmodifiable(sessions);
    }
    final store = await _resolveAssetStore();
    if (store == null) {
      return List<ImageLookupSession>.unmodifiable(sessions);
    }
    final resolved = <ImageLookupSession>[];
    for (final session in sessions) {
      resolved.add(await _resolveManagedSources(session, store));
    }
    return List<ImageLookupSession>.unmodifiable(resolved);
  }

  @override
  Future<void> save(ImageLookupSession session) {
    final leasePreparation = _prepareSaveLeases(session);
    // The queued mutation still awaits the same future, but this observer
    // prevents an early pinning failure from becoming unhandled while an
    // earlier mutation keeps the queue busy.
    unawaited(_observeSaveLeasePreparation(leasePreparation));
    return _serializeMutation(
      () async => _save(session, await leasePreparation),
    );
  }

  Future<void> _save(
    ImageLookupSession session,
    _SaveLeasePreparation leasePreparation,
  ) async {
    ImageLookupAssetStore? store = leasePreparation.store;
    final temporaryLeases = leasePreparation.leases;
    final incomingAssetIds = _assetIds(session);
    bool saveFailed = false;
    Object? saveError;
    StackTrace? saveStackTrace;
    try {
      if (_deletedProfiles.contains(session.profileId)) {
        throw const ImageLookupHistoryProfileDeletedException();
      }
      if (leasePreparation.failed) {
        Error.throwWithStackTrace(
          leasePreparation.error!,
          leasePreparation.stackTrace!,
        );
      }

      final previousRows = await _dataSource.getForProfile(session.profileId);
      await _dataSource.put(
        ImageLookupHistoryCollection(
          sessionId: session.id,
          profileId: session.profileId,
          createdAt: session.createdAt,
          payloadJson: _serializer.encode(session),
        ),
      );
      // Establish the new history reference before any readback or eviction
      // work that can fail. The temporary save lease is released after save
      // work; retaining first prevents that release from deleting a
      // successfully persisted offline asset.
      if (store != null) {
        await store.retainHistoryReferences(
          session.profileId,
          incomingAssetIds,
        );
      }
      final rows = await _dataSource.getForProfile(session.profileId);
      final evictedRows = rows.skip(maximumSessions).toList(growable: false);
      for (final row in evictedRows) {
        await _dataSource.delete(row.sessionId);
      }
      _sessionCache[session.id] = session;
      for (final row in evictedRows) {
        _sessionCache.remove(row.sessionId);
      }

      final remainingAssetIds = <String>{};
      for (final row in rows.take(maximumSessions)) {
        final remaining = _decodeRow(row);
        if (remaining != null) {
          remainingAssetIds.addAll(_assetIds(remaining));
        }
      }
      final oldAssetIds = <String>{};
      for (final old in _decodeRows(previousRows)) {
        oldAssetIds.addAll(_assetIds(old));
      }
      for (final row in evictedRows) {
        final evicted = _decodeRow(row);
        if (evicted != null) {
          oldAssetIds.addAll(_assetIds(evicted));
        }
      }
      final releasedAssetIds = oldAssetIds.difference(remainingAssetIds);

      // A local-only save needs the store only when replacing or evicting a
      // managed history reference. Unrelated linked rows remain untouched.
      if (store == null && releasedAssetIds.isNotEmpty) {
        store = await _resolveAssetStore();
      }
      if (store != null) {
        await store.retainHistoryReferences(
          session.profileId,
          remainingAssetIds,
        );
        await store.releaseHistoryReferences(
          session.profileId,
          releasedAssetIds,
        );
      }
    } catch (error, stackTrace) {
      saveFailed = true;
      saveError = error;
      saveStackTrace = stackTrace;
    }

    bool releaseFailed = false;
    Object? releaseError;
    StackTrace? releaseStackTrace;
    if (store != null) {
      for (final lease in temporaryLeases) {
        try {
          await store.release(lease);
        } catch (error, stackTrace) {
          // A failed release must not prevent the remaining save leases from
          // being released. Preserve the first cleanup failure to report it
          // after every lease has had a release attempt.
          releaseFailed = true;
          releaseError ??= error;
          releaseStackTrace ??= stackTrace;
        }
      }
    }

    if (saveFailed) {
      Error.throwWithStackTrace(saveError!, saveStackTrace!);
    }
    if (releaseFailed) {
      Error.throwWithStackTrace(releaseError!, releaseStackTrace!);
    }
  }

  @override
  Future<void> delete(String sessionId) =>
      _serializeMutation(() => _delete(sessionId));

  Future<void> _delete(String sessionId) async {
    final allRows = await _allRowsOrNull();
    ImageLookupHistoryCollection? row;
    if (allRows != null) {
      for (final candidate in allRows) {
        if (candidate.sessionId == sessionId) {
          row = candidate;
          break;
        }
      }
    }
    final cached = _sessionCache.remove(sessionId);
    await _dataSource.delete(sessionId);
    final session = row == null ? cached : _decodeRow(row);
    if (session == null) {
      return;
    }
    final removedAssetIds = _assetIds(session);
    if (removedAssetIds.isEmpty) {
      return;
    }
    final remainingAssetIds = <String>{};
    if (allRows != null) {
      for (final candidate in allRows) {
        if (candidate.sessionId == sessionId) {
          continue;
        }
        final remaining = _decodeRow(candidate);
        if (remaining != null && remaining.profileId == session.profileId) {
          remainingAssetIds.addAll(_assetIds(remaining));
        }
      }
    } else {
      for (final remaining in _sessionCache.values) {
        if (remaining.id != sessionId &&
            remaining.profileId == session.profileId) {
          remainingAssetIds.addAll(_assetIds(remaining));
        }
      }
    }
    final releasedAssetIds = removedAssetIds.difference(remainingAssetIds);
    if (releasedAssetIds.isEmpty) {
      return;
    }
    final store = await _resolveAssetStore();
    await store?.releaseHistoryReferences(session.profileId, releasedAssetIds);
  }

  @override
  Future<void> clear(String profileId) =>
      _serializeMutation(() => _clear(profileId));

  Future<void> _clear(String profileId) async {
    final rows = await _dataSource.getForProfile(profileId);
    await _dataSource.clearProfile(profileId);
    final assetIds = <String>{};
    for (final row in rows) {
      final session = _decodeRow(row);
      if (session != null) {
        assetIds.addAll(_assetIds(session));
      }
    }
    if (assetIds.isNotEmpty) {
      final store = await _resolveAssetStore();
      await store?.releaseHistoryReferences(profileId, assetIds);
    }
    _sessionCache.removeWhere((_, session) => session.profileId == profileId);
  }

  @override
  Future<void> deleteProfile(String profileId) {
    // Mark synchronously so saves queued behind this call cannot recreate rows
    // while the profile's database rows and managed files are being removed.
    _deletedProfiles.add(profileId);
    return _serializeMutation(() async {
      await _clear(profileId);
      final store = await _resolveAssetStore();
      await store?.deleteProfile(profileId);
    });
  }

  Future<void> _serializeMutation(Future<void> Function() mutation) {
    final completer = Completer<void>();
    final previous = _mutationTail;
    _mutationTail = previous.then((_) async {
      try {
        await mutation();
        completer.complete();
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<ImageLookupAssetStore?> _resolveAssetStore() async {
    final direct = _assetStore;
    if (direct != null) {
      return direct;
    }
    final resolved = _resolvedAssetStore;
    if (resolved != null) {
      return resolved;
    }
    final future = _assetStoreFuture;
    if (future == null) {
      return null;
    }
    final initialized = await future;
    _resolvedAssetStore ??= initialized;
    return initialized;
  }

  Future<_SaveLeasePreparation> _prepareSaveLeases(ImageLookupSession session) {
    final incomingAssetIds = _assetIds(session);
    if (incomingAssetIds.isEmpty ||
        _deletedProfiles.contains(session.profileId)) {
      return Future<_SaveLeasePreparation>.value(_SaveLeasePreparation.empty());
    }
    final direct = _assetStore ?? _resolvedAssetStore;
    if (direct != null) {
      return _prepareSaveLeasesWithStore(session, direct, incomingAssetIds);
    }
    final future = _assetStoreFuture;
    if (future == null) {
      return Future<_SaveLeasePreparation>.value(_SaveLeasePreparation.empty());
    }
    return future.then<_SaveLeasePreparation>(
      (store) {
        _resolvedAssetStore ??= store;
        return _prepareSaveLeasesWithStore(session, store, incomingAssetIds);
      },
      onError: (Object error, StackTrace stackTrace) =>
          _SaveLeasePreparation.failure(error, stackTrace),
    );
  }

  Future<_SaveLeasePreparation> _prepareSaveLeasesWithStore(
    ImageLookupSession session,
    ImageLookupAssetStore store,
    Set<String> incomingAssetIds,
  ) {
    // Start every acquire before awaiting any individual result. The store's
    // own queue then places all temporary pins ahead of a UI release queued
    // after this save call.
    final acquisitions = <Future<_LeaseAcquisition>>[];
    for (final assetId in incomingAssetIds) {
      acquisitions.add(_acquireSaveLease(session, store, assetId));
    }
    return Future.wait(acquisitions).then((results) {
      final leases = <ImageLookupAssetLease>[];
      _LeaseAcquisition? firstFailure;
      for (final result in results) {
        if (result.lease case final lease?) {
          leases.add(lease);
        }
        if (result.failed && firstFailure == null) {
          firstFailure = result;
        }
      }
      final failure = firstFailure;
      if (failure != null) {
        return _SaveLeasePreparation.failure(
          failure.error,
          failure.stackTrace!,
          store: store,
          leases: leases,
        );
      }
      return _SaveLeasePreparation.success(store, leases);
    });
  }

  Future<_LeaseAcquisition> _acquireSaveLease(
    ImageLookupSession session,
    ImageLookupAssetStore store,
    String assetId,
  ) async {
    try {
      final lease = await store.acquire(
        profileId: session.profileId,
        assetId: assetId,
        ownerId: 'history-save:${session.id}',
      );
      return _LeaseAcquisition.success(lease);
    } on ImageLookupAssetException {
      // A missing managed asset is retained as an unavailable history
      // reference; saving the rest of the lookup must still work.
      return const _LeaseAcquisition.missing();
    } catch (error, stackTrace) {
      return _LeaseAcquisition.failure(error, stackTrace);
    }
  }

  Future<void> _observeAssetStoreFuture(
    Future<ImageLookupAssetStore> future,
  ) async {
    try {
      final store = await future;
      _resolvedAssetStore ??= store;
    } catch (_) {
      // A linked operation awaits the original future and reports its error;
      // this observer only prevents unused futures from becoming unhandled.
    }
  }

  Future<void> _observeSaveLeasePreparation(
    Future<_SaveLeasePreparation> preparation,
  ) async {
    try {
      await preparation;
    } catch (_) {
      // The queued mutation still awaits and reports the original failure.
    }
  }

  List<ImageLookupSession> _decodeRows(
    Iterable<ImageLookupHistoryCollection> rows,
  ) => rows.map(_decodeRow).whereType<ImageLookupSession>().toList();

  ImageLookupSession? _decodeRow(ImageLookupHistoryCollection row) {
    try {
      return _serializer.decode(row.payloadJson);
    } catch (_) {
      return null;
    }
  }

  Future<List<ImageLookupHistoryCollection>?> _allRowsOrNull() async {
    if (_dataSource is! ImageLookupHistoryAllRowsDataSource) {
      return null;
    }
    final allRows = _dataSource as ImageLookupHistoryAllRowsDataSource;
    try {
      return await allRows.getAll();
    } on UnsupportedError {
      return null;
    }
  }

  Set<String> _assetIds(ImageLookupSession session) => {
    for (final result in session.results)
      if (result.source.cachedAssetId case final assetId?) assetId,
  };

  Future<ImageLookupSession> _resolveManagedSources(
    ImageLookupSession session,
    ImageLookupAssetStore store,
  ) async {
    final results = <ImageLookupResult>[];
    for (final result in session.results) {
      final assetId = result.source.cachedAssetId;
      if (assetId == null) {
        results.add(result);
        continue;
      }
      String? path;
      try {
        path = await store.resolvePath(
          profileId: session.profileId,
          assetId: assetId,
        );
      } on ImageLookupAssetException {
        // A malformed cached id in one corrupt row must not hide the valid
        // history rows beside it.
        path = null;
      }
      if (path == null) {
        // Never fall back to the serialized path: it may be stale or point to
        // an unrelated file after a profile cleanup or app restore.
        final unavailable = result.source.copyWith(path: '');
        results.add(
          result.copyWith(
            source: unavailable,
            query: result.query?.copyWith(source: unavailable),
          ),
        );
        continue;
      }
      final source = result.source.copyWith(path: path);
      results.add(
        result.copyWith(
          source: source,
          query: result.query?.copyWith(source: source),
        ),
      );
    }
    return session.copyWith(results: results);
  }
}

/// Raised when a history write races with profile deletion.
class ImageLookupHistoryProfileDeletedException implements Exception {
  const ImageLookupHistoryProfileDeletedException();

  @override
  String toString() => 'The image lookup profile is no longer available.';
}

class _LeaseAcquisition {
  const _LeaseAcquisition._({
    required this.lease,
    required this.error,
    required this.stackTrace,
    required this.failed,
  });

  const _LeaseAcquisition.success(ImageLookupAssetLease lease)
    : this._(lease: lease, error: null, stackTrace: null, failed: false);

  const _LeaseAcquisition.missing()
    : this._(lease: null, error: null, stackTrace: null, failed: false);

  const _LeaseAcquisition.failure(Object? error, StackTrace stackTrace)
    : this._(lease: null, error: error, stackTrace: stackTrace, failed: true);

  final ImageLookupAssetLease? lease;
  final Object? error;
  final StackTrace? stackTrace;
  final bool failed;
}

class _SaveLeasePreparation {
  const _SaveLeasePreparation({
    required this.store,
    required this.leases,
    required this.failed,
    this.error,
    this.stackTrace,
  });

  factory _SaveLeasePreparation.empty() => const _SaveLeasePreparation(
    store: null,
    leases: <ImageLookupAssetLease>[],
    failed: false,
  );

  factory _SaveLeasePreparation.success(
    ImageLookupAssetStore store,
    List<ImageLookupAssetLease> leases,
  ) => _SaveLeasePreparation(
    store: store,
    leases: List<ImageLookupAssetLease>.unmodifiable(leases),
    failed: false,
  );

  factory _SaveLeasePreparation.failure(
    Object? error,
    StackTrace stackTrace, {
    ImageLookupAssetStore? store,
    List<ImageLookupAssetLease> leases = const <ImageLookupAssetLease>[],
  }) => _SaveLeasePreparation(
    store: store,
    leases: List<ImageLookupAssetLease>.unmodifiable(leases),
    failed: true,
    error: error,
    stackTrace: stackTrace,
  );

  final ImageLookupAssetStore? store;
  final List<ImageLookupAssetLease> leases;
  final bool failed;
  final Object? error;
  final StackTrace? stackTrace;
}
