import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_fast_view/features/duplicates/data/services/image_lookup_asset_store.dart';
import 'package:media_fast_view/features/duplicates/data/services/image_lookup_link_importer.dart';
import 'package:media_fast_view/features/duplicates/data/services/native_compact_descriptor_generator.dart';
import 'package:media_fast_view/features/duplicates/data/services/perceptual_hasher.dart';
import 'package:path/path.dart' as p;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('downloads a link without changing matching input bytes', (
    tester,
  ) async {
    // Pump a test-only root instead of the application root. This test must not
    // bootstrap or migrate the user's Isar database.
    await tester.pumpWidget(const SizedBox.shrink());

    final tempRoot = await Directory.systemTemp.createTemp(
      'media-fast-view-link-integration-',
    );
    final server = await _FixtureServer.start(_fixtureBytes);
    final store = FileImageLookupAssetStore(
      Directory(p.join(tempRoot.path, 'managed-assets')),
    );
    final profileId = 'integration-profile';
    final importer = HttpImageLookupLinkImporter(
      assetStore: Future<ImageLookupAssetStore>.value(store),
    );
    final budget = ImageLookupLinkBudget();
    ImageLookupLinkImport? imported;

    try {
      await store.initialize();
      final localPath = p.join(tempRoot.path, 'local-fixture.png');
      final localFile = await File(
        localPath,
      ).writeAsBytes(_fixtureBytes, flush: true);
      final localHash = await const PerceptualHasher().hashFile(localPath);
      expect(localHash, isNotNull);
      final localDescriptor =
          await const NativeCompactImageDescriptorGenerator().generate(
            path: localPath,
          );
      expect(localDescriptor, isNotNull);

      final sourceUrl = server.fixtureUrl.replace(
        queryParameters: <String, String>{'signed': 'query-value'},
      );
      final progress = <ImageLookupLinkProgress>[];
      final importResult = await importer.importLink(
        sourceUrl.toString(),
        profileId: profileId,
        ownerId: 'integration-owner',
        cancellation: ImageLookupLinkCancellation(),
        budget: budget,
        onProgress: progress.add,
      );
      imported = importResult;
      expect(server.requestCount, 1);
      expect(server.lastRequestUri?.queryParameters['signed'], 'query-value');
      expect(progress.any((entry) => entry.isChecking), isTrue);

      final importedSource = importResult.source;
      expect(importedSource.originalUrl, sourceUrl.toString());
      expect(importedSource.cachedAssetId, isNotNull);

      final downloadedBytes = await File(importedSource.path).readAsBytes();
      expect(downloadedBytes, orderedEquals(_fixtureBytes));
      expect(sha256.convert(downloadedBytes), sha256.convert(_fixtureBytes));
      expect(await localFile.length(), _fixtureBytes.length);
      expect(await File(importedSource.path).length(), _fixtureBytes.length);

      final downloadedHash = await const PerceptualHasher().hashFile(
        importedSource.path,
      );
      expect(downloadedHash, isNotNull);
      expect(downloadedHash!.hash, localHash!.hash);
      expect(downloadedHash.width, localHash.width);
      expect(downloadedHash.height, localHash.height);

      // This invokes the real macOS method channel and native compact
      // descriptor generator. A missing channel is a test failure, not a fake.
      final downloadedDescriptor =
          await const NativeCompactImageDescriptorGenerator().generate(
            path: importedSource.path,
          );
      expect(downloadedDescriptor, isNotNull);
      expect(
        downloadedDescriptor!.fullFrameHash,
        localDescriptor!.fullFrameHash,
      );
      expect(
        downloadedDescriptor.centerCropHash,
        localDescriptor.centerCropHash,
      );
      expect(downloadedDescriptor.width, localDescriptor.width);
      expect(downloadedDescriptor.height, localDescriptor.height);

      expect(
        await store.resolvePath(
          profileId: profileId,
          assetId: importedSource.cachedAssetId!,
        ),
        importedSource.path,
      );

      // Explicitly release the production import lease and budget, then verify
      // the generated file and metadata are removed.
      await store.release(importResult.lease);
      budget.release(importResult.byteCount);
      expect(await File(importedSource.path).exists(), isFalse);
      expect(
        await store.resolvePath(
          profileId: profileId,
          assetId: importedSource.cachedAssetId!,
        ),
        isNull,
      );
    } finally {
      final result = imported;
      if (result != null && await File(result.source.path).exists()) {
        await store.release(result.lease);
        budget.release(result.byteCount);
      }
      await server.close();
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
      expect(await tempRoot.exists(), isFalse);
    }
  });
}

class _FixtureServer {
  _FixtureServer._(this._server);

  final HttpServer _server;
  int requestCount = 0;
  Uri? lastRequestUri;

  Uri get fixtureUrl => Uri(
    scheme: 'http',
    host: InternetAddress.loopbackIPv4.host,
    port: _server.port,
    path: '/fixture.png',
  );

  static Future<_FixtureServer> start(Uint8List bytes) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final fixtureServer = _FixtureServer._(server);
    server.listen((request) async {
      fixtureServer.requestCount++;
      fixtureServer.lastRequestUri = request.uri;
      if (request.uri.path != '/fixture.png') {
        request.response
          ..statusCode = HttpStatus.notFound
          ..close();
        return;
      }
      request.response.headers
        ..contentType = ContentType('image', 'png')
        ..contentLength = bytes.length;
      request.response.add(bytes);
      await request.response.close();
    });
    return fixtureServer;
  }

  Future<void> close() => _server.close(force: true);
}

final Uint8List _fixtureBytes = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  ),
);
