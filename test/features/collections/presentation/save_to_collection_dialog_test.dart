import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/application/collection_selection.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/save_to_collection_dialog.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

void main() {
  testWidgets(
    'narrow save dialog fits long paths and preserves partial result counts',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => SaveToCollectionDialog(
                    profileId: 'p',
                    snapshot: _snapshot(),
                    repository: _Collections(),
                    profileIsCurrent: () => true,
                    save: ({required snapshot, collectionId, name}) async =>
                        _collection(name ?? 'existing'),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(
        find.text('1 unique library files · displayed results'),
        findsOneWidget,
      );
      expect(find.text('Saved from partial results'), findsOneWidget);
      expect(find.text('Current search result limit: 100'), findsOneWidget);
      await tester.tap(find.text('Choose existing'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'failed persistence keeps the dialog open and a successful retry closes it',
    (tester) async {
      var fails = true;
      CollectionEntity? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  saved = await showDialog<CollectionEntity>(
                    context: context,
                    builder: (_) => SaveToCollectionDialog(
                      profileId: 'p',
                      snapshot: _snapshot(),
                      repository: _Collections(),
                      profileIsCurrent: () => true,
                      save: ({required snapshot, collectionId, name}) async {
                        if (fails) {
                          throw StateError('database unavailable');
                        }
                        return _collection(name!);
                      },
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Trips');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved, isNull);
      expect(find.textContaining('Could not save collection'), findsOneWidget);
      fails = false;
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved!.name, 'Trips');
      expect(find.byType(SaveToCollectionDialog), findsNothing);
    },
  );
}

CollectionSelectionSnapshot _snapshot() => CollectionSelectionSnapshot(
  assets: <CollectionAsset>[
    CollectionAsset(
      mediaId: 'm',
      path: '/library/${'long-path-' * 20}/photo.jpg',
      revision: 'r',
      type: MediaType.image,
      size: 10,
      lastModified: DateTime.utc(2026),
    ),
  ],
  timestampsByPath: const <String, int>{},
  provenance: 'Similar Media · Saved from partial results',
  excludedCount: 1,
  displayedResults: true,
  resultLimit: 100,
);

CollectionEntity _collection(String name) => CollectionEntity(
  id: 'c',
  profileId: 'p',
  kind: CollectionKind.manual,
  name: name,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

final class _Collections extends Fake implements CollectionsRepository {
  @override
  Future<CollectionSummaryPage> pageCollections({
    required String profileId,
    String? afterCollectionId,
    CollectionKind? kind,
    String? nameQuery,
    int limit = 100,
  }) async => CollectionSummaryPage(
    collections: <CollectionSummary>[
      CollectionSummary(
        collection: _collection('A very long collection name ' * 10),
        memberCount: 1,
        availableCount: 1,
      ),
    ],
    nextCursor: null,
    hasMore: false,
  );
}
