import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/error/app_error.dart';
import 'package:media_fast_view/features/favorites/data/isar/isar_favorites_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_directory_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_data_source.dart';
import 'package:media_fast_view/features/media_library/data/models/directory_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/profiles/data/active_profile_store.dart';
import 'package:media_fast_view/features/profiles/data/isar/isar_profile_data_source.dart';
import 'package:media_fast_view/features/profiles/data/isar/profile_collection.dart';
import 'package:media_fast_view/features/profiles/data/models/profile_model.dart';
import 'package:media_fast_view/features/profiles/data/repositories/profile_repository_impl.dart';
import 'package:media_fast_view/features/profiles/domain/entities/profile_entity.dart';
import 'package:media_fast_view/features/profiles/domain/profile_scoped_sources.dart';
import 'package:media_fast_view/features/profiles/domain/repositories/profile_repository.dart';
import 'package:media_fast_view/features/profiles/domain/use_cases/get_profiles_use_case.dart';
import 'package:media_fast_view/features/profiles/domain/use_cases/set_directory_profiles_use_case.dart';
import 'package:media_fast_view/features/profiles/presentation/widgets/directory_profile_dialog.dart';
import 'package:media_fast_view/features/tagging/data/isar/isar_saved_filter_data_source.dart';
import 'package:media_fast_view/features/tagging/data/isar/isar_tag_data_source.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/profile_providers.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';

import '../../../../helpers/in_memory_isar_stores.dart';

class _MemoryActiveProfileStore extends ActiveProfileStore {
  String? stored;

  @override
  Future<String?> read() async => stored;

  @override
  Future<void> write(String profileId) async {
    stored = profileId;
  }
}

/// The production membership use case with its invocations counted, so the
/// duplicate-save guard is observed without stubbing the outcome. Delegates
/// every call to the real use case over the in-memory stores.
class _CountingSetDirectoryProfiles implements SetDirectoryProfilesUseCase {
  _CountingSetDirectoryProfiles(this._delegate);

  final SetDirectoryProfilesUseCase _delegate;
  int calls = 0;

  @override
  Future<void> call(String directoryPath, Set<String> profileIds) async {
    calls += 1;
    await _delegate(directoryPath, profileIds);
  }
}

/// Fails the membership write with a [PersistenceError] after the gate opens,
/// so the dialog's persistence-failure path is observed through the real
/// dialog without touching storage.
class _FailingSetDirectoryProfiles implements SetDirectoryProfilesUseCase {
  _FailingSetDirectoryProfiles(this.entered, this.gate);

  final Completer<void> entered;
  final Completer<void> gate;

  @override
  Future<void> call(String directoryPath, Set<String> profileIds) async {
    if (!entered.isCompleted) {
      entered.complete();
    }
    await gate.future;
    throw const PersistenceError('simulated storage failure');
  }
}

/// Blocks the unscoped directory lookup so the test can tap and dismiss
/// while a save is in flight, proving the dialog works from a snapshot.
class _GatedDirectoryStore extends InMemoryDirectoryCollectionStore {
  _GatedDirectoryStore(this.entered, this.gate);

  final Completer<void> entered;
  final Completer<void> gate;

  @override
  Future<DirectoryCollection?> getByPath(String path) async {
    if (!entered.isCompleted) {
      entered.complete();
    }
    await gate.future;
    return super.getByPath(path);
  }
}

ProfileEntity _profile(String id, String name) {
  return ProfileEntity(
    id: id,
    name: name,
    sortOrder: 0,
    createdAt: DateTime(2024, 1, 1),
  );
}

DirectoryEntity _directory(List<String> profileIds) {
  return DirectoryEntity(
    id: 'dir1',
    path: '/library/dir1',
    name: 'dir1',
    thumbnailPath: null,
    tagIds: const <String>[],
    profileIds: profileIds,
    lastModified: DateTime(2024, 1, 1),
  );
}

class _DirectoryFixture {
  final database = FakeIsarDatabase();
  final profileStore = InMemoryProfileCollectionStore();
  InMemoryDirectoryCollectionStore directoryStore =
      InMemoryDirectoryCollectionStore();
  final mediaStore = InMemoryMediaCollectionStore();
  final tagStore = InMemoryTagCollectionStore();
  final favoriteStore = InMemoryFavoriteCollectionStore();
  final filterStore = InMemorySavedFilterCollectionStore();
  final activeStore = _MemoryActiveProfileStore();
  late final ProfileRepository repository = ProfileRepositoryImpl(
    IsarProfileDataSource(database, storeBuilder: (_) => profileStore),
  );
  late final _CountingSetDirectoryProfiles setProfiles =
      _CountingSetDirectoryProfiles(SetDirectoryProfilesUseCase(sourcesFor));

