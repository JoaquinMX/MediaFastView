// Baseline: real temporary-Isar duplicate scan through
// [DuplicateRepositoryImpl] + [IsarPerceptualHashDataSource] + the engine
// [PerceptualHasher].
//
// BEFORE revision of the P5a comparative pair: every number printed here is a
// baseline median for the after-revision to beat. No wall-clock assertions —
// all gates are deterministic (pinned engine hashes/dimensions, cold
// persistence across a database restart, warm reuse without writes,
// stale-source invalidation, banked partial work after cancellation).
//
// First-persist repair note: the pre-existing
// `duplicate_repository_benchmark_test.dart` hashLibrary test resets its timer
// and then scans a fully cached store *without* the write callback attached,
// so its `timeToFirstPersistedGroupMs` reads -1 by construction. Every cold
// scan below attaches the counting write tap BEFORE scanning a fresh store.
//
// Fixture images are deterministic runtime-generated PNGs (painted gradients,
// checker, halves, stripes) written to a temp dir, so the scan fixtures stay
// inside test/features/duplicates. Each variant has a distinct byte length, so
// overwriting a file with another variant also changes the size fingerprint.
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/dismissed_group_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/perceptual_hash_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/isar/dismissed_duplicate_group_collection.dart';
import 'package:media_fast_view/features/duplicates/data/isar/perceptual_hash_collection.dart';
import 'package:media_fast_view/features/duplicates/data/repositories/duplicate_repository_impl.dart';
import 'package:media_fast_view/features/duplicates/data/services/perceptual_hasher.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_scan_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/perceptual_hash.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';

String _resolveIsarCorePath() {
  final override = Platform.environment['ISAR_CORE_PATH'];
  if (override != null && File(override).existsSync()) {
    return File(override).absolute.path;
  }
  const candidates = <String>[
    'macos/Flutter/ephemeral/.symlinks/plugins/'
        'isar_flutter_libs/macos/libisar.dylib',
  ];
  for (final candidate in candidates) {
    if (File(candidate).existsSync()) {
      return File(candidate).absolute.path;
    }
  }
  throw StateError(
    'No Isar core library found; set ISAR_CORE_PATH. '
    'Tried: ${candidates.join(', ')}',
  );
}

const List<CollectionSchema<dynamic>> _schemas = [
  PerceptualHashCollectionSchema,
  DismissedDuplicateGroupCollectionSchema,
];

/// Deterministic fixture-image generator: 8-bit RGB PNGs painted by [paint].
///
/// GENERATED AT RUNTIME (not base64 blobs): Dart's [ZLibEncoder] is
/// deterministic for fixed input, so the same bytes — and therefore the same
/// engine dHashes — come out on every run and host. Dimensions are restricted
/// to sizes the engine probe decoded cleanly (32/48/64 sides).
Uint8List _paintPng(
  int width,
  int height,
  (int, int, int) Function(int x, int y) paint,
) {
  final raw = <int>[];
  for (var y = 0; y < height; y++) {
    raw.add(0);
    for (var x = 0; x < width; x++) {
      final (red, green, blue) = paint(x, y);
      raw.addAll([red, green, blue]);
    }
  }
  final ihdr = <int>[
    (width >> 24) & 0xFF,
    (width >> 16) & 0xFF,
    (width >> 8) & 0xFF,
    width & 0xFF,
    (height >> 24) & 0xFF,
    (height >> 16) & 0xFF,
    (height >> 8) & 0xFF,
    height & 0xFF,
    8,
    2,
    0,
    0,
    0,
  ];
  return Uint8List.fromList([
    137,
    80,
    78,
    71,
    13,
    10,
    26,
    10,
    ..._chunk('IHDR', ihdr),
    ..._chunk('IDAT', ZLibEncoder().convert(raw)),
    ..._chunk('IEND', []),
  ]);
}

