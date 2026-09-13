import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

/// A persisted managed copy of an image imported from a URL.
class ImageLookupManagedAsset {
  const ImageLookupManagedAsset({
    required this.profileId,
    required this.assetId,
    required this.path,
    required this.originalUrl,
    required this.size,
    required this.lastModified,
  });

  final String profileId;
  final String assetId;
  final String path;
  final String originalUrl;
  final int size;
  final DateTime lastModified;
}

/// A unique partial file that can be filled incrementally and committed
/// atomically as a managed asset.
class ImageLookupAssetStaging {
  const ImageLookupAssetStaging({
    required this.profileId,
    required this.assetId,
    required this.originalUrl,
    required this.file,
    required String token,
  }) : _token = token;

  final String profileId;
  final String assetId;
  final String originalUrl;
  final File file;
  final String _token;
}

/// A lease which keeps one managed asset alive for one UI/workflow owner.
///
/// Leases are opaque on purpose: callers may transfer or release only the
/// lease they acquired, while the store keeps the actual owner bookkeeping.
class ImageLookupAssetLease {
  const ImageLookupAssetLease({
    required this.profileId,
    required this.assetId,
    required this.ownerId,
    required String token,
  }) : _token = token;

  final String profileId;
  final String assetId;
  final String ownerId;
  final String _token;
}

/// Storage and ownership boundary for profile-scoped URL image assets.
abstract interface class ImageLookupAssetStore {
  Future<void> initialize({
    Map<String, Iterable<String>> historyReferences =
        const <String, Iterable<String>>{},
  });

  Future<ImageLookupManagedAsset> saveAsset({
    required String profileId,
    required String originalUrl,
    required Uint8List bytes,
    String? assetId,
  });

  Future<ImageLookupAssetStaging> beginAsset({
    required String profileId,
    required String originalUrl,
    String? assetId,
  });

  Future<ImageLookupManagedAsset> commitAsset(ImageLookupAssetStaging staging);

  Future<void> discardAsset(ImageLookupAssetStaging staging);

  /// Deletes a committed asset when no history reference or lease protects it.
  Future<void> discardCommittedAsset({
    required String profileId,
    required String assetId,
  });

  Future<ImageLookupAssetLease> acquire({
    required String profileId,
    required String assetId,
    required String ownerId,
  });

  Future<ImageLookupAssetLease> transfer(
    ImageLookupAssetLease lease, {
    required String ownerId,
  });

  Future<void> release(ImageLookupAssetLease lease);

  Future<void> retainHistoryReferences(
    String profileId,
    Iterable<String> assetIds,
  );

  Future<void> releaseHistoryReferences(
    String profileId,
    Iterable<String> assetIds,
  );

  Future<String?> resolvePath({
    required String profileId,
    required String assetId,
  });

  /// Drops unpinned assets in a profile without tombstoning the profile.
  Future<void> clearProfile(String profileId);

  /// Tombstones a profile, preventing late work from recreating its assets.
  Future<void> deleteProfile(String profileId);
}

/// File-backed managed asset storage.
///
/// Files are stored below a generated profile directory and are never named
/// from URL text. A small JSON sidecar records ownership metadata; image bytes
/// are deliberately not stored in Isar.
class FileImageLookupAssetStore implements ImageLookupAssetStore {
  FileImageLookupAssetStore(this.rootDirectory, {Uuid uuid = const Uuid()})
    : _uuid = uuid;

  final Directory rootDirectory;
  final Uuid _uuid;

  final Map<String, _ManagedAssetRecord> _assets =
      <String, _ManagedAssetRecord>{};
  final Map<String, _LeaseRecord> _leases = <String, _LeaseRecord>{};
  final Map<String, Set<String>> _historyReferences = <String, Set<String>>{};
  final Set<String> _deletedProfiles = <String>{};
  final Map<String, ImageLookupAssetStaging> _staging =
      <String, ImageLookupAssetStaging>{};
  Future<void> _tail = Future<void>.value();
  bool _initialized = false;

  @override
  Future<void> initialize({
    Map<String, Iterable<String>> historyReferences =
        const <String, Iterable<String>>{},
  }) {
    return _locked(() async {
      if (_initialized) {
        return;
      }
      await _initializeLocked(historyReferences);
    });
  }

