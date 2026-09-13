import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/data/services/image_lookup_asset_store.dart';
import 'package:media_fast_view/features/duplicates/data/services/image_lookup_link_importer.dart';

void main() {
  test('normalizes direct links without dropping signed query parameters', () {
    expect(
      normalizeImageLookupLinkUrl(
        '  https://cdn.example/image.jpg?token=a%2Bb&expires=5#preview  ',
      ),
      'https://cdn.example/image.jpg?token=a%2Bb&expires=5',
    );
    expect(
      normalizeImageLookupLinkUrl('https://user:pass@cdn.example/a'),
      isNull,
    );
    expect(normalizeImageLookupLinkUrl('file:///tmp/image.jpg'), isNull);
  });

  test('streams bytes to a staged asset and releases its lease', () async {
    final bytes = Uint8List.fromList(List<int>.generate(4096, (i) => i % 251));
    final server = await _TestServer.start((request) async {
      request.response.headers.contentLength = bytes.length;
      request.response.add(bytes);
      await request.response.close();
    });
    final root = await Directory.systemTemp.createTemp(
      'media-fast-view-link-importer-test-',
    );
    final store = FileImageLookupAssetStore(Directory('${root.path}/assets'));
    await store.initialize();
    final importer = HttpImageLookupLinkImporter(
      assetStore: Future<ImageLookupAssetStore>.value(store),
      validator: (file) async {
        expect(await file.readAsBytes(), orderedEquals(bytes));
      },
    );
    final budget = ImageLookupLinkBudget(maximumBytes: bytes.length + 1);
    final progress = <ImageLookupLinkProgress>[];

    try {
      final result = await importer.importLink(
        server.url.toString(),
        profileId: 'test-profile',
        ownerId: 'test-owner',
        cancellation: ImageLookupLinkCancellation(),
        budget: budget,
        onProgress: progress.add,
      );
      expect(
        await File(result.source.path).readAsBytes(),
        orderedEquals(bytes),
      );
      expect(result.byteCount, bytes.length);
      expect(budget.consumedBytes, bytes.length);
      expect(progress.last.isChecking, isTrue);
      await store.release(result.lease);
      budget.release(result.byteCount);
      expect(await File(result.source.path).exists(), isFalse);
      expect(budget.consumedBytes, 0);
    } finally {
      await server.close();
      await root.delete(recursive: true);
    }
  });

  test('enforces the shared budget and cleans staged bytes', () async {
    final server = await _TestServer.start((request) async {
      request.response.add(const <int>[1, 2, 3, 4, 5]);
      await request.response.close();
    });
    final root = await Directory.systemTemp.createTemp(
      'media-fast-view-link-budget-test-',
    );
    final store = FileImageLookupAssetStore(Directory('${root.path}/assets'));
    await store.initialize();
    final importer = HttpImageLookupLinkImporter(
      assetStore: Future<ImageLookupAssetStore>.value(store),
      validator: (_) async {},
    );
    final budget = ImageLookupLinkBudget(maximumBytes: 4);

    try {
      await expectLater(
        importer.importLink(
          server.url.toString(),
          profileId: 'test-profile',
          ownerId: 'test-owner',
          cancellation: ImageLookupLinkCancellation(),
          budget: budget,
        ),
        throwsA(
          isA<ImageLookupLinkException>().having(
            (error) => error.failure,
            'failure',
            ImageLookupLinkFailure.budgetExceeded,
          ),
        ),
      );
      expect(budget.consumedBytes, 0);
      final entries = await Directory('${root.path}/assets').list().toList();
      expect(entries.whereType<Directory>(), isNotEmpty);
      for (final directory in entries.whereType<Directory>()) {
        expect(await directory.list().toList(), isEmpty);
      }
    } finally {
      await server.close();
      await root.delete(recursive: true);
    }
  });

  test('enforces the streamed per-image byte limit', () async {
    final server = await _TestServer.start((request) async {
      request.response.add(const <int>[1, 2, 3, 4, 5]);
      await request.response.close();
    });
    final root = await Directory.systemTemp.createTemp(
      'media-fast-view-link-image-limit-test-',
    );
    final store = FileImageLookupAssetStore(Directory('${root.path}/assets'));
    await store.initialize();
    final importer = HttpImageLookupLinkImporter(
      assetStore: Future<ImageLookupAssetStore>.value(store),
      maximumBytes: 4,
      validator: (_) async {},
    );

    try {
      await expectLater(
        importer.importLink(
          server.url.toString(),
          profileId: 'test-profile',
          ownerId: 'test-owner',
          cancellation: ImageLookupLinkCancellation(),
          budget: ImageLookupLinkBudget(),
        ),
        throwsA(
          isA<ImageLookupLinkException>().having(
            (error) => error.failure,
            'failure',
            ImageLookupLinkFailure.responseTooLarge,
          ),
        ),
      );
    } finally {
      await server.close();
      await root.delete(recursive: true);
    }
  });

  test('follows a bounded redirect and preserves the original link', () async {
    final targetBytes = Uint8List.fromList(<int>[9, 8, 7]);
    final server = await _TestServer.start((request) async {
      if (request.uri.path == '/start') {
        request.response
          ..statusCode = HttpStatus.found
          ..headers.set(HttpHeaders.locationHeader, '/target');
        await request.response.close();
        return;
      }
      request.response.add(targetBytes);
      await request.response.close();
    }, path: '/start');
    final root = await Directory.systemTemp.createTemp(
      'media-fast-view-link-redirect-test-',
    );
    final store = FileImageLookupAssetStore(Directory('${root.path}/assets'));
    await store.initialize();
    final importer = HttpImageLookupLinkImporter(
      assetStore: Future<ImageLookupAssetStore>.value(store),
      validator: (_) async {},
    );

    try {
      final result = await importer.importLink(
        server.url.toString(),
        profileId: 'test-profile',
        ownerId: 'test-owner',
        cancellation: ImageLookupLinkCancellation(),
        budget: ImageLookupLinkBudget(),
      );
      expect(result.source.originalUrl, server.url.toString());
      expect(await File(result.source.path).readAsBytes(), targetBytes);
      await store.release(result.lease);
    } finally {
      await server.close();
      await root.delete(recursive: true);
    }
  });

  test(
    'rejects a corrupt or HTML response before committing an asset',
    () async {
      final server = await _TestServer.start((request) async {
        request.response
          ..headers.contentType = ContentType.html
          ..contentLength = 13;
        request.response.add(utf8.encode('<html></html>'));
        await request.response.close();
      });
      final root = await Directory.systemTemp.createTemp(
        'media-fast-view-link-invalid-image-test-',
      );
      final store = FileImageLookupAssetStore(Directory('${root.path}/assets'));
      await store.initialize();
      final importer = HttpImageLookupLinkImporter(
        assetStore: Future<ImageLookupAssetStore>.value(store),
      );

      try {
        await expectLater(
          importer.importLink(
            server.url.toString(),
            profileId: 'test-profile',
            ownerId: 'test-owner',
            cancellation: ImageLookupLinkCancellation(),
            budget: ImageLookupLinkBudget(),
          ),
          throwsA(
            isA<ImageLookupLinkException>().having(
              (error) => error.failure,
              'failure',
              ImageLookupLinkFailure.invalidImage,
            ),
          ),
        );
      } finally {
        await server.close();
        await root.delete(recursive: true);
      }
    },
  );

  test('rejects a redirect chain beyond the five-hop limit', () async {
    final server = await _TestServer.start((request) async {
      final hop = int.parse(request.uri.path.substring(2));
      request.response
        ..statusCode = HttpStatus.found
        ..headers.set(HttpHeaders.locationHeader, '/r${hop + 1}');
      await request.response.close();
    }, path: '/r0');
    final root = await Directory.systemTemp.createTemp(
      'media-fast-view-link-redirect-limit-test-',
    );
    final store = FileImageLookupAssetStore(Directory('${root.path}/assets'));
    await store.initialize();
    final importer = HttpImageLookupLinkImporter(
      assetStore: Future<ImageLookupAssetStore>.value(store),
    );

    try {
      await expectLater(
        importer.importLink(
          server.url.toString(),
          profileId: 'test-profile',
          ownerId: 'test-owner',
          cancellation: ImageLookupLinkCancellation(),
          budget: ImageLookupLinkBudget(),
        ),
        throwsA(
          isA<ImageLookupLinkException>().having(
            (error) => error.failure,
            'failure',
            ImageLookupLinkFailure.redirectLimitExceeded,
          ),
        ),
      );
    } finally {
      await server.close();
      await root.delete(recursive: true);
    }
  });

  test('enforces inactivity timeout while reading the response', () async {
    final server = await _TestServer.start((request) async {
      request.response.add(const <int>[1]);
      await request.response.flush();
      await Future<void>.delayed(const Duration(seconds: 2));
      await request.response.close();
    });
    final root = await Directory.systemTemp.createTemp(
      'media-fast-view-link-inactivity-test-',
    );
    final store = FileImageLookupAssetStore(Directory('${root.path}/assets'));
    await store.initialize();
    final importer = HttpImageLookupLinkImporter(
      assetStore: Future<ImageLookupAssetStore>.value(store),
      inactivityTimeout: const Duration(milliseconds: 50),
      validator: (_) async {},
    );
    final budget = ImageLookupLinkBudget();

    try {
      await expectLater(
        importer.importLink(
          server.url.toString(),
          profileId: 'test-profile',
          ownerId: 'test-owner',
          cancellation: ImageLookupLinkCancellation(),
          budget: budget,
        ),
        throwsA(
          isA<ImageLookupLinkException>().having(
            (error) => error.failure,
            'failure',
            ImageLookupLinkFailure.timedOut,
          ),
        ),
      );
      expect(budget.consumedBytes, 0);
    } finally {
      await server.close();
      await root.delete(recursive: true);
    }
  });

  test('caps the per-image limit at 20 MiB', () {
    expect(
      () => HttpImageLookupLinkImporter(
        assetStore: Future<ImageLookupAssetStore>.value(
          FileImageLookupAssetStore(Directory.systemTemp),
        ),
        maximumBytes: maximumImageLookupLinkBytes + 1,
      ),
      throwsArgumentError,
    );
  });

  test('rejects an image descriptor above the 50 megapixel limit', () async {
    final server = await _TestServer.start((request) async {
      final bytes = _pngHeader(width: 10_000, height: 5_001);
      request.response
        ..headers.contentLength = bytes.length
        ..headers.contentType = ContentType('image', 'png');
      request.response.add(bytes);
      await request.response.close();
    });
    final root = await Directory.systemTemp.createTemp(
      'media-fast-view-link-pixel-limit-test-',
    );
    final store = FileImageLookupAssetStore(Directory('${root.path}/assets'));
    await store.initialize();
    final importer = HttpImageLookupLinkImporter(
      assetStore: Future<ImageLookupAssetStore>.value(store),
    );

    try {
      await expectLater(
        importer.importLink(
          server.url.toString(),
          profileId: 'test-profile',
          ownerId: 'test-owner',
          cancellation: ImageLookupLinkCancellation(),
          budget: ImageLookupLinkBudget(),
        ),
        throwsA(
          isA<ImageLookupLinkException>().having(
            (error) => error.failure,
            'failure',
            ImageLookupLinkFailure.imageTooLarge,
          ),
        ),
      );
    } finally {
      await server.close();
      await root.delete(recursive: true);
    }
  });

  test(
    'cancellation force-closes a slow response and releases budget',
    () async {
      final server = await _TestServer.start((request) async {
        request.response.add(const <int>[1]);
        await request.response.flush();
        await Future<void>.delayed(const Duration(seconds: 2));
        request.response.add(const <int>[2]);
        await request.response.close();
      });
      final root = await Directory.systemTemp.createTemp(
        'media-fast-view-link-cancel-test-',
      );
      final store = FileImageLookupAssetStore(Directory('${root.path}/assets'));
      await store.initialize();
      final importer = HttpImageLookupLinkImporter(
        assetStore: Future<ImageLookupAssetStore>.value(store),
        validator: (_) async {},
      );
      final cancellation = ImageLookupLinkCancellation();
      final budget = ImageLookupLinkBudget();

      try {
        final operation = importer.importLink(
          server.url.toString(),
          profileId: 'test-profile',
          ownerId: 'test-owner',
          cancellation: cancellation,
          budget: budget,
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        cancellation.cancel();
        await expectLater(operation, throwsA(isA<ImageLookupLinkException>()));
        expect(budget.consumedBytes, 0);
      } finally {
        await server.close();
        await root.delete(recursive: true);
      }
    },
  );

  test('overall timeout interrupts a validator that never completes', () async {
    final server = await _TestServer.start((request) async {
      request.response.add(const <int>[1, 2, 3]);
      await request.response.close();
    });
    final root = await Directory.systemTemp.createTemp(
      'media-fast-view-link-validator-timeout-test-',
    );
    final store = FileImageLookupAssetStore(Directory('${root.path}/assets'));
    await store.initialize();
    final neverCompletes = Completer<void>();
    final importer = HttpImageLookupLinkImporter(
      assetStore: Future<ImageLookupAssetStore>.value(store),
      overallTimeout: const Duration(milliseconds: 50),
      validator: (_) => neverCompletes.future,
    );
    final budget = ImageLookupLinkBudget();
    final started = DateTime.now();

    try {
      await expectLater(
        importer.importLink(
          server.url.toString(),
          profileId: 'test-profile',
          ownerId: 'test-owner',
          cancellation: ImageLookupLinkCancellation(),
          budget: budget,
        ),
        throwsA(
          isA<ImageLookupLinkException>().having(
            (error) => error.failure,
            'failure',
            ImageLookupLinkFailure.timedOut,
          ),
        ),
      );
      expect(
        DateTime.now().difference(started),
        lessThan(const Duration(seconds: 1)),
      );
      expect(budget.consumedBytes, 0);
    } finally {
      neverCompletes.complete();
      await server.close();
      await root.delete(recursive: true);
    }
  });
}

class _TestServer {
  _TestServer._(this._server, this.path);

  final HttpServer _server;
  final String path;

  Uri get url => Uri(
    scheme: 'http',
    host: InternetAddress.loopbackIPv4.host,
    port: _server.port,
    path: path,
  );

  static Future<_TestServer> start(
    Future<void> Function(HttpRequest request) handler, {
    String path = '/image',
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(handler);
    return _TestServer._(server, path);
  }

  Future<void> close() => _server.close(force: true);
}

Uint8List _pngHeader({required int width, required int height}) {
  final ihdr = Uint8List(13)
    ..buffer.asByteData().setUint32(0, width, Endian.big)
    ..buffer.asByteData().setUint32(4, height, Endian.big)
    ..buffer.asByteData().setUint8(8, 8)
    ..buffer.asByteData().setUint8(9, 2);
  return Uint8List.fromList(<int>[
    137,
    80,
    78,
    71,
    13,
    10,
    26,
    10,
    ..._pngChunk('IHDR', ihdr),
    ..._pngChunk('IDAT', ZLibCodec().encode(const <int>[])),
    ..._pngChunk('IEND', const <int>[]),
  ]);
}

List<int> _pngChunk(String type, List<int> data) {
  final typeBytes = type.codeUnits;
  final payload = <int>[...typeBytes, ...data];
  final result = BytesBuilder()
    ..add(_uint32(data.length))
    ..add(payload)
    ..add(_uint32(_crc32(payload)));
  return result.takeBytes();
}

List<int> _uint32(int value) => <int>[
  (value >> 24) & 0xff,
  (value >> 16) & 0xff,
  (value >> 8) & 0xff,
  value & 0xff,
];

int _crc32(List<int> bytes) {
  var crc = 0xffffffff;
  for (final byte in bytes) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
    }
  }
  return (crc ^ 0xffffffff) & 0xffffffff;
}
