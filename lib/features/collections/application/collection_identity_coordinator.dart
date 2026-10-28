import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'package:media_fast_view/core/services/bookmark_service.dart';
import 'package:media_fast_view/core/services/file_transfer_result.dart';
import 'package:media_fast_view/shared/utils/media_id_utils.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/catalog/collection_asset_revision.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_transfer_journal_entry.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collection_transfer_journal_repository.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'collection_move_evidence_store.dart';

typedef CollectionCatalogTransferReconciler =
    Future<MediaEntity> Function(
      String profileId,
      MediaEntity source,
      FileTransferResult result,
      String? destinationBookmarkData,
    );

typedef CollectionPhysicalIdentityVerifier =
    Future<bool> Function({
      required String path,
      required int device,
      required int inode,
      String? bookmarkData,
    });

/// One persisted move intent plus its native collision-resolution receipt.
final class CollectionMoveIntent {
  const CollectionMoveIntent(this.entry, this.receiptPath);

  final CollectionTransferJournalEntry entry;
  final String receiptPath;
}

/// Reconciles organization across every affected profile after physical moves.
///
/// Recovery verifies the actual filesystem outcome; it never repeats a move.
final class CollectionIdentityCoordinator {
  CollectionIdentityCoordinator({
    required CollectionsRepository collections,
    required CollectionTransferJournalRepository journal,
    required LibraryMediaCatalog catalog,
    required CollectionCatalogTransferReconciler reconcileCatalog,
    required Future<bool> Function(String profileId) profileExists,
    required CollectionMoveEvidenceStore moveEvidence,
    Future<Directory> Function()? receiptDirectory,
    BookmarkService? bookmarks,
    CollectionPhysicalIdentityVerifier? physicalIdentityVerifier,
  }) : _collections = collections,
       _journal = journal,
       _catalog = catalog,
       _reconcileCatalog = reconcileCatalog,
       _profileExists = profileExists,
       _moveEvidence = moveEvidence,
       _receiptDirectory = receiptDirectory ?? _defaultReceiptDirectory,
       _bookmarks = bookmarks ?? BookmarkService.instance,
       _physicalIdentityVerifier = physicalIdentityVerifier;

  final CollectionsRepository _collections;
  final CollectionTransferJournalRepository _journal;
  final LibraryMediaCatalog _catalog;
  final CollectionCatalogTransferReconciler _reconcileCatalog;
  final Future<bool> Function(String profileId) _profileExists;
  final CollectionMoveEvidenceStore _moveEvidence;
  final Future<Directory> Function() _receiptDirectory;
  final BookmarkService _bookmarks;
  final CollectionPhysicalIdentityVerifier? _physicalIdentityVerifier;

  Future<CollectionMoveIntent> prepareMove({
    required String profileId,
    required MediaEntity source,
    required String destinationDirectoryPath,
    String? sourceBookmarkData,
    String? destinationBookmarkData,
  }) async {
    final affectedProfiles = <String>{profileId};
    final sourcePathAliases = await _withResolvedAccess(
      sourceBookmarkData,
      (bookmarkRootPath) => _provenPathForms(
        source.path,
        isDirectory: source.type == MediaType.directory,
        bookmarkRootPath: bookmarkRootPath,
      ),
    );
    await _forEachSourceAliasPage(
      sourcePathAliases,
      includeDescendants: source.type == MediaType.directory,
      action: (_, references) {
        affectedProfiles.addAll(references.map((asset) => asset.profileId));
        return Future<void>.value();
      },
    );
    final now = DateTime.now();
    final entry = CollectionTransferJournalEntry(
      id: const Uuid().v4(),
      initiatingProfileId: profileId,
      profileIds: affectedProfiles.toList(growable: false),
      sourceMediaId: source.id,
      sourcePath: p.normalize(source.path),
      destinationPath: p.join(
        destinationDirectoryPath,
        p.basename(source.path),
      ),
      transferKind: source.type == MediaType.directory
          ? CollectionTransferKind.directory
          : CollectionTransferKind.file,
      sourceMetadata: jsonEncode(<String, Object?>{
        ..._encodeMedia(source),
        'sourcePathAliases': sourcePathAliases,
      }),
      sourceBookmarkData: sourceBookmarkData,
      destinationBookmarkData: destinationBookmarkData,
      status: CollectionTransferStatus.prepared,
      createdAt: now,
      updatedAt: now,
    );
    final receipts = await _receiptDirectory();
    await receipts.create(recursive: true);
    await _journal.beginTransfer(entry);
    // Record source continuity before the filesystem operation, not from its
    // destination. A previously replaced file must not inherit old face or
    // subject confirmations merely because it is subsequently moved.
    await _withAccess(sourceBookmarkData, () => _verifySourceRevisions(entry));
    return CollectionMoveIntent(
      entry,
      p.join(receipts.path, '${entry.id}.json'),
    );
  }

