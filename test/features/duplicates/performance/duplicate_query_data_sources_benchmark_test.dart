import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/dismissed_group_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/image_lookup_history_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/isar/dismissed_duplicate_group_collection.dart';
import 'package:media_fast_view/features/duplicates/data/isar/image_lookup_history_collection.dart';

// Measures the scoped P3 query paths against the pre-optimisation full-table
// baseline (kept inline here as the identical-harness reference: hydrate every
// row, filter/sort in memory). Production scoped code must beat it.
//
// Revisions scale the unrelated population 10k -> 100k while the target
// profile (100 sessions) and the requested-signature set stay fixed, with
// realistic ~2 KiB serialized history payloads so hydration cost dominates.

String _resolveIsarCorePath() {
  final override = Platform.environment['ISAR_CORE_PATH'];
  if (override != null && File(override).existsSync()) {
    return File(override).absolute.path;
  }
  const candidates = <String>[
    'macos/Flutter/ephemeral/.symlinks/plugins/'
        'isar_flutter_libs/macos/libisar.dylib',
    '/Users/joaquinmx/personalProjects/prod-pojects/media_fast_view/macos/'
        'Flutter/ephemeral/.symlinks/plugins/isar_flutter_libs/macos/'
        'libisar.dylib',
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

const _schemas = <CollectionSchema<dynamic>>[
  ImageLookupHistoryCollectionSchema,
  DismissedDuplicateGroupCollectionSchema,
];

const String _targetProfile = 'benchmark-target';
const int _targetSessions = 100;
const int _warmups = 3;
const int _reps = 10;

/// A realistic serialized lookup snapshot (~2 KiB): result metadata plus a
/// match list, mirroring ImageLookupSessionSerializer output shape.
String _payloadFor(String sessionId, int day) {
  final matches = List<String>.generate(
    12,
    (i) =>
        '{"mediaId":"media-$sessionId-$i","distance":${(i * 7) % 23},"hash":${1000000 + i * 7919}}',
  ).join(',');
  final paddingLength = 1536 - (sessionId.length + matches.length % 256);
  return '{"sessionId":"$sessionId","day":$day,"results":[{"matches":[$matches]}]'
      ',"padding":"${'p' * paddingLength}"}';
}

ImageLookupHistoryCollection _targetRow(int index) {
  return ImageLookupHistoryCollection(
    sessionId: 'target-$index',
    profileId: _targetProfile,
    createdAt: DateTime.utc(2025, 6, 1).add(Duration(hours: index)),
    payloadJson: _payloadFor('target-$index', index),
  );
}

List<ImageLookupHistoryCollection> _targetRows() {
  return List<ImageLookupHistoryCollection>.generate(
    _targetSessions,
    _targetRow,
    growable: false,
  );
}

Future<void> _seed(
  IsarDatabase database, {
  required int unrelatedRows,
  required List<String> unrelatedDismissals,
  required List<String> requestedSignatures,
}) async {
  final isar = database.instance;
  final history = isar.collection<ImageLookupHistoryCollection>();
  const batch = 2500;
  var written = 0;
  while (written < unrelatedRows) {
    final end = (written + batch).clamp(0, unrelatedRows);
    final rows = <ImageLookupHistoryCollection>[];
    for (var i = written; i < end; i++) {
      rows.add(
        ImageLookupHistoryCollection(
          sessionId: 'unrelated-$i',
          profileId: 'profile-${i % 64}',
          createdAt: DateTime.utc(2024, 1, 1).add(Duration(minutes: i)),
          payloadJson: _payloadFor('unrelated-$i', i),
        ),
      );
    }
    await isar.writeTxn(() => history.putAll(rows));
    written = end;
  }
  await isar.writeTxn(() => history.putAll(_targetRows()));
  final dismissals = isar.collection<DismissedDuplicateGroupCollection>();
  await isar.writeTxn(
    () => dismissals.putAll(
      <DismissedDuplicateGroupCollection>[
        for (final signature in unrelatedDismissals)
          DismissedDuplicateGroupCollection(
            signature: signature,
            dismissedAt: DateTime.utc(2025, 1, 2),
          ),
        for (final signature in requestedSignatures.take(150))
          DismissedDuplicateGroupCollection(
            signature: signature,
            dismissedAt: DateTime.utc(2025, 5, 5),
          ),
      ],
    ),
  );
}

/// Pre-optimisation read: hydrate the whole table, filter/sort in memory.
Future<List<ImageLookupHistoryCollection>> _baselineRead(
  IsarCollection<ImageLookupHistoryCollection> collection,
) async {
  final rows = await collection.where().findAll();
  final scoped = rows
      .where((row) => row.profileId == _targetProfile)
      .toList(growable: false);
  scoped.sort((first, second) => second.createdAt.compareTo(first.createdAt));
  return scoped;
}

/// Pre-optimisation clear: full read, then delete by resolved ids.
Future<void> _baselineClear(
  Isar isar,
  IsarCollection<ImageLookupHistoryCollection> collection,
) async {
  final rows = await _baselineRead(collection);
  if (rows.isEmpty) {
    return;
  }
  await isar.writeTxn(
    () => collection.deleteAll(rows.map((row) => row.id).toList()),
  );
}

double _median(List<double> samples) {
  final sorted = List<double>.from(samples)..sort();
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[mid]
      : (sorted[mid - 1] + sorted[mid]) / 2.0;
}

void main() {
  setUpAll(() async {
    final corePath = _resolveIsarCorePath();
    await Isar.initializeIsarCore(
      libraries: <Abi, String>{
        Abi.macosArm64: corePath,
        Abi.macosX64: corePath,
      },
    );
  });

  for (final total in <int>[10000, 100000]) {
    test(
      'scoped profile read+clear scales at $total rows',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'duplicate-query-bench-$total-',
        );
        final database = IsarDatabase(
          schemas: _schemas,
          name: 'query_bench_$total',
          directoryResolver: () async => directory,
        );
        await database.open();
        addTearDown(() async {
          await database.close();
          await directory.delete(recursive: true);
        });

        final requestedSignatures = List<String>.generate(
          200,
          (i) => 'requested-bench-$i',
          growable: false,
        );
        final unrelatedDismissals = List<String>.generate(
          2000,
          (i) => 'unrelated-dismissal-$i',
          growable: false,
        );
        await _seed(
          database,
          unrelatedRows: total - _targetSessions,
          unrelatedDismissals: unrelatedDismissals,
          requestedSignatures: requestedSignatures,
        );
        final stored = await database.instance
            .collection<ImageLookupHistoryCollection>()
            .count();
        expect(stored, total);

        final history = IsarImageLookupHistoryDataSource(database);
        final collection = database.instance
            .collection<ImageLookupHistoryCollection>();
        final dismissals = IsarDismissedGroupDataSource(database);
        final lookup = dismissals as DismissedGroupLookupDataSource;

        Future<void> restoreTargets() async {
          await database.instance.writeTxn(
            () => collection.putAll(_targetRows()),
          );
        }

        Future<double> timeScopedReadClear() async {
          final stopwatch = Stopwatch()..start();
          final rows = await history.getForProfile(_targetProfile);
          expect(rows, hasLength(_targetSessions));
          await history.clearProfile(_targetProfile);
          stopwatch.stop();
          expect(await history.getForProfile(_targetProfile), isEmpty);
          return stopwatch.elapsedMicroseconds.toDouble();
        }

        Future<double> timeBaselineReadClear() async {
          final isar = database.instance;
          final stopwatch = Stopwatch()..start();
          final rows = await _baselineRead(collection);
          expect(rows, hasLength(_targetSessions));
          await _baselineClear(isar, collection);
          stopwatch.stop();
          expect(
            await _baselineRead(collection),
            isEmpty,
          );
          return stopwatch.elapsedMicroseconds.toDouble();
        }

        var peakRss = ProcessInfo.currentRss;
        void sampleRss() {
          final rss = ProcessInfo.currentRss;
          if (rss > peakRss) {
            peakRss = rss;
          }
        }

        for (var i = 0; i < _warmups; i++) {
          await timeScopedReadClear();
          sampleRss();
          await restoreTargets();
          await timeBaselineReadClear();
          sampleRss();
          await restoreTargets();
        }
        final scopedSamples = <double>[];
        final baselineSamples = <double>[];
        for (var i = 0; i < _reps; i++) {
          scopedSamples.add(await timeScopedReadClear());
          sampleRss();
          await restoreTargets();
          baselineSamples.add(await timeBaselineReadClear());
          sampleRss();
          await restoreTargets();
        }

        final scopedMedian = _median(scopedSamples);
        final baselineMedian = _median(baselineSamples);
        final reduction = (baselineMedian - scopedMedian) / baselineMedian;
        // ignore: avoid_print
        print(
          'BENCHMARK total=$total targetSessions=$_targetSessions '
          'scopedReadClearMedianUs=${scopedMedian.toStringAsFixed(0)} '
          'baselineReadClearMedianUs=${baselineMedian.toStringAsFixed(0)} '
          'reduction=${reduction.toStringAsFixed(3)} '
          'peakRssMb=${(peakRss / 1048576).toStringAsFixed(1)}',
        );

        // Scoped dismissal probes (same revision): bounded lookups vs the
        // full-table read. Reported; no gate beyond correctness.
        for (var i = 0; i < _warmups; i++) {
          await lookup.getMatchingSignatures(requestedSignatures);
          await dismissals.getSignatures();
        }
        final scopedDismissalSamples = <double>[];
        final fullDismissalSamples = <double>[];
        for (var i = 0; i < _reps; i++) {
          var stopwatch = Stopwatch()..start();
          final matched = await lookup.getMatchingSignatures(
            requestedSignatures,
          );
          stopwatch.stop();
          expect(matched, hasLength(150));
          scopedDismissalSamples.add(
            stopwatch.elapsedMicroseconds.toDouble(),
          );
          stopwatch = Stopwatch()..start();
          final all = await dismissals.getSignatures();
          stopwatch.stop();
          expect(all, hasLength(unrelatedDismissals.length + 150));
          fullDismissalSamples.add(stopwatch.elapsedMicroseconds.toDouble());
          sampleRss();
        }
        // ignore: avoid_print
        print(
          'BENCHMARK total=$total requestedSignatures=${requestedSignatures.length} '
          'scopedDismissalMedianUs='
          '${_median(scopedDismissalSamples).toStringAsFixed(0)} '
          'fullDismissalMedianUs='
          '${_median(fullDismissalSamples).toStringAsFixed(0)} '
          'peakRssMb=${(peakRss / 1048576).toStringAsFixed(1)}',
        );

        expect(
          reduction,
          greaterThanOrEqualTo(0.5),
          reason:
              'Scoped profile read+clear must be >=50% faster than the '
              'full-read baseline at $total rows '
              '(scoped=${scopedMedian.toStringAsFixed(0)}us, '
              'baseline=${baselineMedian.toStringAsFixed(0)}us).',
        );
      },
      timeout: const Timeout(Duration(minutes: 10)),
    );
  }
}
