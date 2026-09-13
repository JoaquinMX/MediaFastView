import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar/isar.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../features/duplicates/data/isar/image_lookup_history_collection.dart';
import '../../features/duplicates/data/services/image_lookup_asset_store.dart';
import '../../features/duplicates/data/services/image_lookup_link_importer.dart';
import '../../features/duplicates/data/services/image_lookup_session_serializer.dart';
import 'repository_providers.dart';

/// The downloader has no mutable batch state; each draft supplies its own
/// cancellation and byte budget.
final imageLookupLinkImporterProvider = Provider<ImageLookupLinkImporter>((
  ref,
) {
  return HttpImageLookupLinkImporter(
    assetStore: ref.watch(imageLookupAssetStoreProvider.future),
  );
});

/// Opens managed query assets only after restoring every profile's history
/// references, so startup cleanup cannot remove saved offline image copies.
final imageLookupAssetStoreProvider = FutureProvider<ImageLookupAssetStore>((
  ref,
) async {
  final database = ref.watch(isarDatabaseProvider);
  await database.open();
  final rows = await database.instance
      .collection<ImageLookupHistoryCollection>()
      .where()
      .findAll();
  final references = <String, Set<String>>{};
  const serializer = ImageLookupSessionSerializer();
  for (final row in rows) {
    try {
      final session = serializer.decode(row.payloadJson);
      final ids = references.putIfAbsent(row.profileId, () => <String>{});
      for (final result in session.results) {
        final assetId = result.source.cachedAssetId;
        if (assetId != null) {
          ids.add(assetId);
        }
      }
    } catch (_) {
      // History loading also skips malformed rows. Their assets are orphaned.
    }
  }
  final supportDirectory = await getApplicationSupportDirectory();
  final store = FileImageLookupAssetStore(
    Directory(p.join(supportDirectory.path, 'image_lookup_assets')),
  );
  await store.initialize(historyReferences: references);
  return store;
});