  /// Native intent is saved before a move; the final outcome precedes remapping.
  Future<FileTransferResult> executeMove(
    CollectionMoveIntent intent,
    Future<FileTransferResult> Function() operation,
  ) async {
    final FileTransferResult result;
    try {
      result = await BookmarkService.withTransferReceipt(
        intent.receiptPath,
        operation,
      );
    } catch (_) {
      try {
        await _withAccess(intent.entry.sourceBookmarkData, () async {
          if ((await FileStat.stat(intent.entry.sourcePath)).type !=
              FileSystemEntityType.notFound) {
            await _journal.updateTransfer(
              profileId: intent.entry.initiatingProfileId,
              entry: _updated(
                intent.entry,
                status: CollectionTransferStatus.failed,
              ),
            );
            await _moveEvidence.deleteOperation(intent.entry.id);
          }
        });
      } catch (_) {
        // Recovery remains pending when access or persistence also fails. Do
        // not mask the original transfer failure with an ancillary error.
      }
      rethrow;
    }
    await _journal.updateTransfer(
      profileId: intent.entry.initiatingProfileId,
      entry: _updated(
        intent.entry,
        status: CollectionTransferStatus.moved,
        result: result,
      ),
    );
    return result;
  }

  Future<void> settleMove(
    CollectionMoveIntent intent,
    FileTransferResult result,
  ) async {
    await _withResolvedAccess(intent.entry.destinationBookmarkData, (rootPath) {
      return _remapReferences(
        intent.entry,
        result,
        destinationBookmarkRootPath: rootPath,
      );
    });
    await _journal.updateTransfer(
      profileId: intent.entry.initiatingProfileId,
      entry: _updated(
        intent.entry,
        status: CollectionTransferStatus.settled,
        result: result,
      ),
    );
    try {
      await _moveEvidence.deleteOperation(intent.entry.id);
      final receipt = File(intent.receiptPath);
      if (await receipt.exists()) {
        // App-owned recovery receipts are consumed only after persistence.
        await receipt.delete();
      }
    } catch (_) {
      // The settled journal is authoritative; cleanup can be retried without
      // reporting a successfully committed organizational move as failed.
    }
  }

  /// Marks only confirmed physical deletions, including directory descendants.
  Future<void> markDeleted(MediaEntity source) async {
    CollectionAssetRefCursor? cursor;
    while (true) {
      final page = await _collections.pageAssetRefs(
        path: source.path,
        includeDescendants: source.type == MediaType.directory,
        after: cursor,
      );
      for (final profileId
          in page.references.map((asset) => asset.profileId).toSet()) {
        if (!await _profileExists(profileId)) {
          continue;
        }
        await _collections.updateAssetRefs(
          profileId: profileId,
          references: <CollectionAssetRef>[
            for (final asset in page.references)
              if (asset.profileId == profileId)
                _referenceAt(
                  asset,
                  asset.path,
                  null,
                  availabilityOverride: CollectionAssetAvailability.missing,
                ),
          ],
        );
      }
      if (!page.hasMore) {
        break;
      }
      cursor = page.nextCursor;
    }
  }

  /// Restores shared roots while preserving inaccessible and deleted records.
  Future<void> refreshVisibility(Set<String> profileIds) async {
    CollectionAssetRefCursor? cursor;
    while (true) {
      final page = await _collections.pageAssetRefs(after: cursor);
      for (final profileId in profileIds) {
        if (!await _profileExists(profileId)) {
          continue;
        }
        final references = page.references
            .where((asset) => asset.profileId == profileId)
            .toList();
        if (references.isEmpty) {
          continue;
        }
        final visible = await _catalog.resolvePaths(
          profileId: profileId,
          paths: references.map((asset) => asset.path),
        );
        await _collections.updateAssetRefs(
          profileId: profileId,
          references: <CollectionAssetRef>[
            for (final asset in references)
              _referenceAt(asset, asset.path, visible[asset.path]),
          ],
        );
      }
      if (!page.hasMore) {
        break;
      }
      cursor = page.nextCursor;
    }
  }