  @override
  Future<ImageLookupManagedAsset> saveAsset({
    required String profileId,
    required String originalUrl,
    required Uint8List bytes,
    String? assetId,
  }) {
    return _locked(() async {
      await _ensureInitializedLocked();
      _ensureProfileCanWrite(profileId);
      final staging = await _beginAssetLocked(
        profileId: profileId,
        originalUrl: originalUrl,
        assetId: assetId,
      );
      try {
        await staging.file.writeAsBytes(bytes, flush: true);
        return await _commitAssetLocked(staging);
      } catch (_) {
        await _discardAssetLocked(staging);
        rethrow;
      }
    });
  }

  @override
  Future<ImageLookupAssetStaging> beginAsset({
    required String profileId,
    required String originalUrl,
    String? assetId,
  }) {
    return _locked(() async {
      await _ensureInitializedLocked();
      _ensureProfileCanWrite(profileId);
      return _beginAssetLocked(
        profileId: profileId,
        originalUrl: originalUrl,
        assetId: assetId,
      );
    });
  }

  @override
  Future<ImageLookupManagedAsset> commitAsset(ImageLookupAssetStaging staging) {
    return _locked(() async {
      await _ensureInitializedLocked();
      final owned = _staging[staging._token];
      if (!identical(owned, staging)) {
        throw const ImageLookupAssetException(
          'Managed asset staging is invalid.',
        );
      }
      _ensureProfileCanWrite(staging.profileId);
      return _commitAssetLocked(staging);
    });
  }

  @override
  Future<void> discardAsset(ImageLookupAssetStaging staging) {
    return _locked(() async {
      await _ensureInitializedLocked();
      final owned = _staging[staging._token];
      if (!identical(owned, staging)) {
        return;
      }
      await _discardAssetLocked(staging);
    });
  }

  @override
  Future<void> discardCommittedAsset({
    required String profileId,
    required String assetId,
  }) {
    return _locked(() async {
      await _ensureInitializedLocked();
      _ensureSafeAssetId(assetId);
      await _deleteIfUnreferencedLocked(profileId, assetId);
    });
  }

  @override
  Future<ImageLookupAssetLease> acquire({
    required String profileId,
    required String assetId,
    required String ownerId,
  }) {
    return _locked(() async {
      await _ensureInitializedLocked();
      _ensureProfileCanWrite(profileId);
      _ensureSafeAssetId(assetId);
      final key = _assetKey(profileId, assetId);
      final record = _assets[key];
      if (record == null || !await _safeExistingAsset(record)) {
        throw const ImageLookupAssetException('Managed image is unavailable.');
      }
      final token = _uuid.v4();
      _leases[token] = _LeaseRecord(
        profileId: profileId,
        assetId: assetId,
        ownerId: ownerId,
      );
      return ImageLookupAssetLease(
        profileId: profileId,
        assetId: assetId,
        ownerId: ownerId,
        token: token,
      );
    });
  }

  @override
  Future<ImageLookupAssetLease> transfer(
    ImageLookupAssetLease lease, {
    required String ownerId,
  }) {
    return _locked(() async {
      await _ensureInitializedLocked();
      final record = _leases[lease._token];
      _ensureLease(lease, record);
      record!.ownerId = ownerId;
      return ImageLookupAssetLease(
        profileId: lease.profileId,
        assetId: lease.assetId,
        ownerId: ownerId,
        token: lease._token,
      );
    });
  }

  @override
  Future<void> release(ImageLookupAssetLease lease) {
    return _locked(() async {
      await _ensureInitializedLocked();
      final record = _leases[lease._token];
      if (record == null) {
        return;
      }
      _ensureLease(lease, record);
      _leases.remove(lease._token);
      await _deleteIfUnreferencedLocked(lease.profileId, lease.assetId);
    });
  }

  @override
  Future<void> retainHistoryReferences(
    String profileId,
    Iterable<String> assetIds,
  ) {
    return _locked(() async {
      await _ensureInitializedLocked();
      _ensureProfileCanWrite(profileId);
      final refs = _historyReferences.putIfAbsent(profileId, () => <String>{});
      for (final assetId in assetIds) {
        // History payloads can be older or corrupt. Ignore an unsafe cached id
        // rather than allowing one bad source to abort saving valid results.
        if (!_isSafeAssetId(assetId)) {
          continue;
        }
        if (_assets.containsKey(_assetKey(profileId, assetId))) {
          refs.add(assetId);
        }
      }
    });
  }

