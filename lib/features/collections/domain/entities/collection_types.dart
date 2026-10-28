/// Kinds of virtual collections supported by the library.
enum CollectionKind { manual, subject, person }

/// Availability of an indexed asset referenced by a collection.
enum CollectionAssetAvailability { available, missing, accessDenied }

/// Independent sources that can contribute an asset to a collection.
enum CollectionContributionSource { explicit, subject, face }

/// Durable decisions made while reviewing people or subject suggestions.
enum CollectionDecisionKind {
  personConfirmed,
  faceRejected,
  photoRemoved,
  differentPeople,
  subjectDismissed,
}

/// Types of cached, recomputable collection data.
enum CollectionProjectionKind {
  subjectClassification,
  subjectSuggestion,
  personSuggestion,
  faceGroupSummary,
  peopleIndexMetadata,
  collectionCandidate,
}

/// Background work that can be resumed by the collection analysis service.
enum CollectionAnalysisJobKind { subjects, people, reconciliation }

/// Lifecycle state of a collection analysis job.
enum CollectionAnalysisJobStatus { queued, running, paused, completed, failed }

/// Physical transfer lifecycle persisted before a file is moved.
enum CollectionTransferStatus { prepared, moved, settled, failed }

/// The filesystem object being moved by a transfer operation.
enum CollectionTransferKind { file, directory }