  /// Replays bounded pending intents before a profile starts collection analysis.
  ///
  /// Returns unresolved operation messages; inaccessible paths remain pending.
  Future<List<String>> recover(String profileId) async {
    final issues = <String>[];
    String? cursor;
    while (true) {
      final page = await _journal.pagePendingTransfers(
        profileId: profileId,
        afterOperationId: cursor,
      );
      for (final entry in page.entries) {
        try {
          final directory = await _receiptDirectory();
          final intent = CollectionMoveIntent(
            entry,
            p.join(directory.path, '${entry.id}.json'),
          );
          final receipt = File(intent.receiptPath);
          FileTransferResult? result;
          Map<String, dynamic>? payload;
          if (await receipt.exists()) {
            payload =
                jsonDecode(await receipt.readAsString())
                    as Map<String, dynamic>;
            result = FileTransferResult.fromMap(payload);
            final requestedSourcePath = payload['requestedSourcePath'];
            final receiptSourcePath = payload.containsKey('requestedSourcePath')
                ? requestedSourcePath
                : result.sourcePath;
            if (receiptSourcePath is! String ||
                p.normalize(receiptSourcePath) !=
                    p.normalize(entry.sourcePath)) {
              throw StateError('Move receipt does not match its source');
            }
          } else if (entry.destinationMetadata != null) {
            result = FileTransferResult.fromMap(
              jsonDecode(entry.destinationMetadata!) as Map<String, dynamic>,
            );
          }
          if (result == null) {
            final sourcePresent = await _withAccess(
              entry.sourceBookmarkData,
              () async =>
                  (await FileStat.stat(entry.sourcePath)).type !=
                  FileSystemEntityType.notFound,
            );
            if (sourcePresent) {
              await _journal.updateTransfer(
                profileId: entry.initiatingProfileId,
                entry: _updated(entry, status: CollectionTransferStatus.failed),
              );
              await _moveEvidence.deleteOperation(entry.id);
              continue;
            }
            throw StateError(
              'The move outcome needs source and destination verification',
            );
          }
          final recoveredResult = result;
          await _withAccess(entry.sourceBookmarkData, () async {
            await _withAccess(entry.destinationBookmarkData, () async {
              final source = await FileStat.stat(entry.sourcePath);
              final destination = await FileStat.stat(
                recoveredResult.destinationPath,
              );
              final expectedDestinationType = recoveredResult.isDirectory
                  ? FileSystemEntityType.directory
                  : FileSystemEntityType.file;
              if (source.type != FileSystemEntityType.notFound ||
                  destination.type != expectedDestinationType) {
                throw StateError(
                  'The source and destination do not verify a completed move',
                );
              }
              final phase = payload?['phase'];
              if (payload != null && phase != 'completed') {
                final device = payload['sourceDevice'];
                final inode = payload['sourceInode'];
                if (recoveredResult.sameVolume != true ||
                    device is! int ||
                    inode is! int) {
                  throw StateError(
                    'An interrupted move lacks same-volume identity proof',
                  );
                }
                final verifier = _physicalIdentityVerifier;
                final verified = verifier == null
                    ? await _bookmarks.verifyFileSystemIdentity(
                        path: recoveredResult.destinationPath,
                        device: device,
                        inode: inode,
                        bookmarkData: entry.destinationBookmarkData,
                      )
                    : await verifier(
                        path: recoveredResult.destinationPath,
                        device: device,
                        inode: inode,
                        bookmarkData: entry.destinationBookmarkData,
                      );
                if (!verified) {
                  throw StateError('The destination is not the original item');
                }
              }
              if (!recoveredResult.isDirectory ||
                  payload == null ||
                  phase == 'completed') {
                final observedRevision = collectionAssetRevision(
                  size: destination.size,
                  lastModified: destination.modified,
                );
                final recordedRevision = collectionAssetRevision(
                  size: recoveredResult.size,
                  lastModified: recoveredResult.lastModified,
                );
                if (observedRevision != recordedRevision) {
                  throw StateError(
                    'The destination revision differs from the move receipt',
                  );
                }
              }
              final original = _decodeMedia(
                jsonDecode(entry.sourceMetadata!) as Map<String, dynamic>,
              );
              await _reconcileCatalog(
                entry.initiatingProfileId,
                original,
                recoveredResult,
                entry.destinationBookmarkData,
              );
            });
          });
          await settleMove(intent, recoveredResult);
        } catch (error) {
          issues.add('${p.basename(entry.sourcePath)}: $error');
        }
      }
      if (!page.hasMore) {
        break;
      }
      cursor = page.nextCursor;
    }
    return issues;
  }

