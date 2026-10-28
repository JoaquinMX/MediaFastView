import 'dart:convert';

import 'package:isar/isar.dart';

import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/collections/data/analysis/collection_analysis_preferences_record.dart';
import 'package:media_fast_view/features/collections/data/isar/collection_records.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_scope_remapper.dart';

/// Atomically remaps every profile's saved roots and every resumable job.
final class IsarCollectionAnalysisScopeRemapper
    implements CollectionAnalysisScopeRemapper {
  IsarCollectionAnalysisScopeRemapper({required IsarDatabase database})
    : _database = database;

  static const int _pageSize = 128;

  final IsarDatabase _database;

  @override
  Future<void> remapDirectoryScopeIds(Map<String, String> oldToNewMap) async {
    final remaps = <String, String>{
      for (final entry in oldToNewMap.entries)
        if (entry.key.isNotEmpty && entry.value.isNotEmpty)
          entry.key: entry.value,
    }..removeWhere((oldId, newId) => oldId == newId);
    if (remaps.isEmpty) {
      return;
    }
    if (!_database.isOpen) {
      await _database.open();
    }
    final isar = _database.instance;
    final preferences = isar.collection<CollectionAnalysisPreferencesRecord>();
    final jobs = isar.collection<CollectionAnalysisJobRecord>();
    await isar.writeTxn(() async {
      await _remapPreferences(preferences, remaps);
      await _remapJobs(jobs, remaps);
    });
  }

  Future<void> _remapPreferences(
    IsarCollection<CollectionAnalysisPreferencesRecord> records,
    Map<String, String> remaps,
  ) async {
    Id? cursor;
    while (true) {
      final page = cursor == null
          ? await records.where().anyId().limit(_pageSize).findAll()
          : await records
                .where()
                .idGreaterThan(cursor)
                .limit(_pageSize)
                .findAll();
      if (page.isEmpty) {
        return;
      }
      for (final record in page) {
        final roots = _decodeRoots(record.rootDirectoryIdsJson);
        final mapped = _mapRoots(roots, remaps);
        if (!_sameValues(roots, mapped)) {
          record.rootDirectoryIdsJson = _encodeRoots(mapped);
          record.updatedAt = DateTime.now();
          await records.put(record);
        }
      }
      cursor = page.last.id;
      if (page.length < _pageSize) {
        return;
      }
    }
  }

  Future<void> _remapJobs(
    IsarCollection<CollectionAnalysisJobRecord> records,
    Map<String, String> remaps,
  ) async {
    Id? cursor;
    while (true) {
      final page = cursor == null
          ? await records.where().anyId().limit(_pageSize).findAll()
          : await records
                .where()
                .idGreaterThan(cursor)
                .limit(_pageSize)
                .findAll();
      if (page.isEmpty) {
        return;
      }
      for (final record in page) {
        final roots = record.rootDirectoryIds;
        final mapped = _mapRoots(roots, remaps);
        if (!_sameValues(roots, mapped)) {
          record.rootDirectoryIds = mapped;
          record.updatedAt = DateTime.now();
          await records.put(record);
        }
      }
      cursor = page.last.id;
      if (page.length < _pageSize) {
        return;
      }
    }
  }

  List<String> _decodeRoots(String encoded) {
    final decoded = jsonDecode(encoded);
    if (decoded is! List || decoded.any((value) => value is! String)) {
      throw const FormatException('Stored analysis roots are malformed.');
    }
    return decoded.cast<String>();
  }

  String _encodeRoots(List<String> roots) => jsonEncode(roots);

  List<String> _mapRoots(List<String> roots, Map<String, String> remaps) =>
      (roots.map((root) => remaps[root] ?? root).toSet().toList()..sort());

  bool _sameValues(List<String> first, List<String> second) {
    if (first.length != second.length) {
      return false;
    }
    for (var index = 0; index < first.length; index++) {
      if (first[index] != second[index]) {
        return false;
      }
    }
    return true;
  }
}
