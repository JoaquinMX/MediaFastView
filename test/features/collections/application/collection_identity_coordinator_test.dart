import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:media_fast_view/core/services/file_transfer_result.dart';
import 'package:media_fast_view/features/collections/application/collection_identity_coordinator.dart';
import 'package:media_fast_view/features/collections/application/collection_move_evidence_store.dart';
import 'package:media_fast_view/features/collections/domain/catalog/collection_asset_revision.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_transfer_journal_entry.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collection_transfer_journal_repository.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

void main() {
  test(
    'a move remaps every profile and independently checks visibility',
    () async {
      final fixture = await _Fixture.create();
      addTearDown(fixture.dispose);
      final intent = await fixture.prepare();
      expect(fixture.journal.entry!.status, CollectionTransferStatus.prepared);
      final result = await fixture.coordinator.executeMove(
        intent,
        fixture.move,
      );
      await fixture.coordinator.settleMove(intent, result);

      final first = fixture.collections.references['a']!;
      final second = fixture.collections.references['b']!;
      expect(first.path, fixture.destination);
      expect(second.path, fixture.destination);
      expect(first.assetId, 'a');
      expect(second.assetId, 'b');
      expect(first.availability, CollectionAssetAvailability.available);
      expect(second.availability, CollectionAssetAvailability.accessDenied);
      expect(second.mediaId, isNot(fixture.source.id));
      expect(
        fixture.collections.preservedEvidence,
        containsAll(<String>['a', 'b']),
      );
      expect(fixture.journal.entry!.status, CollectionTransferStatus.settled);
      expect(fixture.collections.subjectDirectoryPathRemaps, isEmpty);
    },
  );

  test(
    'a changed source keeps membership but does not rebase old evidence',
    () async {
      final fixture = await _Fixture.create();
      addTearDown(fixture.dispose);
      await File(
        fixture.source.path,
      ).writeAsString('replacement content with a different size');
      final intent = await fixture.prepare();
      final result = await fixture.coordinator.executeMove(
        intent,
        fixture.move,
      );
      await fixture.coordinator.settleMove(intent, result);
      expect(fixture.collections.references['a']!.path, fixture.destination);
      expect(fixture.collections.references['b']!.path, fixture.destination);
      expect(fixture.collections.preservedEvidence, isEmpty);
      expect(
        fixture.collections.references['b']!.revision,
        isNot(
          collectionAssetRevision(
            size: fixture.source.size,
            lastModified: fixture.source.lastModified,
          ),
        ),
      );
    },
  );

  test(
    'recovery uses exact renamed destination after interrupted native return',
    () async {
      final fixture = await _Fixture.create();
      addTearDown(fixture.dispose);
      final intent = await fixture.prepare();
      final result = await fixture.move();
      await File(intent.receiptPath).writeAsString(
        jsonEncode(<String, Object>{
          'phase': 'completed',
          'sourcePath': result.sourcePath,
          'destinationPath': result.destinationPath,
          'renamed': true,
          'sameVolume': true,
          'size': result.size,
          'modifiedEpochMs': result.lastModified.millisecondsSinceEpoch,
          'isDirectory': false,
        }),
      );
      final issues = await fixture.coordinator.recover('profile-a');
      expect(issues, isEmpty);
      expect(fixture.catalogReconciliations, 1);
      expect(fixture.collections.references['a']!.path, fixture.destination);
      expect(fixture.journal.entry!.status, CollectionTransferStatus.settled);
      expect(await File(intent.receiptPath).exists(), isFalse);
    },
  );

  test(
    'prepared same-volume directory recovery requires native identity proof',
    () async {
      final fixture = await _Fixture.createDirectory();
      addTearDown(fixture.dispose);
      final intent = await fixture.prepare(
        destinationDirectoryPath: p.dirname(fixture.destination),
      );
      final result = await fixture.move();
      await File(intent.receiptPath).writeAsString(
        jsonEncode(<String, Object>{
          'phase': 'prepared',
          // Native canonical paths can differ from the user's requested path.
          'sourcePath': '/private${result.sourcePath}',
          'requestedSourcePath': intent.entry.sourcePath,
          'destinationPath': result.destinationPath,
          'renamed': result.renamed,
          'sameVolume': true,
          'size': result.size,
          'modifiedEpochMs': result.lastModified.millisecondsSinceEpoch,
          'isDirectory': true,
          'sourceDevice': 17,
          'sourceInode': 29,
        }),
      );

      final issues = await fixture.coordinator.recover('profile-a');

      expect(issues, isEmpty);
      expect(fixture.identityVerifications, hasLength(1));
      expect(fixture.identityVerifications.single, <Object?>[
        fixture.destination,
        17,
        29,
        null,
      ]);
      expect(fixture.catalogReconciliations, 1);
      expect(
        fixture.collections.references['child']!.path,
        p.join(fixture.destination, 'photo.jpg'),
      );
      expect(fixture.journal.entry!.status, CollectionTransferStatus.settled);
    },
  );

  test(
    'prepared directory recovery leaves a false identity match pending',
    () async {
      final fixture = await _Fixture.createDirectory();
      addTearDown(fixture.dispose);
      fixture.physicalIdentityMatches = false;
      final intent = await fixture.prepare(
        destinationDirectoryPath: p.dirname(fixture.destination),
      );
      final result = await fixture.move();
      await _writePreparedDirectoryReceipt(intent, result);

      final issues = await fixture.coordinator.recover('profile-a');

      expect(issues, hasLength(1));
      expect(fixture.catalogReconciliations, 0);
      expect(
        fixture.collections.references['child']!.path,
        isNot(result.destinationPath),
      );
      expect(fixture.journal.entry!.status, CollectionTransferStatus.prepared);
    },
  );

  test(
    'prepared cross-volume directory recovery stays pending without guessing',
    () async {
      final fixture = await _Fixture.createDirectory();
      addTearDown(fixture.dispose);
      final intent = await fixture.prepare(
        destinationDirectoryPath: p.dirname(fixture.destination),
      );
      final result = await fixture.move();
      await _writePreparedDirectoryReceipt(intent, result, sameVolume: false);

      final issues = await fixture.coordinator.recover('profile-a');

      expect(issues, hasLength(1));
      expect(fixture.identityVerifications, isEmpty);
      expect(fixture.catalogReconciliations, 0);
      expect(fixture.journal.entry!.status, CollectionTransferStatus.prepared);
    },
  );

  test(
    'prepared directory recovery rejects a mismatched requested source path',
    () async {
      final fixture = await _Fixture.createDirectory();
      addTearDown(fixture.dispose);
      final intent = await fixture.prepare(
        destinationDirectoryPath: p.dirname(fixture.destination),
      );
      final result = await fixture.move();
      await _writePreparedDirectoryReceipt(
        intent,
        result,
        requestedSourcePath: '${intent.entry.sourcePath}.other',
      );

      final issues = await fixture.coordinator.recover('profile-a');

      expect(issues, hasLength(1));
      expect(fixture.identityVerifications, isEmpty);
      expect(fixture.catalogReconciliations, 0);
      expect(fixture.journal.entry!.status, CollectionTransferStatus.prepared);
    },
  );

  test(
    'completed file recovery rejects changed size, mtime, and destination type',
    () async {
      for (final change in <String>['size', 'mtime', 'type']) {
        final fixture = await _Fixture.create();
        addTearDown(fixture.dispose);
        final intent = await fixture.prepare();
        final result = await fixture.move();
        final destination = File(fixture.destination);
        if (change == 'size') {
          await destination.writeAsString('different-size replacement');
        } else if (change == 'mtime') {
          await destination.setLastModified(
            result.lastModified.add(const Duration(seconds: 30)),
          );
        } else {
          await destination.delete();
          await Directory(fixture.destination).create();
        }
        await File(intent.receiptPath).writeAsString(
          jsonEncode(<String, Object>{
            'phase': 'completed',
            'sourcePath': result.sourcePath,
            'requestedSourcePath': intent.entry.sourcePath,
            'destinationPath': result.destinationPath,
            'renamed': result.renamed,
            'sameVolume': result.sameVolume,
            'size': result.size,
            'modifiedEpochMs': result.lastModified.millisecondsSinceEpoch,
            'isDirectory': false,
          }),
        );

        final issues = await fixture.coordinator.recover('profile-a');

        expect(issues, hasLength(1), reason: change);
        expect(fixture.catalogReconciliations, 0, reason: change);
        expect(fixture.collections.references['a']!.path, fixture.source.path);
        expect(
          fixture.journal.entry!.status,
          CollectionTransferStatus.prepared,
          reason: change,
        );
      }
    },
  );

  test(
    'prepared same-volume file recovery requires matching identity',
    () async {
      final fixture = await _Fixture.create();
      addTearDown(fixture.dispose);
      final intent = await fixture.prepare();
      final result = await fixture.move();
      await _writePreparedFileReceipt(intent, result);

      final issues = await fixture.coordinator.recover('profile-a');

      expect(issues, isEmpty);
      expect(fixture.identityVerifications, hasLength(1));
      expect(fixture.identityVerifications.single, <Object?>[
        fixture.destination,
        17,
        29,
        null,
      ]);
      expect(fixture.catalogReconciliations, 1);
      expect(fixture.collections.references['a']!.path, fixture.destination);
      expect(fixture.journal.entry!.status, CollectionTransferStatus.settled);
    },
  );

  test(
    'prepared file recovery rejects false identity, missing proof, and new revision',
    () async {
      for (final refusal in <String>[
        'identity mismatch',
        'missing proof',
        'revision changed',
      ]) {
        final fixture = await _Fixture.create();
        addTearDown(fixture.dispose);
        if (refusal == 'identity mismatch') {
          fixture.physicalIdentityMatches = false;
        }
        final intent = await fixture.prepare();
        final result = await fixture.move();
        if (refusal == 'revision changed') {
          await File(fixture.destination).setLastModified(
            result.lastModified.add(const Duration(seconds: 30)),
          );
        }
        await _writePreparedFileReceipt(
          intent,
          result,
          includeIdentity: refusal != 'missing proof',
        );

        final issues = await fixture.coordinator.recover('profile-a');

        expect(issues, hasLength(1), reason: refusal);
        expect(fixture.catalogReconciliations, 0, reason: refusal);
        expect(fixture.collections.references['a']!.path, fixture.source.path);
        expect(
          fixture.journal.entry!.status,
          CollectionTransferStatus.prepared,
          reason: refusal,
        );
        if (refusal == 'missing proof') {
          expect(fixture.identityVerifications, isEmpty);
        }
      }
    },
  );

  test(
    'native source facts reject a replacement after preparing the journal',
    () async {
      final fixture = await _Fixture.create();
      addTearDown(fixture.dispose);
      final intent = await fixture.prepare();
      await File(fixture.source.path).writeAsString('other picture');
      await File(fixture.source.path).setLastModified(
        fixture.source.lastModified.add(const Duration(seconds: 10)),
      );
      final sourceStat = await FileStat.stat(fixture.source.path);
      final result = await fixture.coordinator.executeMove(
        intent,
        fixture.move,
      );
      await File(intent.receiptPath).writeAsString(
        jsonEncode(<String, Object>{
          'phase': 'completed',
          'sourcePath': result.sourcePath,
          'destinationPath': result.destinationPath,
          'renamed': true,
          'sameVolume': true,
          'size': result.size,
          'modifiedEpochMs': result.lastModified.millisecondsSinceEpoch,
          'sourceSize': sourceStat.size,
          'sourceModifiedEpochMs': sourceStat.modified.millisecondsSinceEpoch,
          'isDirectory': false,
        }),
      );
      await fixture.coordinator.settleMove(intent, result);
      expect(fixture.collections.preservedEvidence, isEmpty);
      expect(fixture.collections.references['a']!.path, fixture.destination);
    },
  );

  test(
    'directory remap does not preserve evidence after a same-size subtree replacement',
    () async {
      final fixture = await _Fixture.createDirectory();
      addTearDown(fixture.dispose);
      final intent = await fixture.prepare(
        destinationDirectoryPath: p.dirname(fixture.destination),
      );
      final sourceAsset = fixture.collections.references['child']!;
      await File(sourceAsset.path).writeAsString('photo changed');
      await File(sourceAsset.path).setLastModified(
        sourceAsset.lastModified.add(const Duration(seconds: 20)),
      );
      final replacementStat = await File(sourceAsset.path).stat();
      expect(replacementStat.size, sourceAsset.size);
      expect(
        collectionAssetRevision(
          size: replacementStat.size,
          lastModified: replacementStat.modified,
        ),
        isNot(sourceAsset.revision),
      );

      final result = await fixture.coordinator.executeMove(
        intent,
        fixture.move,
      );
      await fixture.coordinator.settleMove(intent, result);

      expect(fixture.collections.preservedEvidence, isEmpty);
      expect(
        fixture.collections.references['child']!.path,
        p.join(fixture.destination, 'photo.jpg'),
      );
      expect(
        fixture.collections.references['child']!.revision,
        isNot(sourceAsset.revision),
      );
    },
  );

  test(
    'directory aliases remap descendants relative to each matched source form',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collection-directory-alias-move-test-',
      );
      final Directory actualRoot = Directory(p.join(directory.path, 'actual'));
      await actualRoot.create();
      final Directory sourceDirectory = Directory(
        p.join(actualRoot.path, 'source-folder'),
      );
      await sourceDirectory.create();
      final File sourceFile = File(p.join(sourceDirectory.path, 'photo.jpg'));
      await sourceFile.writeAsString('photo fixture');
      final Link aliasRoot = Link(p.join(directory.path, 'alias-root'));
      await aliasRoot.create(actualRoot.path);
      final String aliasSourcePath = p.join(aliasRoot.path, 'source-folder');
      final String canonicalSourcePath = await sourceDirectory
          .resolveSymbolicLinks();
      final FileStat sourceFileStat = await sourceFile.stat();
      final FileStat sourceDirectoryStat = await sourceDirectory.stat();
      final MediaEntity source = MediaEntity(
        id: 'source-directory-id',
        path: aliasSourcePath,
        name: p.basename(aliasSourcePath),
        type: MediaType.directory,
        size: sourceDirectoryStat.size,
        lastModified: sourceDirectoryStat.modified,
        tagIds: const <String>[],
        directoryId: 'source-root',
      );
      final Directory destinationRoot = Directory(
        p.join(directory.path, 'destination'),
      );
      await destinationRoot.create();
      final String destination = p.join(
        destinationRoot.path,
        p.basename(source.path),
      );
      final String aliasChild = p.join(aliasSourcePath, 'photo.jpg');
      final String canonicalChild = p.join(canonicalSourcePath, 'photo.jpg');
      final String revision = collectionAssetRevision(
        size: sourceFileStat.size,
        lastModified: sourceFileStat.modified,
      );
      final _Collections collections = _Collections();
      for (final (assetId, profileId, path) in <(String, String, String)>[
        ('alias-ref', 'profile-a', aliasChild),
        ('canonical-ref', 'profile-b', canonicalChild),
      ]) {
        collections.references[assetId] = CollectionAssetRef(
          assetId: assetId,
          profileId: profileId,
          mediaId: 'photo-id',
          path: path,
          name: 'photo.jpg',
          revision: revision,
          type: MediaType.image,
          size: sourceFileStat.size,
          lastModified: sourceFileStat.modified,
          directoryId: source.directoryId,
          availability: CollectionAssetAvailability.available,
          lastObservedAt: DateTime.utc(2026),
        );
      }
      final _Fixture fixture = _Fixture(
        directory,
        source,
        destination,
        collections,
        _Catalog(source, destination),
      );
      addTearDown(fixture.dispose);

      final CollectionMoveIntent intent = await fixture.prepare(
        destinationDirectoryPath: destinationRoot.path,
      );
      expect(
        intent.entry.sourceMetadata,
        contains(canonicalSourcePath),
        reason: intent.entry.sourceMetadata,
      );
      expect(
        (await collections.pageAssetRefs(
          path: canonicalSourcePath,
          includeDescendants: true,
        )).references.map((asset) => asset.profileId),
        contains('profile-b'),
      );
      expect(
        intent.entry.profileIds,
        contains('profile-b'),
        reason: intent.entry.sourceMetadata,
      );
      final FileTransferResult result = await fixture.coordinator.executeMove(
        intent,
        fixture.move,
      );
      await fixture.coordinator.settleMove(intent, result);

      expect(
        collections.references['alias-ref']!.path,
        p.join(destination, 'photo.jpg'),
      );
      expect(
        collections.references['canonical-ref']!.path,
        p.join(destination, 'photo.jpg'),
      );
      expect(collections.references['alias-ref']!.assetId, 'alias-ref');
      expect(collections.references['canonical-ref']!.assetId, 'canonical-ref');
      expect(
        collections.references['canonical-ref']!.availability,
        CollectionAssetAvailability.accessDenied,
      );
      expect(
        collections.subjectDirectoryPathRemaps,
        containsAll(<(String, String)>[
          (aliasSourcePath, destination),
          (canonicalSourcePath, destination),
        ]),
      );
      expect(collections.operationOrder.first, startsWith('remap:'));
      expect(fixture.journal.entry!.status, CollectionTransferStatus.settled);
    },
  );

  test(
    'directory moves rebase rule paths when no asset references exist',
    () async {
      final fixture = await _Fixture.createDirectory();
      addTearDown(fixture.dispose);
      fixture.collections.references.clear();
      final intent = await fixture.prepare();
      final result = await fixture.coordinator.executeMove(
        intent,
        fixture.move,
      );

      await fixture.coordinator.settleMove(intent, result);

      final sourceMetadata =
          jsonDecode(intent.entry.sourceMetadata!) as Map<String, dynamic>;
      final sourceAliases =
          sourceMetadata['sourcePathAliases'] as List<dynamic>;
      expect(
        fixture.collections.subjectDirectoryPathRemaps,
        unorderedEquals(<(String, String)>[
          for (final sourceAlias in sourceAliases)
            (sourceAlias as String, fixture.destination),
        ]),
      );
      expect(fixture.collections.operationOrder.first, startsWith('remap:'));
    },
  );

  test('failed directory transfers do not rebase rule paths', () async {
    final fixture = await _Fixture.createDirectory();
    addTearDown(fixture.dispose);
    final intent = await fixture.prepare();

    await expectLater(
      fixture.coordinator.executeMove(
        intent,
        () async => throw StateError('Physical move failed.'),
      ),
      throwsStateError,
    );

    expect(fixture.collections.subjectDirectoryPathRemaps, isEmpty);
  });

  test(
    'file remap does not preserve evidence after same-size destination replacement',
    () async {
      final fixture = await _Fixture.create();
      addTearDown(fixture.dispose);
      final intent = await fixture.prepare();
      final result = await fixture.coordinator.executeMove(
        intent,
        fixture.move,
      );
      final destinationFile = File(fixture.destination);
      await destinationFile.writeAsString('photo changed');
      await destinationFile.setLastModified(
        fixture.source.lastModified.add(const Duration(seconds: 30)),
      );
      final replacementStat = await destinationFile.stat();
      expect(replacementStat.size, fixture.source.size);
      expect(
        collectionAssetRevision(
          size: replacementStat.size,
          lastModified: replacementStat.modified,
        ),
        isNot(fixture.collections.references['a']!.revision),
      );
      await File(intent.receiptPath).writeAsString(
        jsonEncode(<String, Object>{
          'phase': 'completed',
          'sourcePath': result.sourcePath,
          'destinationPath': result.destinationPath,
          'renamed': true,
          'sameVolume': true,
          'size': result.size,
          'modifiedEpochMs': result.lastModified.millisecondsSinceEpoch,
          'sourceSize': fixture.source.size,
          'sourceModifiedEpochMs':
              fixture.source.lastModified.millisecondsSinceEpoch,
          'isDirectory': false,
        }),
      );

      await fixture.coordinator.settleMove(intent, result);

      expect(fixture.collections.preservedEvidence, isEmpty);
      expect(fixture.collections.references['a']!.path, fixture.destination);
      expect(
        fixture.collections.references['a']!.revision,
        collectionAssetRevision(
          size: replacementStat.size,
          lastModified: replacementStat.modified,
        ),
      );
    },
  );

  test(
    'failed move and uncertain recovery do not remap organization',
    () async {
      final fixture = await _Fixture.create();
      addTearDown(fixture.dispose);
      final intent = await fixture.prepare();
      await expectLater(
        fixture.coordinator.executeMove(
          intent,
          () async => throw StateError('denied'),
        ),
        throwsStateError,
      );
      expect(fixture.journal.entry!.status, CollectionTransferStatus.failed);
      expect(fixture.collections.references['a']!.path, fixture.source.path);
      expect(fixture.catalogReconciliations, 0);
    },
  );

  test(
    'sharing changes restore references and physical deletion stays explicit',
    () async {
      final fixture = await _Fixture.create();
      addTearDown(fixture.dispose);
      await fixture.coordinator.refreshVisibility(<String>{'profile-b'});
      expect(
        fixture.collections.references['b']!.availability,
        CollectionAssetAvailability.accessDenied,
      );
      fixture.catalog.visibleProfiles.add('profile-b');
      await fixture.coordinator.refreshVisibility(<String>{'profile-b'});
      expect(
        fixture.collections.references['b']!.availability,
        CollectionAssetAvailability.available,
      );
      await fixture.coordinator.markDeleted(fixture.source);
      expect(
        fixture.collections.references.values.map(
          (asset) => asset.availability,
        ),
        everyElement(CollectionAssetAvailability.missing),
      );
    },
  );
}

