import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/error/app_error.dart';
import 'package:media_fast_view/core/services/logging_service.dart';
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

/// Fails the membership write at the storage boundary with a generic error,
/// which the data source wraps into a [PersistenceError]. The dialog keeps
/// running the production use case above it; only the store is faulty.
/// Flip [failPut] after seeding so the fixture row is written normally.
class _FailingPutDirectoryStore extends InMemoryDirectoryCollectionStore {
  bool failPut = false;

  @override
  Future<void> put(DirectoryCollection directory) async {
    if (failPut) {
      throw Exception('simulated storage failure');
    }
    return super.put(directory);
  }
}

/// Gates the write and then fails it at the storage boundary, so a dismissal
/// can land before the late failure surfaces through the real use case.
/// Flip [failPut] after seeding so the fixture row is written normally.
class _GatedFailingDirectoryStore extends InMemoryDirectoryCollectionStore {
  _GatedFailingDirectoryStore(this.entered, this.gate);

  final Completer<void> entered;
  final Completer<void> gate;
  bool failPut = false;

  @override
  Future<DirectoryCollection?> getByPath(String path) async {
    if (!entered.isCompleted) {
      entered.complete();
    }
    await gate.future;
    return super.getByPath(path);
  }

  @override
  Future<void> put(DirectoryCollection directory) async {
    if (failPut) {
      throw Exception('simulated storage failure');
    }
    return super.put(directory);
  }
}

/// Fails the unscoped path lookup at the storage boundary with a generic
/// error, which the data source wraps into a path-bearing [PersistenceError].
class _FailingGetDirectoryStore extends InMemoryDirectoryCollectionStore {
  @override
  Future<DirectoryCollection?> getByPath(String path) async {
    throw Exception('disk read failed');
  }
}

/// Commits the membership through the real use case, then throws a
/// path-bearing non-AppError (like a scope notification failing after the
/// committed write), so the dialog's catch-all arm is observed through a real
/// commit rather than a stubbed outcome.
class _CommittedThenFailingSetDirectoryProfiles
    implements SetDirectoryProfilesUseCase {
  _CommittedThenFailingSetDirectoryProfiles(this._delegate, this.absPath);

  final SetDirectoryProfilesUseCase _delegate;
  final String absPath;

  @override
  Future<void> call(String directoryPath, Set<String> profileIds) async {
    await _delegate(directoryPath, profileIds);
    throw StateError('scope notification failed for $absPath');
  }
}

/// Blocks the unscoped path lookup at a gate and then reports the row
/// missing, so a validation failure can land after dismissal.
class _GatedNullDirectoryStore extends InMemoryDirectoryCollectionStore {
  _GatedNullDirectoryStore(this.entered, this.gate);

  final Completer<void> entered;
  final Completer<void> gate;

  @override
  Future<DirectoryCollection?> getByPath(String path) async {
    if (!entered.isCompleted) {
      entered.complete();
    }
    await gate.future;
    return null;
  }
}

/// Captures log records written through [LoggingService].
class _CapturingLogOutput implements LogOutput {
  final List<String> messages = <String>[];

