import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/favorites/data/isar/isar_favorites_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_directory_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_data_source.dart';
import 'package:media_fast_view/features/profiles/data/active_profile_store.dart';
import 'package:media_fast_view/features/profiles/data/isar/isar_profile_data_source.dart';
import 'package:media_fast_view/features/profiles/data/isar/profile_collection.dart';
import 'package:media_fast_view/features/profiles/data/models/profile_model.dart';
import 'package:media_fast_view/features/profiles/data/repositories/profile_repository_impl.dart';
import 'package:media_fast_view/features/profiles/domain/entities/profile_entity.dart';
import 'package:media_fast_view/features/profiles/domain/profile_scoped_sources.dart';
import 'package:media_fast_view/features/profiles/domain/repositories/profile_repository.dart';
import 'package:media_fast_view/features/profiles/domain/use_cases/create_profile_use_case.dart';
import 'package:media_fast_view/features/profiles/domain/use_cases/delete_profile_use_case.dart';
import 'package:media_fast_view/features/profiles/domain/use_cases/get_profiles_use_case.dart';
import 'package:media_fast_view/features/profiles/domain/use_cases/rename_profile_use_case.dart';
import 'package:media_fast_view/core/error/app_error.dart';
import 'package:media_fast_view/core/services/logging_service.dart';
import 'package:media_fast_view/features/profiles/presentation/widgets/profile_management_dialog.dart';
import 'package:media_fast_view/features/tagging/data/isar/isar_saved_filter_data_source.dart';
import 'package:media_fast_view/features/tagging/data/isar/isar_tag_data_source.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/profile_providers.dart';

import '../../../../helpers/in_memory_isar_stores.dart';

/// In-memory [ActiveProfileStore] that also records the write order, so the
/// active-delete test can pin that the active switch lands before the list
/// refresh that follows it.
class _MemoryActiveProfileStore extends ActiveProfileStore {
  _MemoryActiveProfileStore(this.events);

  final List<String> events;
  String? stored;

  @override
  Future<String?> read() async => stored;

  @override
  Future<void> write(String profileId) async {
    events.add('activeWrite:$profileId');
    stored = profileId;
  }
}

/// The real get-profiles use case with its invocations recorded, so tests can
/// order provider refreshes against the active switch without spying on
/// outcomes. Delegates to the production use case; only the call is observed.
class _RecordingGetProfilesUseCase implements GetProfilesUseCase {
  _RecordingGetProfilesUseCase(this._delegate, this.events);

  final GetProfilesUseCase _delegate;
  final List<String> events;

  @override
  Future<List<ProfileEntity>> call() async {
    events.add('getProfiles');
    return _delegate();
  }
}

/// Delegates reads to the real repository but fails every write with a
/// [PersistenceError], so the dialog's persistence-failure path is observed
/// through the real use case without touching storage.
class _FailingSaveRepository implements ProfileRepository {
  _FailingSaveRepository(this._delegate);

  final ProfileRepository _delegate;

  @override
  Future<List<ProfileEntity>> getProfiles() => _delegate.getProfiles();

  @override
  Future<void> saveProfile(ProfileEntity profile) async {
    throw const PersistenceError('simulated storage failure');
  }

  @override
  Future<void> removeProfile(String id) => _delegate.removeProfile(id);
}

/// Captures log records written through [LoggingService], so tests can assert
/// that a failure path logs instead of staying silent in the console.
class _CapturingLogOutput implements LogOutput {
  final List<String> messages = <String>[];

  @override
  void write(LogLevel level, String message, Map<String, dynamic>? context) {
    messages.add('$level: $message');
  }
}

ProfileEntity _profile(String id, String name, [int sortOrder = 0]) {
  return ProfileEntity(
    id: id,
    name: name,
    sortOrder: sortOrder,
    createdAt: DateTime(2024, 1, 1),
  );
}

class _ManagementFixture {
  final database = FakeIsarDatabase();
  final profileStore = InMemoryProfileCollectionStore();
  final directoryStore = InMemoryDirectoryCollectionStore();
  final mediaStore = InMemoryMediaCollectionStore();
  final tagStore = InMemoryTagCollectionStore();
  final favoriteStore = InMemoryFavoriteCollectionStore();
  final filterStore = InMemorySavedFilterCollectionStore();
  final events = <String>[];
  late final _MemoryActiveProfileStore activeStore =
      _MemoryActiveProfileStore(events);
  late final ProfileRepository repository = ProfileRepositoryImpl(
    IsarProfileDataSource(database, storeBuilder: (_) => profileStore),
  );