/// Fixture variants: name -> (png bytes, width, height). Painted gradients, a
/// checker, halves, and stripes. Byte lengths are pairwise distinct so
/// swapping a file's variant also swaps its size fingerprint.
Map<String, (Uint8List, int, int)> _fixtureVariants() {
  return {
    'hgrad': (
      _paintPng(48, 32, (x, y) => (x * 255 ~/ 47, y * 255 ~/ 31, 128)),
      48,
      32,
    ),
    'vgrad': (
      _paintPng(64, 64, (x, y) => (y * 255 ~/ 63, 64, x * 255 ~/ 63)),
      64,
      64,
    ),
    'checker': (
      _paintPng(
        64,
        64,
        (x, y) => ((x ~/ 8) + (y ~/ 8)) % 2 == 0 ? (255, 255, 255) : (0, 0, 0),
      ),
      64,
      64,
    ),
    'diag': (
      _paintPng(
        32,
        32,
        (x, y) => ((x + y) * 255 ~/ 62, x * 255 ~/ 31, y * 255 ~/ 31),
      ),
      32,
      32,
    ),
    'halves': (
      _paintPng(64, 32, (x, y) => x < 32 ? (200, 30, 30) : (30, 30, 200)),
      64,
      32,
    ),
    'stripes': (
      _paintPng(
        32,
        32,
        (x, y) => (y ~/ 4) % 2 == 0 ? (240, 240, 240) : (10, 10, 10),
      ),
      32,
      32,
    ),
  };
}

/// Pinned engine outcomes: variant -> (dHash, width, height).
///
/// Recorded from the macOS engine decoder + 32x32 dHash pipeline. Any drift
/// in the decoder, grid, or bit order fails here (first run prints `PIN`
/// lines to fill this map; the map below holds the recorded values).
const Map<String, (int, int, int)> _pinned = {
  'hgrad': (-1, 48, 32),
  'vgrad': (-1, 64, 64),
  'checker': (3050390867884190293, 64, 64),
  'diag': (-1, 32, 32),
  'halves': (0, 64, 32),
  'stripes': (0, 32, 32),
};

class _FakeMediaRepository implements MediaRepository {
  _FakeMediaRepository(this.media);

  final List<MediaEntity> media;

  @override
  Future<List<MediaEntity>> getAllMedia() async => media;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _FakeDismissedDataSource implements DismissedGroupDataSource {
  final Set<String> signatures = <String>{};

  @override
  Future<Set<String>> getSignatures() async => signatures;

  @override
  Future<void> add(String signature) async {
    signatures.add(signature);
  }
}

/// Write-counting tap over the real Isar hash store. Persistence still goes
/// to Isar; this only observes. The tap MUST be attached before the cold scan
/// starts (see file doc for the bug this repairs).
class _CountingHashDataSource implements PerceptualHashDataSource {
  _CountingHashDataSource(this._inner);

  final IsarPerceptualHashDataSource _inner;
  final Stopwatch _watch = Stopwatch();
  int putCalls = 0;
  int putRows = 0;
  int firstPutMs = -1;

  void startClock() {
    _watch
      ..reset()
      ..start();
  }

  @override
  Future<Map<String, PerceptualHash>> getByMediaIds(
    Iterable<String> mediaIds,
  ) => _inner.getByMediaIds(mediaIds);

  @override
  Future<void> putAll(List<PerceptualHash> hashes) async {
    if (firstPutMs < 0 && _watch.isRunning) {
      firstPutMs = _watch.elapsedMilliseconds;
    }
    putCalls++;
    putRows += hashes.length;
    await _inner.putAll(hashes);
  }
}

class _CountingHasher extends PerceptualHasher {
  int calls = 0;

  @override
  Future<ImageHashResult?> hashFile(String path) async {
    calls++;
    return super.hashFile(path);
  }
}

double _median(List<double> samples) {
  final sorted = List<double>.from(samples)..sort();
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[mid]
      : (sorted[mid - 1] + sorted[mid]) / 2;
}

double _p95(List<double> samples) {
  final sorted = List<double>.from(samples)..sort();
  var index = (0.95 * sorted.length).ceil() - 1;
  if (index < 0) {
    index = 0;
  }
  if (index >= sorted.length) {
    index = sorted.length - 1;
  }
  return sorted[index];
}

Future<List<double>> _measureMs(
  Future<void> Function() body, {
  int warmups = 2,
  int reps = 5,
}) async {
  for (var i = 0; i < warmups; i++) {
    await body();
  }
  final samples = <double>[];
  for (var i = 0; i < reps; i++) {
    final stopwatch = Stopwatch()..start();
    await body();
    stopwatch.stop();
    samples.add(stopwatch.elapsedMicroseconds / 1000.0);
  }
  return samples;
}

int _crc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 1) == 1 ? 0xEDB88320 ^ (crc >>> 1) : crc >>> 1;
    }
  }
  return crc ^ 0xFFFFFFFF;
}

