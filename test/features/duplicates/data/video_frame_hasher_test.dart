import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/data/services/native_video_frame_generator.dart';
import 'package:media_fast_view/features/duplicates/data/services/perceptual_hasher.dart';
import 'package:media_fast_view/features/duplicates/data/services/video_frame_hasher.dart';
import 'package:media_fast_view/features/duplicates/data/services/video_preparation_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_scan_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_frame_hash.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_preparation_failure.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_result.dart';

class _FakeVideoFrameGenerator implements VideoFrameGenerator {
  bool waitForCancellation = false;
  Object? failure;
  String? requestId;
  String? path;
  List<int>? positionPercents;
  int? maximumPixelSize;
  String? bookmarkData;
  List<NativeVideoFrame>? generatedFrames;
  Completer<List<NativeVideoFrame>>? pending;
  final List<String> cancelledRequestIds = <String>[];

  @override
  Future<List<NativeVideoFrame>> generate({
    required String requestId,
    required String path,
    required List<int> positionPercents,
    required int maximumPixelSize,
    String? bookmarkData,
  }) {
    this.requestId = requestId;
    this.path = path;
    this.positionPercents = positionPercents;
    this.maximumPixelSize = maximumPixelSize;
    this.bookmarkData = bookmarkData;
    if (failure != null) {
      return Future<List<NativeVideoFrame>>.error(failure!);
    }
    if (waitForCancellation) {
      pending = Completer<List<NativeVideoFrame>>();
      return pending!.future;
    }
    if (generatedFrames != null) {
      return Future<List<NativeVideoFrame>>.value(generatedFrames);
    }
    return Future<List<NativeVideoFrame>>.value(<NativeVideoFrame>[
      for (final positionPercent in positionPercents.reversed)
        NativeVideoFrame(
          positionPercent: positionPercent,
          timestamp: Duration(seconds: positionPercent * 2),
          bytes: Uint8List.fromList(<int>[positionPercent]),
        ),
    ]);
  }

  @override
  Future<void> cancel(String requestId) async {
    cancelledRequestIds.add(requestId);
    if (!(pending?.isCompleted ?? true)) {
      pending!.completeError(const ThumbnailCancelledException());
    }
  }
}

class _ProgressVideoFrameGenerator extends _FakeVideoFrameGenerator
    implements VideoFrameGeneratorPreparationProgressSource {
  @override
  Future<List<NativeVideoFrame>> generateWithProgress({
    required String requestId,
    required String path,
    required List<int> positionPercents,
    required int maximumPixelSize,
    String? bookmarkData,
    required VideoPreparationProgressCallback onProgress,
  }) async {
    onProgress(
      VideoPreparationProgress(
        requestId: requestId,
        stage: VideoPreparationStage.opening,
      ),
    );
    final frames = await generate(
      requestId: requestId,
      path: path,
      positionPercents: positionPercents,
      maximumPixelSize: maximumPixelSize,
      bookmarkData: bookmarkData,
    );
    onProgress(
      VideoPreparationProgress(
        requestId: requestId,
        stage: VideoPreparationStage.decoding,
      ),
    );
    return frames;
  }
}

class _FakePerceptualHasher extends PerceptualHasher {
  bool returnNull = false;

  @override
  Future<ImageHashResult?> hashBytes(Uint8List bytes) async {
    if (returnNull) {
      return null;
    }
    return ImageHashResult(hash: bytes.single, width: 512, height: 288);
  }
}

