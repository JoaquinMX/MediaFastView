import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/features/collections/data/isar/collection_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';

typedef NamedPersonGenerationQuery = ({String profileId, String collectionId});

/// Emits lightweight invalidations for one target person's new proposals.
final namedPersonSuggestionGenerationProvider = StreamProvider.autoDispose
    .family<int, NamedPersonGenerationQuery>((ref, query) async* {
      final database = ref.watch(isarDatabaseProvider);
      final isar = await database.open();
      var generation = 0;
      final changes = isar
          .collection<CollectionProjectionRecord>()
          .filter()
          .profileIdEqualTo(query.profileId)
          .and()
          .collectionIdEqualTo(query.collectionId)
          .and()
          .kindEqualTo(CollectionProjectionKind.personSuggestion)
          .watchLazy(fireImmediately: true);
      await for (final _ in changes) {
        yield generation++;
      }
    });
