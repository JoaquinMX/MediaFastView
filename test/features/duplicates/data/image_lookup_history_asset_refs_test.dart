import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/image_lookup_history_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/isar/image_lookup_history_collection.dart';
import 'package:media_fast_view/features/duplicates/data/repositories/image_lookup_history_repository_impl.dart';
import 'package:media_fast_view/features/duplicates/data/services/image_lookup_asset_store.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_sensitivity.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_result.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_session.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_source.dart';

class _HistoryDataSource implements ImageLookupHistoryDataSource {
  final Map<String, ImageLookupHistoryCollection> rows =
      <String, ImageLookupHistoryCollection>{};
  bool failPut = false;
  bool failReadAfterWrite = false;
  bool failDelete = false;
  Completer<void>? readStarted;
  Completer<void>? readGate;
  int _readCount = 0;

  @override
  Future<List<ImageLookupHistoryCollection>> getForProfile(
    String profileId,
  ) async {
    _readCount++;
    final started = readStarted;
    if (started != null) {
      readStarted = null;
      started.complete();
    }
    final gate = readGate;
    if (gate != null) {
      readGate = null;
      await gate.future;
    }
    if (failReadAfterWrite && _readCount > 1) {
      throw StateError('readback failed');
    }
    final result = rows.values
        .where((row) => row.profileId == profileId)
        .toList(growable: false);
    result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result;
  }

  @override
  Future<void> put(ImageLookupHistoryCollection session) async {
    if (failPut) {
      throw StateError('write failed');
    }
    rows[session.sessionId] = session;
  }

  @override
  Future<void> delete(String sessionId) async {
    if (failDelete) {
      throw StateError('eviction failed');
    }
    rows.remove(sessionId);
  }

  @override
  Future<void> clearProfile(String profileId) async {
    rows.removeWhere((_, row) => row.profileId == profileId);
  }
}

class _LeaseTrackingStore implements ImageLookupAssetStore {
  _LeaseTrackingStore({this.failAcquireAssetId, this.failFirstRelease = false});

  String? failAcquireAssetId;
  bool failFirstRelease;
  final List<ImageLookupAssetLease> acquiredLeases = <ImageLookupAssetLease>[];
  final List<ImageLookupAssetLease> releaseAttempts = <ImageLookupAssetLease>[];
  final List<ImageLookupAssetLease> releasedLeases = <ImageLookupAssetLease>[];
  final List<Set<String>> retainedReferences = <Set<String>>[];
  int _releaseCount = 0;
  int _tokenCount = 0;

  @override
  Future<void> initialize({
    Map<String, Iterable<String>> historyReferences =
        const <String, Iterable<String>>{},
  }) async {}

  @override
  Future<ImageLookupManagedAsset> saveAsset({
    required String profileId,
    required String originalUrl,
    required Uint8List bytes,
    String? assetId,
  }) async {
    throw UnsupportedError('saveAsset is not used by this test store.');
  }

  @override
  Future<ImageLookupAssetStaging> beginAsset({
    required String profileId,
    required String originalUrl,
    String? assetId,
  }) async {
    throw UnsupportedError('beginAsset is not used by this test store.');
  }

  @override
  Future<ImageLookupManagedAsset> commitAsset(
    ImageLookupAssetStaging staging,
  ) async {
    throw UnsupportedError('commitAsset is not used by this test store.');
  }

  @override
  Future<void> discardAsset(ImageLookupAssetStaging staging) async {}

  @override
  Future<void> discardCommittedAsset({
    required String profileId,
    required String assetId,
  }) async {}

  @override
  Future<ImageLookupAssetLease> acquire({
    required String profileId,
    required String assetId,
    required String ownerId,
  }) async {
    if (assetId == failAcquireAssetId) {
      throw StateError('acquisition failed');
    }
    _tokenCount++;
    final lease = ImageLookupAssetLease(
      profileId: profileId,
      assetId: assetId,
      ownerId: ownerId,
      token: 'token-$_tokenCount',
    );
    acquiredLeases.add(lease);
    return lease;
  }

  @override
  Future<ImageLookupAssetLease> transfer(
    ImageLookupAssetLease lease, {
    required String ownerId,
  }) async => lease;

  @override
  Future<void> release(ImageLookupAssetLease lease) async {
    releaseAttempts.add(lease);
    _releaseCount++;
    if (failFirstRelease && _releaseCount == 1) {
      throw StateError('release failed');
    }
    releasedLeases.add(lease);
  }