  Future<void> seed(List<ProfileEntity> profiles) async {
    for (final profile in profiles) {
      await profileStore.put(
        ProfileModel(
          id: profile.id,
          name: profile.name,
          sortOrder: profile.sortOrder,
          createdAt: profile.createdAt,
        ).toCollection(),
      );
    }
  }

  ProfileScopedSources sourcesFor(String profileId) {
    return ProfileScopedSources(
      directories: IsarDirectoryDataSource(
        database,
        profileId: profileId,
        directoryStoreBuilder: (_) => directoryStore,
        tagStoreBuilder: (_) => tagStore,
      ),
      media: IsarMediaDataSource(
        database,
        profileId: profileId,
        mediaStoreBuilder: (_) => mediaStore,
        directoryStoreBuilder: (_) => directoryStore,
        tagStoreBuilder: (_) => tagStore,
      ),
      tags: IsarTagDataSource(
        database,
        profileId: profileId,
        tagStoreBuilder: (_) => tagStore,
        directoryStoreBuilder: (_) => directoryStore,
        mediaStoreBuilder: (_) => mediaStore,
      ),
      favorites: IsarFavoritesDataSource(
        database,
        profileId: profileId,
        favoriteStoreBuilder: (_) => favoriteStore,
        mediaStoreBuilder: (_) => mediaStore,
        directoryStoreBuilder: (_) => directoryStore,
      ),
      filters: IsarSavedFilterDataSource(
        database,
        profileId: profileId,
        storeBuilder: (_) => filterStore,
      ),
    );
  }

  ProviderContainer container({
    required String activeId,
    List<Override> extra = const <Override>[],
  }) {
    return ProviderContainer(
      overrides: <Override>[
        activeProfileStoreProvider.overrideWithValue(activeStore),
        activeProfileIdProvider.overrideWith(
          () => ActiveProfileIdNotifier(activeId),
        ),
        getProfilesUseCaseProvider.overrideWithValue(
          _RecordingGetProfilesUseCase(GetProfilesUseCase(repository), events),
        ),
        createProfileUseCaseProvider.overrideWithValue(
          CreateProfileUseCase(repository),
        ),
        renameProfileUseCaseProvider.overrideWithValue(
          RenameProfileUseCase(repository),
        ),
        deleteProfileUseCaseProvider.overrideWithValue(
          DeleteProfileUseCase(repository, sourcesFor),
        ),
        ...extra,
      ],
    );
  }

  Future<void> pumpDialog(
    WidgetTester tester,
    ProviderContainer container,
  ) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: ProfileManagementDialog()),
        ),
      ),
    );
  }

  Future<List<ProfileModel>> storedProfiles() async {
    final rows = await profileStore.getAll();
    return <ProfileModel>[for (final row in rows) row.toModel()];
  }
}

/// Mirrors one management-dialog row's subscriptions (own name string, own
/// active bit, list length for the delete guard) and counts builds, so row
/// rebuild isolation is observed through real provider notifications.
class _RowProbe extends ConsumerWidget {
  const _RowProbe(this.profileId);

  final String profileId;
  static int builds = 0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    builds += 1;
    final name = ref.watch(
      profilesProvider.select(
        (profiles) => profiles.whenData((list) {
          for (final profile in list) {
            if (profile.id == profileId) {
              return profile.name;
            }
          }
          return null;
        }),
      ),
    );
    final isActive = ref.watch(
      activeProfileIdProvider.select((activeId) => activeId == profileId),
    );
    final count = ref.watch(
      profilesProvider.select((profiles) => profiles.whenData((list) {
        return list.length;
      })),
    );
    return Text(
      'probe:${name.valueOrNull ?? 'none'}:$isActive:${count.valueOrNull ?? -1}',
    );
  }
}

/// Mirrors the dialog-level subscription (the full ordered list, for the row
/// set) and counts builds, proving an active switch alone never rebuilds the
/// dialog itself.
class _DialogProbe extends ConsumerWidget {
  const _DialogProbe();

  static int builds = 0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    builds += 1;
    final profiles = ref.watch(profilesProvider);
    return Text('dialog:${profiles.valueOrNull?.length ?? -1}');
  }
}

/// An [IconButton] with the given tooltip inside the row rendering [name].
Finder _iconButtonInRow(String name, String tooltip) {
  final tile = find.ancestor(
    of: find.text(name),
    matching: find.byType(ListTile),
  );
  return find.descendant(
    of: tile,
    matching: find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == tooltip,
    ),
  );
}

/// The delete [IconButton] of the row rendering [name].
Finder _deleteButtonFor(String name) => _iconButtonInRow(name, 'Delete');

/// The rename [IconButton] of the row rendering [name].
Finder _renameButtonFor(String name) => _iconButtonInRow(name, 'Rename');