final class _Fixture {
  _Fixture(
    this.directory,
    this.source,
    this.destination,
    this.collections,
    this.catalog,
  );

  final Directory directory;
  final MediaEntity source;
  final String destination;
  final _Collections collections;
  final _Catalog catalog;
  final _Journal journal = _Journal();
  final _MoveEvidence evidence = _MoveEvidence();
  bool physicalIdentityMatches = true;
  final List<List<Object?>> identityVerifications = <List<Object?>>[];
  late final CollectionIdentityCoordinator coordinator =
      CollectionIdentityCoordinator(
        collections: collections,
        catalog: catalog,
        journal: journal,
        moveEvidence: evidence,
        profileExists: (_) async => true,
        physicalIdentityVerifier:
            ({
              required String path,
              required int device,
              required int inode,
              String? bookmarkData,
            }) async {
              identityVerifications.add(<Object?>[
                path,
                device,
                inode,
                bookmarkData,
              ]);
              return physicalIdentityMatches;
            },
        receiptDirectory: () async =>
            Directory(p.join(directory.path, 'receipts')),
        reconcileCatalog: (profileId, original, result, bookmark) async {
          catalogReconciliations++;
          return original.copyWith(path: result.destinationPath);
        },
      );
  var catalogReconciliations = 0;

  static Future<_Fixture> create() async {
    final directory = await Directory.systemTemp.createTemp(
      'collection-move-test-',
    );
    final sourceFile = File(p.join(directory.path, 'source.jpg'));
    await sourceFile.writeAsString('photo fixture');
    final stat = await sourceFile.stat();
    final source = MediaEntity(
      id: 'original-id',
      path: sourceFile.path,
      name: 'source.jpg',
      type: MediaType.image,
      size: stat.size,
      lastModified: stat.modified,
      tagIds: const <String>[],
      directoryId: 'source-root',
    );
    final destination = p.join(directory.path, 'renamed 2.jpg');
    final collections = _Collections();
    for (final entry in <String, String>{
      'a': 'profile-a',
      'b': 'profile-b',
    }.entries) {
      collections.references[entry.key] = CollectionAssetRef(
        assetId: entry.key,
        directoryId: source.directoryId,
        profileId: entry.value,
        mediaId: source.id,
        path: source.path,
        name: source.name,
        revision: collectionAssetRevision(
          size: source.size,
          lastModified: source.lastModified,
        ),
        type: source.type,
        size: source.size,
        lastModified: source.lastModified,
        availability: CollectionAssetAvailability.available,
        lastObservedAt: DateTime.utc(2026),
      );
    }
    return _Fixture(
      directory,
      source,
      destination,
      collections,
      _Catalog(source, destination),
    );
  }

