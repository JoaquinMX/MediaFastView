import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:isar/isar.dart';

import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_id.dart';
import 'package:media_fast_view/features/collections/data/isar/collection_records.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_directory_filter.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence_index.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'subject_evidence_record.dart';

/// Isar-backed per-label index; queries touch one label/scope, not the library.
final class IsarSubjectEvidenceIndex implements SubjectEvidenceIndex {
  IsarSubjectEvidenceIndex({required IsarDatabase database})
    : _database = database;

  static const double _strongConfidence = 0.50;
  static const double _possibleConfidence = 0.20;
  final IsarDatabase _database;

  Future<IsarCollection<SubjectEvidenceRecord>> _records() async {
    final isar = _database.isOpen ? _database.instance : await _database.open();
    return isar.collection<SubjectEvidenceRecord>();
  }

  @override
  Future<Set<String>> replaceAssetEvidence(
    SubjectAssetEvidence evidence,
  ) async {
    final records = await _records();
    final uniqueLabels = <String, SubjectLabelEvidence>{};
    for (final label in evidence.labels) {
      if (label.visionLabel.isEmpty ||
          !label.confidence.isFinite ||
          label.confidence < 0 ||
          label.confidence > 1 ||
          (label.bestVideoTimestampMs != null &&
              label.bestVideoTimestampMs! < 0)) {
        continue;
      }
      final previous = uniqueLabels[label.visionLabel];
      if (previous == null || label.confidence > previous.confidence) {
        uniqueLabels[label.visionLabel] = label;
      }
    }

    final existing = await records
        .where()
        .assetEvidenceKeyEqualTo(_assetEvidenceKey(evidence))
        .findAll();
    final changedLabels = <String>{
      ...existing.map((row) => row.visionLabel),
      ...uniqueLabels.keys,
    };
    final replacement = <SubjectEvidenceRecord>[
      for (final label in uniqueLabels.values)
        SubjectEvidenceRecord(
          evidenceId: _evidenceId(evidence, label.visionLabel),
          profileId: evidence.profileId,
          assetId: evidence.assetId,
          assetEvidenceKey: _assetEvidenceKey(evidence),
          scopeLabelKey: _scopeLabelKey(
            profileId: evidence.profileId,
            recipe: evidence.recipe,
            rootScopeKey: evidence.rootScopeKey,
            visionLabel: label.visionLabel,
          ),
          mediaId: evidence.mediaId,
          revision: evidence.revision,
          recipe: evidence.recipe,
          rootScopeKey: evidence.rootScopeKey,
          visionLabel: label.visionLabel,
          confidence: label.confidence,
          isStrong: label.confidence >= _strongConfidence,
          isPossible: label.confidence >= _possibleConfidence,
          bestVideoTimestampMs: label.bestVideoTimestampMs,
          updatedAt: evidence.updatedAt,
        ),
    ];
    await _database.instance.writeTxn(() async {
      if (existing.isNotEmpty) {
        await records.deleteAll(existing.map((row) => row.id).toList());
      }
      if (replacement.isNotEmpty) {
        await records.putAll(replacement);
      }
    });
    return changedLabels;
  }

  @override
  Future<Set<String>> removeAssetEvidence({
    required String profileId,
    required String assetId,
    required String recipe,
    required String rootScopeKey,
  }) async {
    final records = await _records();
    final existing = await records
        .where()
        .assetEvidenceKeyEqualTo(
          _assetEvidenceKeyValues(
            profileId: profileId,
            assetId: assetId,
            recipe: recipe,
            rootScopeKey: rootScopeKey,
          ),
        )
        .findAll();
    if (existing.isEmpty) {
      return const <String>{};
    }
    await _database.instance.writeTxn(() async {
      await records.deleteAll(existing.map((row) => row.id).toList());
    });
    return existing.map((row) => row.visionLabel).toSet();
  }

