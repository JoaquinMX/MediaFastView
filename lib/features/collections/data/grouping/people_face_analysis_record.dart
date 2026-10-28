import 'package:isar/isar.dart';

import 'package:media_fast_view/core/services/isar_id.dart';

part 'people_face_analysis_record.g.dart';

/// Isar cache row containing one photo's complete People result.
@collection
class PeopleFaceAnalysisRecord {
  PeopleFaceAnalysisRecord({
    required this.recordKey,
    required this.profileId,
    required this.assetId,
    required this.mediaId,
    required this.path,
    required this.directoryId,
    required this.revision,
    required this.modelVersion,
    required this.recipe,
    required this.sourceWidth,
    required this.sourceHeight,
    required this.facesJson,
    required this.updatedAt,
  });

  Id get id => isarIdFromKey('people-face-cache:$recordKey');
  set id(Id value) {}

  @Index(unique: true, replace: true)
  String recordKey;

  @Index(
    composite: <CompositeIndex>[
      CompositeIndex('directoryId'),
      CompositeIndex('assetId'),
    ],
  )
  String profileId;

  String assetId;

  String mediaId;
  String path;
  String directoryId;
  String revision;
  String modelVersion;
  String recipe;
  int sourceWidth;
  int sourceHeight;
  String facesJson;
  DateTime updatedAt;
}
