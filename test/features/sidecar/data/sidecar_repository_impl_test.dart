import 'dart:async';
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
  final Map<String, Completer<void>> gates = <String, Completer<void>>{};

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
      final gate = gates[p.basename(filePath)];
      if (gate != null) {
        await gate.future;
      }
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

Future<void> _waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for condition');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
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

  test(
    'rolling scheduler starts a ninth request while a first-wave slot is blocked',
    () async {
      final fileService = _InstrumentedFileService();
      final repository = SidecarRepositoryImpl(fileService: fileService);
      final album = await Directory(p.join(tempRoot.path, 'album')).create();
      final files = <String, SidecarFileEntry>{};
      for (var i = 0; i < 9; i++) {
        final name = 'f$i.jpg';
        await File(
          p.join(album.path, name),
        ).writeAsBytes(<int>[i, i, i, i, i]);
        files[name] = const SidecarFileEntry(
          size: 1,
          mtimeMs: 2,
          tags: <String>['T'],
        );
      }
      fileService.gates['f0.jpg'] = Completer<void>();
      final backupRoot = SidecarBackupRoot(
        originalPath: '/old/library',
        name: 'library',
        manifestsByRelativeFolder: <String, SidecarManifest>{
          'album': _manifestWithFiles(files),
        },
      );
      var processed = 0;
      final pending = repository.resolveBackupRoot(
        backupRoot,
        _rootFor(tempRoot.path),
        onFolderProcessed: () => processed++,
      );
      unawaited(pending.then((_) {}));

      // With per-folder waves the ninth file waits for the full first wave;
      // with the rolling budget it launches as soon as any slot frees.
      await _waitFor(() => fileService.launched >= 9);
      // Lower bound only: at f8's launch a slot had freed, so at least one
      // stat settled while f0 stayed gated and the budget held. An upper
      // bound here would race the 5ms instrumented delay against the poll.
      expect(fileService.completed, greaterThanOrEqualTo(1));
      expect(fileService.gates['f0.jpg']!.isCompleted, isFalse);
      expect(fileService.maxInFlight, lessThanOrEqualTo(8));
      expect(fileService.scopeReleased, isFalse);

      fileService.gates['f0.jpg']!.complete();
      final report = await pending;

      expect(report.failures, isEmpty);
      expect(report.folders, hasLength(1));
      expect(report.folders.single.liveStats.keys.toSet(), files.keys.toSet());
      // Real prod values: five payload bytes per file laid down above.
      for (var i = 0; i < 9; i++) {
        expect(report.folders.single.liveStats['f$i.jpg']!.size, 5);
        expect(
          report.folders.single.liveStats['f$i.jpg']!.mtimeMs,
          greaterThan(0),
        );
      }
      expect(report.folders.single.missingFileNames, isEmpty);
      expect(processed, 1);
      expect(fileService.maxInFlight, lessThanOrEqualTo(8));
      expect(fileService.scopeReleased, isTrue);
    },
  );

  test(
    'small folders overlap under one aggregate eight-stat budget',
    () async {
      final fileService = _InstrumentedFileService();
      final repository = SidecarRepositoryImpl(fileService: fileService);
      final first = await Directory(p.join(tempRoot.path, 'a')).create();
      final second = await Directory(p.join(tempRoot.path, 'b')).create();
      Map<String, SidecarFileEntry> names(String prefix) => <String,
        SidecarFileEntry>{
        for (var i = 0; i < 5; i++)
          '$prefix$i.jpg': const SidecarFileEntry(
            size: 1,
            mtimeMs: 2,
            tags: <String>['T'],
          ),
      };
      for (var i = 0; i < 5; i++) {
        await File(p.join(first.path, 'a$i.jpg')).writeAsBytes(<int>[i]);
        await File(p.join(second.path, 'b$i.jpg')).writeAsBytes(<int>[i]);
      }
      fileService.gates['a0.jpg'] = Completer<void>();
      final backupRoot = SidecarBackupRoot(
        originalPath: '/old/library',
        name: 'library',
        manifestsByRelativeFolder: <String, SidecarManifest>{
          'a': _manifestWithFiles(names('a')),
          'b': _manifestWithFiles(names('b')),
        },
      );
      var processed = 0;
      final pending = repository.resolveBackupRoot(
        backupRoot,
        _rootFor(tempRoot.path),
        onFolderProcessed: () => processed++,
      );
      unawaited(pending.then((_) {}));

      // Sequential folders would never touch b/ while a0 stays blocked.
      await _waitFor(
        () => fileService.requestedPaths.any(
          (path) => p.basename(path).startsWith('b'),
        ),
      );
      expect(fileService.gates['a0.jpg']!.isCompleted, isFalse);
      expect(fileService.maxInFlight, lessThanOrEqualTo(8));
      expect(fileService.scopeReleased, isFalse);

      fileService.gates['a0.jpg']!.complete();
      final report = await pending;

      expect(report.failures, isEmpty);
      expect(report.folders, hasLength(2));
      expect(report.folders[0].folderPath, first.path);
      expect(report.folders[1].folderPath, second.path);
      expect(report.folders[0].liveStats.keys.toSet(), names('a').keys.toSet());
      expect(report.folders[1].liveStats.keys.toSet(), names('b').keys.toSet());
      expect(processed, 2);
      expect(fileService.maxInFlight, lessThanOrEqualTo(8));
    },
  );

  test(
    'captures real size/mtime and missing names including an absent folder',
    () async {
      final fileService = _InstrumentedFileService();
      final repository = SidecarRepositoryImpl(fileService: fileService);
      final album = await Directory(p.join(tempRoot.path, 'album')).create();
      final payload = <int>[1, 2, 3, 4, 5, 6, 7];
      await File(p.join(album.path, 'real.jpg')).writeAsBytes(payload);
      final diskStat = await FileStat.stat(p.join(album.path, 'real.jpg'));
      final backupRoot = SidecarBackupRoot(
        originalPath: '/old/library',
        name: 'library',
        manifestsByRelativeFolder: <String, SidecarManifest>{
          'album': _manifestWithFiles(<String, SidecarFileEntry>{
            'real.jpg': const SidecarFileEntry(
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
          // Never created on disk: every entry must surface as missing,
          // not as a folder failure.
          'absent': _manifestWithFiles(<String, SidecarFileEntry>{
            'x.jpg': const SidecarFileEntry(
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

      expect(report.failures, isEmpty);
      expect(report.folders, hasLength(2));
      expect(report.folders[0].folderPath, album.path);
      expect(report.folders[0].liveStats.keys, <String>['real.jpg']);
      expect(report.folders[0].liveStats['real.jpg']!.size, payload.length);
      expect(
        report.folders[0].liveStats['real.jpg']!.mtimeMs,
        diskStat.modified.millisecondsSinceEpoch,
      );
      expect(report.folders[0].missingFileNames, <String>{'gone.jpg'});
      expect(
        report.folders[1].folderPath,
        p.join(tempRoot.path, 'absent'),
      );
      expect(report.folders[1].liveStats, isEmpty);
      expect(report.folders[1].missingFileNames, <String>{'x.jpg'});
      expect(processed, 2);
    },
  );

  test(
    'keeps manifest order for folders and failures under reversed completion',
    () async {
      final fileService = _InstrumentedFileService(
        failFileNames: const <String>{'boom.jpg'},
      );
      final repository = SidecarRepositoryImpl(fileService: fileService);
      final first = await Directory(p.join(tempRoot.path, 'f1')).create();
      final second = await Directory(p.join(tempRoot.path, 'f2')).create();
      final third = await Directory(p.join(tempRoot.path, 'f3')).create();
      await File(p.join(first.path, 'one.jpg')).writeAsBytes(<int>[1]);
      await File(p.join(second.path, 'boom.jpg')).writeAsBytes(<int>[2]);
      await File(p.join(third.path, 'three.jpg')).writeAsBytes(<int>[3]);
      for (final name in <String>['one.jpg', 'boom.jpg', 'three.jpg']) {
        fileService.gates[name] = Completer<void>();
      }
      final backupRoot = SidecarBackupRoot(
        originalPath: '/old/library',
        name: 'library',
        manifestsByRelativeFolder: <String, SidecarManifest>{
          'f1': _manifestWithFiles(<String, SidecarFileEntry>{
            'one.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
          }),
          'f2': _manifestWithFiles(<String, SidecarFileEntry>{
            'boom.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
          }),
          'f3': _manifestWithFiles(<String, SidecarFileEntry>{
            'three.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
          }),
        },
      );
      var processed = 0;
      final pending = repository.resolveBackupRoot(
        backupRoot,
        _rootFor(tempRoot.path),
        onFolderProcessed: () => processed++,
      );
      unawaited(pending.then((_) {}));
      await _waitFor(() => fileService.launched == 3);

      // Complete in reverse manifest order: f3, f2, then f1.
      fileService.gates['three.jpg']!.complete();
      await _waitFor(
        () => fileService.events.contains('done:three.jpg'),
      );
      fileService.gates['boom.jpg']!.complete();
      await _waitFor(() => fileService.events.contains('done:boom.jpg'));
      fileService.gates['one.jpg']!.complete();
      final report = await pending;

      expect(report.folders.map((f) => f.folderPath).toList(), <String>[
        first.path,
        third.path,
      ]);
      expect(report.failures, <String>[second.path]);
      expect(report.folders[0].liveStats['one.jpg']!.size, 1);
      expect(report.folders[1].liveStats['three.jpg']!.size, 1);
      // One callback per folder even though completions ran backwards.
      expect(processed, 3);
      // The good folder after the failure still resolved.
      expect(report.folders, hasLength(2));
    },
  );

  test(
    'releases scope only after every launched request finishes',
    () async {
      final fileService = _InstrumentedFileService();
      final repository = SidecarRepositoryImpl(fileService: fileService);
      final first = await Directory(p.join(tempRoot.path, 'a')).create();
      final second = await Directory(p.join(tempRoot.path, 'b')).create();
      await File(p.join(first.path, 'a0.jpg')).writeAsBytes(<int>[0]);
      await File(p.join(first.path, 'a1.jpg')).writeAsBytes(<int>[1]);
      await File(p.join(second.path, 'b0.jpg')).writeAsBytes(<int>[2]);
      await File(p.join(second.path, 'b1.jpg')).writeAsBytes(<int>[3]);
      for (final name in <String>['a0.jpg', 'a1.jpg', 'b0.jpg', 'b1.jpg']) {
        fileService.gates[name] = Completer<void>();
      }
      final backupRoot = SidecarBackupRoot(
        originalPath: '/old/library',
        name: 'library',
        manifestsByRelativeFolder: <String, SidecarManifest>{
          'a': _manifestWithFiles(<String, SidecarFileEntry>{
            'a0.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
            'a1.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
          }),
          'b': _manifestWithFiles(<String, SidecarFileEntry>{
            'b0.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
            'b1.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
          }),
        },
      );
      var processed = 0;
      var finished = false;
      final pending = repository
          .resolveBackupRoot(
            backupRoot,
            _rootFor(tempRoot.path),
            onFolderProcessed: () => processed++,
          )
          .then((report) {
            finished = true;
            return report;
          });
      unawaited(pending);
      await _waitFor(() => fileService.launched == 4);
      expect(finished, isFalse);
      expect(fileService.scopeReleased, isFalse);

      for (final name in <String>['a0.jpg', 'a1.jpg', 'b0.jpg', 'b1.jpg']) {
        fileService.gates[name]!.complete();
      }
      final report = await pending;

      expect(finished, isTrue);
      expect(report.failures, isEmpty);
      expect(report.folders, hasLength(2));
      expect(report.folders[0].folderPath, first.path);
      expect(report.folders[1].folderPath, second.path);
      expect(report.folders[0].liveStats.keys.toSet(), <String>{
        'a0.jpg',
        'a1.jpg',
      });
      expect(report.folders[1].liveStats.keys.toSet(), <String>{
        'b0.jpg',
        'b1.jpg',
      });
      expect(processed, 2);
      expect(fileService.scopeReleased, isTrue);
      expect(fileService.events.last, 'released');
      for (final path in fileService.requestedPaths) {
        expect(
          fileService.events.indexOf('done:${p.basename(path)}'),
          lessThan(fileService.events.indexOf('released')),
        );
      }
    },
  );

  test(
    'issues zero stats when a safe name is followed by an unsafe name',
    () async {
      final fileService = _InstrumentedFileService();
      final repository = SidecarRepositoryImpl(fileService: fileService);
      final tricky = await Directory(p.join(tempRoot.path, 'tricky')).create();
      await File(p.join(tricky.path, 'ok.jpg')).writeAsBytes(<int>[4, 5]);
      final good = await Directory(p.join(tempRoot.path, 'good')).create();
      await File(p.join(good.path, 'fine.jpg')).writeAsBytes(<int>[6]);
      final backupRoot = SidecarBackupRoot(
        originalPath: '/old/library',
        name: 'library',
        manifestsByRelativeFolder: <String, SidecarManifest>{
          // Safe first, unsafe second: the whole folder must see no IO.
          'tricky': _manifestWithFiles(<String, SidecarFileEntry>{
            'ok.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
            '../evil.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
          }),
          'good': _manifestWithFiles(<String, SidecarFileEntry>{
            'fine.jpg': const SidecarFileEntry(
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
      expect(report.folders.single.liveStats['fine.jpg']!.size, 1);
      expect(report.failures, <String>[tricky.path]);
      expect(processed, 2);
      expect(
        fileService.requestedPaths,
        <String>[p.join(good.path, 'fine.jpg')],
      );
    },
  );

  test(
    'fires a settled folder callback before gated folders finish',
    () async {
      final fileService = _InstrumentedFileService();
      final repository = SidecarRepositoryImpl(fileService: fileService);
      final slow = await Directory(p.join(tempRoot.path, 'slow')).create();
      await File(p.join(slow.path, 's0.jpg')).writeAsBytes(<int>[0]);
      await File(p.join(slow.path, 's1.jpg')).writeAsBytes(<int>[1]);
      final fast = await Directory(p.join(tempRoot.path, 'fast')).create();
      await File(p.join(fast.path, 'f0.jpg')).writeAsBytes(<int>[2]);
      // Slow folder stays gated; the fast folder settles on its own.
      fileService.gates['s0.jpg'] = Completer<void>();
      fileService.gates['s1.jpg'] = Completer<void>();
      final backupRoot = SidecarBackupRoot(
        originalPath: '/old/library',
        name: 'library',
        manifestsByRelativeFolder: <String, SidecarManifest>{
          'slow': _manifestWithFiles(<String, SidecarFileEntry>{
            's0.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
            's1.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
          }),
          'fast': _manifestWithFiles(<String, SidecarFileEntry>{
            'f0.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
          }),
        },
      );
      var processed = 0;
      final pending = repository.resolveBackupRoot(
        backupRoot,
        _rootFor(tempRoot.path),
        onFolderProcessed: () => processed++,
      );
      unawaited(pending.then((_) {}));
      // The fast folder's callback arrives while the slow gates are still
      // closed: progress is incremental, not bunched at the end.
      await _waitFor(() => processed == 1);
      expect(fileService.gates['s0.jpg']!.isCompleted, isFalse);
      expect(fileService.gates['s1.jpg']!.isCompleted, isFalse);
      fileService.gates['s0.jpg']!.complete();
      fileService.gates['s1.jpg']!.complete();
      final report = await pending;
      expect(report.folders, hasLength(2));
      expect(processed, 2);
    },
  );

  test(
    'stops issuing stats for a folder that already failed',
    () async {
      // Ten files in the failing folder exceed the 8-slot budget, so the
      // last two are still queued when the first stat throws; the skip
      // branch must pass over them without touching the filesystem.
      final fileService = _InstrumentedFileService(
        failFileNames: const <String>{'x0.jpg'},
      );
      final repository = SidecarRepositoryImpl(fileService: fileService);
      final flaky = await Directory(p.join(tempRoot.path, 'flaky')).create();
      final names = <String>[
        for (var i = 0; i < 10; i++) 'x$i.jpg',
      ];
      for (final name in names) {
        await File(p.join(flaky.path, name)).writeAsBytes(<int>[0]);
        if (name != 'x0.jpg') {
          fileService.gates[name] = Completer<void>();
        }
      }
      final steady = await Directory(p.join(tempRoot.path, 'steady')).create();
      await File(p.join(steady.path, 'y0.jpg')).writeAsBytes(<int>[1]);
      final backupRoot = SidecarBackupRoot(
        originalPath: '/old/library',
        name: 'library',
        manifestsByRelativeFolder: <String, SidecarManifest>{
          'flaky': _manifestWithFiles(<String, SidecarFileEntry>{
            for (final name in names)
              name: const SidecarFileEntry(
                size: 1,
                mtimeMs: 2,
                tags: <String>['T'],
              ),
          }),
          'steady': _manifestWithFiles(<String, SidecarFileEntry>{
            'y0.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
          }),
        },
      );
      var processed = 0;
      final pending = repository.resolveBackupRoot(
        backupRoot,
        _rootFor(tempRoot.path),
        onFolderProcessed: () => processed++,
      );
      unawaited(pending.then((_) {}));
      // Let the failure land and the initial burst settle, then release the
      // remaining gates so the run can drain.
      await _waitFor(() => fileService.completed >= 1);
      for (final name in names) {
        fileService.gates[name]?.complete();
      }
      final report = await pending;
      expect(report.failures, <String>[flaky.path]);
      expect(report.folders.single.folderPath, steady.path);
      // x8/x9 were never issued: slots freed by the gated x1..x7, yet the
      // failed folder's tail was skipped at dequeue time.
      final basenames = fileService.requestedPaths
          .map(p.basename)
          .toSet();
      expect(basenames.contains('x8.jpg'), isFalse);
      expect(basenames.contains('x9.jpg'), isFalse);
      expect(basenames.contains('y0.jpg'), isTrue);
      // Exactly one callback per folder despite the skip path.
      expect(processed, 2);
    },
  );

  test(
    'a throwing progress callback still drains before scope release',
    () async {
      // Ten gated files over the 8-slot budget plus one ungated file in a
      // second folder. The second folder settles first and its callback
      // throws; the drain in the scheduler's finally must still wait out
      // the remaining gated stats before the bookmark scope releases.
      final fileService = _InstrumentedFileService();
      final repository = SidecarRepositoryImpl(fileService: fileService);
      final crowded = await Directory(
        p.join(tempRoot.path, 'crowded'),
      ).create();
      final names = <String>[
        for (var i = 0; i < 10; i++) 'c$i.jpg',
      ];
      for (final name in names) {
        await File(p.join(crowded.path, name)).writeAsBytes(<int>[0]);
        fileService.gates[name] = Completer<void>();
      }
      final quick = await Directory(p.join(tempRoot.path, 'quick')).create();
      await File(p.join(quick.path, 'q0.jpg')).writeAsBytes(<int>[1]);
      final backupRoot = SidecarBackupRoot(
        originalPath: '/old/library',
        name: 'library',
        manifestsByRelativeFolder: <String, SidecarManifest>{
          'crowded': _manifestWithFiles(<String, SidecarFileEntry>{
            for (final name in names)
              name: const SidecarFileEntry(
                size: 1,
                mtimeMs: 2,
                tags: <String>['T'],
              ),
          }),
          'quick': _manifestWithFiles(<String, SidecarFileEntry>{
            'q0.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
          }),
        },
      );
      var calls = 0;
      var finished = false;
      Object? thrown;
      final pending = repository.resolveBackupRoot(
        backupRoot,
        _rootFor(tempRoot.path),
        onFolderProcessed: () {
          calls++;
          if (calls == 1) {
            throw StateError('progress consumer blew up');
          }
        },
      );
      unawaited(
        pending.then((_) {
          finished = true;
        }, onError: (Object error) {
          thrown = error;
          finished = true;
        }),
      );
      // Drive the first burst, then free two slots so the tail of the
      // crowd plus the quick folder launch. The quick file settles first
      // and its callback throws while the gated crowd is still in flight.
      await _waitFor(() => fileService.launched == 8);
      fileService.gates['c0.jpg']!.complete();
      await _waitFor(() => fileService.launched == 9);
      fileService.gates['c1.jpg']!.complete();
      fileService.gates['c2.jpg']!.complete();
      await _waitFor(() => fileService.launched == 11);
      await _waitFor(() => fileService.completed == 4);
      expect(calls, 1);
      // Release the rest; the drain must wait them out before scope exit,
      // then the callback error surfaces instead of a report.
      for (final name in names) {
        final gate = fileService.gates[name];
        if (gate != null && !gate.isCompleted) {
          gate.complete();
        }
      }
      await _waitFor(() => finished);
      expect(thrown, isStateError);
      expect(fileService.scopeReleased, isTrue);
      // Nothing stranded: every launched stat settled before release.
      expect(fileService.completed, fileService.launched);
      expect(fileService.launched, 11);
    },
  );

  test(
    'a second callback failure in the same window still surfaces loudly',
    () async {
      // Two single-file folders whose stats settle back-to-back: the first
      // callback succeeds, the second throws. A naive Future.any drain
      // would swallow an error arriving after the first completion; the
      // scheduler captures it instead and rethrows after draining.
      final fileService = _InstrumentedFileService();
      final repository = SidecarRepositoryImpl(fileService: fileService);
      final first = await Directory(p.join(tempRoot.path, 'first')).create();
      await File(p.join(first.path, 'a.jpg')).writeAsBytes(<int>[0]);
      final second = await Directory(
        p.join(tempRoot.path, 'second'),
      ).create();
      await File(p.join(second.path, 'b.jpg')).writeAsBytes(<int>[1]);
      fileService.gates['a.jpg'] = Completer<void>();
      fileService.gates['b.jpg'] = Completer<void>();
      final backupRoot = SidecarBackupRoot(
        originalPath: '/old/library',
        name: 'library',
        manifestsByRelativeFolder: <String, SidecarManifest>{
          'first': _manifestWithFiles(<String, SidecarFileEntry>{
            'a.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
          }),
          'second': _manifestWithFiles(<String, SidecarFileEntry>{
            'b.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
          }),
        },
      );
      var calls = 0;
      final pending = repository.resolveBackupRoot(
        backupRoot,
        _rootFor(tempRoot.path),
        onFolderProcessed: () {
          calls++;
          if (calls == 2) {
            throw StateError('second callback blew up');
          }
        },
      );
      unawaited(pending.then((_) {}, onError: (_) {}));
      await _waitFor(() => fileService.launched == 2);
      // Release both stats back-to-back so their callbacks fire in the
      // same completion window.
      fileService.gates['a.jpg']!.complete();
      fileService.gates['b.jpg']!.complete();
      await expectLater(pending, throwsStateError);
      expect(calls, 2);
      // Both stats settled before the scope released: nothing stranded.
      expect(fileService.scopeReleased, isTrue);
      expect(fileService.completed, 2);
      expect(fileService.completed, fileService.launched);
    },
  );

  test(
    'a throwing callback on a validation-failed folder still propagates',
    () async {
      // The good folder settles and fires first; the unsafe folder never
      // launches a stat (phase-1 validation) and fires only in phase 3.
      // Without a post-assembly rethrow that second failure would be
      // swallowed and the run would complete normally.
      final fileService = _InstrumentedFileService();
      final repository = SidecarRepositoryImpl(fileService: fileService);
      final good = await Directory(p.join(tempRoot.path, 'good')).create();
      await File(p.join(good.path, 'fine.jpg')).writeAsBytes(<int>[1]);
      final backupRoot = SidecarBackupRoot(
        originalPath: '/old/library',
        name: 'library',
        manifestsByRelativeFolder: <String, SidecarManifest>{
          'good': _manifestWithFiles(<String, SidecarFileEntry>{
            'fine.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
          }),
          '../outside': _manifestWithFiles(<String, SidecarFileEntry>{
            'evil.jpg': const SidecarFileEntry(
              size: 1,
              mtimeMs: 2,
              tags: <String>['T'],
            ),
          }),
        },
      );
      var calls = 0;
      Object? thrown;
      var finished = false;
      final pending = repository.resolveBackupRoot(
        backupRoot,
        _rootFor(tempRoot.path),
        onFolderProcessed: () {
          calls++;
          if (calls == 2) {
            throw StateError('phase-3 consumer blew up');
          }
        },
      );
      unawaited(
        pending.then((_) {
          finished = true;
        }, onError: (Object error) {
          thrown = error;
          finished = true;
        }),
      );
      await _waitFor(() => finished);
      expect(thrown, isStateError);
      expect(calls, 2);
      expect(fileService.scopeReleased, isTrue);
      // The good folder's stat settled and drained before release; the
      // unsafe folder never issued any stat.
      expect(fileService.completed, fileService.launched);
      expect(
        fileService.requestedPaths,
        <String>[p.join(good.path, 'fine.jpg')],
      );
    },
  );
}
