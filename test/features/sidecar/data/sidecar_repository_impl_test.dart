import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/sidecar/data/sidecar_file_service.dart';
import 'package:media_fast_view/features/sidecar/data/sidecar_repository_impl.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_backup.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_file_entry.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_file_stat.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_manifest.dart';
import 'package:path/path.dart' as p;

DirectoryEntity _rootFor(String path) => DirectoryEntity(
  id: 'root',
  path: path,
  name: p.basename(path),
  thumbnailPath: null,
  tagIds: const <String>[],
  lastModified: DateTime(2020),
);

SidecarManifest _manifest() => SidecarManifest(
  generatedAt: DateTime(2026),
  tags: const <String, SidecarTagDef>{'T': SidecarTagDef(color: 1)},
  files: const <String, SidecarFileEntry>{
    'a.jpg': SidecarFileEntry(size: 1, mtimeMs: 2, tags: <String>['T']),
    'missing.jpg': SidecarFileEntry(size: 1, mtimeMs: 2, tags: <String>['T']),
  },
);

SidecarManifest _manifestWithFiles(Map<String, SidecarFileEntry> files) =>
    SidecarManifest(
      generatedAt: DateTime(2026),
      tags: const <String, SidecarTagDef>{'T': SidecarTagDef(color: 1)},
      files: files,
    );

/// [SidecarFileService] decorator that delegates real stat work to the
/// production service while tracking concurrency and scope lifetime.
///
/// The delay makes overlapping reads observable; every behavioural assertion
/// still checks the repository's real output, never the instrumentation alone.
class _InstrumentedFileService implements SidecarFileService {
  _InstrumentedFileService({this.failFileNames = const <String>{}});

  static const Duration _delay = Duration(milliseconds: 5);

  final Set<String> failFileNames;
  final SidecarFileService _inner = const BookmarkSidecarFileService();

  int launched = 0;
  int completed = 0;
  int inFlight = 0;
  int maxInFlight = 0;
  bool scopeReleased = false;
  final List<String> requestedPaths = <String>[];
  final List<String> events = <String>[];

  @override
  Future<T> withAccess<T>(String? bookmarkData, Future<T> Function() body) {
    return _inner.withAccess(bookmarkData, () async {
      try {
        return await body();
      } finally {
        scopeReleased = true;
        events.add('released');
      }
    });
  }

  @override
  Future<SidecarFileStat?> statFile(String filePath) async {
    launched++;
    requestedPaths.add(filePath);
    inFlight++;
    if (inFlight > maxInFlight) {
      maxInFlight = inFlight;
    }
    try {
      await Future<void>.delayed(_delay);
      if (failFileNames.contains(p.basename(filePath))) {
        throw FileSystemException('Instrumented stat failure', filePath);
      }
      return await _inner.statFile(filePath);
    } finally {
      inFlight--;
      completed++;
      events.add('done:${p.basename(filePath)}');
    }
  }
}

