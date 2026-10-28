import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:media_fast_view/features/collections/domain/people/people_analysis_bridge.dart';

/// Method-channel adapter for the bundled macOS offline People engine.
final class MethodChannelPeopleAnalysisBridge implements PeopleAnalysisBridge {
  MethodChannelPeopleAnalysisBridge({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(_channelName);

  static const String _channelName = 'media_fast_view/people_analysis';
  static const String _modelVersion =
      'opencv-4.13.0-yunet-2023mar-sface-2021dec-v1';
  static const String _recipe =
      'opencv-4.13.0+yunet-2023mar+sface-2021dec+oriented-imageio-2048-v1';

  final MethodChannel _channel;

  @override
  Future<PeopleAnalysisCapabilities> capabilities() async {
    try {
      final Map<String, Object?> payload = _asStringMap(
        await _channel.invokeMethod<Object?>('capabilities'),
      );
      return PeopleAnalysisCapabilities(
        supported: payload['supported'] == true,
        modelVersion: _string(payload['modelVersion'], fallback: _modelVersion),
        recipe: _string(payload['recipe'], fallback: _recipe),
        unsupportedReason: payload['unsupportedReason'] as String?,
      );
    } on MissingPluginException {
      return const PeopleAnalysisCapabilities(
        supported: false,
        modelVersion: _modelVersion,
        recipe: _recipe,
        unsupportedReason: 'Offline People analysis is not available here.',
      );
    } on PlatformException catch (error) {
      return PeopleAnalysisCapabilities(
        supported: false,
        modelVersion: _modelVersion,
        recipe: _recipe,
        unsupportedReason: error.message ?? error.code,
      );
    }
  }

  @override
  Future<PeopleAnalysisResult> analyze(PeopleAnalysisRequest request) async {
    final Map<String, Object?> payload = <String, Object?>{
      'requestId': request.requestId,
      'profileId': request.profileId,
      'assetId': request.assetId,
      'mediaId': request.mediaId,
      'path': request.path,
      'revision': request.revision,
      if (request.bookmarkData != null) 'bookmarkData': request.bookmarkData,
    };
    final Map<String, Object?> result = _requiredMap(
      await _invoke('analyze', payload),
    );
    final List<Object?> rawFaces = _requiredList(result['faces'], 'faces');
    final String responseRequestId = _requiredString(
      result['requestId'],
      'requestId',
    );
    final String assetId = _requiredString(result['assetId'], 'assetId');
    final String mediaId = _requiredString(result['mediaId'], 'mediaId');
    final String revision = _requiredString(result['revision'], 'revision');
    if (responseRequestId != request.requestId ||
        assetId != request.assetId ||
        mediaId != request.mediaId ||
        revision != request.revision) {
      throw const PeopleAnalysisException(
        'invalid_response',
        'The native People engine returned a result for a different photo request.',
      );
    }
    return PeopleAnalysisResult(
      requestId: responseRequestId,
      assetId: assetId,
      mediaId: mediaId,
      revision: revision,
      sourceWidth: _requiredDimension(result['sourceWidth'], 'sourceWidth'),
      sourceHeight: _requiredDimension(result['sourceHeight'], 'sourceHeight'),
      modelVersion: _requiredString(result['modelVersion'], 'modelVersion'),
      recipe: _requiredString(result['recipe'], 'recipe'),
      faces: rawFaces.map(_parseFace).toList(growable: false),
    );
  }

  @override
  Future<void> cancel(String requestId) async {
    try {
      await _channel.invokeMethod<void>('cancel', <String, Object?>{
        'requestId': requestId,
      });
    } on MissingPluginException {
      // Cancellation on an unsupported platform has no outstanding work.
    } on PlatformException catch (error) {
      throw _peopleException(error);
    }
  }

  @override
  Future<PeopleIndexShardMetadata> replaceIndexShard({
    required String directory,
    required String shardId,
    required String modelVersion,
    required List<PeopleIndexEntry> entries,
  }) async {
    if (entries.length > 50000) {
      throw const PeopleAnalysisException(
        'invalid_arguments',
        'An HNSW shard cannot contain more than 50,000 entries.',
      );
    }
    final Float32List vectors = _pack(entries.map((entry) => entry.descriptor));
    final Object? raw = await _invoke('replaceIndexShard', <String, Object?>{
      'directory': directory,
      'shardId': shardId,
      'modelVersion': modelVersion,
      'entries': entries
          .map((entry) => <String, Object?>{'faceId': entry.faceId})
          .toList(growable: false),
      'vectors': vectors,
    });
    final Map<String, Object?> result = _asStringMap(raw);
    final String responseShardId = _requiredString(
      result['shardId'],
      'shardId',
    );
    final String responseModelVersion = _requiredString(
      result['modelVersion'],
      'modelVersion',
    );
    final int entryCount = _requiredInteger(result['entryCount'], 'entryCount');
    final String contentHash = _requiredString(
      result['contentHash'],
      'contentHash',
    );
    if (responseShardId != shardId ||
        responseModelVersion != modelVersion ||
        entryCount != entries.length ||
        !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(contentHash)) {
      throw const PeopleAnalysisException(
        'invalid_response',
        'The native People engine returned invalid shard metadata.',
      );
    }
    return PeopleIndexShardMetadata(
      shardId: responseShardId,
      modelVersion: responseModelVersion,
      entryCount: entryCount,
      contentHash: contentHash,
    );
  }

  @override
  Future<List<PeopleIndexNeighbor>> searchIndex({
    required String directory,
    required String modelVersion,
    required List<PeopleIndexQuery> queries,
    int limit = 50,
  }) async {
    if (queries.length > 128 || limit < 1 || limit > 50) {
      throw const PeopleAnalysisException(
        'invalid_arguments',
        'Index search accepts at most 128 queries and 50 neighbors.',
      );
    }
    final Set<String> queryIds = queries
        .map((PeopleIndexQuery query) => query.queryId)
        .toSet();
    if (queryIds.length != queries.length ||
        queries.any((PeopleIndexQuery query) => query.queryId.isEmpty)) {
      throw const PeopleAnalysisException(
        'invalid_arguments',
        'Index queries require unique, nonempty IDs.',
      );
    }
    final Object? raw = await _invoke('searchIndex', <String, Object?>{
      'directory': directory,
      'modelVersion': modelVersion,
      'queryIds': queries.map((query) => query.queryId).toList(growable: false),
      'vectors': _pack(queries.map((query) => query.descriptor)),
      'limit': limit,
    });
    final List<Object?> rawNeighbors = _requiredList(raw, 'neighbors');
    if (rawNeighbors.length > queries.length * limit) {
      throw const PeopleAnalysisException(
        'invalid_response',
        'The native People engine returned too many index neighbors.',
      );
    }
    final List<PeopleIndexNeighbor> neighbors = <PeopleIndexNeighbor>[];
    final Map<String, int> countByQuery = <String, int>{};
    for (final Object? rawNeighbor in rawNeighbors) {
      final Map<String, Object?> neighbor = _requiredMap(rawNeighbor);
      final String queryId = _requiredString(neighbor['queryId'], 'queryId');
      final String faceId = _requiredString(neighbor['faceId'], 'faceId');
      final double similarity = _requiredFiniteNumber(
        neighbor['cosineSimilarity'],
        'cosineSimilarity',
      );
      if (!queryIds.contains(queryId) ||
          similarity < -1.0001 ||
          similarity > 1.0001) {
        throw const PeopleAnalysisException(
          'invalid_response',
          'The native People engine returned an invalid index neighbor.',
        );
      }
      final int queryCount = (countByQuery[queryId] ?? 0) + 1;
      if (queryCount > limit) {
        throw const PeopleAnalysisException(
          'invalid_response',
          'The native People engine returned too many neighbors for a query.',
        );
      }
      countByQuery[queryId] = queryCount;
      neighbors.add(
        PeopleIndexNeighbor(
          queryId: queryId,
          faceId: faceId,
          cosineSimilarity: similarity.clamp(-1, 1).toDouble(),
        ),
      );
    }
    return neighbors;
  }

  @override
  Future<void> removeIndexShard({
    required String directory,
    required String shardId,
  }) async {
    await _invoke('removeIndexShard', <String, Object?>{
      'directory': directory,
      'shardId': shardId,
    });
  }

  Future<Object?> _invoke(String method, Object? arguments) async {
    try {
      return await _channel.invokeMethod<Object?>(method, arguments);
    } on MissingPluginException {
      throw const PeopleAnalysisException(
        'unsupported',
        'Offline People analysis is not available on this platform.',
      );
    } on PlatformException catch (error) {
      throw _peopleException(error);
    }
  }

  PeopleDetectedFace _parseFace(Object? raw) {
    final Map<String, Object?> face = _requiredMap(raw);
    final Map<String, Object?> bounds = _requiredMap(face['bounds']);
    final double left = _requiredFiniteNumber(bounds['left'], 'bounds.left');
    final double top = _requiredFiniteNumber(bounds['top'], 'bounds.top');
    final double width = _requiredFiniteNumber(bounds['width'], 'bounds.width');
    final double height = _requiredFiniteNumber(
      bounds['height'],
      'bounds.height',
    );
    if (left < 0 ||
        top < 0 ||
        width <= 0 ||
        height <= 0 ||
        left + width > 1.000001 ||
        top + height > 1.000001) {
      throw const PeopleAnalysisException(
        'invalid_response',
        'The native People engine returned invalid normalized face bounds.',
      );
    }
    final List<Object?> rawLandmarks = _requiredList(
      face['landmarks'],
      'landmarks',
    );
    if (rawLandmarks.length != 5) {
      throw const PeopleAnalysisException(
        'invalid_response',
        'The native People engine must return five face landmarks.',
      );
    }
    final List<PeopleNormalizedPoint> landmarks = rawLandmarks
        .map(_requiredMap)
        .map((Map<String, Object?> point) {
          final double x = _requiredFiniteNumber(point['x'], 'landmarks.x');
          final double y = _requiredFiniteNumber(point['y'], 'landmarks.y');
          if (x < 0 || x > 1 || y < 0 || y > 1) {
            throw const PeopleAnalysisException(
              'invalid_response',
              'The native People engine returned an out-of-range landmark.',
            );
          }
          return PeopleNormalizedPoint(x: x, y: y);
        })
        .toList(growable: false);
    final Object? rawDescriptor = face['descriptor'];
    if (!face.containsKey('descriptor')) {
      throw const PeopleAnalysisException(
        'invalid_response',
        'The native People engine omitted the face descriptor field.',
      );
    }
    Float32List? descriptor;
    if (rawDescriptor != null) {
      if (rawDescriptor is! List) {
        throw const PeopleAnalysisException(
          'invalid_response',
          'The native People engine returned an invalid face descriptor.',
        );
      }
      final List<Object?> components = (rawDescriptor as List<Object?>);
      if (components.length != PeopleIndexEntry.descriptorLength) {
        throw const PeopleAnalysisException(
          'invalid_response',
          'The native People engine returned a descriptor with an invalid size.',
        );
      }
      descriptor = Float32List.fromList(
        components
            .map((Object? value) => _requiredFiniteNumber(value, 'descriptor'))
            .toList(growable: false),
      );
      if (descriptor.any((double value) => !value.isFinite)) {
        throw const PeopleAnalysisException(
          'invalid_response',
          'The native People engine returned a non-finite descriptor.',
        );
      }
      final double normSquared = descriptor.fold<double>(
        0,
        (double sum, double value) => sum + value * value,
      );
      if (!normSquared.isFinite || (normSquared - 1).abs() > 0.02) {
        throw const PeopleAnalysisException(
          'invalid_response',
          'The native People engine returned a non-normalized descriptor.',
        );
      }
    }
    final int detectionIndex = _requiredInteger(
      face['detectionIndex'],
      'detectionIndex',
    );
    final double confidence = _requiredFiniteNumber(
      face['confidence'],
      'confidence',
    );
    if (detectionIndex < 0 || confidence < 0 || confidence > 1) {
      throw const PeopleAnalysisException(
        'invalid_response',
        'The native People engine returned invalid face metadata.',
      );
    }
    return PeopleDetectedFace(
      detectionIndex: detectionIndex,
      bounds: PeopleNormalizedRect(
        left: left,
        top: top,
        width: width,
        height: height,
      ),
      landmarks: landmarks,
      confidence: confidence,
      descriptor: descriptor,
    );
  }

  static Float32List _pack(Iterable<Float32List> descriptors) {
    final List<Float32List> vectors = descriptors.toList(growable: false);
    final Float32List packed = Float32List(
      vectors.length * PeopleIndexEntry.descriptorLength,
    );
    var offset = 0;
    for (final Float32List descriptor in vectors) {
      if (descriptor.length != PeopleIndexEntry.descriptorLength) {
        throw const PeopleAnalysisException(
          'invalid_arguments',
          'Face descriptors must contain exactly 128 floats.',
        );
      }
      packed.setRange(offset, offset + descriptor.length, descriptor);
      offset += descriptor.length;
    }
    return packed;
  }

  static PeopleAnalysisException _peopleException(PlatformException error) =>
      PeopleAnalysisException(
        error.code,
        error.message ?? error.code,
        details: error.details,
      );

  static Map<String, Object?> _requiredMap(Object? value) {
    if (value is! Map) {
      throw const PeopleAnalysisException(
        'invalid_response',
        'The native People engine returned an invalid map.',
      );
    }
    final Map<String, Object?> result = <String, Object?>{};
    for (final Object? key in value.keys) {
      if (key is! String) {
        throw const PeopleAnalysisException(
          'invalid_response',
          'The native People engine returned a map with non-string fields.',
        );
      }
      result[key] = value[key];
    }
    return result;
  }

  static Map<String, Object?> _asStringMap(Object? value) =>
      _requiredMap(value);

  static String _string(Object? value, {String fallback = ''}) =>
      value is String ? value : fallback;

  static List<Object?> _requiredList(Object? value, String field) {
    if (value is List) {
      return value.cast<Object?>();
    }
    throw PeopleAnalysisException(
      'invalid_response',
      'The native People engine omitted or malformed $field.',
    );
  }

  static String _requiredString(Object? value, String field) {
    if (value is String && value.isNotEmpty) {
      return value;
    }
    throw PeopleAnalysisException(
      'invalid_response',
      'The native People engine omitted or malformed $field.',
    );
  }

  static int _requiredInteger(Object? value, String field) {
    if (value is int) {
      return value;
    }
    throw PeopleAnalysisException(
      'invalid_response',
      'The native People engine omitted or malformed $field.',
    );
  }

  static int _requiredDimension(Object? value, String field) {
    final int dimension = _requiredInteger(value, field);
    if (dimension < 1 || dimension > 2048) {
      throw PeopleAnalysisException(
        'invalid_response',
        'The native People engine returned an invalid $field.',
      );
    }
    return dimension;
  }

  static double _requiredFiniteNumber(Object? value, String field) {
    if (value is num && value.isFinite) {
      return value.toDouble();
    }
    throw PeopleAnalysisException(
      'invalid_response',
      'The native People engine omitted or malformed $field.',
    );
  }
}
