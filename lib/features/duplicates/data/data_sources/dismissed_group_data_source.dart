import 'package:isar/isar.dart';

import '../../../../core/services/isar_database.dart';
import '../isar/dismissed_duplicate_group_collection.dart';

/// Reads and writes dismissed-group signatures. An interface so the repository
/// can be unit-tested against an in-memory fake instead of Isar.
///
/// This interface is stable: scoped consumers use the optional
/// [DismissedGroupLookupDataSource] capability instead.
abstract interface class DismissedGroupDataSource {
  Future<Set<String>> getSignatures();

  Future<void> add(String signature);
}

/// Optional scoped dismissal lookup: resolves only the requested signatures.
///
/// Backends implement bounded primary-key lookups plus a signature
/// verification per row instead of hydrating the whole dismissal table.
abstract interface class DismissedGroupLookupDataSource {
  Future<Set<String>> getMatchingSignatures(Iterable<String> signatures);
}

/// Isar-backed [DismissedGroupDataSource].
class IsarDismissedGroupDataSource
    implements DismissedGroupDataSource, DismissedGroupLookupDataSource {
  IsarDismissedGroupDataSource(this._database);

  final IsarDatabase _database;

  Isar get _isar => _database.instance;

  IsarCollection<DismissedDuplicateGroupCollection> get _collection =>
      _isar.collection<DismissedDuplicateGroupCollection>();

  Future<void> _ensureReady() async {
    if (!_database.isOpen) {
      await _database.open();
    }
  }

  @override
  Future<Set<String>> getSignatures() async {
    await _ensureReady();
    final rows = await _collection.where().findAll();
    return rows.map((row) => row.signature).toSet();
  }

  @override
  Future<void> add(String signature) async {
    await _ensureReady();
    await _isar.writeTxn(() async {
      await _collection.put(
        DismissedDuplicateGroupCollection(
          signature: signature,
          dismissedAt: DateTime.now(),
        ),
      );
    });
  }

  @override
  Future<Set<String>> getMatchingSignatures(
    Iterable<String> signatures,
  ) async {
    final requested = signatures.toSet().toList(growable: false);
    if (requested.isEmpty) {
      return <String>{};
    }
    await _ensureReady();
    // Bounded primary-key lookups: one `get` per requested signature, no
    // table scan. Each row is verified against its requested signature so an
    // id-key collision can never surface a dismissal for another group.
    const batchSize = 1000;
    final matched = <String>{};
    for (var start = 0; start < requested.length; start += batchSize) {
      final end = (start + batchSize).clamp(0, requested.length);
      final batch = requested.sublist(start, end);
      final rows = await _collection.getAll(
        batch.map(dismissedDuplicateGroupId).toList(growable: false),
      );
      for (var i = 0; i < batch.length; i++) {
        final row = rows[i];
        if (row != null && row.signature == batch[i]) {
          matched.add(batch[i]);
        }
      }
    }
    return matched;
  }
}
