import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:isar/isar.dart';

import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_group_review_decision_repository.dart';
import 'people_group_review_decision_record.dart';

/// Isar-backed pair corrections that survive recomputable-data cleanup.
final class IsarPeopleGroupReviewDecisionRepository
    implements PeopleGroupReviewDecisionRepository {
  IsarPeopleGroupReviewDecisionRepository({required IsarDatabase database})
    : _database = database;

  final IsarDatabase _database;

  Future<IsarCollection<PeopleGroupReviewDecisionRecord>> _records() async {
    if (!_database.isOpen) {
      await _database.open();
    }
    return _database.instance.collection<PeopleGroupReviewDecisionRecord>();
  }

  @override
  Future<Set<String>> getDismissedPairKeys({required String profileId}) async {
    final records = await _records();
    final rows = await records.filter().profileIdEqualTo(profileId).findAll();
    return rows
        .map((row) => _pairKey(row.firstAnchorId, row.secondAnchorId))
        .toSet();
  }

  @override
  Future<void> dismissPairs({
    required String profileId,
    required String suggestionId,
    required Iterable<(String, String)> pairs,
  }) async {
    final unique = pairs.map(_normalizePair).toSet();
    if (unique.isEmpty) {
      return;
    }
    final records = await _records();
    await _database.instance.writeTxn(() async {
      await records.putAll(<PeopleGroupReviewDecisionRecord>[
        for (final pair in unique)
          PeopleGroupReviewDecisionRecord(
            decisionKey: _decisionKey(
              profileId,
              suggestionId,
              pair.$1,
              pair.$2,
            ),
            profileId: profileId,
            suggestionId: suggestionId,
            firstAnchorId: pair.$1,
            secondAnchorId: pair.$2,
            dismissedAt: DateTime.now(),
          ),
      ]);
    });
  }

  @override
  Future<void> restoreSuggestion({
    required String profileId,
    required String suggestionId,
  }) async {
    final records = await _records();
    final rows = await records
        .filter()
        .profileIdEqualTo(profileId)
        .suggestionIdEqualTo(suggestionId)
        .findAll();
    final toDelete = rows.map((row) => row.id).toList(growable: false);
    if (toDelete.isNotEmpty) {
      await _database.instance.writeTxn(() async {
        await records.deleteAll(toDelete);
      });
    }
  }

  @override
  Future<void> deleteProfile({required String profileId}) async {
    final records = await _records();
    await _database.instance.writeTxn(() async {
      await records.filter().profileIdEqualTo(profileId).deleteAll();
    });
  }

  (String, String) _normalizePair((String, String) pair) =>
      pair.$1.compareTo(pair.$2) <= 0 ? pair : (pair.$2, pair.$1);

  String _pairKey(String first, String second) {
    final pair = _normalizePair((first, second));
    return sha256.convert(utf8.encode('${pair.$1}\u0000${pair.$2}')).toString();
  }

  String _decisionKey(
    String profileId,
    String suggestionId,
    String first,
    String second,
  ) {
    final pair = _normalizePair((first, second));
    return sha256
        .convert(
          utf8.encode(
            '$profileId\u0000$suggestionId\u0000${pair.$1}\u0000${pair.$2}',
          ),
        )
        .toString();
  }
}
