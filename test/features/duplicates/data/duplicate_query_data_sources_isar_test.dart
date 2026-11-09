import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/dismissed_group_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/image_lookup_history_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/isar/dismissed_duplicate_group_collection.dart';
import 'package:media_fast_view/features/duplicates/data/isar/image_lookup_history_collection.dart';

/// Candidates for the bundled macOS Isar core. The repo-relative path works
/// after `pod install`; an explicit failure (never a skip) surfaces when it
/// is missing. `ISAR_CORE_PATH` overrides for custom layouts.
String _resolveIsarCorePath() {
  final override = Platform.environment['ISAR_CORE_PATH'];
  if (override != null && File(override).existsSync()) {
    return File(override).absolute.path;
  }
  const candidates = <String>[
    'macos/Flutter/ephemeral/.symlinks/plugins/'
        'isar_flutter_libs/macos/libisar.dylib',
  ];
  for (final candidate in candidates) {
    if (File(candidate).existsSync()) {
      return File(candidate).absolute.path;
    }
  }
  throw StateError(
    'No Isar core library found; set ISAR_CORE_PATH. '
    'Tried: ${candidates.join(', ')}',
  );
}

const _schemas = <CollectionSchema<dynamic>>[
  ImageLookupHistoryCollectionSchema,
  DismissedDuplicateGroupCollectionSchema,
];

Future<IsarDatabase> _openDatabase(Directory directory, String name) async {
  final database = IsarDatabase(
    schemas: _schemas,
    name: name,
    directoryResolver: () async => directory,
  );
  await database.open();
  return database;
}

ImageLookupHistoryCollection _historyRow(
  String sessionId,
  String profileId,
  int day,
) {
  // Representative payload: a small but non-trivial serialized snapshot so the
  // scoped reads prove they hydrate exactly the requested profile's rows.
  final payload =
      '{"sessionId":"$sessionId","results":[{"matches":[{"distance":3}]}'
      ',"padding":"${'x' * 512}"}';
  return ImageLookupHistoryCollection(
    sessionId: sessionId,
    profileId: profileId,
    createdAt: DateTime.utc(2025, 3, day),
    payloadJson: payload,
  );
}

