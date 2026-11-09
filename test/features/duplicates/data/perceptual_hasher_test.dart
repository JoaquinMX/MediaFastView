import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/data/services/perceptual_hasher.dart';

/// Baseline hashes below were recorded from the engine decoder on macOS with
/// the current 32x32 root-isolate codec and dHash pipeline. The decoder,
/// grid, and bit order are unchanged by the file-buffer optimisation, so any
/// drift fails here.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const hasher = PerceptualHasher();

  group('PerceptualHasher engine fixtures', () {
    test('jpeg fixture keeps its baseline hash and dimensions', () async {
      const path =
          'test/features/collections/data/people/largest_selfie.jpg';
      final bytes = await File(path).readAsBytes();
      expect(bytes.length, greaterThan(1000000));

      final viaBytes = await hasher.hashBytes(bytes);
      final viaFile = await hasher.hashFile(path);

      expect(viaBytes, isNotNull);
      expect(viaFile, isNotNull);
      // Engine-managed file buffers must decode identically to heap buffers.
      expect(viaFile!.hash, viaBytes!.hash);
      expect(viaFile.width, viaBytes.width);
      expect(viaFile.height, viaBytes.height);

      expect(viaBytes.hash, -1716201098216945242);
      expect(viaBytes.width, 2048);
      expect(viaBytes.height, 1150);
    });

    test('png fixture keeps its baseline hash and dimensions', () async {
      const path =
          'macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_1024.png';
      final bytes = await File(path).readAsBytes();

      final viaBytes = await hasher.hashBytes(bytes);
      final viaFile = await hasher.hashFile(path);

      expect(viaBytes, isNotNull);
      expect(viaFile, isNotNull);
      expect(viaFile!.hash, viaBytes!.hash);
      expect(viaFile.width, viaBytes.width);
      expect(viaFile.height, viaBytes.height);

      expect(viaBytes.hash, 18160120383684608);
      expect(viaBytes.width, 1024);
      expect(viaBytes.height, 1024);
    });

    test('undecodable inputs return null', () async {
      // Missing file.
      expect(
        await hasher.hashFile('/definitely/missing/photo_12345.jpg'),
        isNull,
      );
      // Empty buffer.
      expect(await hasher.hashBytes(Uint8List(0)), isNull);
      // Truncated JPEG: the container opens but no frame is decodable.
      final jpeg = await File(
        'test/features/collections/data/people/largest_selfie.jpg',
      ).readAsBytes();
      expect(
        await hasher.hashBytes(Uint8List.fromList(jpeg.sublist(0, 200))),
        isNull,
      );
      // Random bytes: no image container at all.
      final random = Uint8List.fromList(
        List<int>.generate(1024, (i) => (i * 1103515245 + 12345) & 0xFF),
      );
      expect(await hasher.hashBytes(random), isNull);
    });

    test('heic stills validate on Apple runtimes', () async {
      final bytes = base64Decode(_heicFixture);
      final viaBytes = await hasher.hashBytes(bytes);
      if (viaBytes == null && !_isAppleRuntime) {
        markTestSkipped('HEIC decode needs an Apple ImageIO runtime');
        return;
      }
      expect(viaBytes, isNotNull);
      expect(viaBytes!.hash, -1);
      expect(viaBytes.width, 32);
      expect(viaBytes.height, 32);

      // hashFile must agree with hashBytes on the same content, proving the
      // engine-managed file buffer decodes identically.
      final root = await Directory.systemTemp.createTemp('heic-fixture-');
      addTearDown(() async {
        if (await root.exists()) {
          await root.delete(recursive: true);
        }
      });
      final path = '${root.path}/gradient.heic';
      await File(path).writeAsBytes(bytes);
      final viaFile = await hasher.hashFile(path);
      expect(viaFile, isNotNull);
      expect(viaFile!.hash, viaBytes.hash);
      expect(viaFile.width, 32);
      expect(viaFile.height, 32);
    });

    test('raw (dng) stills validate on Apple runtimes', () async {
      final bytes = base64Decode(_dngFixture);
      final viaBytes = await hasher.hashBytes(bytes);
      if (viaBytes == null && !_isAppleRuntime) {
        markTestSkipped('RAW decode needs an Apple ImageIO runtime');
        return;
      }
      expect(viaBytes, isNotNull);
      expect(viaBytes!.hash, -7783350471297338377);
      expect(viaBytes.width, 24);
      expect(viaBytes.height, 16);

      final root = await Directory.systemTemp.createTemp('dng-fixture-');
      addTearDown(() async {
        if (await root.exists()) {
          await root.delete(recursive: true);
        }
      });
      final path = '${root.path}/gradient.dng';
      await File(path).writeAsBytes(bytes);
      final viaFile = await hasher.hashFile(path);
      expect(viaFile, isNotNull);
      expect(viaFile!.hash, viaBytes.hash);
      expect(viaFile.width, 24);
      expect(viaFile.height, 16);
    });
  });
}

