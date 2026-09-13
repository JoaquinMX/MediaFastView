import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/data/services/image_lookup_asset_store.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('media-fast-view-assets-');
  });

  tearDown(() {
    if (root.existsSync()) {
      root.deleteSync(recursive: true);
    }
  });

  test(
    'leases and saved history references independently keep bytes alive',
    () async {
      final store = FileImageLookupAssetStore(root);
      await store.initialize();
      final asset = await store.saveAsset(
        profileId: 'profile-a',
        originalUrl: 'https://example.test/image',
        bytes: Uint8List.fromList(<int>[1, 2, 3]),
      );

      final lease = await store.acquire(
        profileId: 'profile-a',
        assetId: asset.assetId,
        ownerId: 'draft',
      );
      await store.retainHistoryReferences('profile-a', <String>[asset.assetId]);
      await store.release(lease);
      expect(
        await store.resolvePath(profileId: 'profile-a', assetId: asset.assetId),
        isNotNull,
      );

      await store.releaseHistoryReferences('profile-a', <String>[
        asset.assetId,
      ]);
      expect(
        await store.resolvePath(profileId: 'profile-a', assetId: asset.assetId),
        isNull,
      );
    },
  );

  test(
    'startup reconciliation preserves referenced assets and drops orphans',
    () async {
      final first = FileImageLookupAssetStore(root);
      await first.initialize();
      final retained = await first.saveAsset(
        profileId: 'profile-a',
        originalUrl: 'https://example.test/retained',
        bytes: Uint8List.fromList(<int>[4, 5]),
      );
      final orphan = await first.saveAsset(
        profileId: 'profile-a',
        originalUrl: 'https://example.test/orphan',
        bytes: Uint8List.fromList(<int>[6, 7]),
      );
      await first.retainHistoryReferences('profile-a', <String>[
        retained.assetId,
      ]);

      final second = FileImageLookupAssetStore(root);
      await second.initialize(
        historyReferences: <String, Iterable<String>>{
          'profile-a': <String>[retained.assetId],
        },
      );
      expect(
        await second.resolvePath(
          profileId: 'profile-a',
          assetId: retained.assetId,
        ),
        isNotNull,
      );
      expect(
        await second.resolvePath(
          profileId: 'profile-a',
          assetId: orphan.assetId,
        ),
        isNull,
      );

      final partial = File('${retained.path}.partial');
      await partial.writeAsBytes(<int>[9]);
      final third = FileImageLookupAssetStore(root);
      await third.initialize(
        historyReferences: <String, Iterable<String>>{
          'profile-a': <String>[retained.assetId],
        },
      );
      expect(await partial.exists(), isFalse);
    },
  );

  test(
    'startup restores history references for two profiles before cleanup',
    () async {
      final first = FileImageLookupAssetStore(root);
      await first.initialize();
      final retainedA = await first.saveAsset(
        profileId: 'profile-a',
        originalUrl: 'https://example.test/a-retained',
        bytes: Uint8List.fromList(<int>[1]),
      );
      final orphanA = await first.saveAsset(
        profileId: 'profile-a',
        originalUrl: 'https://example.test/a-orphan',
        bytes: Uint8List.fromList(<int>[2]),
      );
      final retainedB = await first.saveAsset(
        profileId: 'profile-b',
        originalUrl: 'https://example.test/b-retained',
        bytes: Uint8List.fromList(<int>[3]),
      );
      final orphanB = await first.saveAsset(
        profileId: 'profile-b',
        originalUrl: 'https://example.test/b-orphan',
        bytes: Uint8List.fromList(<int>[4]),
      );
      await first.retainHistoryReferences('profile-a', <String>[
        retainedA.assetId,
      ]);
      await first.retainHistoryReferences('profile-b', <String>[
        retainedB.assetId,
      ]);

      final restored = FileImageLookupAssetStore(root);
      await restored.initialize(
        historyReferences: <String, Iterable<String>>{
          'profile-a': <String>[retainedA.assetId],
          'profile-b': <String>[retainedB.assetId],
        },
      );
      expect(
        await restored.resolvePath(
          profileId: 'profile-a',
          assetId: retainedA.assetId,
        ),
        isNotNull,
      );
      expect(
        await restored.resolvePath(
          profileId: 'profile-b',
          assetId: retainedB.assetId,
        ),
        isNotNull,
      );
      expect(
        await restored.resolvePath(
          profileId: 'profile-a',
          assetId: orphanA.assetId,
        ),
        isNull,
      );
      expect(
        await restored.resolvePath(
          profileId: 'profile-b',
          assetId: orphanB.assetId,
        ),
        isNull,
      );
    },
  );

  test(
    'unsafe ids and symlinked asset paths never touch external originals',
    () async {
      final external = File('${root.path}-user-original.bin');
      addTearDown(() async {
        if (await external.exists()) {
          await external.delete();
        }
      });
      final originalBytes = Uint8List.fromList(<int>[7, 8, 9]);
      await external.writeAsBytes(originalBytes);

      final store = FileImageLookupAssetStore(root);
      await store.initialize();
      await expectLater(
        store.resolvePath(profileId: 'profile-a', assetId: '../outside'),
        throwsA(isA<ImageLookupAssetException>()),
      );
      await expectLater(
        store.discardCommittedAsset(
          profileId: 'profile-a',
          assetId: '../../user-original',
        ),
        throwsA(isA<ImageLookupAssetException>()),
      );
      expect(await external.readAsBytes(), originalBytes);

      final profileId = 'profile-symlink';
      final partitionName = sha256.convert(utf8.encode(profileId)).toString();
      final partition = Directory('${root.path}/$partitionName');
      await partition.create(recursive: true);
      final link = Link('${partition.path}/asset-id.asset');
      await link.create(external.path);

      final restarted = FileImageLookupAssetStore(root);
      await restarted.initialize(
        historyReferences: <String, Iterable<String>>{
          profileId: const <String>['asset-id'],
        },
      );
      expect(
        await restarted.resolvePath(profileId: profileId, assetId: 'asset-id'),
        isNull,
      );
      expect(await external.readAsBytes(), originalBytes);
    },
  );

  test(
    'profile deletion tombstones late writes but lets active leases drain',
    () async {
      final store = FileImageLookupAssetStore(root);
      await store.initialize();
      final asset = await store.saveAsset(
        profileId: 'profile-a',
        originalUrl: 'https://example.test/image',
        bytes: Uint8List.fromList(<int>[8]),
      );
      final lease = await store.acquire(
        profileId: 'profile-a',
        assetId: asset.assetId,
        ownerId: 'preview',
      );

      await store.deleteProfile('profile-a');
      await expectLater(
        store.saveAsset(
          profileId: 'profile-a',
          originalUrl: 'https://example.test/late',
          bytes: Uint8List.fromList(<int>[1]),
        ),
        throwsA(isA<ImageLookupAssetException>()),
      );
      expect(await File(asset.path).exists(), isTrue);
      await store.release(lease);
      await store.release(lease); // disposal paths may release more than once.
      expect(await File(asset.path).exists(), isFalse);
    },
  );

  test(
    'metadata derives paths from profile and asset ids after root moves',
    () async {
      final first = FileImageLookupAssetStore(root);
      await first.initialize();
      final asset = await first.saveAsset(
        profileId: 'profile-a',
        originalUrl: 'https://example.test/image',
        bytes: Uint8List.fromList(<int>[3]),
      );
      await first.retainHistoryReferences('profile-a', <String>[asset.assetId]);

      final moved = Directory('${root.path}-moved');
      await root.rename(moved.path);
      root = moved;
      final second = FileImageLookupAssetStore(root);
      await second.initialize(
        historyReferences: <String, Iterable<String>>{
          'profile-a': <String>[asset.assetId],
        },
      );
      final resolved = await second.resolvePath(
        profileId: 'profile-a',
        assetId: asset.assetId,
      );
      expect(resolved, startsWith(root.path));
      expect(await File(resolved!).readAsBytes(), <int>[3]);
    },
  );

  test(
    'deleting one profile preserves another profile managed assets',
    () async {
      final store = FileImageLookupAssetStore(root);
      await store.initialize();
      final deletedProfileAsset = await store.saveAsset(
        profileId: 'profile-a',
        originalUrl: 'https://example.test/deleted',
        bytes: Uint8List.fromList(<int>[1]),
      );
      final activeLease = await store.acquire(
        profileId: 'profile-a',
        assetId: deletedProfileAsset.assetId,
        ownerId: 'preview',
      );
      final preservedProfileAsset = await store.saveAsset(
        profileId: 'profile-b',
        originalUrl: 'https://example.test/preserved',
        bytes: Uint8List.fromList(<int>[2]),
      );

      await store.deleteProfile('profile-a');
      expect(await File(deletedProfileAsset.path).exists(), isTrue);
      expect(await File(preservedProfileAsset.path).exists(), isTrue);
      await store.release(activeLease);
      expect(await File(deletedProfileAsset.path).exists(), isFalse);
      expect(await File(preservedProfileAsset.path).exists(), isTrue);
    },
  );
}