  Future<void> _remapReferences(
    CollectionTransferJournalEntry entry,
    FileTransferResult result, {
    required String? destinationBookmarkRootPath,
  }) async {
    final nativeSourceRevision = await _nativeSourceRevision(entry);
    final destinationBasePath = await _storedDestinationPath(
      entry,
      result,
      bookmarkRootPath: destinationBookmarkRootPath,
    );
    if (entry.transferKind == CollectionTransferKind.directory) {
      if (!result.isDirectory ||
          await FileSystemEntity.type(result.destinationPath) !=
              FileSystemEntityType.directory) {
        throw StateError(
          'The moved directory is unavailable at its destination.',
        );
      }
      for (final sourceAlias in _sourcePathAliases(entry)) {
        await _collections.remapSubjectDirectoryPaths(
          sourcePath: sourceAlias,
          destinationPath: destinationBasePath,
        );
      }
    }
    await _forEachSourceAliasPage(
      _sourcePathAliases(entry),
      includeDescendants:
          entry.transferKind == CollectionTransferKind.directory,
      action: (matchedSourcePath, references) async {
        final byProfile = <String, List<CollectionAssetRef>>{};
        for (final asset in references) {
          byProfile
              .putIfAbsent(asset.profileId, () => <CollectionAssetRef>[])
              .add(asset);
        }
        for (final group in byProfile.entries) {
          if (!await _profileExists(group.key)) {
            continue;
          }
          final paths = <String, String>{
            for (final asset in group.value)
              asset.assetId: _destinationPathForReference(
                asset.path,
                matchedSourcePath,
                destinationBasePath,
                isDirectory:
                    entry.transferKind == CollectionTransferKind.directory,
              ),
          };
          final visible = await _catalog.resolvePaths(
            profileId: group.key,
            paths: paths.values,
          );
          final observed = <String, LibraryCatalogAsset>{};
          final verifiedIds = await _moveEvidence.verifiedAssetIds(
            entry.id,
            group.value,
          );
          if (nativeSourceRevision != null) {
            verifiedIds.removeWhere(
              (id) => group.value.any(
                (asset) =>
                    asset.assetId == id &&
                    asset.revision != nativeSourceRevision,
              ),
            );
          }
          for (final asset in group.value) {
            final path = paths[asset.assetId]!;
            final stat = await FileStat.stat(path);
            if (stat.type == FileSystemEntityType.notFound) {
              throw StateError(
                'Moved file is unavailable during reconciliation: $path',
              );
            }
            observed[path] = LibraryCatalogAsset(
              name: p.basename(path),
              mediaId: generateMediaIdFromMetadata(
                size: stat.size,
                lastModified: stat.modified,
                fileName: p.basename(path),
              ),
              path: path,
              revision: collectionAssetRevision(
                size: stat.size,
                lastModified: stat.modified,
              ),
              type: asset.type,
              size: stat.size,
              lastModified: stat.modified,
              bookmarkData: visible[path]?.bookmarkData,
              directoryId: visible[path]?.directoryId ?? asset.directoryId,
              tagIds: visible[path]?.tagIds ?? asset.tagIds,
            );
          }
          for (final preservesEvidence in <bool>[false, true]) {
            final references = <CollectionAssetRef>[
              for (final asset in group.value)
                if ((verifiedIds.contains(asset.assetId) &&
                        observed[paths[asset.assetId]]!.size == asset.size &&
                        observed[paths[asset.assetId]]!.revision ==
                            asset.revision) ==
                    preservesEvidence)
                  _referenceAt(
                    asset,
                    paths[asset.assetId]!,
                    visible[paths[asset.assetId]],
                    observed: observed[paths[asset.assetId]],
                  ),
            ];
            if (references.isNotEmpty) {
              await _collections.updateAssetRefs(
                profileId: group.key,
                references: references,
                preserveEvidence: preservesEvidence,
              );
            }
          }
        }
      },
    );
  }

