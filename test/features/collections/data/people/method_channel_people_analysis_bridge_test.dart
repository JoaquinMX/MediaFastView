import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/data/people/method_channel_people_analysis_bridge.dart';
import 'package:media_fast_view/features/collections/domain/people/people_analysis_bridge.dart';

Map<String, Object?> _validAnalyzeResponse(Float32List descriptor) =>
    <String, Object?>{
      'requestId': 'request-1',
      'assetId': 'asset-1',
      'mediaId': 'media-1',
      'revision': 'revision-1',
      'sourceWidth': 2048,
      'sourceHeight': 1150,
      'modelVersion': 'opencv-4.13.0-yunet-2023mar-sface-2021dec-v1',
      'recipe':
          'opencv-4.13.0+yunet-2023mar+sface-2021dec+oriented-imageio-2048-v1',
      'faces': <Object?>[
        <String, Object?>{
          'detectionIndex': 0,
          'bounds': <String, Object?>{
            'left': 0.2,
            'top': 0.1,
            'width': 0.2,
            'height': 0.25,
          },
          'landmarks': List<Map<String, double>>.generate(
            5,
            (int index) => <String, double>{
              'x': 0.3 + index / 100,
              'y': 0.2 + index / 100,
            },
          ),
          'confidence': 0.98,
          'descriptor': List<double>.of(descriptor),
        },
      ],
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel(
    'media_fast_view/people_analysis',
  );
  final List<MethodCall> calls = <MethodCall>[];
  final Float32List descriptor = Float32List(128)..[0] = 1;
  late Object? analyzeResponse;
  late Object? replaceResponse;
  late Object? searchResponse;

  setUp(() {
    calls.clear();
    analyzeResponse = _validAnalyzeResponse(descriptor);
    replaceResponse = <String, Object?>{
      'shardId': 'tail-1',
      'modelVersion': 'opencv-4.13.0-yunet-2023mar-sface-2021dec-v1',
      'entryCount': 1,
      'contentHash': List<String>.filled(64, 'a').join(),
    };
    searchResponse = <Object?>[
      <String, Object?>{
        'queryId': 'query-1',
        'faceId': 'face-1',
        'cosineSimilarity': 0.99,
      },
    ];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          calls.add(call);
          switch (call.method) {
            case 'capabilities':
              return <String, Object?>{
                'supported': true,
                'modelVersion': 'opencv-4.13.0-yunet-2023mar-sface-2021dec-v1',
                'recipe':
                    'opencv-4.13.0+yunet-2023mar+sface-2021dec+oriented-imageio-2048-v1',
              };
            case 'analyze':
              return analyzeResponse;
            case 'replaceIndexShard':
              return replaceResponse;
            case 'searchIndex':
              return searchResponse;
            case 'cancel':
            case 'removeIndexShard':
              return null;
            default:
              throw PlatformException(code: 'not_implemented');
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('capability gate retains recipe and unsupported reason', () async {
    final bridge = MethodChannelPeopleAnalysisBridge(channel: channel);
    final capabilities = await bridge.capabilities();

    expect(capabilities.supported, isTrue);
    expect(capabilities.modelVersion, contains('yunet-2023mar'));
    expect(calls.single.method, 'capabilities');
  });

  test(
    'analysis parses normalized detections and successful no-face results',
    () async {
      final bridge = MethodChannelPeopleAnalysisBridge(channel: channel);
      final result = await bridge.analyze(
        const PeopleAnalysisRequest(
          requestId: 'request-1',
          profileId: 'profile-1',
          assetId: 'asset-1',
          mediaId: 'media-1',
          path: '/photos/example.jpg',
          revision: 'revision-1',
          bookmarkData: 'ZmFrZQ==',
        ),
      );

      expect(result.sourceWidth, 2048);
      expect(result.faces, hasLength(1));
      expect(result.faces.single.isGroupable, isTrue);
      expect(result.faces.single.descriptor, isA<Float32List>());
      expect(result.faces.single.bounds.left, 0.2);
      expect(result.hasNoFaces, isFalse);
      expect(calls.single.arguments, containsPair('bookmarkData', 'ZmFrZQ=='));

      analyzeResponse = _validAnalyzeResponse(descriptor)
        ..['faces'] = <Object?>[];
      final noFaces = await bridge.analyze(
        const PeopleAnalysisRequest(
          requestId: 'request-1',
          profileId: 'profile-1',
          assetId: 'asset-1',
          mediaId: 'media-1',
          path: '/photos/example.jpg',
          revision: 'revision-1',
        ),
      );
      expect(noFaces.hasNoFaces, isTrue);
    },
  );

  test(
    'malformed analysis payloads cannot become cached no-face results',
    () async {
      final bridge = MethodChannelPeopleAnalysisBridge(channel: channel);
      final List<Object?> malformed = <Object?>[];

      final Map<String, Object?> missingFaces = _validAnalyzeResponse(
        descriptor,
      )..remove('faces');
      malformed.add(missingFaces);
      malformed.add(
        _validAnalyzeResponse(descriptor)..['faces'] = 'not-a-list',
      );
      malformed.add(_validAnalyzeResponse(descriptor)..remove('sourceWidth'));
      final Map<String, Object?> invalidDescriptor = _validAnalyzeResponse(
        descriptor,
      );
      ((invalidDescriptor['faces']! as List<Object?>).single
          as Map<String, Object?>)['descriptor'] = <double>[
        1.0,
      ];
      malformed.add(invalidDescriptor);
      final Map<String, Object?> invalidFace = _validAnalyzeResponse(
        descriptor,
      );
      ((invalidFace['faces']! as List<Object?>).single
              as Map<String, Object?>)['confidence'] =
          double.nan;
      malformed.add(invalidFace);
      final Map<String, Object?> zeroDescriptor = _validAnalyzeResponse(
        descriptor,
      );
      ((zeroDescriptor['faces']! as List<Object?>).single
          as Map<String, Object?>)['descriptor'] = List<double>.filled(
        128,
        0,
      );
      malformed.add(zeroDescriptor);
      final Map<String, Object?> nonUnitDescriptor = _validAnalyzeResponse(
        descriptor,
      );
      ((nonUnitDescriptor['faces']! as List<Object?>).single
          as Map<String, Object?>)['descriptor'] = <double>[
        2,
        ...List<double>.filled(127, 0),
      ];
      malformed.add(nonUnitDescriptor);
      malformed.add(<Object?, Object?>{
        ..._validAnalyzeResponse(descriptor),
        42: 'not-a-string-key',
      });

      for (final Object? response in malformed) {
        analyzeResponse = response;
        await expectLater(
          bridge.analyze(
            const PeopleAnalysisRequest(
              requestId: 'request-1',
              profileId: 'profile-1',
              assetId: 'asset-1',
              mediaId: 'media-1',
              path: '/photos/example.jpg',
              revision: 'revision-1',
            ),
          ),
          throwsA(
            isA<PeopleAnalysisException>().having(
              (PeopleAnalysisException error) => error.code,
              'code',
              'invalid_response',
            ),
          ),
        );
      }
    },
  );

  test(
    'index bridge packs float vectors and returns stable face anchors',
    () async {
      final bridge = MethodChannelPeopleAnalysisBridge(channel: channel);
      final metadata = await bridge.replaceIndexShard(
        directory: '/support/PeopleIndex/profile-1',
        shardId: 'tail-1',
        modelVersion: 'opencv-4.13.0-yunet-2023mar-sface-2021dec-v1',
        entries: <PeopleIndexEntry>[
          PeopleIndexEntry(faceId: 'face-1', descriptor: descriptor),
        ],
      );
      final call = calls.single;
      final payload = call.arguments! as Map<Object?, Object?>;

      expect(metadata.entryCount, 1);
      expect(metadata.contentHash, List<String>.filled(64, 'a').join());
      expect((payload['vectors']! as Float32List).length, 128);
      expect((payload['entries']! as List<Object?>).single, <String, Object?>{
        'faceId': 'face-1',
      });

      final neighbors = await bridge.searchIndex(
        directory: '/support/PeopleIndex/profile-1',
        modelVersion: 'opencv-4.13.0-yunet-2023mar-sface-2021dec-v1',
        queries: <PeopleIndexQuery>[
          PeopleIndexQuery(queryId: 'query-1', descriptor: descriptor),
        ],
      );
      expect(neighbors.single.faceId, 'face-1');
      expect(neighbors.single.cosineSimilarity, 0.99);
      final searchPayload = calls.last.arguments! as Map<Object?, Object?>;
      expect((searchPayload['vectors']! as Float32List).length, 128);
      expect(searchPayload['queryIds'], <String>['query-1']);
    },
  );

  test('malformed index metadata and neighbor results are rejected', () async {
    final MethodChannelPeopleAnalysisBridge bridge =
        MethodChannelPeopleAnalysisBridge(channel: channel);
    final PeopleIndexEntry entry = PeopleIndexEntry(
      faceId: 'face-1',
      descriptor: descriptor,
    );
    final Map<String, Object?> validMetadata = <String, Object?>{
      'shardId': 'tail-1',
      'modelVersion': 'opencv-4.13.0-yunet-2023mar-sface-2021dec-v1',
      'entryCount': 1,
      'contentHash': List<String>.filled(64, 'a').join(),
    };
    for (final Object? malformed in <Object?>[
      null,
      <String, Object?>{...validMetadata}..remove('contentHash'),
      <String, Object?>{...validMetadata, 'shardId': 'other'},
      <String, Object?>{...validMetadata, 'entryCount': 0},
      <String, Object?>{...validMetadata, 'contentHash': 'not-a-hash'},
    ]) {
      replaceResponse = malformed;
      await expectLater(
        bridge.replaceIndexShard(
          directory: '/support/PeopleIndex/profile-1',
          shardId: 'tail-1',
          modelVersion: 'opencv-4.13.0-yunet-2023mar-sface-2021dec-v1',
          entries: <PeopleIndexEntry>[entry],
        ),
        throwsA(
          isA<PeopleAnalysisException>().having(
            (PeopleAnalysisException error) => error.code,
            'code',
            'invalid_response',
          ),
        ),
      );
    }

    final List<PeopleIndexQuery> queries = <PeopleIndexQuery>[
      PeopleIndexQuery(queryId: 'query-1', descriptor: descriptor),
    ];
    final List<Object?> malformedNeighbors = <Object?>[
      null,
      'not-a-list',
      <Object?>[
        <String, Object?>{
          'queryId': 'unknown-query',
          'faceId': 'face-1',
          'cosineSimilarity': 0.9,
        },
      ],
      <Object?>[
        <String, Object?>{
          'queryId': 'query-1',
          'faceId': 'face-1',
          'cosineSimilarity': double.nan,
        },
      ],
      <Object?>[
        <String, Object?>{
          'queryId': 'query-1',
          'faceId': 'face-1',
          'cosineSimilarity': 1.01,
        },
      ],
      <Object?>[
        <String, Object?>{'queryId': 'query-1', 'cosineSimilarity': 0.9},
      ],
    ];
    for (final Object? malformed in malformedNeighbors) {
      searchResponse = malformed;
      await expectLater(
        bridge.searchIndex(
          directory: '/support/PeopleIndex/profile-1',
          modelVersion: 'opencv-4.13.0-yunet-2023mar-sface-2021dec-v1',
          queries: queries,
        ),
        throwsA(
          isA<PeopleAnalysisException>().having(
            (PeopleAnalysisException error) => error.code,
            'code',
            'invalid_response',
          ),
        ),
      );
    }
    searchResponse = <Object?>[];
    expect(
      await bridge.searchIndex(
        directory: '/support/PeopleIndex/profile-1',
        modelVersion: 'opencv-4.13.0-yunet-2023mar-sface-2021dec-v1',
        queries: queries,
      ),
      isEmpty,
    );
  });

  test('bridge maps native errors and enforces shard/query bounds', () async {
    final bridge = MethodChannelPeopleAnalysisBridge(channel: channel);
    await expectLater(
      bridge.replaceIndexShard(
        directory: '/support',
        shardId: 'huge',
        modelVersion: 'model',
        entries: List<PeopleIndexEntry>.generate(
          50001,
          (int index) =>
              PeopleIndexEntry(faceId: 'face-$index', descriptor: descriptor),
        ),
      ),
      throwsA(isA<PeopleAnalysisException>()),
    );
    await expectLater(
      bridge.searchIndex(
        directory: '/support',
        modelVersion: 'model',
        queries: List<PeopleIndexQuery>.generate(
          129,
          (int index) =>
              PeopleIndexQuery(queryId: 'query-$index', descriptor: descriptor),
        ),
      ),
      throwsA(isA<PeopleAnalysisException>()),
    );
  });
}
