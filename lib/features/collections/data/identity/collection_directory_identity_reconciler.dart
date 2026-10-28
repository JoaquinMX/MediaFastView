import 'package:isar/isar.dart';
import 'package:path/path.dart' as p;
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_data_source.dart';
import 'package:media_fast_view/shared/utils/directory_id_utils.dart';

/// Re-keys physical library roots in every profile without stripping metadata.
///
/// Runs only after a verified physical directory move, before references settle.
/// Each transaction and subsequent media-link migration retains bounded pages.
final class CollectionDirectoryIdentityReconciler {
  const CollectionDirectoryIdentityReconciler(
    this._database, {
    Future<void> Function(Map<String, String> replacements)?
    remapAnalysisScopes,
  }) : _remapAnalysisScopes = remapAnalysisScopes;

  final IsarDatabase _database;
  final Future<void> Function(Map<String, String>)? _remapAnalysisScopes;

  Future<void> reconcileTree(String oldPath, String newPath) async {
    final isar = await _database.open();
    final records = isar.collection<DirectoryCollection>();
    final oldRoot = p.normalize(oldPath);
    final prefix = '$oldRoot${p.separator}';
    final media = IsarMediaDataSource(_database, profileId: '');
    int? cursor;
    while (true) {
      final page = cursor == null
          ? await records
                .where()
                .anyId()
                .filter()
                .group(
                  (q) => q.pathEqualTo(oldRoot).or().pathStartsWith(prefix),
                )
                .limit(256)
                .findAll()
          : await records
                .where()
                .idGreaterThan(cursor)
                .filter()
                .group(
                  (q) => q.pathEqualTo(oldRoot).or().pathStartsWith(prefix),
                )
                .limit(256)
                .findAll();
      if (page.isEmpty) {
        break;
      }
      cursor = page.last.id;
      final replacements =
          <({DirectoryCollection oldRow, DirectoryCollection newRow})>[];
      for (final row in page) {
        final path = p.normalize(
          p.join(newPath, p.relative(row.path, from: oldRoot)),
        );
        final id = generateDirectoryId(path);
        final occupied = await records.get(computeDirectoryCollectionId(id));
        if (occupied != null && occupied.directoryId != row.directoryId) {
          throw StateError(
            'Destination library root requires reconciliation: $path',
          );
        }
        replacements.add((
          oldRow: row,
          newRow: row
              .toModel()
              .copyWith(id: id, path: path, name: p.basename(path))
              .toCollection(),
        ));
      }
      await isar.writeTxn(() async {
        await records.deleteAll(
          page.map((row) => row.id).toList(growable: false),
        );
        await records.putAll(
          replacements.map((entry) => entry.newRow).toList(growable: false),
        );
      });
      await _remapAnalysisScopes?.call(<String, String>{
        for (final replacement in replacements)
          replacement.oldRow.directoryId: replacement.newRow.directoryId,
      });
      for (final replacement in replacements) {
        await media.migrateDirectoryId(
          replacement.oldRow.directoryId,
          replacement.newRow.directoryId,
        );
      }
      if (page.length < 256) {
        break;
      }
    }
    // A crash after the directory transaction but before a media-link batch
    // must be replayable. The old/new paths deterministically recover each
    // moved root's previous identity without materializing its media rows.
    cursor = null;
    final newRoot = p.normalize(newPath);
    final newPrefix = '$newRoot${p.separator}';
    while (true) {
      final page = cursor == null
          ? await records
                .where()
                .anyId()
                .filter()
                .group(
                  (q) => q.pathEqualTo(newRoot).or().pathStartsWith(newPrefix),
                )
                .limit(256)
                .findAll()
          : await records
                .where()
                .idGreaterThan(cursor)
                .filter()
                .group(
                  (q) => q.pathEqualTo(newRoot).or().pathStartsWith(newPrefix),
                )
                .limit(256)
                .findAll();
      if (page.isEmpty) {
        return;
      }
      cursor = page.last.id;
      await _remapAnalysisScopes?.call(<String, String>{
        for (final row in page)
          generateDirectoryId(
            p.normalize(p.join(oldRoot, p.relative(row.path, from: newRoot))),
          ): row.directoryId,
      });
      for (final row in page) {
        final sourcePath = p.normalize(
          p.join(oldRoot, p.relative(row.path, from: newRoot)),
        );
        await media.migrateDirectoryId(
          generateDirectoryId(sourcePath),
          row.directoryId,
        );
      }
      if (page.length < 256) {
        return;
      }
    }
  }
}