void main() {
  setUpAll(() async {
    final corePath = _resolveIsarCorePath();
    await Isar.initializeIsarCore(
      libraries: <Abi, String>{
        Abi.macosArm64: corePath,
        Abi.macosX64: corePath,
      },
    );
  });

  test(
    'history reads only the requested profile newest first',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'duplicate-history-scoped-',
      );
      final database = await _openDatabase(directory, 'scoped_history_read');
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final history = IsarImageLookupHistoryDataSource(database);

      await history.put(_historyRow('a-1', 'profile-a', 1));
      await history.put(_historyRow('a-2', 'profile-a', 2));
      await history.put(_historyRow('a-3', 'profile-a', 3));
      await history.put(_historyRow('b-1', 'profile-b', 9));

      final rows = await history.getForProfile('profile-a');

      expect(
        rows.map((row) => row.sessionId).toList(),
        <String>['a-3', 'a-2', 'a-1'],
      );
      expect(
        rows.map((row) => row.profileId).toSet(),
        <String>{'profile-a'},
      );
      for (var i = 0; i + 1 < rows.length; i++) {
        expect(
          rows[i].createdAt.isAfter(rows[i + 1].createdAt),
          isTrue,
          reason: 'rows must be newest-first',
        );
      }
      // The persisted rows really are there: full-table count pins the write.
      final stored = await database.instance
          .collection<ImageLookupHistoryCollection>()
          .count();
      expect(stored, 4);
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'clearing one profile preserves other profiles and global history access',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'duplicate-history-clear-',
      );
      var database = await _openDatabase(directory, 'scoped_history_clear');
      final openDatabases = <IsarDatabase>[database];
      addTearDown(() async {
        for (final open in openDatabases) {
          await open.close();
        }
        await directory.delete(recursive: true);
      });

      Future<void> seed() async {
        final history = IsarImageLookupHistoryDataSource(database);
        await history.put(_historyRow('a-1', 'profile-a', 1));
        await history.put(_historyRow('a-2', 'profile-a', 2));
        await history.put(_historyRow('b-1', 'profile-b', 3));
      }

      await seed();
      await IsarImageLookupHistoryDataSource(database).clearProfile('profile-a');

      final history = IsarImageLookupHistoryDataSource(database);
      expect(await history.getForProfile('profile-a'), isEmpty);
      expect(
        (await history.getForProfile('profile-b'))
            .map((row) => row.sessionId)
            .toList(),
        <String>['b-1'],
      );
      final globalRows =
          await (history as ImageLookupHistoryAllRowsDataSource).getAll();
      expect(
        globalRows.map((row) => row.sessionId).toList(),
        <String>['b-1'],
      );

      // Reopen the same files: the scoped delete must have survived, and the
      // untouched profile must still be intact.
      await database.close();
      database = await _openDatabase(directory, 'scoped_history_clear');
      openDatabases.add(database);
      final reopened = IsarImageLookupHistoryDataSource(database);
      expect(await reopened.getForProfile('profile-a'), isEmpty);
      expect(
        (await reopened.getForProfile('profile-b'))
            .map((row) => row.sessionId)
            .toList(),
        <String>['b-1'],
      );
      expect(
        (reopened as ImageLookupHistoryAllRowsDataSource)
            .getAll()
            .then((rows) => rows.map((row) => row.sessionId).toList()),
        completion(<String>['b-1']),
      );
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'scoped dismissals return only requested persisted signatures',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'duplicate-dismissed-scoped-',
      );
      final database = await _openDatabase(directory, 'scoped_dismissals');
      final openDatabases = <IsarDatabase>[database];
      addTearDown(() async {
        for (final open in openDatabases) {
          await open.close();
        }
        await directory.delete(recursive: true);
      });
      final dismissals = IsarDismissedGroupDataSource(database);

      await dismissals.add('sig-alpha');
      await dismissals.add('sig-beta');
      await dismissals.add('sig-gamma');

      final lookup = dismissals as DismissedGroupLookupDataSource;
      expect(
        await lookup.getMatchingSignatures(
          const <String>['sig-alpha', 'sig-missing', 'sig-gamma'],
        ),
        <String>{'sig-alpha', 'sig-gamma'},
      );
      // The existing full-read interface is unchanged and still sees all rows.
      expect(
        await dismissals.getSignatures(),
        <String>{'sig-alpha', 'sig-beta', 'sig-gamma'},
      );
      // Persisted across reopen.
      await database.close();
      final reopenedDatabase = await _openDatabase(
        directory,
        'scoped_dismissals',
      );
      openDatabases.add(reopenedDatabase);
      final reopened = IsarDismissedGroupDataSource(reopenedDatabase);
      expect(
        await (reopened as DismissedGroupLookupDataSource).getMatchingSignatures(
          const <String>['sig-beta', 'sig-missing'],
        ),
        <String>{'sig-beta'},
      );
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'empty scoped dismissal lookup returns empty',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'duplicate-dismissed-empty-',
      );
      final database = await _openDatabase(directory, 'scoped_dismissals_empty');
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final dismissals = IsarDismissedGroupDataSource(database);
      await dismissals.add('sig-present');

      final lookup = dismissals as DismissedGroupLookupDataSource;
      expect(
        await lookup.getMatchingSignatures(const <String>[]),
        isEmpty,
      );
      expect(
        await lookup.getMatchingSignatures(const <String>['sig-absent']),
        isEmpty,
      );
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'malformed payloads and missing references do not break scoped reads',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'duplicate-history-malformed-',
      );
      final database = await _openDatabase(directory, 'scoped_history_malformed');
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final history = IsarImageLookupHistoryDataSource(database);

      // A payload referencing a file that no longer exists, plus rows whose
      // payloads are not valid JSON: scoped reads never parse payloadJson,
      // so every row must round-trip untouched.
      final stale = await Directory.systemTemp.createTemp(
        'duplicate-history-gone-',
      );
      final gonePath = '${stale.path}/vanished.jpg';
      await File(gonePath).writeAsString('x');
      await stale.delete(recursive: true);
      await history.put(
        ImageLookupHistoryCollection(
          sessionId: 'good-1',
          profileId: 'profile-a',
          createdAt: DateTime.utc(2025, 3, 4),
          payloadJson: '{"sessionId":"good-1","files":["$gonePath"]}',
        ),
      );
      await history.put(
        ImageLookupHistoryCollection(
          sessionId: 'bad-1',
          profileId: 'profile-a',
          createdAt: DateTime.utc(2025, 3, 5),
          payloadJson: 'not-json{{{',
        ),
      );
      await history.put(
        ImageLookupHistoryCollection(
          sessionId: 'bad-other',
          profileId: 'profile-b',
          createdAt: DateTime.utc(2025, 3, 6),
          payloadJson: '{"truncated": tru',
        ),
      );

      final rows = await history.getForProfile('profile-a');
      expect(
        rows.map((row) => row.sessionId).toList(),
        <String>['bad-1', 'good-1'],
      );
      expect(rows.first.payloadJson, 'not-json{{{');
      expect(
        rows.last.payloadJson,
        contains('vanished.jpg'),
      );
      expect(
        (await history.getForProfile('profile-b'))
            .map((row) => row.sessionId)
            .toList(),
        <String>['bad-other'],
      );

      // Deleting a session id that was never stored (a dangling reference to
      // a session whose files are gone) completes without error and changes
      // nothing.
      await history.delete('session-that-never-existed');
      expect(await history.getForProfile('profile-a'), hasLength(2));
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'zero-row scoped reads are empty and clearing is a no-op',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'duplicate-history-zero-',
      );
      final database = await _openDatabase(directory, 'scoped_history_zero');
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final history = IsarImageLookupHistoryDataSource(database);

      // The zero-group scan path: nothing stored, so every scoped read is
      // empty and clearing an unknown profile must not throw.
      expect(await history.getForProfile('nobody'), isEmpty);
      expect(
        await (history as ImageLookupHistoryAllRowsDataSource).getAll(),
        isEmpty,
      );
      await history.clearProfile('nobody');
      expect(await history.getForProfile('nobody'), isEmpty);

      final dismissals = IsarDismissedGroupDataSource(database);
      expect(
        await (dismissals as DismissedGroupLookupDataSource)
            .getMatchingSignatures(const <String>['sig-absent']),
        isEmpty,
      );
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