  @override
  Future<void> retainHistoryReferences(
    String profileId,
    Iterable<String> assetIds,
  ) async {
    retainedReferences.add(assetIds.toSet());
  }

  @override
  Future<void> releaseHistoryReferences(
    String profileId,
    Iterable<String> assetIds,
  ) async {}

  @override
  Future<String?> resolvePath({
    required String profileId,
    required String assetId,
  }) async => null;

  @override
  Future<void> clearProfile(String profileId) async {}

  @override
  Future<void> deleteProfile(String profileId) async {}
}

ImageLookupSession _session(
  String id, {
  String profileId = 'profile-a',
  String? assetId,
  int day = 1,
}) {
  final source = ImageLookupSource(
    path: '/stale/$id.asset',
    name: '$id.asset',
    size: 3,
    lastModified: DateTime(2025, 1, day),
    originalUrl: assetId == null ? null : 'https://example.test/$id',
    cachedAssetId: assetId,
  );
  return ImageLookupSession(
    id: id,
    profileId: profileId,
    createdAt: DateTime(2025, 1, day),
    sensitivity: DuplicateSensitivity.balanced,
    results: <ImageLookupResult>[
      ImageLookupResult(source: source, matches: const []),
    ],
    hasPartialCoverage: false,
    searchedLibraryImages: 0,
  );
}

ImageLookupSession _sessionWithAssetIds(String id, List<String> assetIds) {
  return ImageLookupSession(
    id: id,
    profileId: 'profile-a',
    createdAt: DateTime(2025, 1, 1),
    sensitivity: DuplicateSensitivity.balanced,
    results: <ImageLookupResult>[
      for (final assetId in assetIds)
        ImageLookupResult(
          source: ImageLookupSource(
            path: '/stale/$assetId.asset',
            name: '$assetId.asset',
            size: 1,
            lastModified: DateTime(2025, 1, 1),
            originalUrl: 'https://example.test/$assetId',
            cachedAssetId: assetId,
          ),
          matches: const [],
        ),
    ],
    hasPartialCoverage: false,
    searchedLibraryImages: 0,
  );
}

