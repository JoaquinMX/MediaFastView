import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/data/isar/collection_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/subject_suggestion_generation.dart';
import 'package:media_fast_view/features/collections/presentation/screens/people_review_screen.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';

const String _isarCorePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/'
    'isar_flutter_libs/macos/libisar.dylib';
const String _profileId = 'profile-a';

void main() {
  final canRun = Platform.isMacOS && File(_isarCorePath).existsSync();

  setUpAll(() async {
    if (canRun) {
      await Isar.initializeIsarCore(
        libraries: <Abi, String>{
          Abi.macosArm64: File(_isarCorePath).absolute.path,
          Abi.macosX64: File(_isarCorePath).absolute.path,
        },
      );
    }
  });

  test(
    'People projection changes do not advance subject suggestion generation',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'subject-suggestion-generation-',
      );
      final database = IsarDatabase(
        schemas: isarCollectionSchemas,
        name: 'subject_generation_${DateTime.now().microsecondsSinceEpoch}',
        directoryResolver: () async => directory,
      );
      await database.open();
      final container = ProviderContainer(
        overrides: <Override>[isarDatabaseProvider.overrideWithValue(database)],
      );
      final generations = <int>[];
      final subjectArrival = Completer<void>();
      final subscription = container.listen<AsyncValue<int>>(
        subjectSuggestionGenerationProvider(_profileId),
        (previous, next) {
          final generation = next.valueOrNull;
          if (generation == null) {
            return;
          }
          generations.add(generation);
          if (generation == 1 && !subjectArrival.isCompleted) {
            subjectArrival.complete();
          }
        },
      );
      addTearDown(() async {
        subscription.close();
        container.dispose();
        await database.close();
        await directory.delete(recursive: true);
      });

      await container.read(
        subjectSuggestionGenerationProvider(_profileId).future,
      );
      await database.instance.writeTxn(() async {
        await database.instance.collection<CollectionProjectionRecord>().put(
          _projection(CollectionProjectionKind.peopleIndexMetadata),
        );
      });
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(generations, <int>[0]);

      await database.instance.writeTxn(() async {
        await database.instance.collection<CollectionProjectionRecord>().put(
          _projection(CollectionProjectionKind.subjectSuggestion),
        );
      });
      await subjectArrival.future.timeout(const Duration(seconds: 5));
      expect(generations, <int>[0, 1]);
    },
    skip: !canRun,
  );

  test(
    'People review generations track face groups and named matches only',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'people-review-generation-',
      );
      final database = IsarDatabase(
        schemas: isarCollectionSchemas,
        name: 'people_generation_${DateTime.now().microsecondsSinceEpoch}',
        directoryResolver: () async => directory,
      );
      await database.open();
      final container = ProviderContainer(
        overrides: <Override>[isarDatabaseProvider.overrideWithValue(database)],
      );
      final groupGenerations = <int>[];
      final namedGenerations = <int>[];
      final groupArrival = Completer<void>();
      final namedArrival = Completer<void>();
      final groupSubscription = container.listen<AsyncValue<int>>(
        peopleSuggestionGenerationProvider(_profileId),
        (previous, next) {
          final generation = next.valueOrNull;
          if (generation == null) {
            return;
          }
          groupGenerations.add(generation);
          if (generation == 1 && !groupArrival.isCompleted) {
            groupArrival.complete();
          }
        },
      );
      final namedSubscription = container.listen<AsyncValue<int>>(
        peopleNamedSuggestionGenerationProvider(_profileId),
        (previous, next) {
          final generation = next.valueOrNull;
          if (generation == null) {
            return;
          }
          namedGenerations.add(generation);
          if (generation == 1 && !namedArrival.isCompleted) {
            namedArrival.complete();
          }
        },
      );
      addTearDown(() async {
        groupSubscription.close();
        namedSubscription.close();
        container.dispose();
        await database.close();
        await directory.delete(recursive: true);
      });

      await Future.wait<int>(<Future<int>>[
        container.read(peopleSuggestionGenerationProvider(_profileId).future),
        container.read(
          peopleNamedSuggestionGenerationProvider(_profileId).future,
        ),
      ]);
      await database.instance.writeTxn(() async {
        await database.instance
            .collection<CollectionProjectionRecord>()
            .putAll(<CollectionProjectionRecord>[
              _projection(CollectionProjectionKind.peopleIndexMetadata),
              _projection(CollectionProjectionKind.subjectSuggestion),
              _projection(CollectionProjectionKind.collectionCandidate),
            ]);
      });
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(groupGenerations, <int>[0]);
      expect(namedGenerations, <int>[0]);

      await database.instance.writeTxn(() async {
        await database.instance.collection<CollectionProjectionRecord>().put(
          _projection(CollectionProjectionKind.personSuggestion),
        );
      });
      await namedArrival.future.timeout(const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(groupGenerations, <int>[0]);
      expect(namedGenerations, <int>[0, 1]);

      await database.instance.writeTxn(() async {
        await database.instance.collection<CollectionProjectionRecord>().put(
          _projection(CollectionProjectionKind.faceGroupSummary),
        );
      });
      await groupArrival.future.timeout(const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(groupGenerations, <int>[0, 1]);
      expect(namedGenerations, <int>[0, 1]);
    },
    skip: !canRun,
  );
}

CollectionProjectionRecord _projection(CollectionProjectionKind kind) =>
    CollectionProjectionRecord(
      projectionId: 'projection-${kind.name}',
      profileId: _profileId,
      kind: kind,
      key: kind.name,
      recipe: 'test-v1',
      payload: '{}',
      updatedAt: DateTime.utc(2026),
    );