  @override
  Future<void> releaseHistoryReferences(
    String profileId,
    Iterable<String> assetIds,
  ) {
    return _locked(() async {
      await _ensureInitializedLocked();
      final refs = _historyReferences[profileId];
      if (refs == null) {
        return;
      }
      for (final assetId in assetIds) {
        refs.remove(assetId);
        await _deleteIfUnreferencedLocked(profileId, assetId);
      }
      if (refs.isEmpty) {
        _historyReferences.remove(profileId);
      }
    });
  }

  @override
  Future<String?> resolvePath({
    required String profileId,
    required String assetId,
  }) {
    return _locked(() async {
      await _ensureInitializedLocked();
      if (_deletedProfiles.contains(profileId)) {
        return null;
      }
      _ensureSafeAssetId(assetId);
      final record = _assets[_assetKey(profileId, assetId)];
      if (record == null || !await _safeExistingAsset(record)) {
        return null;
      }
      return record.path;
    });
  }

  @override
  Future<void> clearProfile(String profileId) {
    return _locked(() async {
      await _ensureInitializedLocked();
      _historyReferences.remove(profileId);
      final records = _assets.values
          .where((record) => record.profileId == profileId)
          .toList(growable: false);
      for (final record in records) {
        await _deleteIfUnreferencedLocked(profileId, record.assetId);
      }
    });
  }

  @override
  Future<void> deleteProfile(String profileId) {
    return _locked(() async {
      await _ensureInitializedLocked();
      _deletedProfiles.add(profileId);
      _historyReferences.remove(profileId);
      final records = _assets.values
          .where((record) => record.profileId == profileId)
          .toList(growable: false);
      for (final record in records) {
        // Active preview/search leases continue to own their bytes until the
        // workflow releases them; tombstoning only blocks new work.
        await _deleteIfUnreferencedLocked(profileId, record.assetId);
      }
    });
  }

  Future<void> _initializeLocked(
    Map<String, Iterable<String>> historyReferences, {
    bool preserveUnreferencedComplete = false,
  }) async {
    await rootDirectory.create(recursive: true);
    _historyReferences
      ..clear()
      ..addAll({
        for (final entry in historyReferences.entries)
          entry.key: entry.value.toSet(),
      });

    await for (final entity in rootDirectory.list(followLinks: false)) {
      if (entity is! Directory) {
        continue;
      }
      await _reconcileProfileDirectoryLocked(
        entity,
        preserveUnreferencedComplete: preserveUnreferencedComplete,
      );
    }
    _initialized = true;
  }

  Future<void> _reconcileProfileDirectoryLocked(
    Directory directory, {
    required bool preserveUnreferencedComplete,
  }) async {
    final entities = await directory.list(followLinks: false).toList();
    final seenAssets = <String>{};
    for (final entity in entities) {
      if (entity is File && p.basename(entity.path).endsWith('.partial')) {
        await _deleteSafeFile(entity, directory);
        continue;
      }
      if (entity is! File || !p.basename(entity.path).endsWith('.meta.json')) {
        continue;
      }
      try {
        final json = jsonDecode(await entity.readAsString());
        final parsed = _ManagedAssetRecord.fromJson(
          Map<String, dynamic>.from(json as Map<dynamic, dynamic>),
        );
        final expected = File(
          p.join(directory.path, '${parsed.assetId}.asset'),
        );
        seenAssets.add(p.basename(expected.path));
        if (!await _isSafeChild(entity, directory) ||
            !await _isSafeChild(expected, directory) ||
            !(await expected.exists()) ||
            _profileDirectoryName(parsed.profileId) !=
                p.basename(directory.path)) {
          await _deleteSafeFile(entity, directory);
          if (await _isSafeChild(expected, directory) &&
              await expected.exists()) {
            await _deleteSafeFile(expected, directory);
          }
          continue;
        }
        final refs = _historyReferences[parsed.profileId] ?? const <String>{};
        if (!preserveUnreferencedComplete && !refs.contains(parsed.assetId)) {
          await _deleteSafeFile(entity, directory);
          await _deleteSafeFile(expected, directory);
          continue;
        }
        final record = _ManagedAssetRecord(
          profileId: parsed.profileId,
          assetId: parsed.assetId,
          path: expected.path,
          originalUrl: parsed.originalUrl,
          size: parsed.size,
          lastModified: parsed.lastModified,
        );
        _assets[_assetKey(record.profileId, record.assetId)] = record;
      } catch (_) {
        await _deleteSafeFile(entity, directory);
      }
    }
    if (!preserveUnreferencedComplete) {
      for (final entity in entities) {
        if (entity is File &&
            p.basename(entity.path).endsWith('.asset') &&
            !seenAssets.contains(p.basename(entity.path))) {
          await _deleteSafeFile(entity, directory);
        }
      }
    }
  }