void main() {
  test('forwards native stage events during frame extraction', () async {
    final generator = _ProgressVideoFrameGenerator();
    final stages = <VideoPreparationStage>[];
    final hasher = NativeVideoFrameHasher(
      generator: generator,
      perceptualHasher: _FakePerceptualHasher(),
    );

    await hasher.hashVideoWithProgress(
      mediaId: 'video',
      path: '/video.mov',
      size: 5000,
      lastModified: DateTime.utc(2025),
      onProgress: (progress) => stages.add(progress.stage),
    );

    expect(stages, <VideoPreparationStage>[
      VideoPreparationStage.opening,
      VideoPreparationStage.decoding,
      VideoPreparationStage.descriptorGeneration,
    ]);
  });

  test('extracts, hashes, validates, and sorts all five samples', () async {
    final generator = _FakeVideoFrameGenerator();
    final hasher = NativeVideoFrameHasher(
      generator: generator,
      perceptualHasher: _FakePerceptualHasher(),
    );
    final modified = DateTime.utc(2025);

    final hashes = await hasher.hashVideo(
      mediaId: 'video',
      path: '/video.mov',
      size: 5000,
      lastModified: modified,
      bookmarkData: 'bookmark',
    );

    expect(generator.path, '/video.mov');
    expect(generator.positionPercents, videoFrameSamplePercents);
    expect(generator.maximumPixelSize, 512);
    expect(generator.bookmarkData, 'bookmark');
    expect(hashes, hasLength(5));
    expect(
      hashes!.map((hash) => hash.positionPercent),
      videoFrameSamplePercents,
    );
    expect(hashes.map((hash) => hash.hash), videoFrameSamplePercents);
    expect(hashes.first.timestamp, const Duration(seconds: 20));
    expect(hashes.first.fingerprint, startsWith('video_frame_lookup_v1_'));
  });

  test('propagates cancellation to native frame generation', () async {
    final generator = _FakeVideoFrameGenerator()..waitForCancellation = true;
    final hasher = NativeVideoFrameHasher(
      generator: generator,
      perceptualHasher: _FakePerceptualHasher(),
    );
    final cancellation = DuplicateScanCancellation();
    final result = hasher.hashVideo(
      mediaId: 'video',
      path: '/video.mov',
      size: 5000,
      lastModified: DateTime.utc(2025),
      cancellation: cancellation,
    );
    for (
      var attempt = 0;
      attempt < 20 && generator.requestId == null;
      attempt++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }

    cancellation.cancel();

    expect(await result, isNull);
    expect(generator.cancelledRequestIds, <String>[generator.requestId!]);
  });

  test('preserves native preparation failures for the caller', () async {
    final generator = _FakeVideoFrameGenerator()
      ..failure = PlatformException(
        code: 'VIDEO_PREPARATION_FAILED',
        message: 'Could not prepare video while opening',
        details: <String, dynamic>{
          'stage': 'opening',
          'domain': 'AVFoundationErrorDomain',
          'code': -11829,
          'underlyingDomain': 'CoreMediaErrorDomain',
          'underlyingCode': -12848,
        },
      );
    final hasher = NativeVideoFrameHasher(
      generator: generator,
      perceptualHasher: _FakePerceptualHasher(),
    );

    await expectLater(
      hasher.hashVideo(
        mediaId: 'video',
        path: '/video.mp4',
        size: 5000,
        lastModified: DateTime.utc(2025),
      ),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'VIDEO_PREPARATION_FAILED',
        ),
      ),
    );
  });

  test('reports missing representative frames as a decoding failure', () async {
    final generator = _FakeVideoFrameGenerator()
      ..generatedFrames = <NativeVideoFrame>[
        NativeVideoFrame(
          positionPercent: videoFrameSamplePercents.first,
          timestamp: Duration.zero,
          bytes: Uint8List.fromList(<int>[1]),
        ),
      ];
    final hasher = NativeVideoFrameHasher(
      generator: generator,
      perceptualHasher: _FakePerceptualHasher(),
    );

    await expectLater(
      hasher.hashVideo(
        mediaId: 'video',
        path: '/video.mp4',
        size: 5000,
        lastModified: DateTime.utc(2025),
      ),
      throwsA(
        isA<VideoPreparationException>()
            .having(
              (error) => error.stage,
              'stage',
              VideoPreparationStage.decoding,
            )
            .having((error) => error.frameCount, 'frameCount', 1),
      ),
    );
  });

  test(
    'reports a null representative descriptor as a descriptor failure',
    () async {
      final perceptualHasher = _FakePerceptualHasher()..returnNull = true;
      final hasher = NativeVideoFrameHasher(
        generator: _FakeVideoFrameGenerator(),
        perceptualHasher: perceptualHasher,
      );

      await expectLater(
        hasher.hashVideo(
          mediaId: 'video',
          path: '/video.mp4',
          size: 5000,
          lastModified: DateTime.utc(2025),
        ),
        throwsA(
          isA<VideoPreparationException>()
              .having(
                (error) => error.stage,
                'stage',
                VideoPreparationStage.descriptorGeneration,
              )
              .having((error) => error.frameCount, 'frameCount', 0),
        ),
      );
    },
  );
}
