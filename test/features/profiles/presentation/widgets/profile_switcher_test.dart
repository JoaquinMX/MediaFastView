import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/profiles/data/active_profile_store.dart';
import 'package:media_fast_view/features/profiles/data/isar/isar_profile_data_source.dart';
import 'package:media_fast_view/features/profiles/data/isar/profile_collection.dart';
import 'package:media_fast_view/features/profiles/data/models/profile_model.dart';
import 'package:media_fast_view/features/profiles/data/repositories/profile_repository_impl.dart';
import 'package:media_fast_view/features/profiles/domain/entities/profile_entity.dart';
import 'package:media_fast_view/features/profiles/domain/repositories/profile_repository.dart';
import 'package:media_fast_view/features/profiles/domain/use_cases/create_profile_use_case.dart';
import 'package:media_fast_view/features/profiles/domain/use_cases/get_profiles_use_case.dart';
import 'package:media_fast_view/features/profiles/domain/use_cases/rename_profile_use_case.dart';
import 'package:media_fast_view/features/profiles/presentation/widgets/profile_switcher.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/profile_providers.dart';

import '../../../../helpers/in_memory_isar_stores.dart';

/// In-memory [ActiveProfileStore] so `switchTo` never reaches
/// SharedPreferences in tests.
class _MemoryActiveProfileStore extends ActiveProfileStore {
  String? stored;

  @override
  Future<String?> read() async => stored;

  @override
  Future<void> write(String profileId) async {
    stored = profileId;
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

class _SwitcherFixture {
  final database = FakeIsarDatabase();
  final profileStore = InMemoryProfileCollectionStore();
  final activeStore = _MemoryActiveProfileStore();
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
        createProfileUseCaseProvider.overrideWithValue(
          CreateProfileUseCase(repository),
        ),
        renameProfileUseCaseProvider.overrideWithValue(
          RenameProfileUseCase(repository),
        ),
        ...extra,
      ],
    );
  }

  Future<void> pump(
    WidgetTester tester,
    ProviderContainer container,
    Widget child,
  ) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(body: Center(child: child)),
        ),
      ),
    );
  }
}

List<String> _menuProfileNames(WidgetTester tester) {
  final items = tester.widgetList(
    find.byWidgetPredicate((widget) => widget is CheckedPopupMenuItem),
  );
  return <String>[
    for (final item in items)
      ((item as CheckedPopupMenuItem).child! as Text).data!,
  ];
}

String? _checkedMenuName(WidgetTester tester) {
  final items = tester.widgetList(
    find.byWidgetPredicate((widget) => widget is CheckedPopupMenuItem),
  );
  for (final item in items) {
    final typed = item as CheckedPopupMenuItem;
    if (typed.checked == true) {
      return (typed.child! as Text).data;
    }
  }
  return null;
}

Future<void> _openMenu(WidgetTester tester) async {
  await tester.tap(find.byType(ProfileSwitcher));
  await tester.pumpAndSettle();
}

Future<void> _dismissMenu(WidgetTester tester) async {
  await tester.tapAt(const Offset(1, 1));
  await tester.pumpAndSettle();
}