void main() {
  late Directory tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('sidecar_repo_test');
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test(
    'resolves relative backup folders and captures live file stats',
    () async {
      final repository = const SidecarRepositoryImpl(
        fileService: BookmarkSidecarFileService(),
      );
      final album = await Directory(p.join(tempRoot.path, 'album')).create();
      await File(p.join(album.path, 'a.jpg')).writeAsBytes(<int>[0]);
      final backupRoot = SidecarBackupRoot(
        originalPath: '/old/library',
        name: 'library',
        manifestsByRelativeFolder: <String, SidecarManifest>{
          'album': _manifest(),
        },
      );

      final report = await repository.resolveBackupRoot(
        backupRoot,
        _rootFor(tempRoot.path),
      );

      expect(report.failures, isEmpty);
      expect(report.folders, hasLength(1));
      expect(report.folders.single.folderPath, album.path);
      expect(report.folders.single.liveStats, contains('a.jpg'));
      expect(report.folders.single.missingFileNames, <String>{'missing.jpg'});
    },
  );

  test(
    'rejects a constructed backup path that escapes the mapped root',
    () async {
      final repository = const SidecarRepositoryImpl(
        fileService: BookmarkSidecarFileService(),
      );
      final backupRoot = SidecarBackupRoot(
        originalPath: '/old/library',
        name: 'library',
        manifestsByRelativeFolder: <String, SidecarManifest>{
          '../outside': _manifest(),
        },
      );

      final report = await repository.resolveBackupRoot(
        backupRoot,
        _rootFor(tempRoot.path),
      );

      expect(report.folders, isEmpty);
      expect(report.failures, hasLength(1));
    },
  );

  test(
    'stats large folders concurrently but never more than eight at once',
    () async {
      const fileCount = 20;
      final fileService = _InstrumentedFileService();
      final repository = SidecarRepositoryImpl(fileService: fileService);
      final album = await Directory(p.join(tempRoot.path, 'album')).create();
      final files = <String, SidecarFileEntry>{};
      for (var i = 0; i < fileCount; i++) {
        final name = 'f$i.jpg';
        await File(p.join(album.path, name)).writeAsBytes(<int>[i]);
        files[name] = const SidecarFileEntry(
          size: 1,
          mtimeMs: 2,
          tags: <String>['T'],
        );
      }
      final backupRoot = SidecarBackupRoot(
        originalPath: '/old/library',
        name: 'library',
        manifestsByRelativeFolder: <String, SidecarManifest>{
          'album': _manifestWithFiles(files),
        },
      );
      var processed = 0;

      final report = await repository.resolveBackupRoot(
        backupRoot,
        _rootFor(tempRoot.path),
        onFolderProcessed: () => processed++,
      );

      expect(report.failures, isEmpty);
      expect(report.folders, hasLength(1));
      expect(report.folders.single.liveStats.keys.toSet(), files.keys.toSet());
      expect(report.folders.single.missingFileNames, isEmpty);
      for (final name in files.keys) {
        expect(report.folders.single.liveStats[name]!.size, 1);
      }
      expect(processed, 1);
      expect(fileService.launched, fileCount);
      expect(fileService.maxInFlight, greaterThan(1));
      expect(fileService.maxInFlight, lessThanOrEqualTo(8));
    },
  );

  test(
    'drains in-flight stats on error and still resolves later folders',
    () async {
      final fileService = _InstrumentedFileService(
        failFileNames: const <String>{'boom.jpg'},
      );
      final repository = SidecarRepositoryImpl(fileService: fileService);
      final bad = await Directory(p.join(tempRoot.path, 'bad')).create();
      final badFiles = <String, SidecarFileEntry>{};
      for (var i = 0; i < 10; i++) {
        final name = i == 0 ? 'boom.jpg' : 'b$i.jpg';
        await File(p.join(bad.path, name)).writeAsBytes(<int>[i]);
        badFiles[name] = const SidecarFileEntry(
          size: 1,
          mtimeMs: 2,
          tags: <String>['T'],
        );
      }
      final good = await Directory(p.join(tempRoot.path, 'good')).create();
      await File(p.join(good.path, 'ok.jpg')).writeAsBytes(<int>[7]);
      final backupRoot = SidecarBackupRoot(
        originalPath: '/old/library',
        name: 'library',
        manifestsByRelativeFolder: <String, SidecarManifest>{
          'bad': _manifestWithFiles(badFiles),
          'good': _manifestWithFiles(<String, SidecarFileEntry>{
            'ok.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
            'gone.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
          }),
        },
      );
      var processed = 0;

      final report = await repository.resolveBackupRoot(
        backupRoot,
        _rootFor(tempRoot.path),
        onFolderProcessed: () => processed++,
      );

      expect(report.failures, hasLength(1));
      expect(report.failures.single, p.join(tempRoot.path, 'bad'));
      expect(report.folders, hasLength(1));
      expect(report.folders.single.folderPath, good.path);
      expect(report.folders.single.liveStats.keys, <String>['ok.jpg']);
      expect(report.folders.single.liveStats['ok.jpg']!.size, 1);
      expect(
        report.folders.single.missingFileNames,
        <String>{'gone.jpg'},
      );
      expect(processed, 2);
      // Every launched read ran to completion before the bookmark scope was
      // released, even though one of them failed.
      expect(fileService.scopeReleased, isTrue);
      expect(fileService.events.last, 'released');
      for (final path in fileService.requestedPaths) {
        expect(
          fileService.events,
          contains('done:${p.basename(path)}'),
        );
        expect(
          fileService.events.indexOf('done:${p.basename(path)}'),
          lessThan(fileService.events.indexOf('released')),
        );
      }
    },
  );

  test(
    'never issues stat requests for unsafe folders or file names',
    () async {
      final fileService = _InstrumentedFileService();
      final repository = SidecarRepositoryImpl(fileService: fileService);
      final good = await Directory(p.join(tempRoot.path, 'good')).create();
      await File(p.join(good.path, 'ok.jpg')).writeAsBytes(<int>[9]);
      final backupRoot = SidecarBackupRoot(
        originalPath: '/old/library',
        name: 'library',
        manifestsByRelativeFolder: <String, SidecarManifest>{
          '../outside': _manifest(),
          'tricky': _manifestWithFiles(<String, SidecarFileEntry>{
            '../evil.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
          }),
          'good': _manifestWithFiles(<String, SidecarFileEntry>{
            'ok.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
          }),
        },
      );
      var processed = 0;

      final report = await repository.resolveBackupRoot(
        backupRoot,
        _rootFor(tempRoot.path),
        onFolderProcessed: () => processed++,
      );

      expect(report.folders, hasLength(1));
      expect(report.folders.single.folderPath, good.path);
      expect(report.folders.single.liveStats.keys, <String>['ok.jpg']);
      expect(report.failures, hasLength(2));
      expect(processed, 3);
      for (final path in fileService.requestedPaths) {
        expect(p.isWithin(tempRoot.path, path), isTrue);
      }
      expect(
        fileService.requestedPaths,
        <String>[p.join(good.path, 'ok.jpg')],
      );
    },
  );
}
