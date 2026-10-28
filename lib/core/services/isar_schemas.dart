import 'package:isar/isar.dart';

import '../../features/collections/data/identity/collection_move_evidence_record.dart';
import '../../features/collections/data/analysis/collection_analysis_preferences_record.dart';
import '../../features/collections/data/analysis/collection_analysis_issue_record.dart';
import '../../features/collections/data/analysis/subject_evidence_record.dart';
import '../../features/collections/data/grouping/people_face_analysis_record.dart';
import '../../features/collections/data/grouping/people_group_review_decision_record.dart';
import '../../features/collections/data/isar/collection_records.dart';
import '../../features/duplicates/data/isar/dismissed_duplicate_group_collection.dart';
import '../../features/duplicates/data/isar/image_lookup_history_collection.dart';
import '../../features/duplicates/data/isar/perceptual_hash_collection.dart';
import '../../features/duplicates/data/isar/video_frame_hash_collection.dart';
import '../../features/duplicates/data/isar/video_maximum_frame_index_chunk_collection.dart';
import '../../features/duplicates/data/isar/video_maximum_frame_index_status_collection.dart';
import '../../features/favorites/data/isar/favorite_collection.dart';
import '../../features/media_library/data/isar/directory_collection.dart';
import '../../features/media_library/data/isar/directory_cover_collection.dart';
import '../../features/media_library/data/isar/media_collection.dart';
import '../../features/profiles/data/isar/profile_collection.dart';
import '../../features/tagging/data/isar/saved_filter_collection.dart';
import '../../features/tagging/data/isar/tag_collection.dart';

/// Aggregated list of Isar collection schemas used by the application.
///
/// Appending a new collection needs no migration — Isar creates the empty
/// collection on next open. Only re-keying or reshaping an existing collection
/// does (see [runIsarMigrations]).
const List<CollectionSchema<dynamic>> isarCollectionSchemas =
    <CollectionSchema<dynamic>>[
      DirectoryCollectionSchema,
      DirectoryCoverCollectionSchema,
      MediaCollectionSchema,
      TagCollectionSchema,
      FavoriteCollectionSchema,
      SavedFilterCollectionSchema,
      ProfileCollectionSchema,
      PerceptualHashCollectionSchema,
      VideoFrameHashCollectionSchema,
      VideoMaximumFrameIndexStatusCollectionSchema,
      VideoMaximumFrameIndexChunkCollectionSchema,
      DismissedDuplicateGroupCollectionSchema,
      ImageLookupHistoryCollectionSchema,
      CollectionRecordSchema,
      SubjectCandidateBootstrapRecordSchema,
      CollectionAssetRecordSchema,
      CollectionContributionRecordSchema,
      CollectionMemberRecordSchema,
      FaceAnchorRecordSchema,
      FaceAssignmentRecordSchema,
      CollectionDecisionRecordSchema,
      CollectionProjectionRecordSchema,
      CollectionAnalysisJobRecordSchema,
      CollectionTransferJournalRecordSchema,
      SubjectEvidenceRecordSchema,
      CollectionAnalysisIssueRecordSchema,
      PeopleFaceAnalysisRecordSchema,
      PeopleGroupReviewDecisionRecordSchema,
      CollectionMoveEvidenceRecordSchema,
      CollectionAnalysisPreferencesRecordSchema,
    ];
