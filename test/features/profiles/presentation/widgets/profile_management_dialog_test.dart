import 'dart:async';
import 'dart:io';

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
import 'package:media_fast_view/features/profiles/presentation/widgets/profile_switcher.dart';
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

/// Fails every active write, so the post-delete switch and the row/menu
/// switch paths fail through the real notifier while the writes above them
/// still run against the real stores.
class _FailingWriteActiveProfileStore extends ActiveProfileStore {
  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String profileId) async {
    throw Exception('simulated active write failure');
  }
}

/// Fails every active write with a path-bearing error, so the row/menu
/// switch failure paths are observed redacting storage paths from logs while
/// the writes above them still run against the real stores.
class _PathFailingWriteActiveProfileStore extends ActiveProfileStore {
  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String profileId) async {
    throw FileSystemException(
      'cannot write active profile',
      '/Users/me/Library/prefs/active_profile',
    );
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

/// Returns an empty list once flagged, so the dialog's post-delete re-read can
/// be driven empty while the delete itself still runs against the real store.
class _FlaggedGetProfilesUseCase implements GetProfilesUseCase {
  _FlaggedGetProfilesUseCase(this._delegate);

  final GetProfilesUseCase _delegate;
  bool returnEmpty = false;

  @override
  Future<List<ProfileEntity>> call() async {
    if (returnEmpty) {
      return const <ProfileEntity>[];
    }
    return _delegate();
  }
}

/// Delegates to the real re-read until flagged, then throws a path-bearing
/// error, so only the dialog's post-delete re-read fails while the delete
/// itself still commits against the real store.
class _FlaggedFailingGetProfilesUseCase implements GetProfilesUseCase {
  _FlaggedFailingGetProfilesUseCase(this._delegate);

  final GetProfilesUseCase _delegate;
  bool failNext = false;

  @override
  Future<List<ProfileEntity>> call() async {
    if (failNext) {
      throw FileSystemException(
        'cannot open store',
        '/Users/me/Library/isar/profiles.mdb',
      );
    }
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

/// Fails every write with a caller-supplied message, so redaction of
/// path-bearing persistence failures is observed through the real use case.
class _MessageFailingSaveRepository implements ProfileRepository {
  _MessageFailingSaveRepository(this._delegate, this.message);

  final ProfileRepository _delegate;
  final String message;

  @override
  Future<List<ProfileEntity>> getProfiles() => _delegate.getProfiles();

  @override
  Future<void> saveProfile(ProfileEntity profile) async {
    throw PersistenceError(message);
  }

  @override
  Future<void> removeProfile(String id) => _delegate.removeProfile(id);
}

/// Blocks the first active-profile write at a gate while counting every
/// write, so two rapid row taps can land before the first switch completes.
class _GatedCountingActiveProfileStore extends ActiveProfileStore {
  _GatedCountingActiveProfileStore(this.gate);

  Completer<void> gate;
  final entered = Completer<void>();
  int writes = 0;
  String? stored;

  @override
  Future<String?> read() async => stored;

  @override
  Future<void> write(String profileId) async {
    writes += 1;
    if (!entered.isCompleted) {
      entered.complete();
    }
    await gate.future;
    stored = profileId;
  }
}

/// Fails the next write only, then delegates, so a test can prove the guard
/// recovers after a failure instead of staying wedged.
class _FailOnceSaveRepository implements ProfileRepository {
  _FailOnceSaveRepository(this._delegate);

  final ProfileRepository _delegate;
  bool failNext = true;

  @override
  Future<List<ProfileEntity>> getProfiles() => _delegate.getProfiles();

  @override
  Future<void> saveProfile(ProfileEntity profile) async {
    if (failNext) {
      failNext = false;
      throw const PersistenceError('simulated storage failure');
    }
    return _delegate.saveProfile(profile);
  }

  @override
  Future<void> removeProfile(String id) => _delegate.removeProfile(id);
}

/// Production create use case with its invocations counted and its first call
/// held at a gate, so a repeated tap lands while the first write is pending.
/// Delegates to the real use case; the outcome is never stubbed.
class _GatedCreateProfileUseCase implements CreateProfileUseCase {
  _GatedCreateProfileUseCase(this._delegate, this.entered, this.gate);

  final CreateProfileUseCase _delegate;
  final Completer<void> entered;
  final Completer<void> gate;
  int calls = 0;

  @override
  Future<ProfileEntity> call(String name) async {
    calls += 1;
    if (!entered.isCompleted) {
      entered.complete();
    }
    await gate.future;
    return _delegate(name);
  }
}

/// Production rename use case held at a gate, counting invocations.
class _GatedRenameProfileUseCase implements RenameProfileUseCase {
  _GatedRenameProfileUseCase(this._delegate, this.entered, this.gate);

  final RenameProfileUseCase _delegate;
  final Completer<void> entered;
  final Completer<void> gate;
  int calls = 0;

  @override
  Future<ProfileEntity> call(String id, String name) async {
    calls += 1;
    if (!entered.isCompleted) {
      entered.complete();
    }
    await gate.future;
    return _delegate(id, name);
  }
}

/// Production delete use case held at a gate, counting invocations.
class _GatedDeleteProfileUseCase implements DeleteProfileUseCase {
  _GatedDeleteProfileUseCase(this._delegate, this.entered, this.gate);

  final DeleteProfileUseCase _delegate;
  final Completer<void> entered;
  final Completer<void> gate;
  int calls = 0;

  @override
  Future<DeleteProfileReport> call(String profileId) async {
    calls += 1;
    if (!entered.isCompleted) {
      entered.complete();
    }
    await gate.future;
    return _delegate(profileId);
  }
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
  late final _MemoryActiveProfileStore activeStore = _MemoryActiveProfileStore(
    events,
  );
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

bool _buttonEnabled(WidgetTester tester, String label) {
  return tester
          .widget<TextButton>(find.widgetWithText(TextButton, label))
          .onPressed !=
      null;
}

void main() {
  group('ProfileManagementDialog', () {
    testWidgets('shows loading, then rows with names and the active check', (
      tester,
    ) async {
      final fixture = _ManagementFixture();
      await fixture.seed([_profile('pa', 'Alpha'), _profile('pb', 'Beta')]);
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

    testWidgets('reports load errors instead of an empty dialog', (
      tester,
    ) async {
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
      await fixture.seed([_profile('pa', 'Alpha'), _profile('pb', 'Beta')]);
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
      'row selects isolate rebuilds: unrelated changes leave this row '
      'rendered as-is, own changes follow',
      (tester) async {
        final fixture = _ManagementFixture();
        await fixture.seed([
          _profile('pa', 'Alpha'),
          _profile('pb', 'Beta'),
          _profile('pc', 'Gamma'),
        ]);
        final container = fixture.container(activeId: 'pa');
        addTearDown(container.dispose);

        await fixture.pumpDialog(tester, container);
        await tester.pumpAndSettle();
        expect(find.text('Alpha'), findsOneWidget);
        expect(find.text('Beta'), findsOneWidget);
        expect(find.text('Gamma'), findsOneWidget);

        // Test-only mirror of this row's own three selects (name string, own
        // active bit, list length for the delete guard) sharing ONE
        // notification counter. It observes the same notifications the
        // production row receives: an unrelated change must not change any
        // rendered value, and only this row's own name/active flips may.
        // Selecting entities or unfiltered state here would fire on unrelated
        // reloads. Transitional loading emissions carry no value and never
        // render, so only changed rendered values count.
        var rowNotifications = 0;
        String? lastName = 'Alpha';
        final nameSub = container.listen(
          profilesProvider.select(
            (profiles) => profiles.whenData((list) {
              for (final profile in list) {
                if (profile.id == 'pa') {
                  return profile.name;
                }
              }
              return null;
            }),
          ),
          (_, next) {
            final value = next.valueOrNull;
            if (value == null || value == lastName) {
              return;
            }
            lastName = value;
            rowNotifications += 1;
          },
        );
        addTearDown(nameSub.close);
        final activeSub = container.listen(
          activeProfileIdProvider.select((activeId) => activeId == 'pa'),
          (_, __) {
            rowNotifications += 1;
          },
        );
        addTearDown(activeSub.close);
        int? lastCount = 3;
        final countSub = container.listen(
          profilesProvider.select(
            (profiles) => profiles.whenData((list) => list.length),
          ),
          (_, next) {
            final value = next.valueOrNull;
            if (value == null || value == lastCount) {
              return;
            }
            lastCount = value;
            rowNotifications += 1;
          },
        );
        addTearDown(countSub.close);

        // Rename of another row through the real path: this row's rendered
        // values stay put while the renamed row follows. None of this row's
        // own selects reports a changed rendered value for the unrelated
        // reload.
        await container.read(renameProfileUseCaseProvider)('pb', 'Beta2');
        container.invalidate(profilesProvider);
        await tester.pumpAndSettle();
        expect(find.text('Alpha'), findsOneWidget);
        expect(find.text('Beta2'), findsOneWidget);
        expect(find.text('Beta'), findsNothing);
        expect(rowNotifications, 0);

        // Positive control for the active bit: tapping this row's own tile
        // moves the check to it through the production notifier.
        await tester.tap(find.text('Beta2'));
        await tester.pumpAndSettle();
        final checkedTile = find.ancestor(
          of: find.byIcon(Icons.radio_button_checked),
          matching: find.byType(ListTile),
        );
        expect(
          find.descendant(of: checkedTile, matching: find.text('Beta2')),
          findsOneWidget,
        );
        expect(container.read(activeProfileIdProvider), 'pb');

        // Positive control for the own-name select: renaming this row updates
        // its rendered title while the untouched rows stay rendered as-is.
        await container.read(renameProfileUseCaseProvider)('pa', 'Alpha2');
        container.invalidate(profilesProvider);
        await tester.pumpAndSettle();
        expect(find.text('Alpha2'), findsOneWidget);
        expect(find.text('Gamma'), findsOneWidget);
        final stored = await fixture.storedProfiles();
        expect(
          stored.firstWhere((profile) => profile.id == 'pa').name,
          'Alpha2',
        );

        // Active switches between two other rows leave this row's title in
        // place; the check follows the newly active row. None of this row's
        // selects reports a changed rendered value for a switch between other
        // rows, so the counter holds at its two own-change notifications (own
        // active flip, own rename).
        await container.read(activeProfileIdProvider.notifier).switchTo('pc');
        await tester.pumpAndSettle();
        expect(find.text('Alpha2'), findsOneWidget);
        expect(rowNotifications, 2);
        final movedCheck = find.ancestor(
          of: find.byIcon(Icons.radio_button_checked),
          matching: find.byType(ListTile),
        );
        expect(
          find.descendant(of: movedCheck, matching: find.text('Gamma')),
          findsOneWidget,
        );
      },
    );

    testWidgets('rename of one row leaves the other rows rendered as-is', (
      tester,
    ) async {
      final fixture = _ManagementFixture();
      await fixture.seed([_profile('pa', 'Alpha'), _profile('pb', 'Beta')]);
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
      expect(stored.firstWhere((profile) => profile.id == 'pb').name, 'Beta2');
    });

    testWidgets('create persists a new profile through the name prompt', (
      tester,
    ) async {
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

    testWidgets('rename persists under the same id through the name prompt', (
      tester,
    ) async {
      final fixture = _ManagementFixture();
      await fixture.seed([_profile('pa', 'Alpha'), _profile('pb', 'Beta')]);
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
      expect(stored.firstWhere((profile) => profile.id == 'pa').name, 'Alpha2');
    });

    testWidgets('delete removes a non-active profile and reports the outcome', (
      tester,
    ) async {
      final fixture = _ManagementFixture();
      await fixture.seed([_profile('pa', 'Alpha'), _profile('pb', 'Beta')]);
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
                (widget) => widget is IconButton && widget.tooltip == 'Delete',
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

    testWidgets('deleting the active profile switches active before the list '
        'refresh', (tester) async {
      final fixture = _ManagementFixture();
      await fixture.seed([_profile('pa', 'Alpha'), _profile('pb', 'Beta')]);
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

    testWidgets('a persistence failure surfaces a retry snackbar, not silence', (
      tester,
    ) async {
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

    testWidgets(
      'repeated create taps while one save is pending produce a single '
      'invocation',
      (tester) async {
        final fixture = _ManagementFixture();
        await fixture.seed([_profile('pa', 'Alpha')]);
        final entered = Completer<void>();
        final gate = Completer<void>();
        final gated = _GatedCreateProfileUseCase(
          CreateProfileUseCase(fixture.repository),
          entered,
          gate,
        );
        final container = fixture.container(
          activeId: 'pa',
          extra: <Override>[
            createProfileUseCaseProvider.overrideWithValue(gated),
          ],
        );
        addTearDown(container.dispose);

        await fixture.pumpDialog(tester, container);
        await tester.pumpAndSettle();

        await tester.tap(find.text('New profile'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Gamma');
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump();
        await entered.future;
        await tester.pumpAndSettle();

        // While the first save is in flight the conflicting affordances are
        // disabled, so a second tap cannot start another write.
        expect(_buttonEnabled(tester, 'New profile'), isFalse);
        expect(
          tester.widget<IconButton>(_renameButtonFor('Alpha')).onPressed,
          isNull,
        );
        await tester.tap(find.widgetWithText(TextButton, 'New profile'));
        await tester.pump();
        expect(gated.calls, 1);
        expect(find.byType(TextField), findsNothing);

        gate.complete();
        await tester.pumpAndSettle();

        expect(gated.calls, 1);
        expect(find.text('Gamma'), findsOneWidget);
        final stored = await fixture.storedProfiles();
        expect(stored.map((profile) => profile.name), contains('Gamma'));
        expect(stored, hasLength(2));
        expect(_buttonEnabled(tester, 'New profile'), isTrue);
      },
    );

    testWidgets(
      'repeated rename taps while one save is pending produce a single '
      'invocation',
      (tester) async {
        final fixture = _ManagementFixture();
        await fixture.seed([_profile('pa', 'Alpha'), _profile('pb', 'Beta')]);
        final entered = Completer<void>();
        final gate = Completer<void>();
        final gated = _GatedRenameProfileUseCase(
          RenameProfileUseCase(fixture.repository),
          entered,
          gate,
        );
        final container = fixture.container(
          activeId: 'pa',
          extra: <Override>[
            renameProfileUseCaseProvider.overrideWithValue(gated),
          ],
        );
        addTearDown(container.dispose);

        await fixture.pumpDialog(tester, container);
        await tester.pumpAndSettle();

        await tester.tap(_renameButtonFor('Alpha'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Alpha2');
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump();
        await entered.future;
        await tester.pumpAndSettle();

        expect(
          tester.widget<IconButton>(_renameButtonFor('Alpha')).onPressed,
          isNull,
        );
        await tester.tap(_renameButtonFor('Alpha'));
        await tester.pump();
        expect(gated.calls, 1);

        gate.complete();
        await tester.pumpAndSettle();

        expect(gated.calls, 1);
        expect(find.text('Alpha2'), findsOneWidget);
        final stored = await fixture.storedProfiles();
        expect(
          stored.firstWhere((profile) => profile.id == 'pa').name,
          'Alpha2',
        );
      },
    );

    testWidgets(
      'repeated delete taps while one delete is pending produce a single '
      'invocation',
      (tester) async {
        final fixture = _ManagementFixture();
        await fixture.seed([_profile('pa', 'Alpha'), _profile('pb', 'Beta')]);
        final entered = Completer<void>();
        final gate = Completer<void>();
        final gated = _GatedDeleteProfileUseCase(
          DeleteProfileUseCase(fixture.repository, fixture.sourcesFor),
          entered,
          gate,
        );
        final container = fixture.container(
          activeId: 'pa',
          extra: <Override>[
            deleteProfileUseCaseProvider.overrideWithValue(gated),
          ],
        );
        addTearDown(container.dispose);

        await fixture.pumpDialog(tester, container);
        await tester.pumpAndSettle();

        await tester.tap(_deleteButtonFor('Beta'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pump();
        await entered.future;
        await tester.pumpAndSettle();
        expect(
          tester.widget<IconButton>(_deleteButtonFor('Beta')).onPressed,
          isNull,
        );
        await tester.tap(_deleteButtonFor('Beta'));
        await tester.pump();
        expect(gated.calls, 1);

        gate.complete();
        await tester.pumpAndSettle();

        expect(gated.calls, 1);
        expect(find.text('Beta'), findsNothing);
        final stored = await fixture.storedProfiles();
        expect(stored.map((profile) => profile.id), <String>['pa']);
      },
    );

    testWidgets('the in-flight guard recovers after a failure', (tester) async {
      final fixture = _ManagementFixture();
      await fixture.seed([_profile('pa', 'Alpha')]);
      final flaky = _FailOnceSaveRepository(fixture.repository);
      final container = fixture.container(
        activeId: 'pa',
        extra: <Override>[
          createProfileUseCaseProvider.overrideWithValue(
            CreateProfileUseCase(flaky),
          ),
        ],
      );
      addTearDown(container.dispose);

      await fixture.pumpDialog(tester, container);
      await tester.pumpAndSettle();

      await tester.tap(find.text('New profile'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Gamma');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(
        find.text('Could not save changes. Please try again.'),
        findsOneWidget,
      );
      expect((await fixture.storedProfiles()), hasLength(1));

      // The guard released in `finally`: the affordance works again and the
      // retry persists through the real use case.
      expect(_buttonEnabled(tester, 'New profile'), isTrue);
      await tester.tap(find.text('New profile'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Delta');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.text('Delta'), findsOneWidget);
      final stored = await fixture.storedProfiles();
      expect(stored.map((profile) => profile.name), contains('Delta'));
      expect(stored, hasLength(2));
    });

    testWidgets('dismissal mid-save causes no disposed-ref error and still '
        'invalidates', (tester) async {
      final fixture = _ManagementFixture();
      await fixture.seed([_profile('pa', 'Alpha')]);
      final entered = Completer<void>();
      final gate = Completer<void>();
      final gated = _GatedCreateProfileUseCase(
        CreateProfileUseCase(fixture.repository),
        entered,
        gate,
      );
      final container = fixture.container(
        activeId: 'pa',
        extra: <Override>[
          createProfileUseCaseProvider.overrideWithValue(gated),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => FilledButton(
                  onPressed: () => ProfileManagementDialog.show(context),
                  child: const Text('open dialog'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('open dialog'));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileManagementDialog), findsOneWidget);

      await tester.tap(find.text('New profile'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Gamma');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await entered.future;

      // Done stays enabled for dismissal; the pending write is container
      // captured so popping now must not throw.
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileManagementDialog), findsNothing);

      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // The write landed from its snapshot even though the dialog is gone.
      final stored = await fixture.storedProfiles();
      expect(stored.map((profile) => profile.name), contains('Gamma'));
      // The captured container still refreshed the list: a fresh read sees it.
      final refreshed = await container.read(profilesProvider.future);
      expect(refreshed.map((profile) => profile.name), contains('Gamma'));
    });

    testWidgets('empty post-delete re-read is handled without a StateError', (
      tester,
    ) async {
      final fixture = _ManagementFixture();
      await fixture.seed([_profile('pa', 'Alpha'), _profile('pb', 'Beta')]);
      final flagged = _FlaggedGetProfilesUseCase(
        GetProfilesUseCase(fixture.repository),
      );
      final container = fixture.container(
        activeId: 'pa',
        extra: <Override>[
          getProfilesUseCaseProvider.overrideWithValue(flagged),
        ],
      );
      addTearDown(container.dispose);
      final logs = _CapturingLogOutput();
      LoggingService.instance.addOutput(logs);
      addTearDown(() => LoggingService.instance.removeOutput(logs));

      await fixture.pumpDialog(tester, container);
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);

      // Drive only the post-delete re-read empty: the delete itself still runs
      // against the real two-profile store and commits.
      flagged.returnEmpty = true;

      await tester.tap(_deleteButtonFor('Alpha'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining('Deleted "Alpha"'), findsOneWidget);
      // No switch off a missing active: the active id is untouched and the
      // committed deletion still refreshed the list.
      expect(container.read(activeProfileIdProvider), 'pa');
      final stored = await fixture.storedProfiles();
      expect(stored.map((profile) => profile.id), <String>['pb']);
      expect(
        logs.messages.any((message) => message.contains('no remaining')),
        isTrue,
      );
    });

    testWidgets(
      'a failed post-delete switch still reports the committed delete',
      (tester) async {
        final fixture = _ManagementFixture();
        await fixture.seed([_profile('pa', 'Alpha'), _profile('pb', 'Beta')]);
        final container = fixture.container(
          activeId: 'pa',
          extra: <Override>[
            activeProfileStoreProvider.overrideWithValue(
              _FailingWriteActiveProfileStore(),
            ),
          ],
        );
        addTearDown(container.dispose);
        final logs = _CapturingLogOutput();
        LoggingService.instance.addOutput(logs);
        addTearDown(() => LoggingService.instance.removeOutput(logs));

        await fixture.pumpDialog(tester, container);
        await tester.pumpAndSettle();

        await tester.tap(_deleteButtonFor('Alpha'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();

        // The switch failure is contained: the committed delete is still
        // reported, the list still refreshes, and the failure is logged.
        expect(tester.takeException(), isNull);
        expect(find.textContaining('Deleted "Alpha"'), findsOneWidget);
        expect(find.text('Beta'), findsOneWidget);
        expect(find.text('Alpha'), findsNothing);
        expect(container.read(activeProfileIdProvider), 'pa');
        final stored = await fixture.storedProfiles();
        expect(stored.map((profile) => profile.id), <String>['pb']);
        expect(
          logs.messages.any(
            (message) => message.contains('switch after delete failed'),
          ),
          isTrue,
        );

        // The queued generic retry follows once the delete report dismisses.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(
          find.text('Could not save changes. Please try again.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('a validation failure surfaces its message and logs it', (
      tester,
    ) async {
      final fixture = _ManagementFixture();
      await fixture.seed([_profile('pa', 'Alpha')]);
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);
      final logs = _CapturingLogOutput();
      LoggingService.instance.addOutput(logs);
      addTearDown(() => LoggingService.instance.removeOutput(logs));

      await fixture.pumpDialog(tester, container);
      await tester.pumpAndSettle();

      await tester.tap(find.text('New profile'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Alpha');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      // The validation message reaches the user instead of dying silently,
      // and the failure is logged before any mounted check.
      expect(tester.takeException(), isNull);
      expect(
        find.text('A profile named "Alpha" already exists'),
        findsOneWidget,
      );
      // The log carries a stable operation code + error class only: the
      // interpolated name must never reach device logs.
      expect(
        logs.messages.any(
          (message) =>
              message.contains('Profile validation failed') &&
              message.contains('ProfileValidationException') &&
              message.contains('profile-validation'),
        ),
        isTrue,
      );
      expect(
        logs.messages.any((message) => message.contains('already exists')),
        isFalse,
      );
      expect((await fixture.storedProfiles()), hasLength(1));
    });

    testWidgets('a row-switch store failure shows a retry snackbar and logs', (
      tester,
    ) async {
      final fixture = _ManagementFixture();
      await fixture.seed([_profile('pa', 'Alpha'), _profile('pb', 'Beta')]);
      final container = fixture.container(
        activeId: 'pa',
        extra: <Override>[
          activeProfileStoreProvider.overrideWithValue(
            _FailingWriteActiveProfileStore(),
          ),
        ],
      );
      addTearDown(container.dispose);
      final logs = _CapturingLogOutput();
      LoggingService.instance.addOutput(logs);
      addTearDown(() => LoggingService.instance.removeOutput(logs));

      await fixture.pumpDialog(tester, container);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Beta'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.text('Could not switch profile. Please try again.'),
        findsOneWidget,
      );
      expect(
        logs.messages.any(
          (message) => message.contains('Profile switch failed'),
        ),
        isTrue,
      );
      expect(container.read(activeProfileIdProvider), 'pa');
    });

    testWidgets(
      'a switcher menu switch failure shows a retry snackbar and logs',
      (tester) async {
        final fixture = _ManagementFixture();
        await fixture.seed([_profile('pa', 'Alpha'), _profile('pb', 'Beta')]);
        final container = fixture.container(
          activeId: 'pa',
          extra: <Override>[
            activeProfileStoreProvider.overrideWithValue(
              _FailingWriteActiveProfileStore(),
            ),
          ],
        );
        addTearDown(container.dispose);
        final logs = _CapturingLogOutput();
        LoggingService.instance.addOutput(logs);
        addTearDown(() => LoggingService.instance.removeOutput(logs));

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Scaffold(
                body: Center(child: ProfileSwitcher(fallbackTitle: 'Library')),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Alpha'), findsOneWidget);

        await tester.tap(find.byType(ProfileSwitcher));
        await tester.pumpAndSettle();
        // The tap lands on the menu item backing the text; silence the
        // hit-test warning for the inner Text span.
        await tester.tap(find.text('Beta'), warnIfMissed: false);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.text('Could not switch profile. Please try again.'),
          findsOneWidget,
        );
        expect(
          logs.messages.any(
            (message) => message.contains('Profile switch failed'),
          ),
          isTrue,
        );
        expect(container.read(activeProfileIdProvider), 'pa');
      },
    );

    testWidgets('unavailable switcher state opens profile management on tap', (
      tester,
    ) async {
      final fixture = _ManagementFixture();
      await fixture.seed([_profile('pa', 'Alpha'), _profile('pb', 'Beta')]);
      // The active id names no profile: the switcher renders its _unavailable
      // fallback instead of a menu.
      final container = fixture.container(activeId: 'px');
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: Center(child: ProfileSwitcher(fallbackTitle: 'Library')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Library'), findsOneWidget);
      expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);

      // The recovery route: tapping the unavailable affordance opens profile
      // management instead of leaving the app with no way back.
      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileManagementDialog), findsOneWidget);
      expect(find.text('Alpha'), findsOneWidget);
    });

    testWidgets('an unexpected cleanup failure logs at error and shows a retry '
        'snackbar', (tester) async {
      final fixture = _ManagementFixture();
      await fixture.seed([_profile('pa', 'Alpha'), _profile('pb', 'Beta')]);
      final container = fixture.container(
        activeId: 'pa',
        extra: <Override>[
          deleteProfileUseCaseProvider.overrideWithValue(
            DeleteProfileUseCase(
              fixture.repository,
              fixture.sourcesFor,
              cleanupLookup: (_) async {
                throw FileSystemException(
                  'cannot remove lookup history',
                  '/Users/me/My Photos/lookup',
                );
              },
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final logs = _CapturingLogOutput();
      LoggingService.instance.addOutput(logs);
      addTearDown(() => LoggingService.instance.removeOutput(logs));

      await fixture.pumpDialog(tester, container);
      await tester.pumpAndSettle();

      // Deleting the non-active row still runs cleanup, which throws an
      // unexpected FileSystemException after the org data is destroyed.
      await tester.tap(_deleteButtonFor('Beta'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      // The generic arm catches it: error-level log plus the retry snackbar,
      // not an unhandled zone error with zero feedback.
      expect(tester.takeException(), isNull);
      expect(
        find.text('Could not save changes. Please try again.'),
        findsOneWidget,
      );
      expect(
        logs.messages.any(
          (message) =>
              message.startsWith('LogLevel.error') &&
              message.contains('Profile operation failed') &&
              message.contains('FileSystemException'),
        ),
        isTrue,
      );
      // The cleanup path is redacted like every other log arm.
      expect(
        logs.messages.any(
          (message) => message.contains('/Users/me/My Photos/lookup'),
        ),
        isFalse,
      );
      // The row survives: the throw landed before the profile removal.
      expect(find.text('Beta'), findsOneWidget);
      expect(
        (await fixture.storedProfiles()).map((profile) => profile.id),
        contains('pb'),
      );
    });

    testWidgets('empty post-delete re-read keeps the delete report and signals '
        'continuation', (tester) async {
      final fixture = _ManagementFixture();
      await fixture.seed([_profile('pa', 'Alpha'), _profile('pb', 'Beta')]);
      final flagged = _FlaggedGetProfilesUseCase(
        GetProfilesUseCase(fixture.repository),
      );
      final container = fixture.container(
        activeId: 'pa',
        extra: <Override>[
          getProfilesUseCaseProvider.overrideWithValue(flagged),
        ],
      );
      addTearDown(container.dispose);
      final logs = _CapturingLogOutput();
      LoggingService.instance.addOutput(logs);
      addTearDown(() => LoggingService.instance.removeOutput(logs));

      await fixture.pumpDialog(tester, container);
      await tester.pumpAndSettle();

      // Drive only the post-delete re-read empty: the delete itself still runs
      // against the real two-profile store and commits.
      flagged.returnEmpty = true;

      await tester.tap(_deleteButtonFor('Alpha'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      // The committed delete is reported first ...
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Deleted "Alpha"'), findsOneWidget);

      // ... and the empty remainder surfaces a user-visible continuation
      // signal on top of the warning log, instead of a silent dangling id.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Select a profile to continue.'), findsOneWidget);
      expect(container.read(activeProfileIdProvider), 'pa');
      expect(
        logs.messages.any((message) => message.contains('no remaining')),
        isTrue,
      );
    });

    testWidgets(
      'a persistence message carrying absolute paths is redacted in logs',
      (tester) async {
        final fixture = _ManagementFixture();
        await fixture.seed([_profile('pa', 'Alpha')]);
        final container = fixture.container(
          activeId: 'pa',
          extra: <Override>[
            createProfileUseCaseProvider.overrideWithValue(
              CreateProfileUseCase(
                _MessageFailingSaveRepository(
                  fixture.repository,
                  'failure at /Users/me/My Photos/RedVault and '
                  r'C:\Users\me\BlueVault',
                ),
              ),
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
        await tester.enterText(find.byType(TextField), 'Zed');
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.text('Could not save changes. Please try again.'),
          findsOneWidget,
        );
        // Basenames keep the line greppable; the absolute forms never land.
        expect(
          logs.messages.any(
            (message) =>
                message.contains('Profile save failed') &&
                message.contains('RedVault') &&
                message.contains('BlueVault'),
          ),
          isTrue,
        );
        expect(
          logs.messages.any(
            (message) => message.contains('/Users/me/My Photos/RedVault'),
          ),
          isFalse,
        );
        expect(
          logs.messages.any(
            (message) => message.contains(r'C:\Users\me\BlueVault'),
          ),
          isFalse,
        );
        expect(find.textContaining('RedVault'), findsNothing);
        expect((await fixture.storedProfiles()), hasLength(1));
      },
    );

    testWidgets('rapid taps on two rows start a single switch', (tester) async {
      final fixture = _ManagementFixture();
      await fixture.seed([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
        _profile('pc', 'Gamma'),
      ]);
      final gate = Completer<void>();
      final gatedStore = _GatedCountingActiveProfileStore(gate);
      final container = fixture.container(
        activeId: 'pa',
        extra: <Override>[
          activeProfileStoreProvider.overrideWithValue(gatedStore),
        ],
      );
      addTearDown(container.dispose);
      final logs = _CapturingLogOutput();
      LoggingService.instance.addOutput(logs);
      addTearDown(() => LoggingService.instance.removeOutput(logs));

      await fixture.pumpDialog(tester, container);
      await tester.pumpAndSettle();

      // Two rapid taps before rebuild: the stale `busy` prop lets both onTap
      // closures run, but the synchronously acquired dialog guard admits only
      // the first switch.
      await tester.tap(find.text('Beta'));
      await tester.tap(find.text('Gamma'));
      await gatedStore.entered.future;

      expect(gatedStore.writes, 1);
      expect(
        logs.messages.any((message) => message.contains('already in progress')),
        isTrue,
      );

      gate.complete();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(gatedStore.writes, 1);
      expect(container.read(activeProfileIdProvider), 'pb');
    });

    testWidgets(
      'a path-bearing post-delete re-read failure is redacted from logs',
      (tester) async {
        const absPath = '/Users/me/Library/isar/profiles.mdb';
        final fixture = _ManagementFixture();
        await fixture.seed([_profile('pa', 'Alpha'), _profile('pb', 'Beta')]);
        final flagged = _FlaggedFailingGetProfilesUseCase(
          GetProfilesUseCase(fixture.repository),
        );
        final container = fixture.container(
          activeId: 'pa',
          extra: <Override>[
            getProfilesUseCaseProvider.overrideWithValue(flagged),
          ],
        );
        addTearDown(container.dispose);
        final logs = _CapturingLogOutput();
        LoggingService.instance.addOutput(logs);
        addTearDown(() => LoggingService.instance.removeOutput(logs));

        await fixture.pumpDialog(tester, container);
        await tester.pumpAndSettle();
        expect(find.text('Alpha'), findsOneWidget);

        // Drive only the post-delete re-read into failure: the delete itself
        // still runs against the real two-profile store and commits.
        flagged.failNext = true;

        await tester.tap(_deleteButtonFor('Alpha'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();

        // The committed delete is still reported: the switch failure is
        // contained and the deletion landed in the real store.
        expect(tester.takeException(), isNull);
        expect(find.textContaining('Deleted "Alpha"'), findsOneWidget);
        final stored = await fixture.storedProfiles();
        expect(stored.map((profile) => profile.id), <String>['pb']);
        // The switch failure logs the runtime type with only the basename: the
        // absolute Isar path never reaches device logs.
        expect(
          logs.messages.any(
            (message) =>
                message.contains('switch after delete failed') &&
                message.contains('FileSystemException') &&
                message.contains('profiles.mdb'),
          ),
          isTrue,
        );
        expect(
          logs.messages.any((message) => message.contains(absPath)),
          isFalse,
        );

        // The queued generic retry follows once the delete report dismisses.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(
          find.text('Could not save changes. Please try again.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('a switcher menu switch failure with a path-bearing error is '
        'redacted from logs', (tester) async {
      const absPath = '/Users/me/Library/prefs/active_profile';
      final fixture = _ManagementFixture();
      await fixture.seed([_profile('pa', 'Alpha'), _profile('pb', 'Beta')]);
      final container = fixture.container(
        activeId: 'pa',
        extra: <Override>[
          activeProfileStoreProvider.overrideWithValue(
            _PathFailingWriteActiveProfileStore(),
          ),
        ],
      );
      addTearDown(container.dispose);
      final logs = _CapturingLogOutput();
      LoggingService.instance.addOutput(logs);
      addTearDown(() => LoggingService.instance.removeOutput(logs));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: Center(child: ProfileSwitcher(fallbackTitle: 'Library')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);

      await tester.tap(find.byType(ProfileSwitcher));
      await tester.pumpAndSettle();
      // The tap lands on the menu item backing the text; silence the
      // hit-test warning for the inner Text span.
      await tester.tap(find.text('Beta'), warnIfMissed: false);
      await tester.pumpAndSettle();

      // The path-bearing write failure surfaces as the generic retry while
      // the log carries only the basename, never the absolute path.
      expect(tester.takeException(), isNull);
      expect(
        find.text('Could not switch profile. Please try again.'),
        findsOneWidget,
      );
      expect(
        logs.messages.any(
          (message) =>
              message.contains('Profile switch failed') &&
              message.contains('active_profile'),
        ),
        isTrue,
      );
      expect(
        logs.messages.any((message) => message.contains(absPath)),
        isFalse,
      );
      expect(container.read(activeProfileIdProvider), 'pa');
    });

    testWidgets(
      'a disposal StateError logs an op code with its type and shows a '
      'retry snackbar',
      (tester) async {
        final fixture = _ManagementFixture();
        await fixture.seed([_profile('pa', 'Alpha')]);
        final container = fixture.container(activeId: 'pa');
        addTearDown(container.dispose);
        final logs = _CapturingLogOutput();
        LoggingService.instance.addOutput(logs);
        addTearDown(() => LoggingService.instance.removeOutput(logs));

        await fixture.pumpDialog(tester, container);
        await tester.pumpAndSettle();

        final context = tester.element(find.byType(ProfileManagementDialog));
        await ProfileManagementDialog.runGuarded(context, () async {
          throw StateError('Bad state: used Ref after dispose');
        });
        await tester.pumpAndSettle();

        // The disposal path stays contained: no rethrow, generic retry shown.
        expect(tester.takeException(), isNull);
        expect(
          find.text('Could not save changes. Please try again.'),
          findsOneWidget,
        );
        expect(
          logs.messages.any(
            (message) =>
                message.startsWith('LogLevel.warning') &&
                message.contains('Profile operation failed') &&
                message.contains('profile-state-error') &&
                message.contains('StateError'),
          ),
          isTrue,
        );
      },
    );

    testWidgets('a non-disposal StateError logs at error with an op code and '
        'rethrows', (tester) async {
      final fixture = _ManagementFixture();
      await fixture.seed([_profile('pa', 'Alpha')]);
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);
      final logs = _CapturingLogOutput();
      LoggingService.instance.addOutput(logs);
      addTearDown(() => LoggingService.instance.removeOutput(logs));

      await fixture.pumpDialog(tester, container);
      await tester.pumpAndSettle();

      final context = tester.element(find.byType(ProfileManagementDialog));
      await expectLater(
        ProfileManagementDialog.runGuarded(context, () async {
          throw StateError('simulated programming failure');
        }),
        throwsA(isA<StateError>()),
      );

      // The error-level log lands before the rethrow, and the loud path never
      // masquerades as a handled retry.
      expect(
        logs.messages.any(
          (message) =>
              message.startsWith('LogLevel.error') &&
              message.contains('Profile operation failed') &&
              message.contains('profile-state-error') &&
              message.contains('StateError'),
        ),
        isTrue,
      );
      expect(
        find.text('Could not save changes. Please try again.'),
        findsNothing,
      );
    });
  });
}