  static Future<_Fixture> createDirectory() async {
    final directory = await Directory.systemTemp.createTemp(
      'collection-directory-move-test-',
    );
    final sourceDirectory = Directory(p.join(directory.path, 'source-folder'));
    await sourceDirectory.create();
    final sourceFile = File(p.join(sourceDirectory.path, 'photo.jpg'));
    await sourceFile.writeAsString('photo fixture');
    final fileStat = await sourceFile.stat();
    final sourceStat = await sourceDirectory.stat();
    final source = MediaEntity(
      id: 'source-directory-id',
      path: sourceDirectory.path,
      name: p.basename(sourceDirectory.path),
      type: MediaType.directory,
      size: sourceStat.size,
      lastModified: sourceStat.modified,
      tagIds: const <String>[],
      directoryId: 'source-root',
    );
    final destinationRoot = Directory(p.join(directory.path, 'destination'));
    await destinationRoot.create();
    final destination = p.join(destinationRoot.path, p.basename(source.path));
    final collections = _Collections();
    collections.references['child'] = CollectionAssetRef(
      assetId: 'child',
      profileId: 'profile-a',
      mediaId: 'child-photo-id',
      path: sourceFile.path,
      name: p.basename(sourceFile.path),
      directoryId: source.directoryId,
      revision: collectionAssetRevision(
        size: fileStat.size,
        lastModified: fileStat.modified,
      ),
      type: MediaType.image,
      size: fileStat.size,
      lastModified: fileStat.modified,
      availability: CollectionAssetAvailability.available,
      lastObservedAt: DateTime.utc(2026),
    );
    return _Fixture(
      directory,
      source,
      destination,
      collections,
      _Catalog(source, destination),
    );
  }

