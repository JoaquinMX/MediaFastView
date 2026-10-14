import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/similar_media/data/services/native_similar_media_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('media_fast_view/similar_media');

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('parses describeMedia and comparison wire payloads', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'describeMedia') {
            return <String, dynamic>{
              'recipe': similarMediaNativeRecipe,
              'durationMs': 4000,
              'frames': <Map<String, dynamic>>[
                <String, dynamic>{
                  'timestampMs': 1200,
                  'visualDescriptor': Uint8List.fromList([1, 2]),
                  'subjects': <String, double>{'coast': 0.8},
                },
              ],
            };
          }
          return <String, dynamic>{
            'bestDistance': 0.25,
            'sourceIndex': 0,
            'candidateIndex': 0,
          };
        });
    final bridge = NativeSimilarMediaBridge(channel: channel);

    final description = await bridge.describeMedia(
      requestId: 'describe-1',
      path: '/source.mp4',
      mediaType: MediaType.video,
      timestampMs: 1200,
    );
    final comparison = await bridge.compareVisualDescriptors(
      requestId: 'compare-1',
      sourceDescriptors: description.visualDescriptors,
      candidateDescriptors: description.visualDescriptors,
    );

    expect(description.durationMs, 4000);
    expect(description.frameTimestampsMs, [1200]);
    expect(description.subjects['coast'], 0.8);
    expect(comparison.bestDistance, 0.25);
  });

  test('maps native cancellation into a domain cancellation', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (_) => Future<Never>.error(
            PlatformException(code: 'CANCELLED', message: 'stopped'),
          ),
        );
    final bridge = NativeSimilarMediaBridge(channel: channel);

    await expectLater(
      bridge.describeMedia(
        requestId: 'cancel-1',
        path: '/source.png',
        mediaType: MediaType.image,
      ),
      throwsA(isA<SimilarMediaNativeCancelledException>()),
    );
  });
}
