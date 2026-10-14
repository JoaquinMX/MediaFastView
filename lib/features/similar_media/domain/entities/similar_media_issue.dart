/// Why one candidate, or the complete operation, could not produce a result.
enum SimilarMediaIssueKind {
  nativeFailure,
  noConcept,
  enumerationFailure,
  cacheFailure,
  sourceUnavailable,
  cancelled,
}

/// A bounded diagnostic that can be rendered and persisted in history.
class SimilarMediaIssue {
  const SimilarMediaIssue({
    required this.kind,
    required this.message,
    this.mediaId,
    this.mediaPath,
    this.wasPreviouslySuppressed = false,
    this.isNew = true,
    this.retryable = true,
    this.createdAt,
    this.stage,
    this.nativeErrorDomain,
    this.nativeErrorCode,
    this.diagnosticDetails,
  });

  final SimilarMediaIssueKind kind;
  final String message;
  final String? mediaId;
  final String? mediaPath;
  final bool wasPreviouslySuppressed;
  final bool isNew;
  final bool retryable;
  final DateTime? createdAt;
  final String? stage;
  final String? nativeErrorDomain;
  final int? nativeErrorCode;
  final String? diagnosticDetails;

  bool get isOperationIssue => mediaId == null;
}