  Future<CollectionMoveIntent> prepare({String? destinationDirectoryPath}) =>
      coordinator.prepareMove(
        profileId: 'profile-a',
        source: source,
        destinationDirectoryPath: destinationDirectoryPath ?? directory.path,
      );

  Future<FileTransferResult> move() async {
    if (source.type == MediaType.directory) {
      await Directory(source.path).rename(destination);
    } else {
      await File(source.path).rename(destination);
    }
    final stat = await FileStat.stat(destination);
    return FileTransferResult(
      sourcePath: source.path,
      destinationPath: destination,
      renamed: true,
      sameVolume: true,
      size: stat.size,
      lastModified: stat.modified,
      isDirectory: source.type == MediaType.directory,
    );
  }

  Future<void> dispose() => directory.delete(recursive: true);
}

Future<void> _writePreparedDirectoryReceipt(
  CollectionMoveIntent intent,
  FileTransferResult result, {
  bool sameVolume = true,
  String? requestedSourcePath,
}) => File(intent.receiptPath).writeAsString(
  jsonEncode(<String, Object>{
    'phase': 'prepared',
    'sourcePath': result.sourcePath,
    'requestedSourcePath': requestedSourcePath ?? intent.entry.sourcePath,
    'destinationPath': result.destinationPath,
    'renamed': result.renamed,
    'sameVolume': sameVolume,
    'size': result.size,
    'modifiedEpochMs': result.lastModified.millisecondsSinceEpoch,
    'isDirectory': true,
    'sourceDevice': 17,
    'sourceInode': 29,
  }),
);