  Future<List<String>> _provenPathForms(
    String path, {
    required bool isDirectory,
    required String? bookmarkRootPath,
  }) async {
    final normalizedPath = p.normalize(path);
    final forms = <String>{normalizedPath};
    final canonicalPath = await _resolveExistingPath(
      normalizedPath,
      isDirectory: isDirectory,
    );
    if (canonicalPath == null) {
      return forms.toList(growable: false);
    }
    forms.add(canonicalPath);

    if (bookmarkRootPath == null) {
      return forms.toList(growable: false);
    }
    final canonicalRoot = await _resolveExistingPath(
      bookmarkRootPath,
      isDirectory: true,
    );
    if (canonicalRoot == null || !_containsPath(canonicalRoot, canonicalPath)) {
      return forms.toList(growable: false);
    }

    final rootRelativePath = p.relative(canonicalPath, from: canonicalRoot);
    final bookmarkSpelling = p.normalize(
      rootRelativePath == '.'
          ? bookmarkRootPath
          : p.join(bookmarkRootPath, rootRelativePath),
    );
    final canonicalBookmarkSpelling = await _resolveExistingPath(
      bookmarkSpelling,
      isDirectory: isDirectory,
    );
    if (canonicalBookmarkSpelling == canonicalPath) {
      forms.add(bookmarkSpelling);
    }
    return forms.toList(growable: false);
  }

  Future<void> _forEachSourceAliasPage(
    List<String> sourcePathAliases, {
    required bool includeDescendants,
    required Future<void> Function(
      String matchedSourcePath,
      List<CollectionAssetRef> references,
    )
    action,
  }) async {
    for (final sourceAlias in sourcePathAliases) {
      CollectionAssetRefCursor? cursor;
      while (true) {
        final page = await _collections.pageAssetRefs(
          path: sourceAlias,
          includeDescendants: includeDescendants,
          after: cursor,
        );
        if (page.references.isNotEmpty) {
          await action(sourceAlias, page.references);
        }
        if (!page.hasMore) {
          break;
        }
        cursor = page.nextCursor;
      }
    }
  }

  List<String> _sourcePathAliases(CollectionTransferJournalEntry entry) {
    final aliases = <String>{p.normalize(entry.sourcePath)};
    final metadata = entry.sourceMetadata;
    if (metadata == null) {
      return aliases.toList(growable: false);
    }
    try {
      final decoded = jsonDecode(metadata);
      if (decoded is! Map<String, dynamic>) {
        return aliases.toList(growable: false);
      }
      final storedAliases = decoded['sourcePathAliases'];
      if (storedAliases is Iterable<Object?>) {
        for (final alias in storedAliases) {
          if (alias is String && p.isAbsolute(alias)) {
            aliases.add(p.normalize(alias));
          }
        }
      }
    } on FormatException {
      // Legacy entries still use their exact persisted source spelling.
    }
    return aliases.toList(growable: false);
  }

  String _destinationPathForReference(
    String referencePath,
    String matchedSourcePath,
    String destinationBasePath, {
    required bool isDirectory,
  }) {
    final normalizedReference = p.normalize(referencePath);
    final normalizedSource = p.normalize(matchedSourcePath);
    if (normalizedReference == normalizedSource) {
      return destinationBasePath;
    }
    if (!isDirectory || !_containsPath(normalizedSource, normalizedReference)) {
      throw StateError('Reference is outside the proven source path.');
    }
    final relativePath = p.relative(
      normalizedReference,
      from: normalizedSource,
    );
    if (relativePath == '.' || p.isAbsolute(relativePath)) {
      throw StateError('Reference has an invalid source-relative path.');
    }
    return p.normalize(p.join(destinationBasePath, relativePath));
  }

