import 'dart:async';
import 'package:flutter/services.dart';

import '../../../media_library/domain/entities/media_entity.dart';
import '../../../media_analysis/domain/entities/media_analysis_preparation.dart';
import '../../../media_analysis/domain/repositories/media_analysis_native_bridge.dart';
import '../../domain/entities/similar_media_descriptor.dart';
import '../../domain/entities/similar_media_mode.dart';

const String similarMediaNativeRecipe = similarMediaVisionRecipe;

/// One descriptor comparison returned by native Vision.
class SimilarMediaDescriptorComparison {
  const SimilarMediaDescriptorComparison({
    required this.bestDistance,
    required this.sourceIndex,
    required this.candidateIndex,
  });

  final double bestDistance;
  final int sourceIndex;
  final int candidateIndex;
}

/// Boundary for the dedicated similar-media native channel.
abstract interface class SimilarMediaNativeBridge
    implements MediaAnalysisNativeBridge {
  @override
  Future<SimilarMediaDescriptor> describeMedia({
    required String requestId,
    required String path,
    required MediaType mediaType,
    String? bookmarkData,
    int? timestampMs,
  });

  Future<SimilarMediaDescriptorComparison> compareVisualDescriptors({
    required String requestId,
    required List<Uint8List> sourceDescriptors,
    required List<Uint8List> candidateDescriptors,
  });

  @override
  Future<void> cancel(String requestId);
}

/// Signals that native work was cancelled before it produced a complete
/// description. Cancellations are never cached as failures.
class SimilarMediaNativeCancelledException
    implements MediaAnalysisNativeCancelled {
  const SimilarMediaNativeCancelledException();

  @override
  String toString() => 'Similar media native work was cancelled.';
}

/// Structured native failure retained in cache and shown in diagnostics.
class SimilarMediaNativeException implements MediaAnalysisNativeFailure {
  const SimilarMediaNativeException({
    required this.code,
    this.message,
    this.details,
  });

  final String code;
  final String? message;
  final Object? details;

  Map<Object?, Object?>? get _detailMap => details is Map
      ? Map<Object?, Object?>.from(details as Map<Object?, Object?>)
      : null;

  @override
  String? get stage => _detailMap?['stage'] as String?;
  @override
  String? get nativeErrorDomain => _detailMap?['nativeErrorDomain'] as String?;
  @override
  int? get nativeErrorCode {
    final value = _detailMap?['nativeErrorCode'];
    return value is num ? value.toInt() : null;
  }

  @override
  String? get diagnosticDetails {
    final map = _detailMap;
    if (map == null) {
      return details?.toString();
    }
    final explicit = map['diagnosticDetails'];
    if (explicit is String && explicit.isNotEmpty) {
      return _boundedDiagnostic(explicit);
    }
    final fields = <String>[];
    for (final key in <String>[
      'nativeErrorDescription',
      'underlyingErrorDomain',
      'underlyingErrorCode',
      'underlyingError',
      'diagnosis',
      'availableFrameCount',
      'lastTimestampMs',
      'lastTimestampMilliseconds',
    ]) {
      final value = map[key];
      if (value != null) {
        fields.add('$key: $value');
      }
    }
    return _boundedDiagnostic(
      fields.isEmpty ? map.toString() : fields.join('; '),
    );
  }

  @override
  String toString() =>
      'Native similar-media error ($code): ${message ?? diagnosticDetails ?? 'unknown error'}';
}

String _boundedDiagnostic(String value) =>
    value.length <= 8000 ? value : value.substring(0, 8000);