Future<void> _writePreparedFileReceipt(
  CollectionMoveIntent intent,
  FileTransferResult result, {
  bool includeIdentity = true,
}) => File(intent.receiptPath).writeAsString(
  jsonEncode(<String, Object>{
    'phase': 'prepared',
    'sourcePath': result.sourcePath,
    'requestedSourcePath': intent.entry.sourcePath,
    'destinationPath': result.destinationPath,
    'renamed': result.renamed,
    'sameVolume': result.sameVolume,
    'size': result.size,
    'modifiedEpochMs': result.lastModified.millisecondsSinceEpoch,
    'isDirectory': false,
    if (includeIdentity) 'sourceDevice': 17,
    if (includeIdentity) 'sourceInode': 29,
  }),
);

final class _Collections extends Fake implements CollectionsRepository {
  final Set<String> preservedEvidence = <String>{};
  final Map<String, CollectionAssetRef> references =
      <String, CollectionAssetRef>{};
  final List<(String, String)> subjectDirectoryPathRemaps =
      <(String, String)>[];
  final List<String> operationOrder = <String>[];

  @override
  Future<void> remapSubjectDirectoryPaths({
    required String sourcePath,
    required String destinationPath,
  }) async {
    subjectDirectoryPathRemaps.add((sourcePath, destinationPath));
    operationOrder.add('remap:$sourcePath');
  }