List<int> _chunk(String type, List<int> data) {
  final typeBytes = type.codeUnits;
  final out = <int>[
    (data.length >> 24) & 0xFF,
    (data.length >> 16) & 0xFF,
    (data.length >> 8) & 0xFF,
    data.length & 0xFF,
    ...typeBytes,
    ...data,
  ];
  final crc = _crc32([...typeBytes, ...data]);
  out.addAll([
    (crc >> 24) & 0xFF,
    (crc >> 16) & 0xFF,
    (crc >> 8) & 0xFF,
    crc & 0xFF,
  ]);
  return out;
}

int _storeChecksum(Map<String, PerceptualHash> store) {
  final ids = store.keys.toList()..sort();
  var sum = 7;
  for (final id in ids) {
    final hash = store[id]!;
    sum =
        ((sum * 1000003) ^ (hash.hash & 0x7FFFFFFFFFFFFFFF)) &
        0x7FFFFFFFFFFFFFFF;
    sum = ((sum * 1000003) ^ hash.width) & 0x7FFFFFFFFFFFFFFF;
    sum = ((sum * 1000003) ^ hash.height) & 0x7FFFFFFFFFFFFFFF;
  }
  return sum;
}

/// Writes each variant PNG to [images] ([copies] ids per variant) and returns
/// the media list with size/mtime taken from the real files.
Future<List<MediaEntity>> _writeFixtures(
  Directory images, {
  int copies = 2,
}) async {
  final media = <MediaEntity>[];
  final variants = _fixtureVariants();
  final names = variants.keys.toList();
  // Distinct byte lengths prove every variant swap also swaps the fingerprint.
  expect(
    variants.values.map((variant) => variant.$1.length).toSet(),
    hasLength(variants.length),
  );
  for (var copy = 0; copy < copies; copy++) {
    for (final name in names) {
      final id = 'scan-$name-$copy';
      final file = File('${images.path}/$id.png');
      await file.writeAsBytes(variants[name]!.$1);
      final stat = await file.stat();
      media.add(
        MediaEntity(
          id: id,
          path: file.path,
          name: '$id.png',
          type: MediaType.image,
          size: stat.size,
          lastModified: stat.modified,
          tagIds: const [],
          directoryId: 'scan-bench',
        ),
      );
    }
  }
  return media;
}

Future<IsarDatabase> _openDatabase(Directory directory, String name) async {
  final database = IsarDatabase(
    schemas: _schemas,
    name: name,
    directoryResolver: () async => directory,
  );
  await database.open();
  return database;
}