void main() {
  group('ProfileSwitcher', () {
    testWidgets('shows the fallback title while loading, then the active name',
        (tester) async {
      final fixture = _SwitcherFixture();
      await fixture.seed([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await fixture.pump(
        tester,
        container,
        const ProfileSwitcher(fallbackTitle: 'Library'),
      );

      // First frame, before the real future resolves.
      expect(find.text('Library'), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Library'), findsNothing);
    });

    testWidgets('falls back to the fallback title on load error',
        (tester) async {
      final fixture = _SwitcherFixture();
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

      await fixture.pump(
        tester,
        container,
        const ProfileSwitcher(fallbackTitle: 'Library'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Library'), findsOneWidget);
    });

    testWidgets('same-id rename updates the closed state without new identity',
        (tester) async {
      final fixture = _SwitcherFixture();
      await fixture.seed([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await fixture.pump(
        tester,
        container,
        const ProfileSwitcher(fallbackTitle: 'Library'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);

      // Rename through the real use case, then refresh like the dialog does.
      await container.read(renameProfileUseCaseProvider)('pa', 'Alpha2');
      container.invalidate(profilesProvider);
      await tester.pumpAndSettle();

      // The closed button must not go stale: ProfileEntity.== compares ids
      // only, which is why the widget selects the rendered name string.
      expect(find.text('Alpha2'), findsOneWidget);
      expect(find.text('Alpha'), findsNothing);

      final stored = await fixture.profileStore.getAll();
      expect(stored, hasLength(2));
      expect(
        stored.firstWhere((row) => row.profileId == 'pa').name,
        'Alpha2',
      );
    });

    testWidgets('menu opens with fresh names, order and checkmarks',
        (tester) async {
      final fixture = _SwitcherFixture();
      await fixture.seed([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await fixture.pump(
        tester,
        container,
        const ProfileSwitcher(fallbackTitle: 'Library'),
      );
      await tester.pumpAndSettle();

      await _openMenu(tester);
      expect(_menuProfileNames(tester), <String>['Alpha', 'Beta']);
      expect(_checkedMenuName(tester), 'Alpha');
      await _dismissMenu(tester);
      expect(find.text('Alpha'), findsOneWidget);

      // Mutate everything behind the closed menu: rename, reorder, switch.
      await container.read(renameProfileUseCaseProvider)('pa', 'Alpha2');
      await fixture.repository.saveProfile(_profile('pa', 'Alpha2', 1));
      await fixture.repository.saveProfile(_profile('pb', 'Beta', 0));
      await container.read(activeProfileIdProvider.notifier).switchTo('pb');
      container.invalidate(profilesProvider);
      await tester.pumpAndSettle();

      // The closed state follows without any menu having been opened.
      expect(find.text('Beta'), findsOneWidget);
      expect(fixture.activeStore.stored, 'pb');

      // itemBuilder runs at open time, so the menu shows the fresh list.
      await _openMenu(tester);
      expect(_menuProfileNames(tester), <String>['Beta', 'Alpha2']);
      expect(_checkedMenuName(tester), 'Beta');
    });

    testWidgets(
        'closed state stays stable across list-only churn and follows '
        'the active name', (tester) async {
      final fixture = _SwitcherFixture();
      await fixture.seed([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await fixture.pump(
        tester,
        container,
        const ProfileSwitcher(fallbackTitle: 'Library'),
      );
      await tester.pumpAndSettle();

      // Store churn with no refresh is invisible: the closed state performs
      // no eager list read of its own.
      await fixture.repository.saveProfile(_profile('pb', 'Beta2', 1));
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);

      // Renaming an unrelated profile through the real path leaves the
      // closed state on the active name; the menu picks the rename up lazily.
      await container.read(renameProfileUseCaseProvider)('pb', 'Beta2');
      final gamma = await container.read(createProfileUseCaseProvider)('Gamma');
      container.invalidate(profilesProvider);
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);

      await _openMenu(tester);
      expect(
        _menuProfileNames(tester),
        <String>['Alpha', 'Beta2', 'Gamma'],
      );
      expect(_checkedMenuName(tester), 'Alpha');
      await _dismissMenu(tester);

      // Reordering behind the closed menu is reflected on the next open.
      await fixture.repository.saveProfile(_profile('pb', 'Beta2', 0));
      await fixture.repository.saveProfile(_profile('pa', 'Alpha', 1));
      await fixture.repository.saveProfile(gamma.copyWith(sortOrder: 2));
      container.invalidate(profilesProvider);
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);

      await _openMenu(tester);
      expect(
        _menuProfileNames(tester),
        <String>['Beta2', 'Alpha', 'Gamma'],
      );
      await _dismissMenu(tester);
    });

    testWidgets(
        'load error keeps the fallback text and exposes an unavailable '
        'affordance', (tester) async {
      final fixture = _SwitcherFixture();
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

      await fixture.pump(
        tester,
        container,
        const ProfileSwitcher(fallbackTitle: 'Library'),
      );
      await tester.pumpAndSettle();

      // The fallback text is unchanged, with a non-tappable unavailable
      // signal beside it instead of a switcher menu.
      expect(find.text('Library'), findsOneWidget);
      expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
      expect(find.byTooltip('Switch profile'), findsNothing);
      final icon = tester.widget<Icon>(find.byIcon(Icons.cloud_off_outlined));
      expect(icon.semanticLabel, 'Profiles unavailable');
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              (widget.properties.label ?? '').contains(
                'profiles unavailable',
              ),
          description: 'unavailable semantics',
        ),
        findsOneWidget,
      );
    });

    testWidgets(
        'missing active profile keeps the fallback text and exposes an '
        'unavailable affordance', (tester) async {
      final fixture = _SwitcherFixture();
      await fixture.seed([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      final container = fixture.container(activeId: 'px');
      addTearDown(container.dispose);

      await fixture.pump(
        tester,
        container,
        const ProfileSwitcher(fallbackTitle: 'Library'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Library'), findsOneWidget);
      expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
      expect(find.byTooltip('Switch profile'), findsNothing);
      final missingIcon = tester.widget<Icon>(
        find.byIcon(Icons.cloud_off_outlined),
      );
      expect(missingIcon.semanticLabel, 'Profiles unavailable');
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              (widget.properties.label ?? '').contains(
                'profiles unavailable',
              ),
          description: 'unavailable semantics',
        ),
        findsOneWidget,
      );
    });

    testWidgets('loading keeps the bare fallback with no menu yet',
        (tester) async {
      final fixture = _SwitcherFixture();
      await fixture.seed([
        _profile('pa', 'Alpha'),
        _profile('pb', 'Beta'),
      ]);
      final container = fixture.container(activeId: 'pa');
      addTearDown(container.dispose);

      await fixture.pump(
        tester,
        container,
        const ProfileSwitcher(fallbackTitle: 'Library'),
      );

      expect(find.text('Library'), findsOneWidget);
      expect(find.byIcon(Icons.cloud_off_outlined), findsNothing);

      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);
    });
  });
}
