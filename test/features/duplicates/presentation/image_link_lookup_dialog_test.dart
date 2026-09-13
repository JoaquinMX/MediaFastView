import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/data/services/image_lookup_asset_store.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_source.dart';
import 'package:media_fast_view/features/duplicates/presentation/controllers/image_link_import_controller.dart';
import 'package:media_fast_view/features/duplicates/presentation/widgets/image_link_lookup_dialog.dart';

class _DialogImporter implements ImageLinkImporter {
  final Set<String> failures = <String>{};

  @override
  Future<ImageLinkImportResult> importLink(
    String normalizedUrl, {
    required String profileId,
    required String ownerId,
    required ImageLinkImportCancellation cancellation,
    required ImageLinkImportBudget budget,
    void Function(ImageLinkImportProgress progress)? onProgress,
  }) async {
    onProgress?.call(
      const ImageLinkImportProgress(bytesReceived: 64, totalBytes: 128),
    );
    if (failures.contains(normalizedUrl)) {
      throw StateError('network unavailable');
    }
    onProgress?.call(
      const ImageLinkImportProgress(
        bytesReceived: 128,
        totalBytes: 128,
        isChecking: true,
      ),
    );
    return ImageLinkImportResult(
      source: ImageLookupSource(
        path: '/tmp/imported.jpg',
        name: 'imported.jpg',
        size: 128,
        lastModified: DateTime(2025),
        originalUrl: normalizedUrl,
        cachedAssetId: 'asset-1',
      ),
      lease: ImageLookupAssetLease(
        profileId: profileId,
        assetId: 'asset-1',
        ownerId: ownerId,
        token: 'token',
      ),
      byteCount: 128,
    );
  }
}

class _DialogStore implements ImageLookupAssetStore {
  int releaseCalls = 0;

  @override
  Future<void> initialize({
    Map<String, Iterable<String>> historyReferences =
        const <String, Iterable<String>>{},
  }) async {}

  @override
  Future<ImageLookupManagedAsset> saveAsset({
    required String profileId,
    required String originalUrl,
    required Uint8List bytes,
    String? assetId,
  }) => throw UnimplementedError();

  @override
  Future<ImageLookupAssetStaging> beginAsset({
    required String profileId,
    required String originalUrl,
    String? assetId,
  }) => throw UnimplementedError();

  @override
  Future<ImageLookupManagedAsset> commitAsset(
    ImageLookupAssetStaging staging,
  ) => throw UnimplementedError();

  @override
  Future<void> discardAsset(ImageLookupAssetStaging staging) async {}

  @override
  Future<void> discardCommittedAsset({
    required String profileId,
    required String assetId,
  }) async {}

  @override
  Future<ImageLookupAssetLease> acquire({
    required String profileId,
    required String assetId,
    required String ownerId,
  }) async => ImageLookupAssetLease(
    profileId: profileId,
    assetId: assetId,
    ownerId: ownerId,
    token: assetId,
  );

  @override
  Future<ImageLookupAssetLease> transfer(
    ImageLookupAssetLease lease, {
    required String ownerId,
  }) async => lease;

  @override
  Future<void> release(ImageLookupAssetLease lease) async {
    releaseCalls++;
  }

  @override
  Future<void> retainHistoryReferences(
    String profileId,
    Iterable<String> assetIds,
  ) async {}

  @override
  Future<void> releaseHistoryReferences(
    String profileId,
    Iterable<String> assetIds,
  ) async {}

  @override
  Future<String?> resolvePath({
    required String profileId,
    required String assetId,
  }) async => null;

  @override
  Future<void> clearProfile(String profileId) async {}

  @override
  Future<void> deleteProfile(String profileId) async {}
}

