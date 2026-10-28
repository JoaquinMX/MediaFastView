import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:isar/isar.dart';

import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/collections/data/grouping/people_face_analysis_record.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_face_analysis.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_face_analysis_cache.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';

/// Isar cache for successful faces, no-face outcomes, and groupable vectors.
final class IsarPeopleFaceAnalysisCache implements PeopleFaceAnalysisCache {
  IsarPeopleFaceAnalysisCache({required IsarDatabase database})
    : _database = database;

  static const int _maximumPageSize = 256;
  final IsarDatabase _database;

  Future<IsarCollection<PeopleFaceAnalysisRecord>> _records() async {
    if (!_database.isOpen) {
      await _database.open();
    }
    return _database.instance.collection<PeopleFaceAnalysisRecord>();
  }

  @override
  Future<PeopleFaceAnalysisProjection?> get({
    required String profileId,
    required String assetId,
    required String revision,
    required String modelVersion,
    required String recipe,
  }) async {
    final records = await _records();
    final record = await records
        .where()
        .recordKeyEqualTo(
          _recordKey(
            profileId: profileId,
            assetId: assetId,
            revision: revision,
            modelVersion: modelVersion,
            recipe: recipe,
          ),
        )
        .findFirst();
    return record == null ? null : _toProjection(record);
  }

  @override
  Future<void> put(PeopleFaceAnalysisProjection projection) async {
    final records = await _records();
    final obsolete = await records
        .filter()
        .profileIdEqualTo(projection.profileId)
        .and()
        .assetIdEqualTo(projection.assetId)
        .findAll();
    await _database.instance.writeTxn(() async {
      if (obsolete.isNotEmpty) {
        await records.deleteAll(obsolete.map((record) => record.id).toList());
      }
      await records.put(
        PeopleFaceAnalysisRecord(
          recordKey: _recordKeyForProjection(projection),
          profileId: projection.profileId,
          assetId: projection.assetId,
          mediaId: projection.mediaId,
          path: projection.path,
          directoryId: projection.directoryId,
          revision: projection.revision,
          modelVersion: projection.modelVersion,
          recipe: projection.recipe,
          sourceWidth: projection.sourceWidth,
          sourceHeight: projection.sourceHeight,
          facesJson: jsonEncode(<Object?>[
            for (final face in projection.faces)
              <String, Object?>{
                'anchor': _anchorToJson(face.anchor),
                'descriptor': face.descriptor?.toList(),
              },
          ]),
          updatedAt: projection.updatedAt,
        ),
      );
    });
  }

  @override
  Future<PeopleFaceDescriptorPage> pageDirectoryDescriptors({
    required String profileId,
    required String directoryId,
    required String modelVersion,
    required String recipe,
    String? afterAssetId,
    int limit = _maximumPageSize,
  }) async {
    if (limit < 1) {
      throw ArgumentError.value(limit, 'limit', 'Must be positive.');
    }
    final boundedLimit = limit.clamp(1, _maximumPageSize);
    final records = await _records();
    var query = records
        .filter()
        .profileIdEqualTo(profileId)
        .directoryIdEqualTo(directoryId)
        .modelVersionEqualTo(modelVersion)
        .recipeEqualTo(recipe);
    if (afterAssetId != null) {
      query = query.assetIdGreaterThan(afterAssetId);
    }
    final found = await query.sortByAssetId().limit(boundedLimit + 1).findAll();
    final hasMore = found.length > boundedLimit;
    final visible = hasMore ? found.take(boundedLimit).toList() : found;
    final faces = <PeopleCachedFace>[];
    for (final record in visible) {
      final projection = _toProjection(record);
      faces.addAll(projection.faces.where((face) => face.descriptor != null));
    }
    return PeopleFaceDescriptorPage(
      faces: faces,
      nextAssetId: visible.isEmpty ? null : visible.last.assetId,
      hasMore: hasMore,
    );
  }

  @override
  Future<void> deleteProfile({required String profileId}) async {
    final records = await _records();
    await _database.instance.writeTxn(() async {
      await records.filter().profileIdEqualTo(profileId).deleteAll();
    });
  }

  PeopleFaceAnalysisProjection _toProjection(PeopleFaceAnalysisRecord record) {
    final decoded = jsonDecode(record.facesJson);
    if (decoded is! List) {
      throw const FormatException('Cached People face data must be a list.');
    }
    return PeopleFaceAnalysisProjection(
      profileId: record.profileId,
      assetId: record.assetId,
      mediaId: record.mediaId,
      path: record.path,
      directoryId: record.directoryId,
      revision: record.revision,
      modelVersion: record.modelVersion,
      recipe: record.recipe,
      sourceWidth: record.sourceWidth,
      sourceHeight: record.sourceHeight,
      faces: decoded
          .map(
            (value) => _faceFromJson(
              value,
              sourceWidth: record.sourceWidth,
              sourceHeight: record.sourceHeight,
            ),
          )
          .toList(growable: false),
      updatedAt: record.updatedAt,
    );
  }

  PeopleCachedFace _faceFromJson(
    Object? value, {
    required int sourceWidth,
    required int sourceHeight,
  }) {
    if (value is! Map<String, dynamic> || value['anchor'] is! Map) {
      throw const FormatException('Cached People face entry is malformed.');
    }
    final anchor = _anchorFromJson(value['anchor'] as Map);
    final rawDescriptor = value['descriptor'];
    Float32List? descriptor;
    if (rawDescriptor is List) {
      final values = rawDescriptor
          .whereType<num>()
          .map((item) => item.toDouble())
          .toList();
      if (values.length == 128) {
        descriptor = Float32List.fromList(values);
      }
    }
    return PeopleCachedFace(
      anchor: anchor,
      descriptor: descriptor,
      sourceWidth: sourceWidth,
      sourceHeight: sourceHeight,
    );
  }

  Map<String, Object?> _anchorToJson(FaceAnchor anchor) => <String, Object?>{
    'id': anchor.id,
    'profileId': anchor.profileId,
    'assetId': anchor.assetId,
    'mediaId': anchor.mediaId,
    'path': anchor.path,
    'revision': anchor.revision,
    'modelVersion': anchor.modelVersion,
    'left': anchor.left,
    'top': anchor.top,
    'width': anchor.width,
    'height': anchor.height,
    'createdAt': anchor.createdAt.toIso8601String(),
  };

  FaceAnchor _anchorFromJson(Map raw) => FaceAnchor(
    id: raw['id'] as String,
    profileId: raw['profileId'] as String,
    assetId: raw['assetId'] as String,
    mediaId: raw['mediaId'] as String,
    path: raw['path'] as String,
    revision: raw['revision'] as String,
    modelVersion: raw['modelVersion'] as String,
    left: (raw['left'] as num).toDouble(),
    top: (raw['top'] as num).toDouble(),
    width: (raw['width'] as num).toDouble(),
    height: (raw['height'] as num).toDouble(),
    createdAt: DateTime.parse(raw['createdAt'] as String),
  );

  String _recordKey({
    required String profileId,
    required String assetId,
    required String revision,
    required String modelVersion,
    required String recipe,
  }) => sha256
      .convert(
        utf8.encode(
          '$profileId\u0000$assetId\u0000$revision'
          '\u0000$modelVersion\u0000$recipe',
        ),
      )
      .toString();

  String _recordKeyForProjection(PeopleFaceAnalysisProjection projection) =>
      _recordKey(
        profileId: projection.profileId,
        assetId: projection.assetId,
        revision: projection.revision,
        modelVersion: projection.modelVersion,
        recipe: projection.recipe,
      );
}
