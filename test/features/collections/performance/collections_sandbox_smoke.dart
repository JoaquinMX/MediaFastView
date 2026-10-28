import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/profiles/data/active_profile_store.dart';
import 'package:media_fast_view/features/profiles/domain/profile_bootstrap.dart';
import 'package:media_fast_view/main.dart' show MyApp;
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Runs the real application against a dedicated manual-verification database.
///
/// Never opens the normal library or changes its active-profile preference.
/// The stable QA directory deliberately survives restart checks.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final support = await getApplicationSupportDirectory();
  final directory = Directory(p.join(support.path, 'CollectionsSandboxQA'));
  await directory.create(recursive: true);
  final database = IsarDatabase(
    schemas: isarCollectionSchemas,
    name: 'collections_sandbox_qa',
    directoryResolver: () async => directory,
    migrate: runIsarMigrations,
  );
  const store = _QaActiveProfileStore();
  final activeProfileId = await ProfileBootstrap(
    database: database,
    store: store,
  ).resolve();
  runApp(
    ProviderScope(
      overrides: <Override>[
        isarDatabaseProvider.overrideWithValue(database),
        activeProfileStoreProvider.overrideWithValue(store),
        activeProfileIdProvider.overrideWith(
          () => ActiveProfileIdNotifier(activeProfileId),
        ),
      ],
      child: const MyApp(),
    ),
  );
}

final class _QaActiveProfileStore extends ActiveProfileStore {
  const _QaActiveProfileStore();

  static const _key = 'collections_sandbox_qa_active_profile';

  @override
  Future<String?> read() async =>
      (await SharedPreferences.getInstance()).getString(_key);

  @override
  Future<void> write(String profileId) async {
    await (await SharedPreferences.getInstance()).setString(_key, profileId);
  }
}