Future<void> _pumpDialog(
  WidgetTester tester,
  ImageLinkImportController controller, {
  Future<void> Function(List<ImageLookupSource>)? onSearch,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ImageLinkLookupDialog(
          controller: controller,
          onSearch: onSearch ?? (_) async {},
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('Add and Enter queue multiple links without starting lookup', (
    tester,
  ) async {
    final importer = _DialogImporter();
    final store = _DialogStore();
    final controller = ImageLinkImportController(
      profileId: 'profile',
      importer: importer,
      assetStore: Future<ImageLookupAssetStore>.value(store),
    );
    var searches = 0;
    await _pumpDialog(tester, controller, onSearch: (_) async => searches++);

    await tester.enterText(find.byType(TextField), 'https://example/one.jpg');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 20));
    await tester.enterText(find.byType(TextField), 'https://example/two.jpg');
    await tester.tap(find.text('Add'));
    await tester.pump(const Duration(milliseconds: 20));

    expect(controller.items, hasLength(2));
    expect(controller.readyCount, 2);
    expect(searches, 0);
    expect(find.text('Ready'), findsNWidgets(2));
    controller.dispose();
  });

  testWidgets('duplicate links show an error and failed rows can retry', (
    tester,
  ) async {
    final importer = _DialogImporter()
      ..failures.add('https://example/fail.jpg');
    final store = _DialogStore();
    final controller = ImageLinkImportController(
      profileId: 'profile',
      importer: importer,
      assetStore: Future<ImageLookupAssetStore>.value(store),
    );
    await _pumpDialog(tester, controller);

    await tester.enterText(find.byType(TextField), 'https://example/fail.jpg');
    await tester.tap(find.text('Add'));
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.textContaining('network unavailable'), findsOneWidget);
    expect(find.byTooltip('Retry download'), findsOneWidget);

    importer.failures.clear();
    await tester.tap(find.byTooltip('Retry download'));
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Ready'), findsOneWidget);

    await tester.enterText(
      find.byType(TextField),
      'https://example/fail.jpg#ignored',
    );
    await tester.tap(find.text('Add'));
    await tester.pump();
    expect(find.text('That link is already in this draft.'), findsOneWidget);
    controller.dispose();
  });

  testWidgets(
    'search is disabled while a row is pending and transfers ready rows',
    (tester) async {
      final importer = _DialogImporter();
      final store = _DialogStore();
      final controller = ImageLinkImportController(
        profileId: 'profile',
        importer: importer,
        assetStore: Future<ImageLookupAssetStore>.value(store),
      );
      List<ImageLookupSource>? searched;
      await _pumpDialog(
        tester,
        controller,
        onSearch: (sources) async => searched = sources,
      );

      expect(
        tester
            .widget<FilledButton>(
              find.byWidgetPredicate((widget) => widget is FilledButton).last,
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextField), 'https://example/one.jpg');
      await tester.tap(find.text('Add'));
      await tester.pump(const Duration(milliseconds: 20));
      expect(
        tester
            .widget<FilledButton>(
              find.byWidgetPredicate((widget) => widget is FilledButton).last,
            )
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.text('Search 1 image'));
      await tester.pumpAndSettle();
      expect(searched, hasLength(1));
      controller.dispose();
    },
  );

  testWidgets('cancel removes draft sources', (tester) async {
    final importer = _DialogImporter();
    final store = _DialogStore();
    final controller = ImageLinkImportController(
      profileId: 'profile',
      importer: importer,
      assetStore: Future<ImageLookupAssetStore>.value(store),
    );
    await _pumpDialog(tester, controller);
    await tester.enterText(find.byType(TextField), 'https://example/one.jpg');
    await tester.tap(find.text('Add'));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.releaseCalls, 1);
    expect(controller.items, isEmpty);
    controller.dispose();
  });

  testWidgets('search closes before a delayed lookup callback settles', (
    tester,
  ) async {
    final store = _DialogStore();
    final controller = ImageLinkImportController(
      profileId: 'profile',
      importer: _DialogImporter(),
      assetStore: Future<ImageLookupAssetStore>.value(store),
    );
    final lookupGate = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => ImageLinkLookupDialog(
                  controller: controller,
                  onSearch: (_) async {
                    final leases = controller.takeTransferredLeases();
                    await lookupGate.future;
                    for (final lease in leases) {
                      await store.release(lease);
                    }
                  },
                ),
              ),
              child: const Text('Open links'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open links'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'https://example/one.jpg');
    await tester.tap(find.text('Add'));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tap(find.text('Search 1 image'));
    await tester.pumpAndSettle();

    expect(find.text('Add image links'), findsNothing);
    lookupGate.complete();
    await tester.pumpAndSettle();
    expect(store.releaseCalls, 1);
    controller.dispose();
  });
}
