import 'subject_evidence.dart';

/// Indexed per-file Vision evidence used to count and page subject matches.
abstract interface class SubjectEvidenceIndex {
  /// Replaces all labels for one profile/asset/root-scope/recipe identity.
  ///
  /// Returns labels whose tallies may have changed, including labels removed
  /// by the replacement.
  Future<Set<String>> replaceAssetEvidence(SubjectAssetEvidence evidence);

  Future<Set<String>> removeAssetEvidence({
    required String profileId,
    required String assetId,
    required String recipe,
    required String rootScopeKey,
  });

  /// Counts distinct indexed files, optionally limited to selected paths.
  ///
  /// Filtered counts use the current profile-owned asset reference; they do not
  /// freshly inspect files on disk.
  Future<SubjectLabelTally> countLabel({
    required String profileId,
    required String recipe,
    required String rootScopeKey,
    required String visionLabel,
    double strongConfidence = 0.50,
    double possibleConfidence = 0.20,
    List<String> directoryPaths = const <String>[],
  });

  /// Pages matching evidence, optionally limiting it to selected paths.
  ///
  /// When filtering is active, [SubjectEvidencePage.nextAssetId] advances over
  /// raw indexed rows, including rows omitted by the filter.
  Future<SubjectEvidencePage> pageAssetsForLabel({
    required String profileId,
    required String recipe,
    required String rootScopeKey,
    required String visionLabel,
    required double minimumConfidence,
    String? afterAssetId,
    int limit = 256,
    List<String> directoryPaths = const <String>[],
  });

  /// Resolves one asset's indexed evidence without scanning a label page.
  Future<SubjectAssetEvidence?> getAssetForLabel({
    required String profileId,
    required String assetId,
    required String recipe,
    required String rootScopeKey,
    required String visionLabel,
  });

  Future<void> deleteProfileEvidence({required String profileId});
}
