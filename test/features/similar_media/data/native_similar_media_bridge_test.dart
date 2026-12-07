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
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(channel.name, null);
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

  test(
    'parses multiple ordered frames and aggregates subject maxima',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            return <String, dynamic>{
              'recipe': similarMediaNativeRecipe,
              'durationMs': 9000,
              'frames': <Map<String, dynamic>>[
                <String, dynamic>{
                  'timestampMs': 100,
                  'visualDescriptor': Uint8List.fromList([1, 2]),
                  'subjects': <String, double>{'coast': 0.2},
                },
                <String, dynamic>{
                  'timestampMs': 200,
                  'visualDescriptor': Uint8List.fromList([3, 4]),
                  'subjects': <String, double>{'coast': 0.9, 'dog': 0.4},
                },
                <String, dynamic>{
                  'timestampMs': 300,
                  'visualDescriptor': Uint8List.fromList([5]),
                  'subjects': <String, double>{'dog': 0.7},
                },
              ],
            };
          });
      final bridge = NativeSimilarMediaBridge(channel: channel);

      final description = await bridge.describeMedia(
        requestId: 'describe-multi',
        path: '/clip.mp4',
        mediaType: MediaType.video,
      );

      expect(description.visualDescriptors.map((d) => d.toList()).toList(), [
        [1, 2],
        [3, 4],
        [5],
      ]);
      expect(description.frameTimestampsMs, [100, 200, 300]);
      expect(description.frameSubjects, [
        {'coast': 0.2},
        {'coast': 0.9, 'dog': 0.4},
        {'dog': 0.7},
      ]);
      expect(description.subjects, {'coast': 0.9, 'dog': 0.7});
      expect(description.durationMs, 9000);
      expect(description.timestampMs, isNull);
    },
  );

  test('rejects malformed description payloads', () async {
    final badPayloads = <String, Map<String, dynamic>?>{
      'null response': null,
      'missing recipe': <String, dynamic>{'frames': <Map<String, dynamic>>[]},
      'empty recipe': <String, dynamic>{
        'recipe': '',
        'frames': <Map<String, dynamic>>[],
      },
      'frames not a list': <String, dynamic>{
        'recipe': similarMediaNativeRecipe,
        'frames': 'nope',
      },
      'empty frames': <String, dynamic>{
        'recipe': similarMediaNativeRecipe,
        'frames': <Map<String, dynamic>>[],
      },
      'frame not a map': <String, dynamic>{
        'recipe': similarMediaNativeRecipe,
        'frames': <Object>['oops'],
      },
      'missing descriptor': <String, dynamic>{
        'recipe': similarMediaNativeRecipe,
        'frames': <Map<String, dynamic>>[
          <String, dynamic>{
            'subjects': <String, double>{'coast': 0.5},
          },
        ],
      },
      'empty descriptor': <String, dynamic>{
        'recipe': similarMediaNativeRecipe,
        'frames': <Map<String, dynamic>>[
          <String, dynamic>{
            'visualDescriptor': Uint8List(0),
            'subjects': <String, double>{'coast': 0.5},
          },
        ],
      },
      'descriptor wrong type': <String, dynamic>{
        'recipe': similarMediaNativeRecipe,
        'frames': <Map<String, dynamic>>[
          <String, dynamic>{
            'visualDescriptor': 'bytes',
            'subjects': <String, double>{'coast': 0.5},
          },
        ],
      },
      'descriptor list with non-int': <String, dynamic>{
        'recipe': similarMediaNativeRecipe,
        'frames': <Map<String, dynamic>>[
          <String, dynamic>{
            'visualDescriptor': <Object>[1, 'x'],
            'subjects': <String, double>{'coast': 0.5},
          },
        ],
      },
      'missing subjects': <String, dynamic>{
        'recipe': similarMediaNativeRecipe,
        'frames': <Map<String, dynamic>>[
          <String, dynamic>{
            'visualDescriptor': Uint8List.fromList([1]),
          },
        ],
      },
      'subjects not a map': <String, dynamic>{
        'recipe': similarMediaNativeRecipe,
        'frames': <Map<String, dynamic>>[
          <String, dynamic>{
            'visualDescriptor': Uint8List.fromList([1]),
            'subjects': <Object>['coast'],
          },
        ],
      },
      'subject key not a string': <String, dynamic>{
        'recipe': similarMediaNativeRecipe,
        'frames': <Map<String, dynamic>>[
          <String, dynamic>{
            'visualDescriptor': Uint8List.fromList([1]),
            'subjects': <Object, Object>{1: 0.5},
          },
        ],
      },
      'subject value not a number': <String, dynamic>{
        'recipe': similarMediaNativeRecipe,
        'frames': <Map<String, dynamic>>[
          <String, dynamic>{
            'visualDescriptor': Uint8List.fromList([1]),
            'subjects': <String, Object>{'coast': 'high'},
          },
        ],
      },
      'subject value NaN': <String, dynamic>{
        'recipe': similarMediaNativeRecipe,
        'frames': <Map<String, dynamic>>[
          <String, dynamic>{
            'visualDescriptor': Uint8List.fromList([1]),
            'subjects': <String, double>{'coast': double.nan},
          },
        ],
      },
      'subject value negative': <String, dynamic>{
        'recipe': similarMediaNativeRecipe,
        'frames': <Map<String, dynamic>>[
          <String, dynamic>{
            'visualDescriptor': Uint8List.fromList([1]),
            'subjects': <String, double>{'coast': -0.1},
          },
        ],
      },
      'subject value above one': <String, dynamic>{
        'recipe': similarMediaNativeRecipe,
        'frames': <Map<String, dynamic>>[
          <String, dynamic>{
            'visualDescriptor': Uint8List.fromList([1]),
            'subjects': <String, double>{'coast': 1.5},
          },
        ],
      },
      'timestamp not an int': <String, dynamic>{
        'recipe': similarMediaNativeRecipe,
        'frames': <Map<String, dynamic>>[
          <String, dynamic>{
            'timestampMs': '1200',
            'visualDescriptor': Uint8List.fromList([1]),
            'subjects': <String, double>{'coast': 0.5},
          },
        ],
      },
      'zero duration': <String, dynamic>{
        'recipe': similarMediaNativeRecipe,
        'durationMs': 0,
        'frames': <Map<String, dynamic>>[
          <String, dynamic>{
            'timestampMs': 100,
            'visualDescriptor': Uint8List.fromList([1]),
            'subjects': <String, double>{'coast': 0.5},
          },
        ],
      },
      'negative duration': <String, dynamic>{
        'recipe': similarMediaNativeRecipe,
        'durationMs': -5,
        'frames': <Map<String, dynamic>>[
          <String, dynamic>{
            'timestampMs': 100,
            'visualDescriptor': Uint8List.fromList([1]),
            'subjects': <String, double>{'coast': 0.5},
          },
        ],
      },
      'duration not an int': <String, dynamic>{
        'recipe': similarMediaNativeRecipe,
        'durationMs': '4000',
        'frames': <Map<String, dynamic>>[
          <String, dynamic>{
            'timestampMs': 100,
            'visualDescriptor': Uint8List.fromList([1]),
            'subjects': <String, double>{'coast': 0.5},
          },
        ],
      },
    };
    final bridge = NativeSimilarMediaBridge(channel: channel);

    for (final entry in badPayloads.entries) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => entry.value);
      await expectLater(
        bridge.describeMedia(
          requestId: 'bad-${entry.key}',
          path: '/clip.mp4',
          mediaType: MediaType.video,
        ),
        throwsA(isA<FormatException>()),
        reason: entry.key,
      );
    }
  });

  test('rejects incomplete comparisons and out-of-range indices', () async {
    final sourceDescriptors = <Uint8List>[
      Uint8List.fromList([1]),
      Uint8List.fromList([2]),
    ];
    final candidateDescriptors = <Uint8List>[
      Uint8List.fromList([3]),
    ];
    final badResponses = <String, Map<String, dynamic>? Function()>{
      'null response': () => null,
      'missing fields': () => <String, dynamic>{},
      'negative distance': () => <String, dynamic>{
        'bestDistance': -0.1,
        'sourceIndex': 0,
        'candidateIndex': 0,
      },
      'NaN distance': () => <String, dynamic>{
        'bestDistance': double.nan,
        'sourceIndex': 0,
        'candidateIndex': 0,
      },
      'infinite distance': () => <String, dynamic>{
        'bestDistance': double.infinity,
        'sourceIndex': 0,
        'candidateIndex': 0,
      },
      'negative source index': () => <String, dynamic>{
        'bestDistance': 0.1,
        'sourceIndex': -1,
        'candidateIndex': 0,
      },
      'source index past the end': () => <String, dynamic>{
        'bestDistance': 0.1,
        'sourceIndex': 2,
        'candidateIndex': 0,
      },
      'candidate index past the end': () => <String, dynamic>{
        'bestDistance': 0.1,
        'sourceIndex': 0,
        'candidateIndex': 1,
      },
      'non-int index': () => <String, dynamic>{
        'bestDistance': 0.1,
        'sourceIndex': '0',
        'candidateIndex': 0,
      },
    };
    final bridge = NativeSimilarMediaBridge(channel: channel);

    for (final entry in badResponses.entries) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => entry.value());
      await expectLater(
        bridge.compareVisualDescriptors(
          requestId: 'compare-${entry.key}',
          sourceDescriptors: sourceDescriptors,
          candidateDescriptors: candidateDescriptors,
        ),
        throwsA(isA<FormatException>()),
        reason: entry.key,
      );
    }
  });

  test('maps comparison cancellation into a domain cancellation', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (_) => Future<Never>.error(
            PlatformException(code: 'CANCELLED', message: 'stopped'),
          ),
        );
    final bridge = NativeSimilarMediaBridge(channel: channel);

    await expectLater(
      bridge.compareVisualDescriptors(
        requestId: 'compare-cancel-1',
        sourceDescriptors: <Uint8List>[
          Uint8List.fromList([1]),
        ],
        candidateDescriptors: <Uint8List>[
          Uint8List.fromList([1]),
        ],
      ),
      throwsA(isA<SimilarMediaNativeCancelledException>()),
    );
  });

  test(
    'stored descriptor owns bytes decoded from the reply envelope',
    () async {
      // setMockMethodCallHandler round-trips handler results through the
      // channel codec, so it cannot discriminate ownership: mutating a
      // test-owned payload after the call never reaches the parsed value.
      // This test drives the raw messenger instead and RETAINS the reply
      // envelope: the codec decodes typed data as views into that buffer, so
      // corrupting it afterwards reaches every aliased view.
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const codec = StandardMethodCodec();
      final wireBytes = Uint8List.fromList([1, 2, 3]);
      ByteData? replyEnvelope;
      messenger.setMockMessageHandler(channel.name, (ByteData? message) async {
        final call = codec.decodeMethodCall(message);
        expect(call.method, 'describeMedia');
        final envelope = codec.encodeSuccessEnvelope(<String, dynamic>{
          'recipe': similarMediaNativeRecipe,
          'frames': <Map<String, dynamic>>[
            <String, dynamic>{
              'timestampMs': 1200,
              'visualDescriptor': wireBytes,
              'subjects': <String, double>{'coast': 0.8},
            },
          ],
        });
        replyEnvelope = envelope;
        return envelope;
      });
      final bridge = NativeSimilarMediaBridge(channel: channel);

      final description = await bridge.describeMedia(
        requestId: 'describe-ownership',
        path: '/source.mp4',
        mediaType: MediaType.video,
      );

      expect(description.visualDescriptors.single.toList(), [1, 2, 3]);
      expect(description.timestampMs, 1200);
      // Control: a second decode of the retained envelope yields a live codec
      // view into the reply buffer. If the SDK ever copies typed data on
      // decode, this control fails loudly instead of leaving a false
      // ownership proof standing.
      final controlView =
          ((codec.decodeEnvelope(replyEnvelope!) as Map)['frames'] as List)
                  .first['visualDescriptor']
              as Uint8List;
      final rawEnvelope = replyEnvelope!.buffer.asUint8List(
        replyEnvelope!.offsetInBytes,
        replyEnvelope!.lengthInBytes,
      );
      for (var i = 0; i < rawEnvelope.length; i++) {
        rawEnvelope[i] = 9;
      }
      expect(controlView.toList(), [9, 9, 9]);
      // The stored descriptor survived the corruption of every codec view, so
      // it aliases neither the decoded reply nor the reply buffer: the shared
      // descriptor constructor owns the bytes even though _bytes forwards
      // Uint8List payloads without copying.
      expect(description.visualDescriptors.single.toList(), [1, 2, 3]);
      expect(
        identical(description.visualDescriptors.single, wireBytes),
        isFalse,
      );
      expect(
        identical(description.visualDescriptors.single, controlView),
        isFalse,
      );
    },
  );

  test(
    'stored descriptor copies a generic int-list payload off the envelope',
    () async {
      // Same raw-messenger harness as the Uint8List ownership test: the reply
      // envelope is retained and corrupted after the call. _bytes copies
      // generic int lists element-wise into a freshly allocated Uint8List, so
      // the stored bytes must be unaffected through every path.
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const codec = StandardMethodCodec();
      ByteData? replyEnvelope;
      messenger.setMockMessageHandler(channel.name, (ByteData? message) async {
        final envelope = codec.encodeSuccessEnvelope(<String, dynamic>{
          'recipe': similarMediaNativeRecipe,
          'frames': <Map<String, dynamic>>[
            <String, dynamic>{
              'visualDescriptor': <int>[4, 5, 6],
              'subjects': <String, double>{'coast': 0.5},
            },
          ],
        });
        replyEnvelope = envelope;
        return envelope;
      });
      final bridge = NativeSimilarMediaBridge(channel: channel);

      final description = await bridge.describeMedia(
        requestId: 'describe-ownership-list',
        path: '/source.mp4',
        mediaType: MediaType.video,
      );

      expect(description.visualDescriptors.single.toList(), [4, 5, 6]);
      final rawEnvelope = replyEnvelope!.buffer.asUint8List(
        replyEnvelope!.offsetInBytes,
        replyEnvelope!.lengthInBytes,
      );
      for (var i = 0; i < rawEnvelope.length; i++) {
        rawEnvelope[i] = 9;
      }
      expect(description.visualDescriptors.single.toList(), [4, 5, 6]);
    },
  );

  test(
    'rejects a large generic descriptor list with a trailing non-int element',
    () async {
      // Allocation avoidance is by construction (the element-type gate in
      // _bytes runs before any Uint8List allocation); this test pins the
      // rejection outcome for a malformed frame that would otherwise force
      // a full-size allocation before failing.
      final wireList = <Object>[...List<int>.filled(4096, 1), 'x'];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            return <String, dynamic>{
              'recipe': similarMediaNativeRecipe,
              'frames': <Map<String, dynamic>>[
                <String, dynamic>{
                  'visualDescriptor': wireList,
                  'subjects': <String, double>{'coast': 0.5},
                },
              ],
            };
          });
      final bridge = NativeSimilarMediaBridge(channel: channel);

      await expectLater(
        bridge.describeMedia(
          requestId: 'describe-malformed-large-list',
          path: '/source.mp4',
          mediaType: MediaType.video,
        ),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test('rejects out-of-range descriptor bytes as malformed frames', () async {
    // Boundary control: 0 and 255 are valid byte values and must parse.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          return <String, dynamic>{
            'recipe': similarMediaNativeRecipe,
            'frames': <Map<String, dynamic>>[
              <String, dynamic>{
                'visualDescriptor': <int>[0, 255],
                'subjects': <String, double>{'coast': 0.5},
              },
            ],
          };
        });
    final bridge = NativeSimilarMediaBridge(channel: channel);

    final boundary = await bridge.describeMedia(
      requestId: 'describe-byte-boundary',
      path: '/source.mp4',
      mediaType: MediaType.video,
    );
    expect(boundary.visualDescriptors.single.toList(), [0, 255]);

    // Out-of-range ints must reject as FormatException (malformed frame),
    // never surface a RangeError nor silently truncate on store.
    final outOfRangePayloads = <String, List<Object>>{
      'above range': <Object>[1, 256],
      'below range': <Object>[1, -1],
      'both bounds breached': <Object>[256, -1],
    };
    for (final entry in outOfRangePayloads.entries) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            return <String, dynamic>{
              'recipe': similarMediaNativeRecipe,
              'frames': <Map<String, dynamic>>[
                <String, dynamic>{
                  'visualDescriptor': entry.value,
                  'subjects': <String, double>{'coast': 0.5},
                },
              ],
            };
          });
      await expectLater(
        bridge.describeMedia(
          requestId: 'describe-out-of-range-${entry.key}',
          path: '/source.mp4',
          mediaType: MediaType.video,
        ),
        throwsA(allOf(isA<FormatException>(), isNot(isA<RangeError>()))),
        reason: entry.key,
      );
    }
  });
}
