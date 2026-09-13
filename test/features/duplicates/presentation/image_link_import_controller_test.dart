import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/data/services/image_lookup_asset_store.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_source.dart';
import 'package:media_fast_view/features/duplicates/presentation/controllers/image_link_import_controller.dart';

class _FakeImporter implements ImageLinkImporter {
  final Set<String> failures = <String>{};
  bool reserveBudget = false;
  int active = 0;
  int maximumActive = 0;

  @override
  Future<ImageLinkImportResult> importLink(
    String normalizedUrl, {
    required String profileId,
    required String ownerId,
    required ImageLinkImportCancellation cancellation,
    required ImageLinkImportBudget budget,
    void Function(ImageLinkImportProgress progress)? onProgress,
  }) async {
    active++;
    maximumActive = active > maximumActive ? active : maximumActive;
    if (reserveBudget) {
      budget.consume(20);
    }
    onProgress?.call(
      const ImageLinkImportProgress(bytesReceived: 10, totalBytes: 20),
    );
    try {
      if (failures.contains(normalizedUrl)) {
        throw StateError('download failed');
      }
      onProgress?.call(
        const ImageLinkImportProgress(
          bytesReceived: 20,
          totalBytes: 20,
          isChecking: true,
        ),
      );
      return ImageLinkImportResult(
        source: _source(normalizedUrl),
        lease: _lease(normalizedUrl),
        byteCount: 20,
      );
    } finally {
      active--;
    }
  }
}

class _CancellationIgnoringImporter implements ImageLinkImporter {
  _CancellationIgnoringImporter(this.gate);

  final Completer<void> gate;

  @override
  Future<ImageLinkImportResult> importLink(
    String normalizedUrl, {
    required String profileId,
    required String ownerId,
    required ImageLinkImportCancellation cancellation,
    required ImageLinkImportBudget budget,
    void Function(ImageLinkImportProgress progress)? onProgress,
  }) async {
    budget.consume(32);
    onProgress?.call(
      const ImageLinkImportProgress(bytesReceived: 32, totalBytes: 32),
    );
    // A real transport should cancel promptly, but the controller must still
    // dispose of a completion queued before cancellation.
    await gate.future;
    return ImageLinkImportResult(
      source: _source(normalizedUrl),
      lease: _lease(normalizedUrl),
      byteCount: 32,
    );
  }
}

class _DelayedTransferStore extends _FakeStore {
  _DelayedTransferStore(this.gate);

  final Completer<void> gate;

  @override
  Future<ImageLookupAssetLease> transfer(
    ImageLookupAssetLease lease, {
    required String ownerId,
  }) async {
    await gate.future;
    return super.transfer(lease, ownerId: ownerId);
  }
}

ImageLookupAssetLease _lease(String value) => ImageLookupAssetLease(
  profileId: 'profile',
  assetId: value,
  ownerId: 'owner',
  token: 'token-$value',
);

class _FakeStore implements ImageLookupAssetStore {
  int transferCalls = 0;
  int releaseCalls = 0;

  @override
  Future<void> initialize({
    Map<String, Iterable<String>> historyReferences =
        const <String, Iterable<String>>{},
  }) async {}

  @override
  Future<ImageLookupManagedAsset> saveAsset({
    required String profileId,
    required String originalUrl,
    required List<int> bytes,
    String? assetId,
  }) => throw UnimplementedError();

  @override
  Future<ImageLookupAssetStaging> beginAsset({
    required String profileId,
    required String originalUrl,
    String? assetId,
  }) => throw UnimplementedError();

  @override
  Future<ImageLookupManagedAsset> commitAsset(
    ImageLookupAssetStaging staging,
  ) => throw UnimplementedError();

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
  }) async => _lease(assetId);

  @override
  Future<ImageLookupAssetLease> transfer(
    ImageLookupAssetLease lease, {
    required String ownerId,
  }) async {
    transferCalls++;
    return ImageLookupAssetLease(
      profileId: lease.profileId,
      assetId: lease.assetId,
      ownerId: ownerId,
      token: 'transferred-${lease.assetId}',
    );
  }

  @override
  Future<void> release(ImageLookupAssetLease lease) async {
    releaseCalls++;
  }

  @override
  Future<void> retainHistoryReferences(
    String profileId,
    Iterable<String> assetIds,
  ) async {}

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

ImageLookupSource _source(String url) => ImageLookupSource(
  path: '/tmp/${Uri.parse(url).host}.jpg',
  name: 'image.jpg',
  size: 20,
  lastModified: DateTime(2025),
  originalUrl: url,
  cachedAssetId: 'asset-${Uri.parse(url).host}',
);