  @override
  Future<SubjectLabelTally> countLabel({
    required String profileId,
    required String recipe,
    required String rootScopeKey,
    required String visionLabel,
    double strongConfidence = 0.50,
    double possibleConfidence = 0.20,
    List<String> directoryPaths = const <String>[],
  }) async {
    final records = await _records();
    final canonicalDirectories = canonicalSubjectDirectoryPaths(directoryPaths);
    final candidates = records.where().scopeLabelKeyEqualToAnyAssetId(
      _scopeLabelKey(
        profileId: profileId,
        recipe: recipe,
        rootScopeKey: rootScopeKey,
        visionLabel: visionLabel,
      ),
    );
    if (canonicalDirectories.isNotEmpty) {
      final scanConfidence = strongConfidence < possibleConfidence
          ? strongConfidence
          : possibleConfidence;
      return _countLabelInDirectories(
        records: records,
        candidates: candidates.filter().confidenceGreaterThan(
          scanConfidence,
          include: true,
        ),
        profileId: profileId,
        strongConfidence: strongConfidence,
        possibleConfidence: possibleConfidence,
        directoryPaths: canonicalDirectories,
      );
    }
    final strongFiles = await candidates
        .filter()
        .confidenceGreaterThan(strongConfidence, include: true)
        .count();
    final possibleFiles = await candidates
        .filter()
        .confidenceGreaterThan(possibleConfidence, include: true)
        .count();
    return SubjectLabelTally(
      strongFiles: strongFiles,
      possibleFiles: possibleFiles,
    );
  }

  @override
  Future<SubjectEvidencePage> pageAssetsForLabel({
    required String profileId,
    required String recipe,
    required String rootScopeKey,
    required String visionLabel,
    required double minimumConfidence,
    String? afterAssetId,
    int limit = 256,
    List<String> directoryPaths = const <String>[],
  }) async {
    if (limit < 1) {
      throw ArgumentError.value(limit, 'limit', 'Must be positive.');
    }
    final boundedLimit = limit.clamp(1, 256);
    final records = await _records();
    final query = records
        .where()
        .scopeLabelKeyEqualToAnyAssetId(
          _scopeLabelKey(
            profileId: profileId,
            recipe: recipe,
            rootScopeKey: rootScopeKey,
            visionLabel: visionLabel,
          ),
        )
        .filter()
        .confidenceGreaterThan(minimumConfidence, include: true);
    final after = afterAssetId;
    final found =
        await (after == null ? query : query.assetIdGreaterThan(after))
            .sortByAssetId()
            .limit(boundedLimit + 1)
            .findAll();
    final hasMore = found.length > boundedLimit;
    final rawPage = hasMore ? found.take(boundedLimit).toList() : found;
    final canonicalDirectories = canonicalSubjectDirectoryPaths(directoryPaths);
    final page = canonicalDirectories.isEmpty
        ? rawPage
        : await _filterCurrentProfileAssets(
            rawPage,
            profileId: profileId,
            directoryPaths: canonicalDirectories,
          );
    return SubjectEvidencePage(
      evidence: page.map(_toEvidence).toList(growable: false),
      // Advance by the last raw row so filtered or stale rows cannot trap a
      // caller on an empty page.
      nextAssetId: rawPage.isEmpty ? null : rawPage.last.assetId,
      hasMore: hasMore,
    );
  }

  @override
  Future<SubjectAssetEvidence?> getAssetForLabel({
    required String profileId,
    required String assetId,
    required String recipe,
    required String rootScopeKey,
    required String visionLabel,
  }) async {
    final records = await _records();
    final rows = await records
        .where()
        .assetEvidenceKeyEqualTo(
          _assetEvidenceKeyValues(
            profileId: profileId,
            assetId: assetId,
            recipe: recipe,
            rootScopeKey: rootScopeKey,
          ),
        )
        .filter()
        .visionLabelEqualTo(visionLabel)
        .findAll();
    if (rows.isEmpty) {
      return null;
    }
    return _toEvidence(rows.first);
  }

  @override
  Future<void> deleteProfileEvidence({required String profileId}) async {
    final records = await _records();
    await _database.instance.writeTxn(() async {
      await records.filter().profileIdEqualTo(profileId).deleteAll();
    });
  }