/// Adapter for `media_fast_view/similar_media`.
class NativeSimilarMediaBridge implements SimilarMediaNativeBridge {
  NativeSimilarMediaBridge({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(_channelName);

  static const String _channelName = 'media_fast_view/similar_media';

  final MethodChannel _channel;

  @override
  Future<SimilarMediaDescriptor> describeMedia({
    required String requestId,
    required String path,
    required MediaType mediaType,
    String? bookmarkData,
    int? timestampMs,
  }) async {
    try {
      final response = await _channel
          .invokeMapMethod<String, dynamic>('describeMedia', <String, dynamic>{
            'requestId': requestId,
            'path': path,
            if (bookmarkData != null) 'bookmarkData': bookmarkData,
            'mediaType': mediaType.name,
            if (timestampMs != null) 'timestampMs': timestampMs,
          });
      return _parseDescription(response);
    } on PlatformException catch (error) {
      _rethrowNativeError(error);
    }
  }

  @override
  Future<SimilarMediaDescriptorComparison> compareVisualDescriptors({
    required String requestId,
    required List<Uint8List> sourceDescriptors,
    required List<Uint8List> candidateDescriptors,
  }) async {
    try {
      final response = await _channel.invokeMapMethod<String, dynamic>(
        'compareVisualDescriptors',
        <String, dynamic>{
          'requestId': requestId,
          'sourceDescriptors': sourceDescriptors,
          'candidateDescriptors': candidateDescriptors,
        },
      );
      final distance = response?['bestDistance'];
      final sourceIndex = response?['sourceIndex'];
      final candidateIndex = response?['candidateIndex'];
      if (distance is! num ||
          sourceIndex is! int ||
          candidateIndex is! int ||
          !distance.isFinite ||
          distance < 0 ||
          sourceIndex < 0 ||
          candidateIndex < 0 ||
          sourceIndex >= sourceDescriptors.length ||
          candidateIndex >= candidateDescriptors.length) {
        throw const FormatException(
          'Native visual descriptor comparison was incomplete.',
        );
      }
      return SimilarMediaDescriptorComparison(
        bestDistance: distance.toDouble(),
        sourceIndex: sourceIndex,
        candidateIndex: candidateIndex,
      );
    } on PlatformException catch (error) {
      _rethrowNativeError(error);
    }
  }

  @override
  Future<void> cancel(String requestId) async {
    try {
      await _channel.invokeMethod<void>('cancel', <String, dynamic>{
        'requestId': requestId,
      });
    } on MissingPluginException {
      // Unit tests and unsupported platforms have no native work to cancel.
    } on PlatformException {
      // Cancellation is best effort when the native request already ended.
    }
  }

  SimilarMediaDescriptor _parseDescription(Map<String, dynamic>? response) {
    final recipe = response?['recipe'];
    final rawFrames = response?['frames'];
    if (recipe is! String || recipe.isEmpty || rawFrames is! List) {
      throw const FormatException('Native media description was incomplete.');
    }
    // Single pass: assemble the validated output lists and the aggregate
    // subject maxima directly instead of materializing transient frame
    // objects and rebuilding each list (plus a second merge traversal).
    final visualDescriptors = <Uint8List>[];
    final frameTimestampsMs = <int?>[];
    final frameSubjects = <Map<String, double>>[];
    final subjects = <String, double>{};
    for (final rawFrame in rawFrames) {
      if (rawFrame is! Map) {
        throw const FormatException(
          'Native media description frame was malformed.',
        );
      }
      final rawDescriptor = rawFrame['visualDescriptor'];
      final descriptor = _bytes(rawDescriptor);
      final rawSubjects = rawFrame['subjects'];
      if (descriptor == null || rawSubjects is! Map) {
        throw const FormatException(
          'Native media description frame was incomplete.',
        );
      }
      final frameSubject = <String, double>{};
      for (final entry in rawSubjects.entries) {
        if (entry.key is! String || entry.value is! num) {
          throw const FormatException('Native subject vector was malformed.');
        }
        final value = (entry.value as num).toDouble();
        if (!value.isFinite || value < 0 || value > 1) {
          throw const FormatException('Native subject vector was invalid.');
        }
        final key = entry.key as String;
        frameSubject[key] = value;
        // Exact legacy parity with `_mergeSubjects` (`?? 0` + strict `>`):
        // zero-only labels are omitted from the aggregate subjects.
        final current = subjects[key] ?? 0;
        if (value > current) {
          subjects[key] = value;
        }
      }
      final rawTimestamp = rawFrame['timestampMs'];
      if (rawTimestamp != null && rawTimestamp is! int) {
        throw const FormatException('Native media timestamp was malformed.');
      }
      final timestampMs = rawTimestamp as int?;
      visualDescriptors.add(descriptor);
      frameTimestampsMs.add(timestampMs);
      frameSubjects.add(frameSubject);
    }
    if (visualDescriptors.isEmpty) {
      throw const FormatException('Native media description had no frames.');
    }
    final rawDuration = response?['durationMs'];
    if (rawDuration != null && (rawDuration is! int || rawDuration <= 0)) {
      throw const FormatException('Native media duration was malformed.');
    }
    return SimilarMediaDescriptor(
      recipe: recipe,
      visualDescriptors: visualDescriptors,
      subjects: subjects,
      frameTimestampsMs: frameTimestampsMs,
      frameSubjects: frameSubjects,
      durationMs: rawDuration as int?,
      timestampMs: visualDescriptors.length == 1
          ? frameTimestampsMs.single
          : null,
    );
  }

  Uint8List? _bytes(Object? value) {
    if (value is Uint8List) {
      // No copy here: [MediaAnalysisDescription] defensively copies every
      // descriptor, so copying again would duplicate the allocation.
      return value.isEmpty ? null : value;
    }
    if (value is List && value.isNotEmpty) {
      // Validate element types AND byte range before allocating: a malformed
      // frame must reject without forcing a full-size Uint8List allocation
      // first. Out-of-range ints reject as malformed frames (null →
      // FormatException) rather than truncating on store.
      for (final item in value) {
        if (item is! int || item < 0 || item > 255) {
          return null;
        }
      }
      final bytes = Uint8List(value.length);
      for (var i = 0; i < value.length; i++) {
        bytes[i] = value[i] as int;
      }
      return bytes;
    }
    return null;
  }

  Never _rethrowNativeError(PlatformException error) {
    if (error.code == 'CANCELLED') {
      throw const SimilarMediaNativeCancelledException();
    }
    throw SimilarMediaNativeException(
      code: error.code,
      message: error.message,
      details: error.details,
    );
  }
}