ImageLinkImportController _controller(
  _FakeImporter importer,
  _FakeStore store,
) => ImageLinkImportController(
  profileId: 'profile',
  importer: importer,
  assetStore: Future<ImageLookupAssetStore>.value(store),
);

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  test('normalizes fragments but preserves signed query parameters', () {
    expect(
      normalizeImageLinkUrl(
        '  https://cdn.example/image.jpg?token=a%2Bb&expires=5#preview  ',
      ),
      'https://cdn.example/image.jpg?token=a%2Bb&expires=5',
    );
    expect(normalizeImageLinkUrl('file:///tmp/image.jpg'), isNull);
  });

  test('deduplicates links and imports at most two concurrently', () async {
    final importer = _FakeImporter();
    final controller = _controller(importer, _FakeStore());
    for (var index = 0; index < 4; index++) {
      controller.addUrl('https://cdn.example/$index.jpg');
    }
    expect(controller.addUrl('https://cdn.example/0.jpg#fragment'), isNull);
    await _settle();
    expect(importer.maximumActive, lessThanOrEqualTo(2));
    expect(controller.readyCount, 4);
    controller.dispose();
  });

  test('failed rows can retry and removed rows release their lease', () async {
    final importer = _FakeImporter()
      ..failures.add('https://cdn.example/fail.jpg');
    final store = _FakeStore();
    final controller = _controller(importer, store);
    final item = controller.addUrl('https://cdn.example/fail.jpg')!;
    await _settle();
    expect(controller.items.single.status, ImageLinkImportStatus.failed);
    importer.failures.clear();
    controller.retry(item.id);
    await _settle();
    expect(controller.items.single.status, ImageLinkImportStatus.ready);
    controller.remove(controller.items.single.id);
    await _settle();
    expect(controller.items, isEmpty);
    expect(store.releaseCalls, 1);
    controller.dispose();
  });

  test(
    'transfer excludes failures and discard leaves transferred leases',
    () async {
      final importer = _FakeImporter()
        ..failures.add('https://cdn.example/fail.jpg');
      final store = _FakeStore();
      final controller = _controller(importer, store);
      controller.addUrl('https://cdn.example/ok.jpg');
      controller.addUrl('https://cdn.example/fail.jpg');
      await _settle();
      expect(controller.canSearch, isTrue);
      final sources = await controller.transferReadySources();
      expect(sources, hasLength(1));
      expect(store.transferCalls, 1);
      expect(controller.takeTransferredLeases(), hasLength(1));
      await controller.discard();
      expect(store.releaseCalls, 0);
      controller.dispose();
    },
  );

  test(
    'late completion after row removal releases its lease and byte budget',
    () async {
      final gate = Completer<void>();
      final importer = _CancellationIgnoringImporter(gate);
      final store = _FakeStore();
      final budget = ImageLinkImportBudget(maximumBytes: 32);
      final controller = ImageLinkImportController(
        profileId: 'profile',
        importer: importer,
        assetStore: Future<ImageLookupAssetStore>.value(store),
        budget: budget,
      );
      final item = controller.addUrl('https://cdn.example/late.jpg')!;
      await Future<void>.delayed(Duration.zero);

      controller.remove(item.id);
      await controller.discard();
      expect(budget.consumedBytes, 32);

      gate.complete();
      await _settle();
      expect(store.releaseCalls, 1);
      expect(budget.consumedBytes, 0);
      controller.dispose();
    },
  );

  test(
    'removing a ready row releases its successful byte reservation',
    () async {
      final importer = _FakeImporter()..reserveBudget = true;
      final store = _FakeStore();
      final budget = ImageLinkImportBudget(maximumBytes: 20);
      final controller = ImageLinkImportController(
        profileId: 'profile',
        importer: importer,
        assetStore: Future<ImageLookupAssetStore>.value(store),
        budget: budget,
      );
      final item = controller.addUrl('https://cdn.example/ready.jpg')!;
      await _settle();
      expect(budget.consumedBytes, 20);

      controller.remove(item.id);
      await _settle();
      expect(store.releaseCalls, 1);
      expect(budget.consumedBytes, 0);
      controller.dispose();
    },
  );

  test(
    'discard waits for an in-flight lease transfer before releasing it',
    () async {
      final gate = Completer<void>();
      final store = _DelayedTransferStore(gate);
      final controller = _controller(_FakeImporter(), store);
      controller.addUrl('https://cdn.example/transfer.jpg');
      await _settle();

      final transfer = controller.transferReadySources();
      await Future<void>.delayed(Duration.zero);
      final discard = controller.discard();
      await Future<void>.delayed(Duration.zero);
      expect(store.releaseCalls, 0);

      gate.complete();
      expect(await transfer, isEmpty);
      await discard;
      expect(store.releaseCalls, 1);
      controller.dispose();
    },
  );
}
