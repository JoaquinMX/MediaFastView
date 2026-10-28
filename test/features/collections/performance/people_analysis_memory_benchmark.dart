import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:media_fast_view/core/services/bookmark_service.dart';
import 'package:media_fast_view/features/collections/data/people/method_channel_people_analysis_bridge.dart';
import 'package:media_fast_view/features/collections/domain/people/people_analysis_bridge.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PeopleAnalysisMemoryBenchmarkApp());
}

/// Runs offline face analysis and the production channel index in a disposable
/// profile-free macOS app process.
class PeopleAnalysisMemoryBenchmarkApp extends StatefulWidget {
  const PeopleAnalysisMemoryBenchmarkApp({super.key});

  @override
  State<PeopleAnalysisMemoryBenchmarkApp> createState() =>
      _PeopleAnalysisMemoryBenchmarkAppState();
}

class _PeopleAnalysisMemoryBenchmarkAppState
    extends State<PeopleAnalysisMemoryBenchmarkApp> {
  final MethodChannelPeopleAnalysisBridge _bridge =
      MethodChannelPeopleAnalysisBridge();
  String _status =
      'Choose the prepared photos folder containing people-one.jpg, then run the benchmark.';
  String? _report;
  bool _running = false;
  int _interactionCount = 0;
  int _scrollEvents = 0;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'People Analysis Memory Benchmark',
    home: Scaffold(
      appBar: AppBar(title: const Text('People analysis benchmark')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(_status),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _running ? null : _runBenchmark,
              child: Text(
                _running ? 'Benchmarking…' : 'Choose fixture and run',
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _interactionCount++),
              child: Text('Responsiveness check: $_interactionCount taps'),
            ),
            const SizedBox(height: 16),
            if (_report != null)
              Expanded(
                child: SingleChildScrollView(
                  child: SelectableText(
                    _report!,
                    style: const TextStyle(fontFamily: 'monospace'),
                  ),
                ),
              ),
            if (_report == null)
              Expanded(
                child: NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (_running && notification is ScrollUpdateNotification) {
                      _scrollEvents++;
                    }
                    return false;
                  },
                  child: ListView.builder(
                    itemCount: 2000,
                    itemBuilder: (context, index) => ListTile(
                      title: Text('Scrolling fixture ${index + 1}'),
                      subtitle: const Text(
                        'Scroll and use the responsiveness button during native work.',
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  Future<void> _runBenchmark() async {
    setState(() {
      _running = true;
      _status = 'Select the prepared photos folder in the file picker.';
      _report = null;
      _interactionCount = 0;
      _scrollEvents = 0;
    });
    String? bookmarkData;
    String? temporaryIndexPath;
    Timer? responsivenessTimer;
    try {
      final PeopleAnalysisCapabilities capabilities = await _bridge
          .capabilities();
      if (!capabilities.supported) {
        throw StateError(
          capabilities.unsupportedReason ??
              'Native People support is unavailable.',
        );
      }
      final Map<String, dynamic> selection = await BookmarkService.instance
          .selectDirectoryAndCreateBookmark();
      bookmarkData = selection['bookmarkData'] as String?;
      if (bookmarkData == null || bookmarkData.isEmpty) {
        throw StateError('The file picker did not return a security bookmark.');
      }
      final String photoRoot = await BookmarkService.instance
          .startAccessingBookmark(bookmarkData);
      try {
        final String photoPath = p.join(photoRoot, 'people-one.jpg');
        final File fixture = File(photoPath);
        if (!await fixture.exists()) {
          throw StateError(
            'Select the prepared photos folder; it must contain people-one.jpg.',
          );
        }
        final FileStat sourceStat = await fixture.stat();
        final String revision =
            '${sourceStat.size}_${sourceStat.modified.millisecondsSinceEpoch}';
        final Directory applicationSupport =
            await getApplicationSupportDirectory();
        final Directory indexDirectory = Directory(
          p.join(
            applicationSupport.path,
            'PeopleAnalysisBenchmark-$pid-${DateTime.now().microsecondsSinceEpoch}',
          ),
        );
        await indexDirectory.create(recursive: true);
        temporaryIndexPath = indexDirectory.path;

        final int initialRss = ProcessInfo.currentRss;
        final int initialMaxRss = ProcessInfo.maxRss;
        final Stopwatch elapsed = Stopwatch()..start();
        int previousTickUs = 0;
        int maximumEventLoopGapUs = 0;
        int sampledPeakRss = initialRss;
        responsivenessTimer = Timer.periodic(const Duration(milliseconds: 10), (
          Timer timer,
        ) {
          final int nowUs = elapsed.elapsedMicroseconds;
          maximumEventLoopGapUs = math.max(
            maximumEventLoopGapUs,
            nowUs - previousTickUs,
          );
          previousTickUs = nowUs;
          sampledPeakRss = math.max(sampledPeakRss, ProcessInfo.currentRss);
        });

        final Stopwatch inferenceTimer = Stopwatch()..start();
        final PeopleAnalysisResult analysis = await _bridge.analyze(
          PeopleAnalysisRequest(
            requestId: 'benchmark-analysis-$pid',
            profileId: 'benchmark-only',
            assetId: 'benchmark-asset',
            mediaId: 'benchmark-media',
            path: photoPath,
            revision: revision,
            bookmarkData: bookmarkData,
          ),
        );
        inferenceTimer.stop();
        if (analysis.faces.isEmpty) {
          throw StateError('The licensed fixture produced no detections.');
        }

        final List<int> shardBuildMilliseconds = <int>[];
        for (int shardIndex = 0; shardIndex < 4; shardIndex++) {
          if (mounted) {
            setState(() => _status = 'Building shard ${shardIndex + 1} of 4…');
          }
          final List<PeopleIndexEntry> entries = await _buildEntries(
            shardIndex,
          );
          final Stopwatch shardTimer = Stopwatch()..start();
          await _bridge.replaceIndexShard(
            directory: indexDirectory.path,
            shardId: 'shard-$shardIndex',
            modelVersion: capabilities.modelVersion,
            entries: entries,
          );
          shardTimer.stop();
          shardBuildMilliseconds.add(shardTimer.elapsedMilliseconds);
        }

        final List<PeopleIndexQuery> queries = List<PeopleIndexQuery>.generate(
          128,
          (int queryIndex) => PeopleIndexQuery(
            queryId: 'query-$queryIndex',
            descriptor: _deterministicDescriptor(queryIndex),
          ),
          growable: false,
        );
        final Stopwatch searchTimer = Stopwatch()..start();
        final List<PeopleIndexNeighbor> neighbors = await _bridge.searchIndex(
          directory: indexDirectory.path,
          modelVersion: capabilities.modelVersion,
          queries: queries,
          limit: 50,
        );
        searchTimer.stop();
        if (neighbors.length != 128 * 50) {
          throw StateError(
            'Expected 6,400 global neighbors, received ${neighbors.length}.',
          );
        }

        await Future<void>.delayed(Duration.zero);
        responsivenessTimer.cancel();
        responsivenessTimer = null;
        elapsed.stop();
        final int finalRss = ProcessInfo.currentRss;
        final int finalMaxRss = ProcessInfo.maxRss;
        final Map<String, Object?> result = <String, Object?>{
          'benchmark': 'people-analysis-flutter-process-v1',
          'platform': Platform.operatingSystem,
          'architecture': Abi.current().toString(),
          'operatingSystemVersion': Platform.operatingSystemVersion,
          'fixture':
              'user-selected licensed people-one.jpg; no library/profile DB opened',
          'nativeModelVersion': capabilities.modelVersion,
          'recipe': capabilities.recipe,
          'fixtureDetections': analysis.faces.length,
          'fixtureGroupableDescriptors': analysis.faces
              .where((PeopleDetectedFace face) => face.isGroupable)
              .length,
          'syntheticIndexEntries': 200000,
          'shardEntryLimit': 50000,
          'shardBuildMilliseconds': shardBuildMilliseconds,
          'queryCount': queries.length,
          'globalNeighborsReturned': neighbors.length,
          'searchMilliseconds': searchTimer.elapsedMilliseconds,
          'inferenceMilliseconds': inferenceTimer.elapsedMilliseconds,
          'processRssBytes': <String, int>{
            'initial': initialRss,
            'sampledPeak': sampledPeakRss,
            'final': finalRss,
          },
          'processMaxRssBytes': <String, int>{
            'initial': initialMaxRss,
            'final': finalMaxRss,
            'growth': math.max(0, finalMaxRss - initialMaxRss),
          },
          'sampledPeakGrowthBytes': math.max(0, sampledPeakRss - initialRss),
          'maximumEventLoopGapMilliseconds': maximumEventLoopGapUs / 1000,
          'interactiveButtonTaps': _interactionCount,
          'observedScrollUpdates': _scrollEvents,
          'elapsedMilliseconds': elapsed.elapsedMilliseconds,
          'passes512MiBProcessPeakDelta':
              math.max(
                finalMaxRss - initialMaxRss,
                sampledPeakRss - initialRss,
              ) <=
              512 * 1024 * 1024,
          'note':
              'Synthetic descriptors benchmark storage/search limits; they do not measure identity accuracy.',
        };
        final String json = const JsonEncoder.withIndent('  ').convert(result);
        if (mounted) {
          setState(() {
            _status = 'Benchmark completed. Copy the JSON report below.';
            _report = json;
          });
        }
      } finally {
        await BookmarkService.instance.stopAccessingBookmark(bookmarkData);
      }
    } catch (error, stackTrace) {
      final String report = const JsonEncoder.withIndent('  ')
          .convert(<String, Object?>{
            'benchmark': 'people-analysis-flutter-process-v1',
            'success': false,
            'error': error.toString(),
            'stack': stackTrace.toString(),
          });
      if (mounted) {
        setState(() {
          _status = 'Benchmark did not complete; see the diagnostic report.';
          _report = report;
        });
      }
    } finally {
      responsivenessTimer?.cancel();
      if (temporaryIndexPath != null) {
        try {
          await Directory(temporaryIndexPath).delete(recursive: true);
        } on FileSystemException {
          // Preserve the failure report; only this benchmark-owned folder is
          // eligible for cleanup and it can be removed manually if needed.
        }
      }
      if (mounted) {
        setState(() => _running = false);
      }
    }
  }

  Future<List<PeopleIndexEntry>> _buildEntries(int shardIndex) async {
    final entries = <PeopleIndexEntry>[];
    for (var faceIndex = 0; faceIndex < 50000; faceIndex++) {
      entries.add(
        PeopleIndexEntry(
          faceId: 'synthetic-$shardIndex-$faceIndex',
          descriptor: _deterministicDescriptor(shardIndex * 50000 + faceIndex),
        ),
      );
      if ((faceIndex + 1) % 256 == 0) {
        // Match the production service's paged descriptor loading rather than
        // attributing a synthetic 50k-vector generation loop to native work.
        await Future<void>.delayed(Duration.zero);
      }
    }
    return entries;
  }

  Float32List _deterministicDescriptor(int seed) {
    final Float32List vector = Float32List(PeopleIndexEntry.descriptorLength);
    var state = seed + 271828;
    var normSquared = 0.0;
    for (int index = 0; index < vector.length; index++) {
      state = (state * 1103515245 + 12345) & 0x7fffffff;
      final double value = state / 1073741824.0 - 1.0;
      vector[index] = value;
      normSquared += value * value;
    }
    final double inverseNorm = 1 / math.sqrt(normSquared);
    for (int index = 0; index < vector.length; index++) {
      vector[index] *= inverseNorm;
    }
    return vector;
  }
}