void main() {
  late Directory root;
  late FileImageLookupAssetStore store;
  late _HistoryDataSource dataSource;
  late ImageLookupHistoryRepositoryImpl repository;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('media-fast-view-history-');
    store = FileImageLookupAssetStore(root);
    await store.initialize();
    dataSource = _HistoryDataSource();
    repository = ImageLookupHistoryRepositoryImpl(
      dataSource,
      assetStore: store,
    );
  });

  tearDown(() {
    if (root.existsSync()) {
      root.deleteSync(recursive: true);
    }
  });

  test(
    'save holds history references and delete releases only unshared assets',
    () async {
      final asset = await store.saveAsset(
        profileId: 'profile-a',
        originalUrl: 'https://example.test/a',
        bytes: Uint8List.fromList(<int>[1, 2, 3]),
      );
      await repository.save(_session('a', assetId: asset.assetId));
      expect(await File(asset.path).exists(), isTrue);

      await repository.delete('a');
      expect(await File(asset.path).exists(), isFalse);
    },
  );

  test('failed history persistence leaves an active lease untouched', () async {
    final asset = await store.saveAsset(
      profileId: 'profile-a',
      originalUrl: 'https://example.test/a',
      bytes: Uint8List.fromList(<int>[1]),
    );
    final active = await store.acquire(
      profileId: 'profile-a',
      assetId: asset.assetId,
      ownerId: 'active-search',
    );
    dataSource.failPut = true;

    await expectLater(
      repository.save(_session('failed', assetId: asset.assetId)),
      throwsStateError,
    );
    expect(await File(asset.path).exists(), isTrue);

    await store.release(active);
    expect(await File(asset.path).exists(), isFalse);
  });

  test(
    'managed save pins before its first history read can release the UI lease',
    () async {
      final asset = await store.saveAsset(
        profileId: 'profile-a',
        originalUrl: 'https://example.test/read-race',
        bytes: Uint8List.fromList(<int>[1, 2, 3]),
      );
      final active = await store.acquire(
        profileId: 'profile-a',
        assetId: asset.assetId,
        ownerId: 'active-search',
      );
      final readStarted = Completer<void>();
      final readGate = Completer<void>();
      dataSource
        ..readStarted = readStarted
        ..readGate = readGate;

      final saveFuture = repository.save(
        _session('read-race', assetId: asset.assetId),
      );
      await readStarted.future;
      await store.release(active);
      expect(await File(asset.path).exists(), isTrue);

      readGate.complete();
      await saveFuture;
      expect(await File(asset.path).exists(), isTrue);
      final loaded = await repository.load('profile-a');
      expect(
        await File(loaded.single.results.single.source.path).readAsBytes(),
        <int>[1, 2, 3],
      );
    },
  );

  test(
    'managed save pins all sources before waiting behind an earlier mutation',
    () async {
      final assets = <ImageLookupManagedAsset>[];
      for (var index = 0; index < 2; index++) {
        assets.add(
          await store.saveAsset(
            profileId: 'profile-a',
            originalUrl: 'https://example.test/queued-$index',
            bytes: Uint8List.fromList(<int>[index + 1]),
          ),
        );
      }
      final activeLeases = <ImageLookupAssetLease>[];
      for (final asset in assets) {
        activeLeases.add(
          await store.acquire(
            profileId: 'profile-a',
            assetId: asset.assetId,
            ownerId: 'active-search',
          ),
        );
      }
      final readStarted = Completer<void>();
      final readGate = Completer<void>();
      dataSource
        ..readStarted = readStarted
        ..readGate = readGate;

      final initializedStore = Future<ImageLookupAssetStore>.value(store);
      final futureOnlyRepository = ImageLookupHistoryRepositoryImpl(
        dataSource,
        assetStoreFuture: initializedStore,
      );
      await initializedStore;
      await Future<void>.delayed(Duration.zero);
      final earlierSave = futureOnlyRepository.save(_session('earlier-local'));
      await readStarted.future;
      final queuedSave = futureOnlyRepository.save(
        _sessionWithAssetIds(
          'queued-managed',
          assets.map((asset) => asset.assetId).toList(),
        ),
      );

      for (final lease in activeLeases) {
        await store.release(lease);
      }
      for (final asset in assets) {
        expect(await File(asset.path).exists(), isTrue);
      }

      readGate.complete();
      await earlierSave;
      await queuedSave;
      final loaded = await futureOnlyRepository.load('profile-a');
      final queuedSession = loaded.firstWhere(
        (session) => session.id == 'queued-managed',
      );
      expect(
        queuedSession.results.map((result) => result.source.path),
        containsAll(assets.map((asset) => asset.path)),
      );
    },
  );

  test(
    'failed lease acquisition releases earlier leases without writing history',
    () async {
      final leaseStore = _LeaseTrackingStore(failAcquireAssetId: 'asset-2');
      repository = ImageLookupHistoryRepositoryImpl(
        dataSource,
        assetStore: leaseStore,
      );

      await expectLater(
        repository.save(
          _sessionWithAssetIds('acquisition-failure', const [
            'asset-1',
            'asset-2',
          ]),
        ),
        throwsStateError,
      );
      expect(leaseStore.releaseAttempts.map((lease) => lease.assetId), <String>[
        'asset-1',
      ]);
      expect(dataSource.rows, isEmpty);

      leaseStore.failAcquireAssetId = null;
      await repository.save(
        _sessionWithAssetIds('after-acquisition-failure', const ['asset-3']),
      );
      expect(dataSource.rows.keys, contains('after-acquisition-failure'));
    },
  );

  test('local-only load and save do not await a pending asset store', () async {
    final pendingStore = Completer<ImageLookupAssetStore>();
    final localRepository = ImageLookupHistoryRepositoryImpl(
      dataSource,
      assetStoreFuture: pendingStore.future,
    );

    await localRepository.save(_session('local-only'));
    final loaded = await localRepository.load('profile-a');

    expect(loaded.single.id, 'local-only');
  });

  test(
    'local-only history handles a failed unused asset store future',
    () async {
      final localRepository = ImageLookupHistoryRepositoryImpl(
        dataSource,
        assetStoreFuture: Future<ImageLookupAssetStore>.error(
          StateError('asset store initialization failed'),
        ),
      );

      await expectLater(
        localRepository.save(_session('local-only-failure')),
        completes,
      );
      expect(
        (await localRepository.load('profile-a')).single.id,
        'local-only-failure',
      );
      await Future<void>.delayed(Duration.zero);
    },
  );

  test(
    'local-only save does not resolve an unrelated linked history row',
    () async {
      final asset = await store.saveAsset(
        profileId: 'profile-a',
        originalUrl: 'https://example.test/unrelated',
        bytes: Uint8List.fromList(<int>[1]),
      );
      await repository.save(_session('linked', assetId: asset.assetId));

      final pendingStore = Completer<ImageLookupAssetStore>();
      final localRepository = ImageLookupHistoryRepositoryImpl(
        dataSource,
        assetStoreFuture: pendingStore.future,
      );
      await localRepository.save(_session('local-only'));

      expect(await File(asset.path).exists(), isTrue);
      expect(dataSource.rows.keys, contains('local-only'));
    },
  );

  test('local replacement releases its old linked history asset', () async {
    final asset = await store.saveAsset(
      profileId: 'profile-a',
      originalUrl: 'https://example.test/replaced',
      bytes: Uint8List.fromList(<int>[1]),
    );
    await repository.save(_session('replacement', assetId: asset.assetId));

    await repository.save(_session('replacement'));

    expect(await File(asset.path).exists(), isFalse);
  });

  test('local save evicts and releases an old linked history asset', () async {
    final assets = <ImageLookupManagedAsset>[];
    for (var index = 0; index < 10; index++) {
      final asset = await store.saveAsset(
        profileId: 'profile-a',
        originalUrl: 'https://example.test/local-eviction-$index',
        bytes: Uint8List.fromList(<int>[index]),
      );
      assets.add(asset);
      await repository.save(
        _session('linked-$index', assetId: asset.assetId, day: index + 1),
      );
    }

    await repository.save(_session('local-eviction', day: 11));

    expect(await File(assets.first.path).exists(), isFalse);
    expect(await File(assets.last.path).exists(), isTrue);
  });

  test(
    'release failure still releases later leases and keeps the queue usable',
    () async {
      final leaseStore = _LeaseTrackingStore(failFirstRelease: true);
      repository = ImageLookupHistoryRepositoryImpl(
        dataSource,
        assetStore: leaseStore,
      );

      await expectLater(
        repository.save(
          _sessionWithAssetIds('release-failure', const ['asset-1', 'asset-2']),
        ),
        throwsStateError,
      );
      expect(leaseStore.releaseAttempts.map((lease) => lease.assetId), <String>[
        'asset-1',
        'asset-2',
      ]);
      expect(leaseStore.releasedLeases.map((lease) => lease.assetId), <String>[
        'asset-2',
      ]);

      await repository.save(
        _sessionWithAssetIds('after-release-failure', const ['asset-3']),
      );
      expect(dataSource.rows.keys, contains('after-release-failure'));
    },
  );

  test(
    'post-save readback failure keeps the new offline history asset',
    () async {
      final asset = await store.saveAsset(
        profileId: 'profile-a',
        originalUrl: 'https://example.test/readback',
        bytes: Uint8List.fromList(<int>[1, 2, 3]),
      );
      final active = await store.acquire(
        profileId: 'profile-a',
        assetId: asset.assetId,
        ownerId: 'active-search',
      );
      dataSource.failReadAfterWrite = true;

      await expectLater(
        repository.save(_session('readback', assetId: asset.assetId)),
        throwsStateError,
      );
      await store.release(active);
      expect(await File(asset.path).exists(), isTrue);

      dataSource.failReadAfterWrite = false;
      final reopenedStore = FileImageLookupAssetStore(root);
      await reopenedStore.initialize(
        historyReferences: <String, Iterable<String>>{
          'profile-a': <String>[asset.assetId],
        },
      );
      final reopened = ImageLookupHistoryRepositoryImpl(
        dataSource,
        assetStore: reopenedStore,
      );
      final loaded = await reopened.load('profile-a');
      expect(loaded.single.results.single.source.path, isNotEmpty);
      expect(
        await File(loaded.single.results.single.source.path).readAsBytes(),
        <int>[1, 2, 3],
      );
    },
  );

  test(
    'clear drops history refs but respects a pinned preview lease',
    () async {
      final asset = await store.saveAsset(
        profileId: 'profile-a',
        originalUrl: 'https://example.test/a',
        bytes: Uint8List.fromList(<int>[1]),
      );
      await repository.save(_session('a', assetId: asset.assetId));
      final preview = await store.acquire(
        profileId: 'profile-a',
        assetId: asset.assetId,
        ownerId: 'preview',
      );

      await repository.clear('profile-a');
      expect(await File(asset.path).exists(), isTrue);
      await store.release(preview);
      expect(await File(asset.path).exists(), isFalse);
    },
  );

  test('history cap evicts the oldest asset reference', () async {
    final assets = <ImageLookupManagedAsset>[];
    for (var index = 0; index < 11; index++) {
      final asset = await store.saveAsset(
        profileId: 'profile-a',
        originalUrl: 'https://example.test/$index',
        bytes: Uint8List.fromList(<int>[index]),
      );
      assets.add(asset);
      await repository.save(
        _session('session-$index', assetId: asset.assetId, day: index + 1),
      );
    }

    expect(await File(assets.first.path).exists(), isFalse);
    expect(await File(assets.last.path).exists(), isTrue);
  });

  test(
    'eviction failure keeps the newly saved asset after UI lease release',
    () async {
      for (var index = 0; index < 10; index++) {
        final existing = await store.saveAsset(
          profileId: 'profile-a',
          originalUrl: 'https://example.test/existing-$index',
          bytes: Uint8List.fromList(<int>[index]),
        );
        await repository.save(
          _session(
            'existing-$index',
            assetId: existing.assetId,
            day: index + 1,
          ),
        );
      }
      final asset = await store.saveAsset(
        profileId: 'profile-a',
        originalUrl: 'https://example.test/eviction',
        bytes: Uint8List.fromList(<int>[11, 12]),
      );
      final active = await store.acquire(
        profileId: 'profile-a',
        assetId: asset.assetId,
        ownerId: 'active-search',
      );
      dataSource.failDelete = true;

      await expectLater(
        repository.save(_session('eviction', assetId: asset.assetId, day: 11)),
        throwsStateError,
      );
      await store.release(active);
      expect(await File(asset.path).exists(), isTrue);

      dataSource.failDelete = false;
      final reopenedStore = FileImageLookupAssetStore(root);
      await reopenedStore.initialize(
        historyReferences: <String, Iterable<String>>{
          'profile-a': <String>[asset.assetId],
        },
      );
      final reopened = ImageLookupHistoryRepositoryImpl(
        dataSource,
        assetStore: reopenedStore,
      );
      final loaded = await reopened.load('profile-a');
      expect(loaded.any((session) => session.id == 'eviction'), isTrue);
      final source = loaded
          .firstWhere((session) => session.id == 'eviction')
          .results
          .single
          .source;
      expect(await File(source.path).readAsBytes(), <int>[11, 12]);
    },
  );

  test(
    'loading a missing managed asset never falls back to its stale path',
    () async {
      final asset = await store.saveAsset(
        profileId: 'profile-a',
        originalUrl: 'https://example.test/a',
        bytes: Uint8List.fromList(<int>[1]),
      );
      await repository.save(_session('a', assetId: asset.assetId));
      await store.deleteProfile('profile-a');

      final loaded = await repository.load('profile-a');
      expect(loaded.single.results.single.source.path, isEmpty);
    },
  );

  test('one malformed cached id does not hide valid history sources', () async {
    final asset = await store.saveAsset(
      profileId: 'profile-a',
      originalUrl: 'https://example.test/valid',
      bytes: Uint8List.fromList(<int>[5]),
    );
    final valid = _session(
      'valid',
      assetId: asset.assetId,
    ).results.single.source;
    final invalid = ImageLookupSource(
      path: '/untrusted/stale',
      name: 'bad',
      size: 1,
      lastModified: DateTime(2025),
      cachedAssetId: '../outside',
      originalUrl: 'https://example.test/bad',
    );
    final mixed = ImageLookupSession(
      id: 'mixed',
      profileId: 'profile-a',
      createdAt: DateTime(2025, 2, 1),
      sensitivity: DuplicateSensitivity.balanced,
      results: <ImageLookupResult>[
        ImageLookupResult(source: valid, matches: const []),
        ImageLookupResult(source: invalid, matches: const []),
      ],
      hasPartialCoverage: false,
      searchedLibraryImages: 0,
    );
    await repository.save(mixed);

    final loaded = await repository.load('profile-a');
    final session = loaded.single;
    expect(session.results.first.source.path, equals(asset.path));
    expect(session.results.last.source.path, isEmpty);
  });

  test('profile references remain isolated', () async {
    final first = await store.saveAsset(
      profileId: 'profile-a',
      originalUrl: 'https://example.test/a',
      bytes: Uint8List.fromList(<int>[1]),
    );
    final second = await store.saveAsset(
      profileId: 'profile-b',
      originalUrl: 'https://example.test/b',
      bytes: Uint8List.fromList(<int>[2]),
    );
    await repository.save(_session('a', assetId: first.assetId));
    await repository.save(
      _session('b', profileId: 'profile-b', assetId: second.assetId),
    );

    await repository.clear('profile-a');
    expect(await File(first.path).exists(), isFalse);
    expect(await File(second.path).exists(), isTrue);
  });
}