void main() {
  group('ProfileManagementDialog', () {
    testWidgets('shows loading, then rows with names and the active check',
        (tester) async {
      final fixture = _ManagementFixture();
      await fixture.seed([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await fixture.pumpDialog(tester, container);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Beta'), findsOneWidget);

      final checkedTile = find.ancestor(
        of: find.byIcon(Icons.radio_button_checked),
        matching: find.byType(ListTile),
      );
      expect(
        find.descendant(of: checkedTile, matching: find.text('Alpha')),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
    });

    testWidgets('reports load errors instead of an empty dialog',
        (tester) async {
      final fixture = _ManagementFixture();
      final container = fixture.container(
        activeId: 'pa',
        extra: <Override>[
          profilesProvider.overrideWith(
            (ref) => Future<List<ProfileEntity>>.error(
              StateError('simulated load failure'),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await fixture.pumpDialog(tester, container);
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not load profiles'), findsOneWidget);
    });

    testWidgets('tapping a row switches the active profile', (tester) async {
      final fixture = _ManagementFixture();
      await fixture.seed([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await fixture.pumpDialog(tester, container);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Beta'));
      await tester.pumpAndSettle();

      expect(container.read(activeProfileIdProvider), 'pb');
      expect(fixture.activeStore.stored, 'pb');
      final checkedTile = find.ancestor(
        of: find.byIcon(Icons.radio_button_checked),
        matching: find.byType(ListTile),
      );
      expect(
        find.descendant(of: checkedTile, matching: find.text('Beta')),
        findsOneWidget,
      );
    });

    testWidgets(
        'row subscriptions isolate rebuilds: unrelated active switches '
        'skip this row and the dialog', (tester) async {
      final fixture = _ManagementFixture();
      await fixture.seed([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
        _profile('pc', 'Gamma'),
      ]);
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _RowProbe('pa'),
                  _DialogProbe(),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('probe:Alpha:true:3'), findsOneWidget);
      expect(find.text('dialog:3'), findsOneWidget);

      // Rename of another row through the real path: this row's own name,
      // active bit and count render unchanged afterwards. (The reload passes
      // through the loading fallback, which is preserved behavior; what the
      // selects guarantee is that no other-row change leaks into this row's
      // rendered values.)
      await container.read(renameProfileUseCaseProvider)('pb', 'Beta2');
      container.invalidate(profilesProvider);
      await tester.pumpAndSettle();
      expect(find.text('probe:Alpha:true:3'), findsOneWidget);

      // Move active away from this row first: pa -> pb legitimately flips
      // this row's own active bit, so it rebuilds here by design.
      await container.read(activeProfileIdProvider.notifier).switchTo('pb');
      await tester.pumpAndSettle();
      expect(find.text('probe:Alpha:false:3'), findsOneWidget);
      _RowProbe.builds = 0;
      _DialogProbe.builds = 0;

      // Active switches between two other rows change neither this row's
      // active bit nor the profile list, so neither the row nor the dialog
      // rebuilds at all. The per-row `id == activeId` boolean select (and
      // the absence of any active-state subscription at dialog level) is
      // what makes this zero.
      await container.read(activeProfileIdProvider.notifier).switchTo('pc');
      await tester.pumpAndSettle();
      await container.read(activeProfileIdProvider.notifier).switchTo('pb');
      await tester.pumpAndSettle();
      expect(_RowProbe.builds, 0);
      expect(_DialogProbe.builds, 0);
      expect(find.text('probe:Alpha:false:3'), findsOneWidget);

      // This row's own rename changes its selected string: it rebuilds and
      // renders the fresh name.
      await container.read(renameProfileUseCaseProvider)('pa', 'Alpha2');
      container.invalidate(profilesProvider);
      await tester.pumpAndSettle();
      expect(_RowProbe.builds, greaterThan(0));
      expect(find.text('probe:Alpha2:false:3'), findsOneWidget);
    });

    testWidgets('rename of one row leaves the other rows rendered as-is',
        (tester) async {
      final fixture = _ManagementFixture();
      await fixture.seed([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await fixture.pumpDialog(tester, container);
      await tester.pumpAndSettle();

      await container.read(renameProfileUseCaseProvider)('pb', 'Beta2');
      container.invalidate(profilesProvider);
      await tester.pumpAndSettle();

      expect(find.text('Beta2'), findsOneWidget);
      expect(find.text('Alpha'), findsOneWidget);
      final stored = await fixture.storedProfiles();
      expect(
        stored.firstWhere((profile) => profile.id == 'pb').name,
        'Beta2',
      );
    });

    testWidgets('create persists a new profile through the name prompt',
        (tester) async {
      final fixture = _ManagementFixture();
      await fixture.seed([_profile('pa', 'Alpha')]);
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await fixture.pumpDialog(tester, container);
      await tester.pumpAndSettle();

      await tester.tap(find.text('New profile'));
      await tester.pumpAndSettle();
      expect(find.text('New profile'), findsWidgets);

      await tester.enterText(find.byType(TextField), 'Gamma');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.text('Gamma'), findsOneWidget);
      final stored = await fixture.storedProfiles();
      expect(stored.map((profile) => profile.name), contains('Gamma'));
      expect(stored, hasLength(2));
    });

    testWidgets('rename persists under the same id through the name prompt',
        (tester) async {
      final fixture = _ManagementFixture();
      await fixture.seed([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await fixture.pumpDialog(tester, container);
      await tester.pumpAndSettle();

      await tester.tap(_renameButtonFor('Alpha'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Alpha2');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.text('Alpha2'), findsOneWidget);
      expect(find.text('Alpha'), findsNothing);
      final stored = await fixture.storedProfiles();
      expect(stored.map((profile) => profile.id), contains('pa'));
      expect(
        stored.firstWhere((profile) => profile.id == 'pa').name,
        'Alpha2',
      );
    });

    testWidgets('delete removes a non-active profile and reports the outcome',
        (tester) async {
      final fixture = _ManagementFixture();
      await fixture.seed([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await fixture.pumpDialog(tester, container);
      await tester.pumpAndSettle();

      await tester.tap(_deleteButtonFor('Beta'));
      await tester.pumpAndSettle();
      expect(find.text('Delete "Beta"?'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Beta'), findsNothing);
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.textContaining('Deleted "Beta"'), findsOneWidget);
      final stored = await fixture.storedProfiles();
      expect(stored.map((profile) => profile.id), <String>['pa']);
      expect(container.read(activeProfileIdProvider), 'pa');
    });

    testWidgets('the last profile cannot be deleted', (tester) async {
      final fixture = _ManagementFixture();
      await fixture.seed([_profile('pa', 'Alpha')]);
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await fixture.pumpDialog(tester, container);
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (widget) =>
                    widget is IconButton && widget.tooltip == 'Delete',
              ),
            )
            .onPressed,
        isNull,
      );

      // The use case refuses as well, so no path can drop the final row.
      await expectLater(
        container.read(deleteProfileUseCaseProvider)('pa'),
        throwsA(isA<Exception>()),
      );
      expect((await fixture.storedProfiles()), hasLength(1));
    });

    testWidgets(
        'deleting the active profile switches active before the list '
        'refresh', (tester) async {
      final fixture = _ManagementFixture();
      await fixture.seed([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await fixture.pumpDialog(tester, container);
      await tester.pumpAndSettle();
      fixture.events.clear();

      await tester.tap(_deleteButtonFor('Alpha'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      // The remaining profile is active and listed; the deleted one is gone.
      expect(container.read(activeProfileIdProvider), 'pb');
      expect(fixture.activeStore.stored, 'pb');
      expect(find.text('Beta'), findsOneWidget);
      expect(find.text('Alpha'), findsNothing);

      // Ordering through the real dialog path: the active write lands before
      // the refresh fetch that follows the delete.
      expect(fixture.events, contains('activeWrite:pb'));
      expect(
        fixture.events.indexOf('activeWrite:pb'),
        lessThan(fixture.events.lastIndexOf('getProfiles')),
      );
    });

    testWidgets('a persistence failure surfaces a retry snackbar, not silence',
        (tester) async {
      final fixture = _ManagementFixture();
      await fixture.seed([_profile('pa', 'Alpha')]);
      final container = fixture.container(
        activeId: 'pa',
        extra: <Override>[
          createProfileUseCaseProvider.overrideWithValue(
            CreateProfileUseCase(_FailingSaveRepository(fixture.repository)),
          ),
        ],
      );
      addTearDown(container.dispose);
      final logs = _CapturingLogOutput();
      LoggingService.instance.addOutput(logs);
      addTearDown(() => LoggingService.instance.removeOutput(logs));

      await fixture.pumpDialog(tester, container);
      await tester.pumpAndSettle();

      await tester.tap(find.text('New profile'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Gamma');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      // The storage failure is reported generically instead of dying in the
      // console; the internal message never leaks to the UI.
      expect(tester.takeException(), isNull);
      expect(
        find.text('Could not save changes. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('simulated storage failure'), findsNothing);
      // The failure is also logged so the silent-snackbar path leaves a trace.
      expect(
        logs.messages.any(
          (message) => message.contains('simulated storage failure'),
        ),
        isTrue,
      );
      expect((await fixture.storedProfiles()), hasLength(1));
    });
  });
}