  Future<void> seedProfiles(List<ProfileEntity> profiles) async {
    var order = 0;
    for (final profile in profiles) {
      await profileStore.put(
        ProfileModel(
          id: profile.id,
          name: profile.name,
          sortOrder: order++,
          createdAt: profile.createdAt,
        ).toCollection(),
      );
    }
  }

  Future<void> seedDirectory({
    required String path,
    required List<String> profileIds,
  }) async {
    await directoryStore.put(
      DirectoryModel(
        id: 'dir1',
        path: path,
        name: 'dir1',
        profileIds: profileIds,
        lastModified: DateTime(2024, 1, 1),
        bookmarkData: 'bookmark-dir1',
      ).toCollection(),
    );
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
          GetProfilesUseCase(repository),
        ),
        setDirectoryProfilesUseCaseProvider.overrideWithValue(setProfiles),
        trackedDirectoriesProvider.overrideWith(
          (ref) async => <DirectoryEntity>[],
        ),
        ...extra,
      ],
    );
  }

  Future<void> pumpDialog(
    WidgetTester tester,
    ProviderContainer container,
    DirectoryEntity directory,
  ) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(body: DirectoryProfileDialog(directory: directory)),
        ),
      ),
    );
  }

  Future<Set<String>> storedMembership() async {
    final row = await directoryStore.getByDirectoryId('dir1');
    return <String>{...?row?.profileIds};
  }
}

/// Host that watches [trackedDirectoriesProvider] and counts its builds, so
/// the test observes the save-time invalidation through a real rebuild.
class _DirectoryHost extends ConsumerWidget {
  const _DirectoryHost({required this.directory});

  final DirectoryEntity directory;
  static int trackedBuilds = 0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracked = ref.watch(trackedDirectoriesProvider);
    trackedBuilds += 1;
    return Scaffold(
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text('tracked:${tracked.valueOrNull?.length ?? -1}'),
          FilledButton(
            onPressed: () => DirectoryProfileDialog.show(context, directory),
            child: const Text('open dialog'),
          ),
        ],
      ),
    );
  }
}

bool _checkboxValue(WidgetTester tester, String name) {
  final tile = tester.widget<CheckboxListTile>(
    find.byWidgetPredicate(
      (widget) =>
          widget is CheckboxListTile && (widget.title as Text?)?.data == name,
    ),
  );
  return tile.value ?? false;
}

bool _saveEnabled(WidgetTester tester) {
  return tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
          .onPressed !=
      null;
}

