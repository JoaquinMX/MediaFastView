import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/data/services/perceptual_hasher.dart';
import 'package:media_fast_view/features/duplicates/data/services/video_thumbnail_hasher.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_scan_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_preparation_failure.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/thumbnails/data/native_thumbnail_generator.dart';
import 'package:media_fast_view/features/thumbnails/data/thumbnail_coordinator.dart';
import 'package:media_fast_view/features/thumbnails/data/thumbnail_disk_cache.dart';
import 'package:media_fast_view/features/thumbnails/data/thumbnail_progress.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_request.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_result.dart';

class _ControllableThumbnailGenerator implements ThumbnailGenerator {
  bool waitForCancellation = false;
  Object? failure;
  ThumbnailRequest? request;
  String? requestId;
  Completer<NativeThumbnail>? pending;
  final List<String> cancelledRequestIds = <String>[];

  @override
  Future<NativeThumbnail> generate(
    ThumbnailRequest request, {
    required String requestId,
  }) {
    this.request = request;
    this.requestId = requestId;
    if (failure != null) {
      return Future<NativeThumbnail>.error(failure!);
    }
    if (!waitForCancellation) {
      return Future<NativeThumbnail>.value(
        NativeThumbnail(
          bytes: Uint8List.fromList(<int>[1, 2, 3]),
          fileExtension: 'jpg',
        ),
      );
    }
    pending = Completer<NativeThumbnail>();
    return pending!.future;
  }

  @override
  Future<void> cancel(String requestId) async {
    cancelledRequestIds.add(requestId);
    if (!(pending?.isCompleted ?? true)) {
      pending!.completeError(const ThumbnailCancelledException());
    }
  }
}

class _ProgressControllableThumbnailGenerator
    extends _ControllableThumbnailGenerator
    implements ThumbnailGeneratorPreparationProgressSource {
  @override
  Future<NativeThumbnail> generateWithProgress(
    ThumbnailRequest request, {
    required String requestId,
    required ThumbnailPreparationProgressCallback onProgress,
  }) async {
    onProgress(
      ThumbnailPreparationProgress(
        requestId: requestId,
        stage: ThumbnailPreparationStage.opening,
      ),
    );
    final thumbnail = await generate(request, requestId: requestId);
    onProgress(
      ThumbnailPreparationProgress(
        requestId: requestId,
        stage: ThumbnailPreparationStage.decoding,
      ),
    );
    return thumbnail;
  }
}

class _FakePerceptualHasher extends PerceptualHasher {
  String? hashedPath;
  bool returnNull = false;

  @override
  Future<ImageHashResult?> hashFile(String path) async {
    hashedPath = path;
    if (returnNull) {
      return null;
    }
    return const ImageHashResult(hash: 9, width: 512, height: 288);
  }
}

void main() {
  late Directory temporaryDirectory;
  late _ControllableThumbnailGenerator generator;
  late ThumbnailCoordinator coordinator;
  late _FakePerceptualHasher perceptualHasher;
  late CachedVideoThumbnailHasher hasher;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'media-fast-view-video-hasher-',
    );
    generator = _ControllableThumbnailGenerator();
    coordinator = ThumbnailCoordinator(
      generator: generator,
      cache: ThumbnailDiskCache(
        directoryResolver: () async => temporaryDirectory,
      ),
    );
    perceptualHasher = _FakePerceptualHasher();
    hasher = CachedVideoThumbnailHasher(
      coordinator: coordinator,
      perceptualHasher: perceptualHasher,
    );
  });

  tearDown(() async {
    await coordinator.dispose();
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test('hashes the shared medium video miniature from disk cache', () async {
    final result = await hasher.hashVideo(
      path: '/query.mov',
      size: 5000,
      lastModified: DateTime.utc(2025),
      bookmarkData: 'bookmark',
    );

    expect(result?.hash, 9);
    expect(generator.request?.mediaType, MediaType.video);
    expect(generator.request?.thumbnailSize, ThumbnailSize.medium);
    expect(generator.request?.diskCacheEnabled, isTrue);
    expect(generator.request?.bookmarkData, 'bookmark');
    expect(perceptualHasher.hashedPath, isNotNull);
  });

  test(
    'forwards native stage events while hashing a video miniature',
    () async {
      final progressGenerator = _ProgressControllableThumbnailGenerator();
      final progressCoordinator = ThumbnailCoordinator(
        generator: progressGenerator,
        cache: ThumbnailDiskCache(
          directoryResolver: () async => temporaryDirectory,
        ),
      );
      addTearDown(progressCoordinator.dispose);
      final progressHasher = CachedVideoThumbnailHasher(
        coordinator: progressCoordinator,
        perceptualHasher: perceptualHasher,
      );
      final stages = <VideoPreparationStage>[];

      final result = await progressHasher.hashVideoWithProgress(
        path: '/query.mov',
        size: 5000,
        lastModified: DateTime.utc(2025),
        onProgress: (progress) => stages.add(progress.stage),
      );

      expect(result?.hash, 9);
      expect(stages, <VideoPreparationStage>[
        VideoPreparationStage.opening,
        VideoPreparationStage.decoding,
        VideoPreparationStage.descriptorGeneration,
      ]);
    },
  );

  test('propagates lookup cancellation into native generation', () async {
    generator.waitForCancellation = true;
    final cancellation = DuplicateScanCancellation();
    final result = hasher.hashVideo(
      path: '/query.mov',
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
    expect(generator.requestId, isNotNull);

    cancellation.cancel();

    expect(await result, isNull);
    expect(generator.cancelledRequestIds, <String>[generator.requestId!]);
  });

  test('preserves native preparation failures for the caller', () async {
    generator.failure = PlatformException(
      code: 'VIDEO_PREPARATION_FAILED',
      message: 'Could not prepare video while opening',
      details: <String, dynamic>{
        'stage': 'opening',
        'domain': 'AVFoundationErrorDomain',
        'code': -11829,
      },
    );

    await expectLater(
      hasher.hashVideo(
        path: '/query.mp4',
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

  test('reports a null thumbnail descriptor as a descriptor failure', () async {
    perceptualHasher.returnNull = true;

    await expectLater(
      hasher.hashVideo(
        path: '/query.mp4',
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
            .having((error) => error.frameCount, 'frameCount', 1),
      ),
    );
  });
}