  Future<String> _storedDestinationPath(
    CollectionTransferJournalEntry entry,
    FileTransferResult result, {
    required String? bookmarkRootPath,
  }) async {
    final isDirectory = entry.transferKind == CollectionTransferKind.directory;
    final requestedDirectoryPath = isDirectory
        ? result.destinationPath
        : p.dirname(result.destinationPath);
    final directoryResolution = await _catalog.resolveDestinationDirectory(
      path: requestedDirectoryPath,
      bookmarkData: entry.destinationBookmarkData,
    );
    if (directoryResolution != null) {
      return p.normalize(
        isDirectory
            ? directoryResolution.path
            : p.join(
                directoryResolution.path,
                p.basename(result.destinationPath),
              ),
      );
    }

    if (bookmarkRootPath != null) {
      final canonicalDestination = await _resolveExistingPath(
        result.destinationPath,
        isDirectory: isDirectory,
      );
      final canonicalBookmarkRoot = await _resolveExistingPath(
        bookmarkRootPath,
        isDirectory: true,
      );
      if (canonicalDestination != null &&
          canonicalBookmarkRoot != null &&
          _containsPath(canonicalBookmarkRoot, canonicalDestination)) {
        final relativePath = p.relative(
          canonicalDestination,
          from: canonicalBookmarkRoot,
        );
        final bookmarkSpelling = p.normalize(
          relativePath == '.'
              ? bookmarkRootPath
              : p.join(bookmarkRootPath, relativePath),
        );
        if (await _resolveExistingPath(
              bookmarkSpelling,
              isDirectory: isDirectory,
            ) ==
            canonicalDestination) {
          return bookmarkSpelling;
        }
      }
    }
    return p.normalize(result.destinationPath);
  }

  Future<String?> _resolveExistingPath(
    String path, {
    required bool isDirectory,
  }) async {
    try {
      final type = await FileSystemEntity.type(path, followLinks: false);
      if (type == FileSystemEntityType.link ||
          type == FileSystemEntityType.notFound ||
          (isDirectory && type != FileSystemEntityType.directory) ||
          (!isDirectory && type != FileSystemEntityType.file)) {
        return null;
      }
      return p.normalize(
        isDirectory
            ? await Directory(path).resolveSymbolicLinks()
            : await File(path).resolveSymbolicLinks(),
      );
    } on FileSystemException {
      return null;
    }
  }

  bool _containsPath(String parent, String candidate) {
    final normalizedParent = p.normalize(parent);
    final normalizedCandidate = p.normalize(candidate);
    return normalizedParent == normalizedCandidate ||
        p.isWithin(normalizedParent, normalizedCandidate);
  }

  Future<String?> _nativeSourceRevision(
    CollectionTransferJournalEntry entry,
  ) async {
    if (entry.transferKind != CollectionTransferKind.file) {
      return null;
    }
    final directory = await _receiptDirectory();
    final receipt = File(p.join(directory.path, '${entry.id}.json'));
    if (!await receipt.exists()) {
      return null;
    }
    final payload =
        jsonDecode(await receipt.readAsString()) as Map<String, dynamic>;
    final size = payload['sourceSize'];
    final modified = payload['sourceModifiedEpochMs'];
    if (size is! int || modified is! int) {
      return null;
    }
    return collectionAssetRevision(
      size: size,
      lastModified: DateTime.fromMillisecondsSinceEpoch(modified),
    );
  }

  Future<void> _verifySourceRevisions(
    CollectionTransferJournalEntry entry,
  ) async {
    await _forEachSourceAliasPage(
      _sourcePathAliases(entry),
      includeDescendants:
          entry.transferKind == CollectionTransferKind.directory,
      action: (_, references) async {
        final verified = <CollectionAssetRef>[];
        for (final asset in references) {
          final stat = await FileStat.stat(asset.path);
          if (stat.type == FileSystemEntityType.file &&
              collectionAssetRevision(
                    size: stat.size,
                    lastModified: stat.modified,
                  ) ==
                  asset.revision) {
            verified.add(asset);
          }
        }
        if (verified.isNotEmpty) {
          await _moveEvidence.saveVerifiedAssets(entry.id, verified);
        }
      },
    );
  }