  @override
  void write(LogLevel level, String message, Map<String, dynamic>? context) {
    messages.add('$level: $message');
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
        trackedDirectoriesProvider.overrideWith((ref) async {
          final rows = await directoryStore.getByProfileId(activeId);
          return <DirectoryEntity>[
            for (final row in rows)
              DirectoryEntity(
                id: row.directoryId,
                path: row.path,
                name: row.name,
                thumbnailPath: row.thumbnailPath,
                tagIds: const <String>[],
                profileIds: List<String>.from(row.profileIds),
                lastModified: row.lastModified,
              ),
          ];
        }),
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
/// the test observes the save-time invalidation through a real rebuild. The
/// tracked line renders the membership read from the real store, so a refresh
/// is visible as changed contents rather than a bare counter.
class _DirectoryHost extends ConsumerWidget {
  const _DirectoryHost({required this.directory});

  final DirectoryEntity directory;
  static int trackedBuilds = 0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracked = ref.watch(trackedDirectoriesProvider);
    trackedBuilds += 1;
    final rendered = tracked.when(
      loading: () => 'loading',
      error: (error, _) => 'error:$error',
      data: (list) => list
          .map((item) => '${item.id}:${item.profileIds.join(',')}')
          .join(';'),
    );
    return Scaffold(
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text('tracked:$rendered'),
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

bool _cancelEnabled(WidgetTester tester) {
  return tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Cancel'))
          .onPressed !=
      null;
}

void main() {
  group('DirectoryProfileDialog', () {
    testWidgets('renders membership and disables save on empty selection', (
      tester,
    ) async {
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

    testWidgets('save persists the new membership, pops, and invalidates the '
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
      _DirectoryHost.trackedBuilds = 0;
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
      expect(find.textContaining('tracked:dir1:pa'), findsOneWidget);
      _DirectoryHost.trackedBuilds = 0;

      await tester.tap(find.text('open dialog'));
      await tester.pumpAndSettle();

      // CHANGED membership: adding Beta is the persisted mutation.
      await tester.tap(find.text('Beta'));
      await tester.pump();
      expect(_checkboxValue(tester, 'Beta'), isTrue);

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.byType(DirectoryProfileDialog), findsNothing);
      expect(await fixture.storedMembership(), <String>{'pa', 'pb'});
      expect(fixture.setProfiles.calls, 1);
      // A watcher of the tracked list rebuilt from a real store read: the
      // save invalidated it and the visible membership changed.
      expect(_DirectoryHost.trackedBuilds, greaterThan(0));
      expect(find.textContaining('tracked:dir1:pa'), findsOneWidget);
      final refreshed = await container.read(trackedDirectoriesProvider.future);
      expect(refreshed, hasLength(1));
      expect(refreshed.first.profileIds, contains('pb'));
      expect(find.textContaining('pb'), findsOneWidget);
    });

    testWidgets('disabled controls during a pending save prevent a second '
        'invocation', (tester) async {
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

      // CHANGED membership submitted: Beta joins before the save starts.
      await tester.tap(find.text('Beta'));
      await tester.pump();
      expect(_checkboxValue(tester, 'Beta'), isTrue);

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await entered.future;
      await tester.pump();

      // While the save is in flight the Save button stays disabled and repeat
      // taps cannot start a second write.
      expect(_saveEnabled(tester), isFalse);
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      expect(fixture.setProfiles.calls, 1);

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
      // Cancel is disabled while saving so the pending write cannot be
      // confused with a discarded edit.
      expect(_cancelEnabled(tester), isFalse);

      // Selection edits during the save are dropped: the pending write works
      // from the snapshot taken at save time.
      await tester.tap(find.text('Beta'));
      await tester.pump();
      expect(_checkboxValue(tester, 'Beta'), isTrue);
      await tester.tap(find.text('Alpha'));
      await tester.pump();
      expect(_checkboxValue(tester, 'Alpha'), isTrue);

      gate.complete();
      await tester.pumpAndSettle();

      expect(fixture.setProfiles.calls, 1);
      expect(await fixture.storedMembership(), <String>{'pa', 'pb'});
      expect(find.byType(DirectoryProfileDialog), findsNothing);
    });

    testWidgets('cancel is disabled while saving; dismissing mid-save still '
        'refreshes the tracked list', (tester) async {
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
      _DirectoryHost.trackedBuilds = 0;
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

      // Open through show() so dismissal pops a real dialog route.
      await tester.tap(find.text('open dialog'));
      await tester.pumpAndSettle();
      expect(find.byType(DirectoryProfileDialog), findsOneWidget);

      // CHANGED membership: the pending write adds Beta.
      await tester.tap(find.text('Beta'));
      await tester.pump();
      expect(_checkboxValue(tester, 'Beta'), isTrue);

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await entered.future;
      await tester.pump();
      expect(_saveEnabled(tester), isFalse);
      expect(_cancelEnabled(tester), isFalse);

      // Cancel is disabled, so dismiss through the route itself: the write
      // must still land from its snapshot with no disposed-ref use.
      Navigator.of(tester.element(find.byType(DirectoryProfileDialog))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(DirectoryProfileDialog), findsNothing);

      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(fixture.setProfiles.calls, 1);
      expect(await fixture.storedMembership(), <String>{'pa', 'pb'});
      expect(_DirectoryHost.trackedBuilds, greaterThan(0));
      final refreshed = await container.read(trackedDirectoriesProvider.future);
      expect(refreshed.first.profileIds, contains('pb'));
    });

    testWidgets(
      'a late persistence failure after dismissal still logs instead of '
      'throwing',
      (tester) async {
        final fixture = _DirectoryFixture();
        await fixture.seedProfiles([
          _profile('pa', 'Alpha'),
          _profile('pb', 'Beta'),
        ]);
        final entered = Completer<void>();
        final gate = Completer<void>();
        final failingStore = _GatedFailingDirectoryStore(entered, gate);
        fixture.directoryStore = failingStore;
        await fixture.seedDirectory(
          path: '/library/dir1',
          profileIds: <String>['pa'],
        );
        failingStore.failPut = true;
        final container = fixture.container(activeId: 'pa');
        addTearDown(container.dispose);
        final logs = _CapturingLogOutput();
        LoggingService.instance.addOutput(logs);
        addTearDown(() => LoggingService.instance.removeOutput(logs));

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: _DirectoryHost(directory: _directory(<String>['pa'])),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('open dialog'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Beta'));
        await tester.pump();

        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump();
        await entered.future;
        await tester.pump();

        // Dismiss before the gated write fails: no snackbar can show, but the
        // failure must still be logged and must not throw.
        Navigator.of(tester.element(find.byType(DirectoryProfileDialog))).pop();
        await tester.pumpAndSettle();

        gate.complete();
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          logs.messages.any(
            (message) => message.contains('simulated storage failure'),
          ),
          isTrue,
        );
        // Nothing persisted: the write failed below the real use case.
        expect(await fixture.storedMembership(), <String>{'pa'});
      },
    );

    testWidgets(
      'a persistence failure below the use case shows a retry snackbar '
      'and keeps the dialog open with save re-enabled',
      (tester) async {
        final fixture = _DirectoryFixture();
        await fixture.seedProfiles([
          _profile('pa', 'Alpha'),
          _profile('pb', 'Beta'),
        ]);
        final failingStore = _FailingPutDirectoryStore();
        fixture.directoryStore = failingStore;
        await fixture.seedDirectory(
          path: '/library/dir1',
          profileIds: <String>['pa'],
        );
        failingStore.failPut = true;
        final container = fixture.container(activeId: 'pa');
        addTearDown(container.dispose);
        final logs = _CapturingLogOutput();
        LoggingService.instance.addOutput(logs);
        addTearDown(() => LoggingService.instance.removeOutput(logs));

        await fixture.pumpDialog(tester, container, _directory(<String>['pa']));
        await tester.pumpAndSettle();

        // CHANGED membership: Beta joins, so the write path is exercised (the
        // early-out cannot mask a broken write).
        await tester.tap(find.text('Beta'));
        await tester.pump();
        expect(_checkboxValue(tester, 'Beta'), isTrue);

        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();

        // The storage failure below the real use case surfaces generically: the
        // dialog stays open, saving resets so Save works again.
        expect(tester.takeException(), isNull);
        expect(
          find.text('Could not save changes. Please try again.'),
          findsOneWidget,
        );
        expect(find.text('simulated storage failure'), findsNothing);
        expect(find.byType(DirectoryProfileDialog), findsOneWidget);
        expect(_saveEnabled(tester), isTrue);
        expect(_cancelEnabled(tester), isTrue);
        expect(await fixture.storedMembership(), <String>{'pa'});
        expect(
          logs.messages.any(
            (message) => message.contains('simulated storage failure'),
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'a missing-directory validation failure logs a redacted path and '
      'keeps the full message in the snackbar',
      (tester) async {
        final fixture = _DirectoryFixture();
        await fixture.seedProfiles([
          _profile('pa', 'Alpha'),
          _profile('pb', 'Beta'),
        ]);
        // No directory row is seeded: the save below runs the real use case
        // against the real (empty) store and fails its missing-row validation.
        final container = fixture.container(activeId: 'pa');
        addTearDown(container.dispose);
        final logs = _CapturingLogOutput();
        LoggingService.instance.addOutput(logs);
        addTearDown(() => LoggingService.instance.removeOutput(logs));

        // A non-empty selection keeps Save enabled; the failure comes from the
        // missing row, not the empty-selection guard.
        await fixture.pumpDialog(tester, container, _directory(<String>['pa']));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();

        // The validation failure is reported in place: the dialog stays open
        // with saving reset, so the user can retry.
        expect(tester.takeException(), isNull);
        expect(find.byType(DirectoryProfileDialog), findsOneWidget);
        expect(_saveEnabled(tester), isTrue);
        // The user-facing message keeps the full path ...
        expect(
          find.text('No directory in the library at /library/dir1'),
          findsOneWidget,
        );
        // ... while the log carries only the basename, never the absolute path.
        expect(
          logs.messages.any(
            (message) =>
                message.contains('Directory profiles validation failed') &&
                message.contains('dir1'),
          ),
          isTrue,
        );
        expect(
          logs.messages.any((message) => message.contains('/library/dir1')),
          isFalse,
        );
      },
    );

    testWidgets('a duplicate-id row proceeds to the normalising write', (
      tester,
    ) async {
      final fixture = _DirectoryFixture();
      await fixture.seedProfiles([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      // A duplicates-bearing row: not producible by current writers, but the
      // early-out must not treat it as unchanged.
      await fixture.seedDirectory(
        path: '/library/dir1',
        profileIds: <String>['pa', 'pa'],
      );
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await fixture.pumpDialog(tester, container, _directory(<String>['pa']));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(DirectoryProfileDialog), findsNothing);
      final row = await fixture.directoryStore.getByDirectoryId('dir1');
      expect(row!.profileIds, <String>['pa']);
    });

    testWidgets(
      'a store read failure redacts the absolute path from logs while the '
      'retry snackbar stays user-visible',
      (tester) async {
        final fixture = _DirectoryFixture();
        await fixture.seedProfiles([
          _profile('pa', 'Alpha'),
          _profile('pb', 'Beta'),
        ]);
        // The read itself throws below the real use case: the data source wraps
        // it as 'Failed to load directory at <absolute path>: ...'.
        fixture.directoryStore = _FailingGetDirectoryStore();
        final container = fixture.container(activeId: 'pa');
        addTearDown(container.dispose);
        final logs = _CapturingLogOutput();
        LoggingService.instance.addOutput(logs);
        addTearDown(() => LoggingService.instance.removeOutput(logs));

        const absPath = '/Users/tester/My Photos/dir1';
        final directory = DirectoryEntity(
          id: 'dir1',
          path: absPath,
          name: 'dir1',
          thumbnailPath: null,
          tagIds: const <String>[],
          profileIds: const <String>['pa'],
          lastModified: DateTime(2024, 1, 1),
        );
        await fixture.pumpDialog(tester, container, directory);
        await tester.pumpAndSettle();

        // CHANGED membership so the write path (and its leading read) runs.
        await tester.tap(find.text('Beta'));
        await tester.pump();

        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();

        // The persistence arm redacts like the validation arm: the absolute
        // path never lands in device logs. (The persistence snackbar is
        // intentionally generic — storage detail stays internal — so the
        // user-visible half here is the retry snackbar itself; the full path in
        // the snackbar is covered by the validation-failure tests.)
        expect(tester.takeException(), isNull);
        expect(
          find.text('Could not save changes. Please try again.'),
          findsOneWidget,
        );
        expect(find.byType(DirectoryProfileDialog), findsOneWidget);
        expect(_saveEnabled(tester), isTrue);
        expect(
          logs.messages.any(
            (message) =>
                message.contains('Directory profiles save failed') &&
                message.contains('dir1'),
          ),
          isTrue,
        );
        expect(
          logs.messages.any((message) => message.contains(absPath)),
          isFalse,
        );
      },
    );

    testWidgets('a duplicates-bearing row with equal lengths still writes the '
        'normalised set', (tester) async {
      final fixture = _DirectoryFixture();
      await fixture.seedProfiles([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
        _profile('pc', 'Gamma'),
      ]);
      // Stored list length (3) equals the requested set size (3), but the
      // sets differ: the old list-length guard would have dropped Gamma.
      await fixture.seedDirectory(
        path: '/library/dir1',
        profileIds: <String>['pa', 'pb', 'pa'],
      );
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await fixture.pumpDialog(
        tester,
        container,
        _directory(<String>['pa', 'pb', 'pa']),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Gamma'));
      await tester.pump();

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(DirectoryProfileDialog), findsNothing);
      // Exactly one membership write, and the row is normalised.
      expect(fixture.setProfiles.calls, 1);
      final row = await fixture.directoryStore.getByDirectoryId('dir1');
      expect(row!.profileIds, <String>['pa', 'pb', 'pc']);
    });

    testWidgets(
      'a validation failure with a spaced path keeps the full path in the '
      'snackbar but only the basename in logs',
      (tester) async {
        final fixture = _DirectoryFixture();
        await fixture.seedProfiles([
          _profile('pa', 'Alpha'),
          _profile('pb', 'Beta'),
        ]);
        // No directory row is seeded: the save runs the real use case against
        // the real (empty) store and fails its missing-row validation.
        final container = fixture.container(activeId: 'pa');
        addTearDown(container.dispose);
        final logs = _CapturingLogOutput();
        LoggingService.instance.addOutput(logs);
        addTearDown(() => LoggingService.instance.removeOutput(logs));

        const absPath = '/Users/me/My Photos/dir1';
        final directory = DirectoryEntity(
          id: 'dir1',
          path: absPath,
          name: 'dir1',
          thumbnailPath: null,
          tagIds: const <String>[],
          profileIds: const <String>['pa'],
          lastModified: DateTime(2024, 1, 1),
        );
        await fixture.pumpDialog(tester, container, directory);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(DirectoryProfileDialog), findsOneWidget);
        // The user-facing message keeps the full spaced path ...
        expect(
          find.text('No directory in the library at $absPath'),
          findsOneWidget,
        );
        // ... while the log carries only the basename.
        expect(
          logs.messages.any(
            (message) =>
                message.contains('Directory profiles validation failed') &&
                message.contains('dir1'),
          ),
          isTrue,
        );
        expect(
          logs.messages.any((message) => message.contains(absPath)),
          isFalse,
        );
      },
    );

    testWidgets(
      'a validation failure with a drive-letter path redacts the log but '
      'not the snackbar',
      (tester) async {
        final fixture = _DirectoryFixture();
        await fixture.seedProfiles([
          _profile('pa', 'Alpha'),
          _profile('pb', 'Beta'),
        ]);
        final container = fixture.container(activeId: 'pa');
        addTearDown(container.dispose);
        final logs = _CapturingLogOutput();
        LoggingService.instance.addOutput(logs);
        addTearDown(() => LoggingService.instance.removeOutput(logs));

        const absPath = r'C:\Users\me\Library\dir1';
        final directory = DirectoryEntity(
          id: 'dir1',
          path: absPath,
          name: 'dir1',
          thumbnailPath: null,
          tagIds: const <String>[],
          profileIds: const <String>['pa'],
          lastModified: DateTime(2024, 1, 1),
        );
        await fixture.pumpDialog(tester, container, directory);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.text('No directory in the library at $absPath'),
          findsOneWidget,
        );
        expect(
          logs.messages.any(
            (message) =>
                message.contains('Directory profiles validation failed') &&
                message.contains('dir1'),
          ),
          isTrue,
        );
        expect(
          logs.messages.any((message) => message.contains(absPath)),
          isFalse,
        );
      },
    );

    testWidgets(
      'a validation failure after dismissal still logs the redacted path',
      (tester) async {
        final fixture = _DirectoryFixture();
        await fixture.seedProfiles([
          _profile('pa', 'Alpha'),
          _profile('pb', 'Beta'),
        ]);
        final entered = Completer<void>();
        final gate = Completer<void>();
        fixture.directoryStore = _GatedNullDirectoryStore(entered, gate);
        // No directory row is seeded: the gated read reports the row missing.
        _DirectoryHost.trackedBuilds = 0;
        final container = fixture.container(activeId: 'pa');
        addTearDown(container.dispose);
        final logs = _CapturingLogOutput();
        LoggingService.instance.addOutput(logs);
        addTearDown(() => LoggingService.instance.removeOutput(logs));

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: _DirectoryHost(directory: _directory(<String>['pa'])),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('open dialog'));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump();
        await entered.future;
        await tester.pump();

        // Dismiss before the gated read fails: no snackbar can show, but the
        // redacted validation failure must still be logged without throwing.
        Navigator.of(tester.element(find.byType(DirectoryProfileDialog))).pop();
        await tester.pumpAndSettle();

        gate.complete();
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          logs.messages.any(
            (message) =>
                message.contains('Directory profiles validation failed') &&
                message.contains('dir1'),
          ),
          isTrue,
        );
        expect(
          logs.messages.any((message) => message.contains('/library/dir1')),
          isFalse,
        );
      },
    );

    testWidgets('a non-AppError after a committed write logs at error, shows a '
        'retry snackbar, and still invalidates', (tester) async {
      final fixture = _DirectoryFixture();
      await fixture.seedProfiles([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      await fixture.seedDirectory(
        path: '/library/dir1',
        profileIds: <String>['pa'],
      );
      const absPath = '/Users/me/My Photos/dir1';
      _DirectoryHost.trackedBuilds = 0;
      final container = fixture.container(
        activeId: 'pa',
        extra: <Override>[
          setDirectoryProfilesUseCaseProvider.overrideWithValue(
            _CommittedThenFailingSetDirectoryProfiles(
              fixture.setProfiles,
              absPath,
            ),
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
          child: MaterialApp(
            home: _DirectoryHost(directory: _directory(<String>['pa'])),
          ),
        ),
      );
      await tester.pumpAndSettle();
      _DirectoryHost.trackedBuilds = 0;

      await tester.tap(find.text('open dialog'));
      await tester.pumpAndSettle();

      // CHANGED membership so the write path commits before the late throw.
      await tester.tap(find.text('Beta'));
      await tester.pump();

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      // The membership committed before the late non-AppError ...
      expect(await fixture.storedMembership(), <String>{'pa', 'pb'});
      expect(fixture.setProfiles.calls, 1);
      // ... so the dialog reports generically and stays open with Save live.
      expect(tester.takeException(), isNull);
      expect(
        find.text('Could not save changes. Please try again.'),
        findsOneWidget,
      );
      expect(find.byType(DirectoryProfileDialog), findsOneWidget);
      expect(_saveEnabled(tester), isTrue);
      expect(_cancelEnabled(tester), isTrue);
      // The catch-all logs at error with the runtime type and only the
      // basename, never the absolute path.
      expect(
        logs.messages.any(
          (message) =>
              message.startsWith('LogLevel.error') &&
              message.contains('Directory profiles save failed') &&
              message.contains('StateError') &&
              message.contains('dir1'),
        ),
        isTrue,
      );
      expect(
        logs.messages.any((message) => message.contains(absPath)),
        isFalse,
      );
      // ... and still refreshes the tracked list through the captured
      // container even though the save reported failure: a fresh read sees
      // the committed membership instead of the stale cached list.
      expect(_DirectoryHost.trackedBuilds, greaterThan(0));
      final refreshed = await container.read(trackedDirectoriesProvider.future);
      expect(refreshed, hasLength(1));
      expect(refreshed.first.profileIds, contains('pb'));
    });
  });
}