  Future<void> _ensureInitializedLocked() async {
    if (!_initialized) {
      await _initializeLocked(
        const <String, Iterable<String>>{},
        preserveUnreferencedComplete: true,
      );
    }
  }

  Future<Directory> _profileDirectoryLocked(String profileId) async {
    final directory = Directory(
      p.join(rootDirectory.path, _profileDirectoryName(profileId)),
    );
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    final root = await rootDirectory.resolveSymbolicLinks();
    final resolved = await directory.resolveSymbolicLinks();
    if (p.dirname(resolved) != root) {
      throw const ImageLookupAssetException(
        'Managed asset directory is unsafe.',
      );
    }
    return directory;
  }

  String _profileDirectoryName(String profileId) =>
      sha256.convert(utf8.encode(profileId)).toString();

  File _metadataFile(Directory directory, String assetId) =>
      File(p.join(directory.path, '$assetId.meta.json'));

  String _assetKey(String profileId, String assetId) => '$profileId::$assetId';

  Future<ImageLookupAssetStaging> _beginAssetLocked({
    required String profileId,
    required String originalUrl,
    String? assetId,
  }) async {
    final id = assetId ?? _uuid.v4();
    _ensureSafeAssetId(id);
    if (_assets.containsKey(_assetKey(profileId, id))) {
      throw const ImageLookupAssetException(
        'Managed asset id is already in use.',
      );
    }
    final directory = await _profileDirectoryLocked(profileId);
    if (await File(p.join(directory.path, '$id.asset')).exists() ||
        await _metadataFile(directory, id).exists()) {
      throw const ImageLookupAssetException(
        'Managed asset id is already in use.',
      );
    }
    final file = File(p.join(directory.path, '.$id.${_uuid.v4()}.partial'));
    if (!await _isSafeChild(file, directory)) {
      throw const ImageLookupAssetException('Managed asset path is unsafe.');
    }
    final staging = ImageLookupAssetStaging(
      profileId: profileId,
      assetId: id,
      originalUrl: originalUrl,
      file: file,
      token: _uuid.v4(),
    );
    _staging[staging._token] = staging;
    return staging;
  }

  Future<ImageLookupManagedAsset> _commitAssetLocked(
    ImageLookupAssetStaging staging,
  ) async {
    final directory = Directory(p.dirname(staging.file.path));
    final assetFile = File(p.join(directory.path, '${staging.assetId}.asset'));
    final metadataFile = _metadataFile(directory, staging.assetId);
    if (!await staging.file.exists() ||
        !await _isSafeChild(staging.file, directory) ||
        !await _isSafeChild(assetFile, directory) ||
        !await _isSafeChild(metadataFile, directory)) {
      throw const ImageLookupAssetException('Managed asset path is unsafe.');
    }
    final stat = await staging.file.stat();
    await staging.file.rename(assetFile.path);
    final record = _ManagedAssetRecord(
      profileId: staging.profileId,
      assetId: staging.assetId,
      path: assetFile.path,
      originalUrl: staging.originalUrl,
      size: stat.size,
      lastModified: stat.modified,
    );
    try {
      await metadataFile.writeAsString(
        jsonEncode(record.toJson()),
        flush: true,
      );
    } catch (_) {
      await _deleteSafeFile(assetFile, directory);
      rethrow;
    }
    _staging.remove(staging._token);
    _assets[_assetKey(record.profileId, record.assetId)] = record;
    return record.toManagedAsset();
  }

  Future<void> _discardAssetLocked(ImageLookupAssetStaging staging) async {
    _staging.remove(staging._token);
    final directory = Directory(p.dirname(staging.file.path));
    if (await _isSafeChild(staging.file, directory)) {
      await _deleteSafeFile(staging.file, directory);
    }
  }

  void _ensureProfileCanWrite(String profileId) {
    if (_deletedProfiles.contains(profileId)) {
      throw const ImageLookupAssetException(
        'This profile is no longer available.',
      );
    }
  }

