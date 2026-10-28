import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/features/collections/data/isar/collection_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';

/// Emits a profile-scoped generation for new classification/review projections.
final subjectSuggestionGenerationProvider = StreamProvider.autoDispose
    .family<int, String>((ref, profileId) async* {
      final database = ref.watch(isarDatabaseProvider);
      final isar = await database.open();
      var generation = 0;
      final changes = isar
          .collection<CollectionProjectionRecord>()
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .kindEqualTo(CollectionProjectionKind.subjectSuggestion)
          .watchLazy(fireImmediately: true);
      await for (final _ in changes) {
        yield generation++;
      }
    });