  @override
  Future<CollectionAssetRefPage> pageAssetRefs({
    CollectionAssetRefCursor? after,
    String? path,
    bool includeDescendants = false,
    int limit = 256,
  }) async {
    final rows = references.values
        .where(
          (asset) =>
              path == null ||
              asset.path == path ||
              (includeDescendants && p.isWithin(path, asset.path)),
        )
        .toList();
    return CollectionAssetRefPage(
      references: rows,
      nextCursor: null,
      hasMore: false,
    );
  }

  @override
  Future<void> updateAssetRefs({
    required String profileId,
    required List<CollectionAssetRef> references,
    bool preserveEvidence = false,
  }) async {
    operationOrder.add('updateAssetRefs:$profileId');
    for (final asset in references) {
      expect(asset.profileId, profileId);
      if (preserveEvidence) {
        preservedEvidence.add(asset.assetId);
      }
      this.references[asset.assetId] = asset;
    }
  }

  @override
  Future<void> markAssetUnavailable({
    required String profileId,
    required String assetId,
    required CollectionAssetAvailability reason,
  }) async {
    final asset = references[assetId]!;
    references[assetId] = CollectionAssetRef(
      assetId: asset.assetId,
      directoryId: asset.directoryId,
      profileId: profileId,
      mediaId: asset.mediaId,
      path: asset.path,
      name: asset.name,
      type: asset.type,
      size: asset.size,
      lastModified: asset.lastModified,
      revision: asset.revision,
      availability: reason,
      lastObservedAt: asset.lastObservedAt,
    );
  }
}