bool get _isAppleRuntime => Platform.isMacOS || Platform.isIOS;

/// 32x32 RGB gradient PNG converted with macOS `sips -s format heic`.
/// Decodes through Apple ImageIO (and the macOS flutter tester).
const String _heicFixture =
    'AAAAJGZ0eXBoZWljAAAAAG1pZjFNaVBybWlhZk1pSEJoZWljAAABhm1ldGEAAAAAAAAA'
    'IWhkbHIAAAAAAAAAAHBpY3QAAAAAAAAAAAAAAAAAAAAAJGRpbmYAAAAcZHJlZgAAAAAA'
    'AAABAAAADHVybCAAAAABAAAADnBpdG0AAAAAAAEAAAAjaWluZgAAAAAAAQAAABVpbmZl'
    'AgAAAAABAABodmMxAAAAAOZpcHJwAAAAxWlwY28AAAATY29scm5jbHgAAgACAAaAAAAA'
    'DGNsbGkAywBAAAAAFGlzcGUAAAAAAAAAIAAAACAAAAAJaXJvdAAAAAAQcGl4aQAAAAAD'
    'CAgIAAAAcWh2Y0MBA3AAAACwAAAAAAAe8AD8/fj4AAALA6AAAQAXQAEMAf//A3AAAAMA'
    'sAAAAwAAAwAecCShAAEAI0IBAQNwAAADALAAAAMAAAMAHqAUIEHAgwjiHuRZVNwICBgC'
    'ogABAAlEAcBhcshEU2QAAAAZaXBtYQAAAAAAAAABAAEGgQIDBYaEAAAAHmlsb2MAAAAA'
    'RAAAAQABAAAAAQAAAboAAAB5AAAAAW1kYXQAAAAAAAAAiQAAAHUoAa+jy4BGffzSxwuc'
    'h9/8fxVJ+9/YMA/ypMheo2M+Jc74J6euvOHQtwklE6P79gk6WyGqLG18U5f3O5rC6a3g'
    'tVdbpdddPHC2HLmG9emV/P9AJpYwH/8lKQjTvCWzX6zAzv4Kc4XUE5q58Vn2aORl336W'
    'w/w=';

/// Minimal 24x16 uncompressed grayscale DNG (TIFF 6.0 container plus the
/// DNGVersion/DNGBackwardVersion/UniqueCameraModel tags ImageIO requires).
const String _dngFixture =
    'SUkqAAgAAAAMAAABAwABAAAAGAAAAAEBAwABAAAAEAAAAAIBAwABAAAACAAAAAMBAwAB'
    'AAAAAQAAAAYBAwABAAAAAQAAABUBAwABAAAAAQAAABYBAwABAAAAEAAAABcBBAABAAAA'
    'gAEAABLGAQAEAAAAAQEAABPGAQAEAAAAAQEAABTGAgAIAAAAlgAAABEBBAABAAAApgAA'
    'AAAAAAAxLjEuMC4wAFRlc3RDYW0AVGVzdENhbQAAChQeKDI8RlBaZG54goyWoKq0vsjS'
    '3OYDDRchKzU/SVNdZ3F7hY+Zo623wcvV3+kGEBokLjhCTFZganR+iJKcprC6xM7Y4uwJ'
    'Ex0nMTtFT1ljbXeBi5WfqbO9x9Hb5e8MFiAqND5IUlxmcHqEjpiirLbAytTe6PIPGSMt'
    'N0FLVV9pc32HkZulr7nDzdfh6/USHCYwOkROWGJsdoCKlJ6osrzG0Nrk7vgVHykzPUdR'
    'W2VveYONl6Grtb/J093n8fsYIiw2QEpUXmhyfIaQmqSuuMLM1uDq9P4bJS85Q01XYWt1'
    'f4mTnaexu8XP2ePt9wEeKDI8RlBaZG54goyWoKq0vsjS3Obw+gQhKzU/SVNdZ3F7hY+Z'
    'o623wcvV3+nz/QckLjhCTFZganR+iJKcprC6xM7Y4uz2AAonMTtFT1ljbXeBi5WfqbO9'
    'x9Hb5e/5Aw0qND5IUlxmcHqEjpiirLbAytTe6PL8BhAtN0FLVV9pc32HkZulr7nDzdfh'
    '6/X/CRM=';
