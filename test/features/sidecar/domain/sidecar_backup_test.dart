import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/sidecar/data/sidecar_serializer.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_backup.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_file_entry.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_manifest.dart';

void main() {
  const serializer = SidecarSerializer();

  test('round-trips embedded sidecar manifests', () {
    final backup = SidecarBackup(
      generatedAt: DateTime.utc(2026, 7, 25),
      roots: <SidecarBackupRoot>[
        SidecarBackupRoot(
          originalPath: '/library/photos',
          name: 'photos',
          manifestsByRelativeFolder: <String, SidecarManifest>{
            '2026/trip': SidecarManifest(
              generatedAt: DateTime.utc(2026, 7, 25),
              tags: const <String, SidecarTagDef>{
                'Travel': SidecarTagDef(color: 0xFF0000FF),
              },
              files: const <String, SidecarFileEntry>{
                'IMG.jpg': SidecarFileEntry(
                  size: 42,
                  mtimeMs: 1000,
                  tags: <String>['Travel'],
                  favorite: true,
                ),
              },
            ),
          },
        ),
      ],
    );

    final decoded = serializer.decodeBackup(serializer.encodeBackup(backup));

    expect(decoded, isNotNull);
    expect(decoded!.roots.single.originalPath, '/library/photos');
    final manifest =
        decoded.roots.single.manifestsByRelativeFolder['2026/trip']!;
    expect(manifest.files['IMG.jpg']!.favorite, isTrue);
    expect(manifest.tags['Travel']!.color, 0xFF0000FF);
  });

  test('rejects unsupported versions and legacy standalone manifests', () {
    final unsupported = jsonEncode(<String, dynamic>{
      'schema': kSidecarBackupSchema,
      'version': kSidecarBackupVersion + 1,
      'roots': <dynamic>[],
    });
    final legacy = serializer.encode(
      SidecarManifest(generatedAt: DateTime(2026)),
    );

    expect(serializer.decodeBackup(unsupported), isNull);
    expect(serializer.decodeBackup(legacy), isNull);
  });

  test('rejects relative paths that escape a mapped root', () {
    final unsafe = jsonEncode(<String, dynamic>{
      'schema': kSidecarBackupSchema,
      'version': kSidecarBackupVersion,
      'generatedAt': DateTime.utc(2026).toIso8601String(),
      'roots': <dynamic>[
        <String, dynamic>{
          'originalPath': '/library',
          'name': 'library',
          'manifests': <String, dynamic>{
            '../outside': SidecarManifest(generatedAt: DateTime(2026)).toJson(),
          },
        },
      ],
    });

    expect(serializer.decodeBackup(unsafe), isNull);
  });

  test('rejects embedded file names that escape their folder', () {
    final unsafe = jsonEncode(<String, dynamic>{
      'schema': kSidecarBackupSchema,
      'version': kSidecarBackupVersion,
      'generatedAt': DateTime.utc(2026).toIso8601String(),
      'roots': <dynamic>[
        <String, dynamic>{
          'originalPath': '/library',
          'name': 'library',
          'manifests': <String, dynamic>{
            '.': SidecarManifest(
              generatedAt: DateTime(2026),
              files: const <String, SidecarFileEntry>{
                '../outside.jpg': SidecarFileEntry(size: 1, mtimeMs: 1),
              },
            ).toJson(),
          },
        },
      ],
    });

    expect(serializer.decodeBackup(unsafe), isNull);
  });

  group('backup tolerant scalars and strict version', () {
    test('malformed generatedAt falls back to epoch without throwing', () {
      for (final bad in <dynamic>[123, true, 'not-a-date', <String>['x']]) {
        final raw = jsonEncode(<String, dynamic>{
          'schema': kSidecarBackupSchema,
          'version': kSidecarBackupVersion,
          'generatedAt': bad,
          'roots': <dynamic>[],
        });
        final decoded = serializer.decodeBackup(raw);
        expect(decoded, isNotNull, reason: 'generatedAt=$bad');
        expect(
          decoded!.generatedAt,
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
          reason: 'generatedAt=$bad',
        );
      }
      final missing = jsonEncode(<String, dynamic>{
        'schema': kSidecarBackupSchema,
        'version': kSidecarBackupVersion,
        'roots': <dynamic>[],
      });
      expect(
        serializer.decodeBackup(missing)!.generatedAt,
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );
    });

    test('strict backup version rejection (missing/unknown)', () {
      for (final version in <dynamic>[null, 0, 2, 999, '1']) {
        final raw = jsonEncode(<String, dynamic>{
          'schema': kSidecarBackupSchema,
          if (version != null) 'version': version,
          'generatedAt': DateTime.utc(2026).toIso8601String(),
          'roots': <dynamic>[],
        });
        expect(serializer.decodeBackup(raw), isNull,
            reason: 'version=$version');
      }
      // Exact current version is accepted.
      final ok = jsonEncode(<String, dynamic>{
        'schema': kSidecarBackupSchema,
        'version': kSidecarBackupVersion,
        'generatedAt': DateTime.utc(2026).toIso8601String(),
        'roots': <dynamic>[],
      });
      expect(serializer.decodeBackup(ok), isNotNull);
    });
  });

  group('raw-backup path validation table', () {
    String backupWithFolder(String relativeFolder) {
      return jsonEncode(<String, dynamic>{
        'schema': kSidecarBackupSchema,
        'version': kSidecarBackupVersion,
        'generatedAt': DateTime.utc(2026).toIso8601String(),
        'roots': <dynamic>[
          <String, dynamic>{
            'originalPath': '/library',
            'name': 'library',
            'manifests': <String, dynamic>{
              relativeFolder: SidecarManifest(
                generatedAt: DateTime.utc(2026),
              ).toJson(),
            },
          },
        ],
      });
    }

    String backupWithFile(String fileName) {
      return jsonEncode(<String, dynamic>{
        'schema': kSidecarBackupSchema,
        'version': kSidecarBackupVersion,
        'generatedAt': DateTime.utc(2026).toIso8601String(),
        'roots': <dynamic>[
          <String, dynamic>{
            'originalPath': '/library',
            'name': 'library',
            'manifests': <String, dynamic>{
              '.': <String, dynamic>{
                'schema': kSidecarManifestSchema,
                'version': kSidecarManifestVersion,
                'generatedAt': DateTime.utc(2026).toIso8601String(),
                'folderTags': <dynamic>[],
                'folderFavorite': false,
                'tags': <String, dynamic>{},
                'files': <String, dynamic>{
                  fileName: <String, dynamic>{'size': 1, 'mtimeMs': 2},
                },
              },
            },
          },
        ],
      });
    }

    test('relative folder keys: accepted vs rejected', () {
      final cases = <Map<String, dynamic>>[
        <String, dynamic>{'folder': '.', 'accepted': true},
        <String, dynamic>{'folder': 'a', 'accepted': true},
        <String, dynamic>{'folder': 'a/b', 'accepted': true},
        <String, dynamic>{'folder': '2026/trip', 'accepted': true},
        <String, dynamic>{'folder': '', 'accepted': false},
        <String, dynamic>{'folder': '/abs', 'accepted': false},
        <String, dynamic>{'folder': '/a/b', 'accepted': false},
        <String, dynamic>{'folder': '..', 'accepted': false},
        <String, dynamic>{'folder': '../outside', 'accepted': false},
        <String, dynamic>{'folder': 'a/../b', 'accepted': false},
        <String, dynamic>{'folder': 'a/./b', 'accepted': false},
        <String, dynamic>{'folder': 'a//b', 'accepted': false},
        <String, dynamic>{'folder': './a', 'accepted': false},
        <String, dynamic>{'folder': 'a/', 'accepted': false},
      ];
      for (final entry in cases) {
        final folder = entry['folder'] as String;
        final accepted = entry['accepted'] as bool;
        final decoded = serializer.decodeBackup(backupWithFolder(folder));
        if (accepted) {
          expect(decoded, isNotNull, reason: 'folder=$folder');
          expect(
            decoded!.roots.single.manifestsByRelativeFolder.containsKey(folder),
            isTrue,
            reason: 'folder=$folder',
          );
        } else {
          expect(decoded, isNull, reason: 'folder=$folder');
        }
      }
    });

    test('embedded file basenames: accepted vs rejected', () {
      final cases = <Map<String, dynamic>>[
        <String, dynamic>{'file': 'a.jpg', 'accepted': true},
        <String, dynamic>{'file': 'IMG_001.jpg', 'accepted': true},
        <String, dynamic>{'file': '', 'accepted': false},
        <String, dynamic>{'file': '.', 'accepted': false},
        <String, dynamic>{'file': '..', 'accepted': false},
        <String, dynamic>{'file': '/abs.jpg', 'accepted': false},
        <String, dynamic>{'file': 'a/b.jpg', 'accepted': false},
        <String, dynamic>{'file': '../outside.jpg', 'accepted': false},
      ];
      for (final entry in cases) {
        final file = entry['file'] as String;
        final accepted = entry['accepted'] as bool;
        final decoded = serializer.decodeBackup(backupWithFile(file));
        if (accepted) {
          expect(decoded, isNotNull, reason: 'file=$file');
          expect(
            decoded!.roots.single.manifestsByRelativeFolder['.']!.files
                .containsKey(file),
            isTrue,
            reason: 'file=$file',
          );
        } else {
          expect(decoded, isNull, reason: 'file=$file');
        }
      }
    });

    test('duplicate normalized roots are rejected', () {
      String backupWithRoots(List<String> paths) {
        return jsonEncode(<String, dynamic>{
          'schema': kSidecarBackupSchema,
          'version': kSidecarBackupVersion,
          'generatedAt': DateTime.utc(2026).toIso8601String(),
          'roots': <dynamic>[
            for (final path in paths)
              <String, dynamic>{
                'originalPath': path,
                'name': 'n',
                'manifests': <String, dynamic>{},
              },
          ],
        });
      }

      expect(
        serializer.decodeBackup(backupWithRoots(['/a', '/b'])),
        isNotNull,
        reason: 'distinct roots accepted',
      );
      expect(
        serializer.decodeBackup(backupWithRoots(['/library', '/library/'])),
        isNull,
        reason: 'trailing-slash alias is a duplicate',
      );
      expect(
        serializer.decodeBackup(backupWithRoots(['/a/b', '/a/./b'])),
        isNull,
        reason: 'dot-segment alias is a duplicate',
      );
    });

    test('normalization aliases for folder keys are rejected, not coerced',
        () {
      // 'a/./b' normalizes to 'a/b' but must be rejected outright.
      final decoded = serializer.decodeBackup(backupWithFolder('a/./b'));
      expect(decoded, isNull);
      final ok = serializer.decodeBackup(backupWithFolder('a/b'));
      expect(ok, isNotNull);
      expect(
        ok!.roots.single.manifestsByRelativeFolder.containsKey('a/b'),
        isTrue,
      );
    });
  });
}