  bool _isSafeAssetId(String assetId) =>
      RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(assetId);

  void _ensureSafeAssetId(String assetId) {
    if (!_isSafeAssetId(assetId)) {
      throw const ImageLookupAssetException('Managed asset id is invalid.');
    }
  }

  void _ensureLease(ImageLookupAssetLease lease, _LeaseRecord? record) {
    if (record == null ||
        record.profileId != lease.profileId ||
        record.assetId != lease.assetId ||
        record.ownerId != lease.ownerId) {
      throw const ImageLookupAssetException('Managed asset lease is invalid.');
    }
  }

  Future<bool> _safeExistingAsset(_ManagedAssetRecord record) async {
    final file = File(record.path);
    final directory = Directory(p.dirname(record.path));
    return await file.exists() && await _isSafeChild(file, directory);
  }

  Future<bool> _isSafeChild(File file, Directory directory) async {
    final expectedParent = await directory.resolveSymbolicLinks();
    if (p.dirname(file.path) != directory.path) {
      return false;
    }
    if (!await file.exists()) {
      return true;
    }
    final resolved = await file.resolveSymbolicLinks();
    return p.dirname(resolved) == expectedParent;
  }

  Future<void> _deleteIfUnreferencedLocked(
    String profileId,
    String assetId,
  ) async {
    if (_historyReferences[profileId]?.contains(assetId) ?? false) {
      return;
    }
    if (_leases.values.any(
      (lease) => lease.profileId == profileId && lease.assetId == assetId,
    )) {
      return;
    }
    final record = _assets.remove(_assetKey(profileId, assetId));
    if (record != null) {
      await _deleteRecordFilesLocked(record);
    }
  }

  Future<void> _deleteRecordFilesLocked(_ManagedAssetRecord record) async {
    final directory = Directory(p.dirname(record.path));
    final asset = File(record.path);
    final metadata = _metadataFile(directory, record.assetId);
    if (await _isSafeChild(asset, directory)) {
      await _deleteSafeFile(asset, directory);
    }
    if (await _isSafeChild(metadata, directory)) {
      await _deleteSafeFile(metadata, directory);
    }
  }

  Future<void> _deleteSafeFile(File file, Directory directory) async {
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.link) {
      // Unlink a symlink itself, never its target. The parent is still checked
      // so a crafted path cannot escape the generated profile partition.
      final parent = await directory.resolveSymbolicLinks();
      final resolvedParent = await file.parent.resolveSymbolicLinks();
      if (p.dirname(file.path) == directory.path && parent == resolvedParent) {
        await file.delete();
      }
      return;
    }
    if (await file.exists() && await _isSafeChild(file, directory)) {
      await file.delete();
    }
  }

  Future<T> _locked<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    final previous = _tail;
    _tail = previous.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }
}

class _ManagedAssetRecord {
  const _ManagedAssetRecord({
    required this.profileId,
    required this.assetId,
    required this.path,
    required this.originalUrl,
    required this.size,
    required this.lastModified,
  });

  final String profileId;
  final String assetId;
  final String path;
  final String originalUrl;
  final int size;
  final DateTime lastModified;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'profileId': profileId,
    'assetId': assetId,
    'originalUrl': originalUrl,
    'size': size,
    'lastModified': lastModified.toIso8601String(),
  };

  factory _ManagedAssetRecord.fromJson(Map<String, dynamic> json) {
    return _ManagedAssetRecord(
      profileId: json['profileId'] as String,
      assetId: json['assetId'] as String,
      path: json['path'] as String? ?? '',
      originalUrl: json['originalUrl'] as String,
      size: json['size'] as int,
      lastModified: DateTime.parse(json['lastModified'] as String),
    );
  }

  ImageLookupManagedAsset toManagedAsset() => ImageLookupManagedAsset(
    profileId: profileId,
    assetId: assetId,
    path: path,
    originalUrl: originalUrl,
    size: size,
    lastModified: lastModified,
  );
}

class _LeaseRecord {
  _LeaseRecord({
    required this.profileId,
    required this.assetId,
    required this.ownerId,
  });

  final String profileId;
  final String assetId;
  String ownerId;
}

/// A typed, user-safe managed-asset failure.
class ImageLookupAssetException implements Exception {
  const ImageLookupAssetException(this.message);

  final String message;

  @override
  String toString() => message;
}
