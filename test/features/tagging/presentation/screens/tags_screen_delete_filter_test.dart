import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/favorites/domain/use_cases/favorite_media_use_case.dart';
import 'package:media_fast_view/features/favorites/presentation/view_models/favorites_view_model.dart';
import 'package:media_fast_view/features/media_library/domain/use_cases/get_media_use_case.dart';
import 'package:media_fast_view/features/profiles/domain/entities/profile_entity.dart';
import 'package:media_fast_view/features/tagging/domain/entities/saved_filter_entity.dart';
import 'package:media_fast_view/features/tagging/domain/enums/tag_filter_mode.dart';
import 'package:media_fast_view/features/tagging/domain/enums/tag_media_type_filter.dart';
import 'package:media_fast_view/features/tagging/domain/repositories/saved_filter_repository.dart';
import 'package:media_fast_view/features/tagging/domain/use_cases/assign_tag_use_case.dart';
import 'package:media_fast_view/features/tagging/domain/use_cases/delete_saved_filter_use_case.dart';
import 'package:media_fast_view/features/tagging/domain/use_cases/filter_by_tags_use_case.dart';
import 'package:media_fast_view/features/tagging/domain/use_cases/get_tags_use_case.dart';
import 'package:media_fast_view/features/tagging/presentation/screens/tags_screen.dart';
import 'package:media_fast_view/features/tagging/presentation/view_models/tags_view_model.dart';
import 'package:media_fast_view/features/tagging/presentation/widgets/saved_filter_chip_strip.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/profile_providers.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';
import 'package:mockito/mockito.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../view_models/tags_view_model_test.mocks.dart';

/// A [TagsViewModel] whose loaders never reach Isar; the saved-filter delete
/// path under test does not go through them.
class _StubTagsViewModel extends TagsViewModel {
  _StubTagsViewModel(
    super.getTags,
    super.filterByTags,
    super.favorites,
    super.mediaDataSource,
    super.directories,
    super.assignTag,
  );

  @override
  Future<void> loadTags() async {}

  @override
  Future<void> refreshTags() async {}
}

class _StubFavoritesViewModel extends FavoritesViewModel {
  _StubFavoritesViewModel(super.repository, super.favoriteMedia);

  @override
  Future<void> loadFavorites() async {}
}

/// Every delete attempt fails, like a persistence layer that is down.
class _ThrowingSavedFilterRepository implements SavedFilterRepository {
  _ThrowingSavedFilterRepository(this.filters);

  final List<SavedFilterEntity> filters;

  int getFiltersCalls = 0;

  @override
  Future<void> deleteFilter(String id) async {
    throw Exception('disk gone');
  }

  @override
  Future<List<SavedFilterEntity>> getFilters() async {
    getFiltersCalls++;
    return filters;
  }

  @override
  Future<SavedFilterEntity?> getFilterById(String id) async => null;

  @override
  Future<void> saveFilter(SavedFilterEntity filter) async {}

  @override
  Future<void> removeTagId(String tagId) async {}

  @override
  Future<void> rewriteTagId({
    required String sourceTagId,
    required String targetTagId,
  }) async {}
}