  CollectionAssetRef _referenceAt(
    CollectionAssetRef asset,
    String path,
    LibraryCatalogAsset? current, {
    LibraryCatalogAsset? observed,
    CollectionAssetAvailability? availabilityOverride,
  }) => CollectionAssetRef(
    assetId: asset.assetId,
    profileId: asset.profileId,
    mediaId: current?.mediaId ?? observed?.mediaId ?? asset.mediaId,
    path: current?.path ?? path,
    name: p.basename(path),
    directoryId:
        current?.directoryId ?? observed?.directoryId ?? asset.directoryId,
    tagIds: current?.tagIds ?? asset.tagIds,
    type: current?.type ?? observed?.type ?? asset.type,
    size: current?.size ?? observed?.size ?? asset.size,
    lastModified:
        current?.lastModified ?? observed?.lastModified ?? asset.lastModified,
    bookmarkData: current?.bookmarkData ?? asset.bookmarkData,
    revision: current?.revision ?? observed?.revision ?? asset.revision,
    availability:
        availabilityOverride ??
        (current != null
            ? CollectionAssetAvailability.available
            : asset.availability == CollectionAssetAvailability.missing
            ? CollectionAssetAvailability.missing
            : CollectionAssetAvailability.accessDenied),
    lastObservedAt: DateTime.now(),
  );

  Future<T> _withAccess<T>(String? bookmark, Future<T> Function() action) =>
      _withResolvedAccess(bookmark, (_) => action());

  Future<T> _withResolvedAccess<T>(
    String? bookmark,
    Future<T> Function(String? bookmarkRootPath) action,
  ) async {
    if (bookmark == null) {
      return action(null);
    }
    final bookmarkRootPath = await _bookmarks.startAccessingBookmark(bookmark);
    try {
      return await action(bookmarkRootPath);
    } finally {
      await _bookmarks.stopAccessingBookmark(bookmark);
    }
  }

  CollectionTransferJournalEntry _updated(
    CollectionTransferJournalEntry entry, {
    required CollectionTransferStatus status,
    FileTransferResult? result,
  }) => CollectionTransferJournalEntry(
    id: entry.id,
    initiatingProfileId: entry.initiatingProfileId,
    profileIds: entry.profileIds,
    sourceMediaId: entry.sourceMediaId,
    sourcePath: entry.sourcePath,
    destinationPath: result?.destinationPath ?? entry.destinationPath,
    transferKind: entry.transferKind,
    sourceRevision: entry.sourceRevision,
    sourceMetadata: entry.sourceMetadata,
    destinationMetadata: result == null
        ? entry.destinationMetadata
        : jsonEncode(<String, Object>{
            'sourcePath': result.sourcePath,
            'destinationPath': result.destinationPath,
            'renamed': result.renamed,
            'sameVolume': result.sameVolume,
            'size': result.size,
            'modifiedEpochMs': result.lastModified.millisecondsSinceEpoch,
            'isDirectory': result.isDirectory,
          }),
    sourceBookmarkData: entry.sourceBookmarkData,
    destinationBookmarkData: entry.destinationBookmarkData,
    affectedAssetIds: entry.affectedAssetIds,
    status: status,
    createdAt: entry.createdAt,
    updatedAt: DateTime.now(),
  );

  static Map<String, Object?> _encodeMedia(MediaEntity media) =>
      <String, Object?>{
        'id': media.id,
        'path': media.path,
        'name': media.name,
        'type': media.type.name,
        'size': media.size,
        'modified': media.lastModified.microsecondsSinceEpoch,
        'tags': media.tagIds,
        'directoryId': media.directoryId,
        'bookmark': media.bookmarkData,
      };

  static MediaEntity _decodeMedia(Map<String, dynamic> value) => MediaEntity(
    id: value['id'] as String,
    path: value['path'] as String,
    name: value['name'] as String,
    type: MediaType.values.byName(value['type'] as String),
    size: value['size'] as int,
    lastModified: DateTime.fromMicrosecondsSinceEpoch(value['modified'] as int),
    tagIds: List<String>.from(value['tags'] as List<dynamic>),
    directoryId: value['directoryId'] as String,
    bookmarkData: value['bookmark'] as String?,
  );

  static Future<Directory> _defaultReceiptDirectory() async => Directory(
    p.join(
      (await getApplicationSupportDirectory()).path,
      'collections',
      'move_receipts',
    ),
  );
}
