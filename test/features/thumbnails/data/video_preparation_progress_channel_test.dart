import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/data/services/native_maximum_video_frame_indexer.dart';
import 'package:media_fast_view/features/duplicates/data/services/native_video_frame_generator.dart';
import 'package:media_fast_view/features/thumbnails/data/native_thumbnail_generator.dart';
import 'package:media_fast_view/features/thumbnails/data/thumbnail_progress.dart';
import 'package:media_fast_view/features/thumbnails/data/video_preparation_progress_channel.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_request.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const thumbnailsChannel = MethodChannel(
    'com.joaquinmx.media_fast_view/thumbnails',
  );
  const progressChannel = EventChannel(
    'com.joaquinmx.media_fast_view/videoPreparationProgress',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(thumbnailsChannel, null);
    messenger.setMockStreamHandler(progressChannel, null);
  });

  test(
    'shares progress events across adapters while each request is pending',
    () async {
      final thumbnailResponse = Completer<Map<String, dynamic>>();
      final videoResponse = Completer<Map<String, dynamic>>();
      final maximumResponse = Completer<Map<String, dynamic>>();
      final methodCalls = <MethodCall>[];
      final thumbnailStarted = Completer<void>();
      final videoStarted = Completer<void>();
      final maximumReadStarted = Completer<void>();
      final eventListening = Completer<void>();
      late MockStreamHandlerEventSink eventSink;
      var eventListenerCount = 0;
      var eventCancellationCount = 0;

      messenger.setMockMethodCallHandler(thumbnailsChannel, (call) async {
        methodCalls.add(call);
        if (call.method == 'generateThumbnail') {
          thumbnailStarted.complete();
          return thumbnailResponse.future;
        }
        if (call.method == 'generateVideoFrames') {
          videoStarted.complete();
          return videoResponse.future;
        }
        if (call.method == 'readMaximumVideoFrameIndexChunk') {
          maximumReadStarted.complete();
          return maximumResponse.future;
        }
        if (call.method == 'startMaximumVideoFrameIndex' ||
            call.method == 'cancelThumbnail') {
          return null;
        }
        throw UnimplementedError(call.method);
      });
      messenger.setMockStreamHandler(
        progressChannel,
        MockStreamHandler.inline(
          onListen: (_, sink) {
            eventSink = sink;
            eventListenerCount += 1;
            eventListening.complete();
          },
          onCancel: (_) => eventCancellationCount += 1,
        ),
      );

      final thumbnailStages = <ThumbnailPreparationStage>[];
      final videoStages = <String>[];
      final maximumStages = <String>[];
      final thumbnailFuture = NativeThumbnailGenerator().generateWithProgress(
        _thumbnailRequest(),
        requestId: 'thumbnail-request',
        onProgress: (progress) => thumbnailStages.add(progress.stage),
      );
      final videoFuture = NativeVideoFrameGenerator().generateWithProgress(
        requestId: 'video-request',
        path: '/library/video.mp4',
        positionPercents: <int>[50],
        maximumPixelSize: 512,
        onProgress: (progress) => videoStages.add(progress.stage.name),
      );
      final maximumFuture = NativeMaximumVideoFrameIndexer()
          .indexWithProgress(
            requestId: 'maximum-request',
            path: '/library/video.mp4',
            onProgress: (progress) => maximumStages.add(progress.stage.name),
          )
          .toList();

      await eventListening.future;
      await Future.wait<void>(<Future<void>>[
        thumbnailStarted.future,
        videoStarted.future,
        maximumReadStarted.future,
      ]);
      expect(eventListenerCount, 1);
      expect(
        methodCalls.map((call) => call.method),
        containsAll(<String>[
          'generateThumbnail',
          'generateVideoFrames',
          'startMaximumVideoFrameIndex',
          'readMaximumVideoFrameIndexChunk',
        ]),
      );

      eventSink.success(<String, dynamic>{
        'requestId': 'thumbnail-request',
        'stage': 'opening',
      });
      eventSink.success(<String, dynamic>{
        'requestId': 'video-request',
        'stage': 'decoding',
      });
      eventSink.success(<String, dynamic>{
        'requestId': 'maximum-request',
        'stage': 'opening',
      });
      await Future<void>.delayed(Duration.zero);

      expect(thumbnailStages, <ThumbnailPreparationStage>[
        ThumbnailPreparationStage.opening,
      ]);
      expect(videoStages, <String>['decoding']);
      expect(maximumStages, <String>['opening']);
      expect(thumbnailResponse.isCompleted, isFalse);
      expect(videoResponse.isCompleted, isFalse);
      expect(maximumResponse.isCompleted, isFalse);

      thumbnailResponse.complete(<String, dynamic>{
        'bytes': Uint8List.fromList(<int>[1, 2, 3]),
        'extension': 'jpg',
      });
      await thumbnailFuture;
      expect(eventCancellationCount, 0);

      eventSink.success(<String, dynamic>{
        'requestId': 'video-request',
        'stage': 'opening',
      });
      await Future<void>.delayed(Duration.zero);
      expect(videoStages, <String>['decoding', 'opening']);

      videoResponse.complete(<String, dynamic>{
        'frames': <Map<String, dynamic>>[
          <String, dynamic>{
            'positionPercent': 50,
            'timestampMilliseconds': 100,
            'bytes': Uint8List.fromList(<int>[4, 5, 6]),
          },
        ],
      });
      maximumResponse.complete(<String, dynamic>{
        'frames': <Map<String, dynamic>>[
          <String, dynamic>{
            'frameIndex': 0,
            'timestampMilliseconds': 100,
            'presentationTimeValue': 3,
            'presentationTimeScale': 600,
            'fullFrameHash': 10,
            'centerCropHash': 11,
            'width': 1920,
            'height': 1080,
          },
        ],
        'isComplete': true,
      });

      final videoFrames = await videoFuture;
      final maximumChunks = await maximumFuture;
      expect(videoFrames, hasLength(1));
      expect(maximumChunks.single.isComplete, isTrue);
      expect(eventCancellationCount, 1);
    },
  );

  test('canceling one subscriber leaves the shared stream active', () async {
    final eventListening = Completer<void>();
    late MockStreamHandlerEventSink eventSink;
    var eventCancellationCount = 0;
    messenger.setMockStreamHandler(
      progressChannel,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          eventSink = sink;
          eventListening.complete();
        },
        onCancel: (_) => eventCancellationCount += 1,
      ),
    );

    final firstEvents = <Object?>[];
    final secondEvents = <Object?>[];
    final firstSubscription = VideoPreparationProgressChannel.instance.listen(
      firstEvents.add,
    );
    final secondSubscription = VideoPreparationProgressChannel.instance.listen(
      secondEvents.add,
    );
    await eventListening.future;

    await firstSubscription.cancel();
    eventSink.success(<String, dynamic>{'requestId': 'second'});
    await Future<void>.delayed(Duration.zero);

    expect(firstEvents, isEmpty);
    expect(secondEvents, <Object?>[
      <String, dynamic>{'requestId': 'second'},
    ]);
    expect(eventCancellationCount, 0);

    await secondSubscription.cancel();
    expect(eventCancellationCount, 1);
  });

  test('missing progress plugin does not report an unhandled error', () async {
    final subscription = VideoPreparationProgressChannel.instance.listen(
      (_) {},
    );
    await Future<void>.delayed(Duration.zero);
    await subscription.cancel();
  });
}

ThumbnailRequest _thumbnailRequest() {
  return ThumbnailRequest(
    path: '/library/image.jpg',
    mediaType: MediaType.image,
    sourceSize: 100,
    sourceLastModified: DateTime.utc(2025),
    thumbnailSize: ThumbnailSize.medium,
    diskCacheEnabled: false,
  );
}