  Future<SubjectLabelTally> _countLabelInDirectories({
    required IsarCollection<SubjectEvidenceRecord> records,
    required QueryBuilder<
      SubjectEvidenceRecord,
      SubjectEvidenceRecord,
      QAfterFilterCondition
    >
    candidates,
    required String profileId,
    required double strongConfidence,
    required double possibleConfidence,
    required List<String> directoryPaths,
  }) async {
    var strongFiles = 0;
    var possibleFiles = 0;
    String? cursor;
    while (true) {
      final query = cursor == null
          ? candidates
          : candidates.assetIdGreaterThan(cursor);
      final batch = await query.sortByAssetId().limit(256).findAll();
      if (batch.isEmpty) {
        break;
      }
      final visible = await _filterCurrentProfileAssets(
        batch,
        profileId: profileId,
        directoryPaths: directoryPaths,
      );
      for (final evidence in visible) {
        if (evidence.confidence >= possibleConfidence) {
          possibleFiles++;
        }
        if (evidence.confidence >= strongConfidence) {
          strongFiles++;
        }
      }
      cursor = batch.last.assetId;
      if (batch.length < 256) {
        break;
      }
    }
    return SubjectLabelTally(
      strongFiles: strongFiles,
      possibleFiles: possibleFiles,
    );
  }

  Future<List<SubjectEvidenceRecord>> _filterCurrentProfileAssets(
    List<SubjectEvidenceRecord> evidence, {
    required String profileId,
    required List<String> directoryPaths,
  }) async {
    if (evidence.isEmpty) {
      return const <SubjectEvidenceRecord>[];
    }
    final assets = await _database.instance
        .collection<CollectionAssetRecord>()
        .getAll(<Id>[
          for (final item in evidence) _assetRecordId(item.assetId),
        ]);
    final assetByAssetId = <String, CollectionAssetRecord>{
      for (final asset in assets)
        if (asset != null) asset.assetId: asset,
    };
    return <SubjectEvidenceRecord>[
      for (final item in evidence)
        if (assetByAssetId[item.assetId] case final asset?)
          if (asset.profileId == profileId &&
              asset.availability == CollectionAssetAvailability.available &&
              asset.revision == item.revision &&
              isPathInCanonicalSubjectDirectoryFilter(
                asset.path,
                directoryPaths,
              ))
            item,
    ];
  }

  Id _assetRecordId(String assetId) =>
      isarIdFromKey('collection-asset:$assetId');

  String _evidenceId(SubjectAssetEvidence evidence, String label) => sha256
      .convert(
        utf8.encode(
          '${evidence.profileId}\u0000${evidence.assetId}'
          '\u0000${evidence.recipe}\u0000${evidence.rootScopeKey}'
          '\u0000$label',
        ),
      )
      .toString();

  String _assetEvidenceKey(SubjectAssetEvidence evidence) =>
      _assetEvidenceKeyValues(
        profileId: evidence.profileId,
        assetId: evidence.assetId,
        recipe: evidence.recipe,
        rootScopeKey: evidence.rootScopeKey,
      );

  String _assetEvidenceKeyValues({
    required String profileId,
    required String assetId,
    required String recipe,
    required String rootScopeKey,
  }) => sha256
      .convert(
        utf8.encode('$profileId\u0000$assetId\u0000$recipe\u0000$rootScopeKey'),
      )
      .toString();

  String _scopeLabelKey({
    required String profileId,
    required String recipe,
    required String rootScopeKey,
    required String visionLabel,
  }) => sha256
      .convert(
        utf8.encode(
          '$profileId\u0000$recipe\u0000$rootScopeKey\u0000$visionLabel',
        ),
      )
      .toString();

  SubjectAssetEvidence _toEvidence(SubjectEvidenceRecord record) =>
      SubjectAssetEvidence(
        profileId: record.profileId,
        assetId: record.assetId,
        mediaId: record.mediaId,
        revision: record.revision,
        recipe: record.recipe,
        rootScopeKey: record.rootScopeKey,
        labels: <SubjectLabelEvidence>[
          SubjectLabelEvidence(
            visionLabel: record.visionLabel,
            confidence: record.confidence,
            bestVideoTimestampMs: record.bestVideoTimestampMs,
          ),
        ],
        updatedAt: record.updatedAt,
      );
}
