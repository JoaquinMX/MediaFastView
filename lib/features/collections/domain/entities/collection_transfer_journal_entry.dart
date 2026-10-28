import 'collection_types.dart';

/// A durable record written before a physical media transfer begins.
class CollectionTransferJournalEntry {
  const CollectionTransferJournalEntry({
    required this.id,
    required this.initiatingProfileId,
    required this.profileIds,
    required this.sourcePath,
    required this.destinationPath,
    required this.transferKind,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.sourceMediaId,
    this.destinationMediaId,
    this.sourceRevision,
    this.destinationRevision,
    this.sourceMetadata,
    this.destinationMetadata,
    this.sourceBookmarkData,
    this.destinationBookmarkData,
    this.affectedAssetIds = const <String>[],
    this.attemptCount = 0,
    this.lastError,
  });

  final String id;
  final String initiatingProfileId;
  final List<String> profileIds;
  final String? sourceMediaId;
  final String? destinationMediaId;
  final String sourcePath;
  final String destinationPath;
  final CollectionTransferKind transferKind;
  final String? sourceRevision;
  final String? destinationRevision;
  final String? sourceMetadata;
  final String? destinationMetadata;
  final String? sourceBookmarkData;
  final String? destinationBookmarkData;
  final List<String> affectedAssetIds;
  final CollectionTransferStatus status;
  final int attemptCount;
  final String? lastError;
  final DateTime createdAt;
  final DateTime updatedAt;
}