final class _MoveEvidence implements CollectionMoveEvidenceStore {
  final Map<String, Map<String, String>> _proofs =
      <String, Map<String, String>>{};

  @override
  Future<void> saveVerifiedAssets(
    String operationId,
    List<CollectionAssetRef> assets,
  ) async {
    final proofs = _proofs.putIfAbsent(operationId, () => <String, String>{});
    for (final asset in assets) {
      proofs[asset.assetId] = asset.revision;
    }
  }

  @override
  Future<Set<String>> verifiedAssetIds(
    String operationId,
    List<CollectionAssetRef> assets,
  ) async => <String>{
    for (final asset in assets)
      if (_proofs[operationId]?[asset.assetId] == asset.revision) asset.assetId,
  };

  @override
  Future<void> deleteOperation(String operationId) async {
    _proofs.remove(operationId);
  }

  @override
  Future<void> deleteProfile(String profileId) async {}
}

final class _Journal extends Fake
    implements CollectionTransferJournalRepository {
  CollectionTransferJournalEntry? entry;

  @override
  Future<void> beginTransfer(CollectionTransferJournalEntry entry) async {
    this.entry = entry;
  }

  @override
  Future<void> updateTransfer({
    required String profileId,
    required CollectionTransferJournalEntry entry,
  }) async {
    this.entry = entry;
  }

  @override
  Future<CollectionTransferJournalPage> pagePendingTransfers({
    required String profileId,
    String? afterOperationId,
    int limit = 256,
  }) async => CollectionTransferJournalPage(
    entries: entry == null
        ? <CollectionTransferJournalEntry>[]
        : <CollectionTransferJournalEntry>[entry!],
    nextCursor: null,
    hasMore: false,
  );
}

final class _Catalog extends Fake implements LibraryMediaCatalog {
  _Catalog(this.source, this.destination);
  final MediaEntity source;
  final String destination;
  final Set<String> visibleProfiles = <String>{'profile-a'};

  @override
  Future<LibraryCatalogDirectoryResolution?> resolveDestinationDirectory({
    required String path,
    String? bookmarkData,
  }) async => null;

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    final resolved = <String, LibraryCatalogAsset>{};
    if (!visibleProfiles.contains(profileId)) {
      return resolved;
    }
    for (final path in paths) {
      final stat = await FileStat.stat(path);
      if (stat.type == FileSystemEntityType.notFound) {
        continue;
      }
      final isDestination =
          p.normalize(path) == p.normalize(destination) ||
          p.isWithin(destination, path);
      resolved[path] = LibraryCatalogAsset(
        name: p.basename(path),
        mediaId: isDestination ? 'new-id' : source.id,
        path: path,
        revision: collectionAssetRevision(
          size: stat.size,
          lastModified: stat.modified,
        ),
        type: source.type == MediaType.directory
            ? MediaType.image
            : source.type,
        size: stat.size,
        lastModified: stat.modified,
      );
    }
    return resolved;
  }
}