DuplicateRepositoryImpl _repository({
  required List<MediaEntity> media,
  required PerceptualHashDataSource hashDataSource,
  PerceptualHasher? hasher,
}) {
  return DuplicateRepositoryImpl(
    mediaRepository: _FakeMediaRepository(media),
    hashDataSource: hashDataSource,
    dismissedDataSource: _FakeDismissedDataSource(),
    hasher: hasher ?? const PerceptualHasher(),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final corePath = _resolveIsarCorePath();
    await Isar.initializeIsarCore(
      libraries: <Abi, String>{
        Abi.macosArm64: corePath,
        Abi.macosX64: corePath,
      },
    );
  });

  group('duplicate scan real-Isar baselines', () {
    test('cold scan persists engine hashes and pins outcomes', () async {
      final root = await Directory.systemTemp.createTemp('scan-bench-');
      final images = await Directory('${root.path}/images').create();
      final dbDir = await Directory('${root.path}/db').create();
      addTearDown(() async {
        if (await root.exists()) {
          await root.delete(recursive: true);
        }
      });
      final media = await _writeFixtures(images, copies: 12);
      expect(media, hasLength(72));

      final database = await _openDatabase(dbDir, 'scan_cold');
      addTearDown(database.close);
      final tap = _CountingHashDataSource(
        IsarPerceptualHashDataSource(database),
      );
      final hasher = _CountingHasher();
      final repository = _repository(
        media: media,
        hashDataSource: tap,
        hasher: hasher,
      );

      // The write tap is attached BEFORE the first scan of a fresh store.
      tap.startClock();
      final stopwatch = Stopwatch()..start();
      final events = await repository.hashLibrary().toList();
      stopwatch.stop();
      expect(events.last.isComplete, isTrue);
      expect(events.last.processed, media.length);
      expect(events.last.failed, 0);
      expect(hasher.calls, media.length);

      final stored = await tap.getByMediaIds(media.map((item) => item.id));
      expect(stored, hasLength(media.length));
      expect(tap.putCalls, greaterThan(0));
      expect(tap.firstPutMs, greaterThanOrEqualTo(0));
      expect(
        tap.firstPutMs,
        lessThanOrEqualTo(stopwatch.elapsedMilliseconds),
        reason: 'first persist must land before the scan completes',
      );

      // Pinned engine outcomes per variant (dimensions + dHash).
      for (final item in media) {
        final variant = item.id.split('-')[1];
        final row = stored[item.id]!;
        final pinned = _pinned[variant]!;
        expect(row.hash, pinned.$1, reason: 'hash $variant');
        expect(row.width, pinned.$2, reason: 'width $variant');
        expect(row.height, pinned.$3, reason: 'height $variant');
        // Fingerprint tracks the real file the repo was told about.
        expect(row.fingerprint, isNotEmpty);
      }

      // Cold persistence: reopen the same files with a fresh handle and
      // prove every row survived the restart.
      await database.close();
      final reopened = await _openDatabase(dbDir, 'scan_cold');
      addTearDown(reopened.close);
      final reread = await IsarPerceptualHashDataSource(
        reopened,
      ).getByMediaIds(media.map((item) => item.id));
      expect(reread, hasLength(media.length));
      expect(_storeChecksum(reread), _storeChecksum(stored));

      // ignore: avoid_print
      print(
        'scan-cold images=${media.length} '
        'coldTotalMs=${stopwatch.elapsedMilliseconds} '
        'timeToFirstPersistMs=${tap.firstPutMs} '
        'putCalls=${tap.putCalls} putRows=${tap.putRows} '
        'checksum=${_storeChecksum(stored)}',
      );
    }, timeout: const Timeout(Duration(minutes: 10)));

    test('warm rescan reuses without writes', () async {
      final root = await Directory.systemTemp.createTemp('scan-warm-');
      final images = await Directory('${root.path}/images').create();
      final dbDir = await Directory('${root.path}/db').create();
      addTearDown(() async {
        if (await root.exists()) {
          await root.delete(recursive: true);
        }
      });
      final media = await _writeFixtures(images);
      final database = await _openDatabase(dbDir, 'scan_warm');
      addTearDown(database.close);

      final coldTap = _CountingHashDataSource(
        IsarPerceptualHashDataSource(database),
      );
      await _repository(
        media: media,
        hashDataSource: coldTap,
      ).hashLibrary().toList();
      expect(coldTap.putRows, media.length);

      // Warm: fresh repository over the same store, fresh tap.
      final warmHasher = _CountingHasher();
      final warmTap = _CountingHashDataSource(
        IsarPerceptualHashDataSource(database),
      );
      final warmRepository = _repository(
        media: media,
        hashDataSource: warmTap,
        hasher: warmHasher,
      );
      final warmSamples = await _measureMs(() async {
        final events = await warmRepository.hashLibrary().toList();
        expect(events.last.isComplete, isTrue);
        expect(events.last.reused, media.length);
        expect(events.last.processed, media.length);
      });
      expect(warmHasher.calls, 0);
      expect(warmTap.putCalls, 0);

      // ignore: avoid_print
      print(
        'scan-warm images=${media.length} '
        'warmMedianMs=${_median(warmSamples).toStringAsFixed(2)} '
        'warmP95Ms=${_p95(warmSamples).toStringAsFixed(2)} '
        'putCalls=${warmTap.putCalls}',
      );
    }, timeout: const Timeout(Duration(minutes: 10)));

    test('stale fingerprint invalidates a single source', () async {
      final root = await Directory.systemTemp.createTemp('scan-stale-');
      final images = await Directory('${root.path}/images').create();
      final dbDir = await Directory('${root.path}/db').create();
      addTearDown(() async {
        if (await root.exists()) {
          await root.delete(recursive: true);
        }
      });
      final media = await _writeFixtures(images);
      final database = await _openDatabase(dbDir, 'scan_stale');
      addTearDown(database.close);
      final tap = _CountingHashDataSource(
        IsarPerceptualHashDataSource(database),
      );
      await _repository(
        media: media,
        hashDataSource: tap,
      ).hashLibrary().toList();
      final before = await tap.getByMediaIds(media.map((item) => item.id));
      expect(before, hasLength(media.length));

      // Change one source: new bytes on disk plus a new size/mtime in the
      // media model, so the fingerprint no longer matches the cache.
      final victim = media.firstWhere(
        (item) => item.id.startsWith('scan-halves'),
      );
      final file = File(victim.path);
      await file.writeAsBytes(_fixtureVariants()['diag']!.$1);
      final stat = await file.stat();
      final staleMedia = <MediaEntity>[
        for (final item in media)
          if (item.id == victim.id)
            MediaEntity(
              id: item.id,
              path: item.path,
              name: item.name,
              type: item.type,
              size: stat.size,
              lastModified: stat.modified.add(const Duration(seconds: 1)),
              tagIds: item.tagIds,
              directoryId: item.directoryId,
            )
          else
            item,
      ];
      final staleHasher = _CountingHasher();
      final staleRepository = _repository(
        media: staleMedia,
        hashDataSource: tap,
        hasher: staleHasher,
      );
      final events = await staleRepository.hashLibrary().toList();
      expect(events.last.isComplete, isTrue);
      expect(events.last.reused, media.length - 1);
      expect(staleHasher.calls, 1);

      final after = await tap.getByMediaIds(media.map((item) => item.id));
      expect(after, hasLength(media.length));
      expect(
        after[victim.id]!.hash,
        isNot(before[victim.id]!.hash),
        reason: 'stale source must be rehashed',
      );
      for (final item in media) {
        if (item.id != victim.id) {
          expect(
            after[item.id]!.hash,
            before[item.id]!.hash,
            reason: 'fresh source must be reused ${item.id}',
          );
        }
      }

      // ignore: avoid_print
      print(
        'scan-stale images=${media.length} reused=${events.last.reused} '
        'decodeCalls=${staleHasher.calls} '
        'checksum=${_storeChecksum(after)}',
      );
    }, timeout: const Timeout(Duration(minutes: 10)));

    test('cancelled scan banks partial work, resume completes', () async {
      final root = await Directory.systemTemp.createTemp('scan-cancel-');
      final images = await Directory('${root.path}/images').create();
      final dbDir = await Directory('${root.path}/db').create();
      addTearDown(() async {
        if (await root.exists()) {
          await root.delete(recursive: true);
        }
      });
      // 120 images round-robin over the 6 variants: the first progress
      // event lands at processed=16, well before the end.
      const total = 120;
      final variants = _fixtureVariants();
      final names = variants.keys.toList();
      final media = <MediaEntity>[];
      for (var i = 0; i < total; i++) {
        final name = names[i % names.length];
        final id = 'cancel-$i';
        final file = File('${images.path}/$id.png');
        await file.writeAsBytes(variants[name]!.$1);
        final stat = await file.stat();
        media.add(
          MediaEntity(
            id: id,
            path: file.path,
            name: '$id.png',
            type: MediaType.image,
            size: stat.size,
            lastModified: stat.modified,
            tagIds: const [],
            directoryId: 'scan-bench',
          ),
        );
      }
      final database = await _openDatabase(dbDir, 'scan_cancel');
      addTearDown(database.close);
      final tap = _CountingHashDataSource(
        IsarPerceptualHashDataSource(database),
      );
      final repository = _repository(media: media, hashDataSource: tap);

      final cancellation = DuplicateScanCancellation();
      var sawCancelled = false;
      var cancelledAt = -1;
      await for (final event in repository.hashLibrary(
        cancellation: cancellation,
      )) {
        if (!cancellation.isCancelled && event.processed >= 16) {
          cancellation.cancel();
        }
        if (event.isCancelled) {
          sawCancelled = true;
          cancelledAt = event.processed;
        }
      }
      expect(sawCancelled, isTrue);
      // The cancelled scan flushes its pending chunk: partial work is
      // banked in Isar instead of lost.
      final partial = await tap.getByMediaIds(media.map((item) => item.id));
      expect(partial, isNotEmpty);
      expect(partial.length, lessThan(total));

      // Resume: a fresh scan over the same store completes and fills the
      // remainder without re-decoding the banked rows.
      final resumeHasher = _CountingHasher();
      final resumeRepository = _repository(
        media: media,
        hashDataSource: tap,
        hasher: resumeHasher,
      );
      final resumeEvents = await resumeRepository.hashLibrary().toList();
      expect(resumeEvents.last.isComplete, isTrue);
      expect(resumeEvents.last.processed, total);
      final full = await tap.getByMediaIds(media.map((item) => item.id));
      expect(full, hasLength(total));
      // Banked rows must not be re-decoded: resume decodes exactly the
      // remainder (total minus banked).
      expect(
        resumeHasher.calls,
        total - partial.length,
        reason: 'banked rows must not be re-decoded on resume',
      );

      // ignore: avoid_print
      print(
        'scan-cancel images=$total cancelledAt=$cancelledAt '
        'bankedRows=${partial.length} '
        'resumeDecodeCalls=${resumeHasher.calls} '
        'checksum=${_storeChecksum(full)}',
      );
    }, timeout: const Timeout(Duration(minutes: 10)));
  });
}