void main() {
  group('TagsScreen delete-saved-filter failure', () {
    final doomed = SavedFilterEntity(
      id: 'doomed',
      name: 'Doomed',
      definition: const SavedFilterDefinition(
        requiredTagIds: {'tag-1'},
      ),
      createdAt: DateTime(2024, 1, 1),
      updatedAt: DateTime(2024, 1, 1),
    );

    TagsLoaded emptyLoaded() => const TagsLoaded(
      sections: [],
      selectedTagIds: {},
      optionalTagIds: {},
      excludedTagIds: {},
      filterMode: TagFilterMode.any,
      mediaTypeFilter: TagMediaTypeFilter.all,
      selectionMode: TagSelectionMode.required,
      libraryDirectories: [],
      selectedDirectoryPaths: {},
      mediaById: {},
    );

    Future<void> pumpDeleteFailure(
      WidgetTester tester,
      ProviderContainer container,
    ) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: TagsScreen()),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets(
      'a failing delete shows a SnackBar and keeps the filter applied',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});

        final tagRepository = MockTagRepository();
        final directoryRepository = MockDirectoryRepository();
        final mediaRepository = MockMediaRepository();
        final favoritesRepository = MockFavoritesRepository();
        final mediaDataSource = MockIsarMediaDataSource();
        final throwingRepository = _ThrowingSavedFilterRepository([doomed]);
        when(tagRepository.getTags()).thenAnswer((_) async => const []);
        when(
          favoritesRepository.getFavoriteMediaIds(),
        ).thenAnswer((_) async => const <String>[]);

        final viewModel = _StubTagsViewModel(
          GetTagsUseCase(tagRepository),
          FilterByTagsUseCase(
            directoryRepository: directoryRepository,
            mediaRepository: mediaRepository,
          ),
          favoritesRepository,
          mediaDataSource,
          directoryRepository,
          AssignTagUseCase(
            directoryRepository: directoryRepository,
            mediaRepository: mediaRepository,
          ),
        );
        viewModel.state = emptyLoaded();
        viewModel.setAppliedFilter(doomed.id);

        final container = ProviderContainer(
          overrides: [
            activeProfileIdProvider.overrideWith(
              () => ActiveProfileIdNotifier('profile-1'),
            ),
            profilesProvider.overrideWith(
              (ref) async => <ProfileEntity>[
                ProfileEntity(
                  id: 'profile-1',
                  name: 'Default',
                  sortOrder: 0,
                  createdAt: DateTime(2024, 1, 1),
                ),
              ],
            ),
            tagsViewModelProvider.overrideWith((ref) => viewModel),
            favoritesViewModelProvider.overrideWith(
              (ref) => _StubFavoritesViewModel(
                MockFavoritesRepository(),
                FavoriteMediaUseCase(
                  MockMediaRepository(),
                  GetMediaUseCase(MockMediaRepository()),
                ),
              ),
            ),
            savedFiltersProvider.overrideWith(
              (ref) => throwingRepository.getFilters(),
            ),
            deleteSavedFilterUseCaseProvider.overrideWithValue(
              DeleteSavedFilterUseCase(throwingRepository),
            ),
          ],
        );
        addTearDown(container.dispose);

        await pumpDeleteFailure(tester, container);
        // The provider served the strip, so the observation below is live:
        // a refresh on the failure path would add another read.
        expect(throwingRepository.getFiltersCalls, greaterThanOrEqualTo(1));
        final readsBeforeDelete = throwingRepository.getFiltersCalls;
        expect(
          find.byKey(const ValueKey<String>('saved_filter_doomed')),
          findsOneWidget,
        );

        // The real chip-strip callback the screen wired up: context menu —
        // delete. Only the menu itself (a framework showMenu call) is skipped.
        tester.widget<SavedFilterChipStrip>(
          find.byType(SavedFilterChipStrip),
        ).onAction(doomed, SavedFilterAction.delete);
        await tester.pump();
        expect(find.text('Delete filter'), findsOneWidget);

        await tester.tap(find.widgetWithText(TextButton, 'Delete'));
        await tester.pump();

        // The failure path: a red SnackBar names the error ...
        expect(
          find.textContaining('Failed to delete filter'),
          findsOneWidget,
        );

        // ... and nothing else happened: the chip is still there, the failed
        // delete triggered zero refresh reads (the success path invalidates
        // savedFiltersProvider; this path must not), and the filter is still
        // the applied one.
        expect(
          find.byKey(const ValueKey<String>('saved_filter_doomed')),
          findsOneWidget,
        );
        expect(
          throwingRepository.getFiltersCalls,
          equals(readsBeforeDelete),
          reason: 'a failed delete must not refresh the saved-filter list',
        );
        expect(
          (container.read(tagsViewModelProvider) as TagsLoaded).appliedFilterId,
          doomed.id,
        );

        // Let the SnackBar's dismiss timer fire so teardown stays clean.
        await tester.pump(const Duration(seconds: 5));
      },
    );
  });
}