void main() {
  group('DirectoryProfileDialog', () {
    testWidgets('renders membership and disables save on empty selection',
        (tester) async {
      final fixture = _DirectoryFixture();
      await fixture.seedProfiles([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      await fixture.seedDirectory(
        path: '/library/dir1',
        profileIds: <String>['pa'],
      );
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await fixture.pumpDialog(tester, container, _directory(<String>['pa']));
      await tester.pumpAndSettle();

      expect(_checkboxValue(tester, 'Alpha'), isTrue);
      expect(_checkboxValue(tester, 'Beta'), isFalse);
      expect(_saveEnabled(tester), isTrue);

      // Emptying the selection disables Save and explains how to remove the
      // folder instead.
      await tester.tap(find.text('Alpha'));
      await tester.pump();
      expect(_checkboxValue(tester, 'Alpha'), isFalse);
      expect(_saveEnabled(tester), isFalse);
      expect(
        find.textContaining('must belong to at least one profile'),
        findsOneWidget,
      );
      expect(await fixture.storedMembership(), <String>{'pa'});
    });

    testWidgets(
        'save persists the new membership, pops, and invalidates the '
        'tracked list', (tester) async {
      final fixture = _DirectoryFixture();
      await fixture.seedProfiles([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      await fixture.seedDirectory(
        path: '/library/dir1',
        profileIds: <String>['pa'],
      );
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: _DirectoryHost(directory: _directory(<String>['pa'])),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final buildsBefore = _DirectoryHost.trackedBuilds;
      _DirectoryHost.trackedBuilds = 0;

      await tester.tap(find.text('open dialog'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Beta'));
      await tester.pump();
      expect(_checkboxValue(tester, 'Beta'), isTrue);

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.byType(DirectoryProfileDialog), findsNothing);
      expect(await fixture.storedMembership(), <String>{'pa', 'pb'});
      expect(fixture.setProfiles.calls, 1);
      // A watcher of the tracked list rebuilt: the save invalidated it.
      expect(_DirectoryHost.trackedBuilds, greaterThan(0));
      expect(buildsBefore, greaterThan(0));
    });

    testWidgets(
        'duplicate saves and selection edits during a pending save are '
        'ignored; the snapshot wins', (tester) async {
      final fixture = _DirectoryFixture();
      await fixture.seedProfiles([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      final entered = Completer<void>();
      final gate = Completer<void>();
      fixture.directoryStore = _GatedDirectoryStore(entered, gate);
      await fixture.seedDirectory(
        path: '/library/dir1',
        profileIds: <String>['pa'],
      );
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await fixture.pumpDialog(tester, container, _directory(<String>['pa']));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await entered.future;

      // While the save is in flight the button stays disabled and repeat
      // taps cannot start a second write.
      expect(_saveEnabled(tester), isFalse);
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();

      // Checkboxes are visibly disabled while saving: onChanged is null so
      // taps cannot even reach the _saving guard.
      for (final name in <String>['Alpha', 'Beta']) {
        final tile = tester.widget<CheckboxListTile>(
          find.byWidgetPredicate(
            (widget) =>
                widget is CheckboxListTile &&
                (widget.title as Text?)?.data == name,
          ),
        );
        expect(tile.onChanged, isNull, reason: name);
      }

      // Selection edits during the save are dropped: the pending write works
      // from the snapshot taken at save time.
      await tester.tap(find.text('Beta'));
      await tester.pump();
      expect(_checkboxValue(tester, 'Beta'), isFalse);
      await tester.tap(find.text('Alpha'));
      await tester.pump();
      expect(_checkboxValue(tester, 'Alpha'), isTrue);

      gate.complete();
      await tester.pumpAndSettle();

      expect(fixture.setProfiles.calls, 1);
      expect(await fixture.storedMembership(), <String>{'pa'});
      expect(find.byType(DirectoryProfileDialog), findsNothing);
    });

    testWidgets('dismiss-mid-save still refreshes the tracked list',
        (tester) async {
      final fixture = _DirectoryFixture();
      await fixture.seedProfiles([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      final entered = Completer<void>();
      final gate = Completer<void>();
      fixture.directoryStore = _GatedDirectoryStore(entered, gate);
      await fixture.seedDirectory(
        path: '/library/dir1',
        profileIds: <String>['pa'],
      );
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: _DirectoryHost(directory: _directory(<String>['pa'])),
          ),
        ),
      );
      await tester.pumpAndSettle();
      _DirectoryHost.trackedBuilds = 0;

      // Open through show() so Cancel dismisses a real dialog route, then
      // start a save and dismiss it while the write is gated.
      await tester.tap(find.text('open dialog'));
      await tester.pumpAndSettle();
      expect(find.byType(DirectoryProfileDialog), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await entered.future;
      expect(_saveEnabled(tester), isFalse);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(DirectoryProfileDialog), findsNothing);

      // The write still lands from its snapshot, and the invalidation goes
      // through the captured container even though the dialog is gone: the
      // library underneath rebuilds instead of showing stale membership.
      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(fixture.setProfiles.calls, 1);
      expect(await fixture.storedMembership(), <String>{'pa'});
      expect(_DirectoryHost.trackedBuilds, greaterThan(0));
    });

    testWidgets('dismissal during a pending save is safe', (tester) async {
      final fixture = _DirectoryFixture();
      await fixture.seedProfiles([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      final entered = Completer<void>();
      final gate = Completer<void>();
      fixture.directoryStore = _GatedDirectoryStore(entered, gate);
      await fixture.seedDirectory(
        path: '/library/dir1',
        profileIds: <String>['pa'],
      );
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await fixture.pumpDialog(tester, container, _directory(<String>['pa']));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await entered.future;

      // Dismiss mid-save. Cancel stays available while Save is guarded.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(DirectoryProfileDialog), findsNothing);
      expect(tester.takeException(), isNull);

      // The write still lands from its snapshot, with no post-dispose use of
      // ref: no invalidate-after-dispose, no setState on an unmounted state.
      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(fixture.setProfiles.calls, 1);
      expect(await fixture.storedMembership(), <String>{'pa'});
    });

    testWidgets(
        'a persistence failure shows a retry snackbar and keeps the dialog '
        'open with save re-enabled', (tester) async {
      final fixture = _DirectoryFixture();
      await fixture.seedProfiles([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      await fixture.seedDirectory(
        path: '/library/dir1',
        profileIds: <String>['pa'],
      );
      final entered = Completer<void>();
      final gate = Completer<void>();
      final container = fixture.container(
        activeId: 'pa',
        extra: <Override>[
          setDirectoryProfilesUseCaseProvider.overrideWithValue(
            _FailingSetDirectoryProfiles(entered, gate),
          ),
        ],
      );
      addTearDown(container.dispose);

      await fixture.pumpDialog(tester, container, _directory(<String>['pa']));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Beta'));
      await tester.pump();
      expect(_checkboxValue(tester, 'Beta'), isTrue);

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await entered.future;
      expect(_saveEnabled(tester), isFalse);

      // The write fails once the gate opens: the generic retry snackbar
      // appears, the dialog stays open, and saving resets so Save works again.
      gate.complete();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.text('Could not save changes. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('simulated storage failure'), findsNothing);
      expect(find.byType(DirectoryProfileDialog), findsOneWidget);
      expect(_saveEnabled(tester), isTrue);
      expect(await fixture.storedMembership(), <String>{'pa'});
    });
  });
}
