import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/sidecar/data/sidecar_serializer.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_backup.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_file_entry.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_manifest.dart';

SidecarBackup _representativeBackup() {
  return SidecarBackup(
    generatedAt: DateTime.utc(2026, 7, 25, 12),
    roots: <SidecarBackupRoot>[
      SidecarBackupRoot(
        originalPath: '/library/photos',
        name: 'photos',
        manifestsByRelativeFolder: <String, SidecarManifest>{
          '.': SidecarManifest(
            generatedAt: DateTime.utc(2026, 7, 25, 12),
            folderTags: const <String>['Family'],
            folderFavorite: true,
            tags: const <String, SidecarTagDef>{
              'Family': SidecarTagDef(color: 0xFFFF0000),
              'Travel': SidecarTagDef(color: 0xFF0000FF),
            },
            files: const <String, SidecarFileEntry>{
              'IMG_001.jpg': SidecarFileEntry(
                size: 1024,
                mtimeMs: 1699999999000,
                tags: <String>['Family'],
                favorite: true,
              ),
              'IMG_002.jpg': SidecarFileEntry(
                size: 2048,
                mtimeMs: 1699999998000,
                tags: <String>['Family', 'Travel'],
              ),
            },
          ),
          '2026/trip': SidecarManifest(
            generatedAt: DateTime.utc(2026, 7, 25, 12),
            tags: const <String, SidecarTagDef>{
              'Travel': SidecarTagDef(color: 0xFF0000FF),
            },
            files: const <String, SidecarFileEntry>{
              'DSC_100.jpg': SidecarFileEntry(
                size: 4096,
                mtimeMs: 1700000000000,
                tags: <String>['Travel'],
                favorite: true,
              ),
              'DSC_101.jpg': SidecarFileEntry(
                size: 512,
                mtimeMs: 1700000001000,
              ),
            },
          ),
          '2026/birthday': SidecarManifest(
            generatedAt: DateTime.utc(2026, 7, 25, 12),
            folderTags: const <String>['Party'],
            tags: const <String, SidecarTagDef>{
              'Party': SidecarTagDef(color: 0xFF00FF00),
            },
            files: const <String, SidecarFileEntry>{
              'cake.jpg': SidecarFileEntry(
                size: 777,
                mtimeMs: 1700000002000,
                tags: <String>['Party'],
              ),
            },
          ),
        },
      ),
      SidecarBackupRoot(
        originalPath: '/library/videos',
        name: 'videos',
        manifestsByRelativeFolder: <String, SidecarManifest>{
          '.': SidecarManifest(
            generatedAt: DateTime.utc(2026, 7, 25, 12),
            tags: const <String, SidecarTagDef>{
              'Clips': SidecarTagDef(color: 0xFF123456),
            },
            files: const <String, SidecarFileEntry>{
              'intro.mp4': SidecarFileEntry(
                size: 9999,
                mtimeMs: 1700000003000,
                tags: <String>['Clips'],
              ),
            },
          ),
          'clips/trip': SidecarManifest(
            generatedAt: DateTime.utc(2026, 7, 25, 12),
            tags: const <String, SidecarTagDef>{
              'Clips': SidecarTagDef(color: 0xFF123456),
            },
            files: const <String, SidecarFileEntry>{
              'outro.mp4': SidecarFileEntry(
                size: 4242,
                mtimeMs: 1700000004000,
                favorite: true,
              ),
            },
          ),
        },
      ),
    ],
  );
}

void main() {
  const serializer = SidecarSerializer();

  group('SidecarSerializer compact backup encoding', () {
    test('encodeBackup is compact JSON (no pretty whitespace)', () {
      final backup = _representativeBackup();
      final compact = serializer.encodeBackup(backup);
      final expectedCompact = jsonEncode(backup.toJson());

      // Compact encoding must match dart:convert compact output exactly:
      // same keys, values, ordering, no extra whitespace.
      expect(compact, expectedCompact);
      expect(compact.contains('\n'), isFalse);
    });

    test('standalone manifest encoding stays pretty-printed', () {
      final manifest = SidecarManifest(
        generatedAt: DateTime.utc(2026, 7, 18),
        tags: const <String, SidecarTagDef>{'T': SidecarTagDef(color: 1)},
        files: const <String, SidecarFileEntry>{
          'a.jpg': SidecarFileEntry(size: 1, mtimeMs: 2, tags: <String>['T']),
        },
      );
      final encoded = serializer.encode(manifest);
      final expectedPretty = const JsonEncoder.withIndent(
        '  ',
      ).convert(manifest.toJson());

      expect(encoded, expectedPretty);
      expect(encoded.contains('\n'), isTrue);
    });

    test('compact backup is smaller than pretty and decodes to equal data',
        () {
      final backup = _representativeBackup();
      final compact = serializer.encodeBackup(backup);
      final pretty = const JsonEncoder.withIndent(
        '  ',
      ).convert(backup.toJson());

      final bCompact = utf8.encode(compact).length;
      final bPretty = utf8.encode(pretty).length;
      expect(bCompact < bPretty, isTrue,
          reason: 'compact $bCompact must be < pretty $bPretty');

      // Same JSON data under both whitespace presentations.
      expect(jsonDecode(compact), equals(jsonDecode(pretty)));

      // Independently specified decoded fields from the compact payload.
      final fromCompact = serializer.decodeBackup(compact)!;
      expect(fromCompact.roots.length, 2);
      expect(fromCompact.roots[0].originalPath, '/library/photos');
      expect(fromCompact.roots[1].originalPath, '/library/videos');
      expect(fromCompact.manifestCount, 5);
      expect(
        fromCompact.roots[0].manifestsByRelativeFolder['.']!.folderTags,
        <String>['Family'],
      );
      expect(
        fromCompact.roots[0].manifestsByRelativeFolder['2026/trip']!
            .files['DSC_100.jpg']!.favorite,
        isTrue,
      );
      expect(
        fromCompact.roots[0].manifestsByRelativeFolder['2026/trip']!
            .files['DSC_101.jpg']!.size,
        512,
      );
      expect(
        fromCompact.roots[1].manifestsByRelativeFolder['clips/trip']!
            .files['outro.mp4']!.favorite,
        isTrue,
      );
      expect(
        fromCompact.roots[0].manifestsByRelativeFolder['.']!
            .tags['Family']!.color,
        0xFFFF0000,
      );

      // Historical pretty payload decodes to the same independently
      // specified fields.
      final fromPretty = serializer.decodeBackup(pretty)!;
      expect(fromPretty.roots.length, 2);
      expect(fromPretty.roots[0].originalPath, '/library/photos');
      expect(fromPretty.manifestCount, 5);
      expect(
        fromPretty.roots[0].manifestsByRelativeFolder['.']!.folderTags,
        <String>['Family'],
      );
      expect(
        fromPretty.roots[0].manifestsByRelativeFolder['2026/trip']!
            .files['DSC_100.jpg']!.favorite,
        isTrue,
      );
      expect(
        fromPretty.roots[1].manifestsByRelativeFolder['clips/trip']!
            .files['outro.mp4']!.favorite,
        isTrue,
      );
      expect(
        fromPretty.roots[0].manifestsByRelativeFolder['.']!
            .tags['Family']!.color,
        0xFFFF0000,
      );
    });
  });

  group('SidecarSerializer tolerant top-level parsing', () {
    test('syntax errors yield null', () {
      expect(serializer.decode('not json {'), isNull);
      expect(serializer.decode('{"schema": '), isNull);
      expect(serializer.decodeBackup('not json {'), isNull);
      expect(serializer.decodeBackup('{"schema": '), isNull);
    });

    test('non-map JSON yields null', () {
      for (final payload in <String>['[]', '"str"', '123', 'null', 'true']) {
        expect(serializer.decode(payload), isNull,
            reason: 'decode($payload)');
        expect(serializer.decodeBackup(payload), isNull,
            reason: 'decodeBackup($payload)');
      }
    });

    test('foreign schemas yield null', () {
      expect(serializer.decode('{"schema":"other"}'), isNull);
      expect(serializer.decode('{"hello":"world"}'), isNull);
      expect(
        serializer.decodeBackup(
          jsonEncode(<String, dynamic>{
            'schema': kSidecarManifestSchema,
            'version': kSidecarManifestVersion,
            'generatedAt': DateTime.utc(2026).toIso8601String(),
          }),
        ),
        isNull,
      );
      expect(
        serializer.decodeBackup(jsonEncode(<String, dynamic>{'a': 1})),
        isNull,
      );
      expect(
        serializer.decode(
          jsonEncode(<String, dynamic>{
            'schema': kSidecarBackupSchema,
            'version': kSidecarBackupVersion,
            'roots': <dynamic>[],
          }),
        ),
        isNull,
      );
    });
  });

  group('Unicode payloads (hand-written, not round-tripped)', () {
    test('manifest decodes Unicode names, escapes, and preserves key order',
        () {
      // Independently authored JSON: emoji/CJK/accented names plus a
      // \uXXXX-escaped file name, with deliberately non-alphabetical key
      // order that decoding must preserve.
      const raw =
          '{"schema":"media-fast-view/tags","version":1,'
          '"generatedAt":"2026-07-25T12:00:00.000Z",'
          '"folderTags":["Familia 🎄","日本語","café"],'
          '"folderFavorite":true,'
          '"tags":{"zeta":{"color":1},"Familia 🎄":{"color":2},"日本語":{"color":3}},'
          '"files":{"z.jpg":{"size":1,"mtimeMs":2},'
          '"café_🎄.jpg":{"size":3,"mtimeMs":4,"tags":["Familia 🎄"],"favorite":true},'
          '"\\u00e9.jpg":{"size":5,"mtimeMs":6}}}';

      final manifest = serializer.decode(raw)!;

      expect(manifest.folderTags, <String>['Familia 🎄', '日本語', 'café']);
      expect(manifest.folderFavorite, isTrue);
      expect(
        manifest.tags.keys.toList(),
        <String>['zeta', 'Familia 🎄', '日本語'],
      );
      expect(
        manifest.files.keys.toList(),
        <String>['z.jpg', 'café_🎄.jpg', 'é.jpg'],
      );
      expect(manifest.tags['Familia 🎄']!.color, 2);
      expect(
        manifest.files['café_🎄.jpg']!.tags,
        <String>['Familia 🎄'],
      );
      expect(manifest.files['café_🎄.jpg']!.favorite, isTrue);
      expect(manifest.files['é.jpg']!.size, 5);
    });

    test('backup decodes Unicode roots/folders/files and preserves order',
        () {
      const raw =
          '{"schema":"media-fast-view/backup","version":1,'
          '"generatedAt":"2026-07-25T12:00:00.000Z",'
          '"roots":[{"originalPath":"/librería 📚","name":"fotos 🎉",'
          '"manifests":{"zeta":{"schema":"media-fast-view/tags","version":1,'
          '"generatedAt":"2026-07-25T12:00:00.000Z",'
          '"tags":{"日本語":{"color":7}},'
          '"files":{"niño_照片.jpg":{"size":10,"mtimeMs":20,"tags":["日本語"],"favorite":true}}},'
          '"a/b":{"schema":"media-fast-view/tags","version":1,'
          '"generatedAt":"2026-07-25T12:00:00.000Z","tags":{},"files":{}}}}]}';

      final backup = serializer.decodeBackup(raw)!;

      expect(backup.roots.length, 1);
      expect(backup.roots.single.originalPath, '/librería 📚');
      expect(backup.roots.single.name, 'fotos 🎉');
      expect(
        backup.roots.single.manifestsByRelativeFolder.keys.toList(),
        <String>['zeta', 'a/b'],
      );
      final manifest =
          backup.roots.single.manifestsByRelativeFolder['zeta']!;
      expect(manifest.tags.keys.toList(), <String>['日本語']);
      expect(manifest.files.keys.toList(), <String>['niño_照片.jpg']);
      expect(
        manifest.files['niño_照片.jpg']!.tags,
        <String>['日本語'],
      );
      expect(manifest.files['niño_照片.jpg']!.favorite, isTrue);
    });

    test('compact and historical pretty encodings decode to equal data', () {
      final backup = _representativeBackup();
      final compact = serializer.encodeBackup(backup);
      final pretty = const JsonEncoder.withIndent('  ').convert(
        backup.toJson(),
      );

      final fromCompact = serializer.decodeBackup(compact)!;
      final fromPretty = serializer.decodeBackup(pretty)!;

      // Same JSON data under both whitespace presentations, and the same
      // independently specified fields as the compact-only test above.
      expect(jsonDecode(compact), equals(jsonDecode(pretty)));
      expect(fromPretty.toJson(), equals(fromCompact.toJson()));
      expect(fromPretty.manifestCount, fromCompact.manifestCount);
      expect(fromPretty.roots.length, 2);
    });
  });

  group('generic nested Map inputs decode identically', () {
    test('manifest tolerates non-String-parameterized nested maps', () {
      Map<String, dynamic> base() => <String, dynamic>{
        'schema': kSidecarManifestSchema,
        'version': kSidecarManifestVersion,
        'generatedAt': DateTime.utc(2026, 7, 18).toIso8601String(),
        'folderTags': <dynamic>['T'],
        'folderFavorite': true,
        'tags': <String, dynamic>{
          'typed': <String, dynamic>{'color': 11},
        },
        'files': <String, dynamic>{
          'typed.jpg': <String, dynamic>{
            'size': 3,
            'mtimeMs': 4,
            'tags': <dynamic>['typed'],
          },
        },
      };

      // Same content but with runtime-generic nested maps, exercising the
      // eager-conversion branch for inputs jsonDecode never produces.
      final generic = base()
        ..['tags'] = <String, dynamic>{
          'typed': <dynamic, dynamic>{'color': 11},
        }
        ..['files'] = <String, dynamic>{
          'typed.jpg': <dynamic, dynamic>{
            'size': 3,
            'mtimeMs': 4,
            'tags': <dynamic>['typed'],
          },
        };

      final fromTyped = SidecarManifest.fromJson(base())!;
      final fromGeneric = SidecarManifest.fromJson(generic)!;

      expect(fromGeneric.toJson(), equals(fromTyped.toJson()));
      expect(fromGeneric.tags['typed']!.color, 11);
      expect(fromGeneric.files['typed.jpg']!.size, 3);
      expect(fromGeneric.files['typed.jpg']!.tags, <String>['typed']);
    });

    test('backup tolerates non-String-parameterized nested root maps', () {
      Map<String, dynamic> rootJson() => <String, dynamic>{
        'originalPath': '/library',
        'name': 'library',
        'manifests': <String, dynamic>{
          '.': <String, dynamic>{
            'schema': kSidecarManifestSchema,
            'version': kSidecarManifestVersion,
            'generatedAt': DateTime.utc(2026).toIso8601String(),
            'tags': <String, dynamic>{
              'T': <String, dynamic>{'color': 9},
            },
            'files': <String, dynamic>{
              'a.jpg': <String, dynamic>{'size': 1, 'mtimeMs': 2},
            },
          },
        },
      };
      String wrap(Map Function() makeRoot) {
        return jsonEncode(<String, dynamic>{
          'schema': kSidecarBackupSchema,
          'version': kSidecarBackupVersion,
          'generatedAt': DateTime.utc(2026).toIso8601String(),
          // The roots list is dynamic-typed, so a runtime-generic map here
          // exercises the eager-conversion branch for whole roots.
          'roots': <dynamic>[makeRoot()],
        });
      }

      final fromTyped = serializer.decodeBackup(wrap(rootJson))!;
      final fromGeneric = serializer.decodeBackup(wrap(() {
        final root = <dynamic, dynamic>{
          'originalPath': '/library',
          'name': 'library',
          'manifests': <dynamic, dynamic>{
            '.': <dynamic, dynamic>{
              'schema': kSidecarManifestSchema,
              'version': kSidecarManifestVersion,
              'generatedAt': DateTime.utc(2026).toIso8601String(),
              'tags': <dynamic, dynamic>{
                'T': <dynamic, dynamic>{'color': 9},
              },
              'files': <dynamic, dynamic>{
                'a.jpg': <dynamic, dynamic>{'size': 1, 'mtimeMs': 2},
              },
            },
          },
        };
        return root;
      }))!;

      expect(fromGeneric.toJson(), equals(fromTyped.toJson()));
      expect(
        fromGeneric.roots.single.manifestsByRelativeFolder['.']!
            .tags['T']!.color,
        9,
      );
    });
  });

  group('malformed backup and manifest fields', () {
    String backupWith(dynamic roots) => jsonEncode(<String, dynamic>{
      'schema': kSidecarBackupSchema,
      'version': kSidecarBackupVersion,
      'generatedAt': DateTime.utc(2026).toIso8601String(),
      'roots': roots,
    });

    Map<String, dynamic> rootWith(dynamic manifests) => <String, dynamic>{
      'originalPath': '/library',
      'name': 'library',
      'manifests': manifests,
    };

    test('non-list roots and non-map roots/manifests are rejected', () {
      for (final badRoots in <dynamic>[
        <String, dynamic>{},
        'roots',
        42,
        <dynamic>['not-a-map'],
        <dynamic>[42],
        <dynamic>[rootWith(<dynamic>['not-a-map'])],
        <dynamic>[rootWith(<String, dynamic>{'.': 42})],
      ]) {
        expect(serializer.decodeBackup(backupWith(badRoots)), isNull,
            reason: 'roots=$badRoots');
      }
    });

    test('blank or non-string originalPath is rejected', () {
      for (final bad in <dynamic>['', '   ', 42, null, <dynamic>[]]) {
        final raw = jsonEncode(<String, dynamic>{
          'schema': kSidecarBackupSchema,
          'version': kSidecarBackupVersion,
          'generatedAt': DateTime.utc(2026).toIso8601String(),
          'roots': <dynamic>[
            <String, dynamic>{
              'originalPath': bad,
              'name': 'library',
              'manifests': <String, dynamic>{},
            },
          ],
        });
        expect(serializer.decodeBackup(raw), isNull, reason: 'path=$bad');
      }
    });

    test('non-string or blank names fall back to the path basename', () {
      for (final bad in <dynamic>[42, true, '', '   ', null]) {
        final raw = jsonEncode(<String, dynamic>{
          'schema': kSidecarBackupSchema,
          'version': kSidecarBackupVersion,
          'generatedAt': DateTime.utc(2026).toIso8601String(),
          'roots': <dynamic>[
            <String, dynamic>{
              'originalPath': '/library/photos',
              'name': bad,
              'manifests': <String, dynamic>{},
            },
          ],
        });
        final decoded = serializer.decodeBackup(raw);
        expect(decoded, isNotNull, reason: 'name=$bad');
        expect(decoded!.roots.single.name, 'photos', reason: 'name=$bad');
      }
    });

    test('non-boolean favorites and doubles truncate like numbers', () {
      Map<String, dynamic> manifestWith({
        required dynamic folderFavorite,
        required dynamic color,
        required dynamic size,
        required dynamic favorite,
      }) =>
          <String, dynamic>{
            'schema': kSidecarManifestSchema,
            'version': kSidecarManifestVersion,
            'generatedAt': DateTime.utc(2026).toIso8601String(),
            'folderTags': <dynamic>[],
            'folderFavorite': folderFavorite,
            'tags': <String, dynamic>{
              'T': <String, dynamic>{'color': color},
            },
            'files': <String, dynamic>{
              'a.jpg': <String, dynamic>{
                'size': size,
                'mtimeMs': 2,
                'favorite': favorite,
              },
            },
          };

      final truthy = SidecarManifest.fromJson(
        manifestWith(
          folderFavorite: 'yes',
          color: 42.9,
          size: 7.9,
          favorite: 'yes',
        ),
      )!;
      // Only literal `true` counts as favorited; doubles truncate via toInt.
      expect(truthy.folderFavorite, isFalse);
      expect(truthy.tags['T']!.color, 42);
      expect(truthy.files['a.jpg']!.size, 7);
      expect(truthy.files['a.jpg']!.favorite, isFalse);

      final ones = SidecarManifest.fromJson(
        manifestWith(
          folderFavorite: 1,
          color: 5,
          size: 6,
          favorite: 1,
        ),
      )!;
      expect(ones.folderFavorite, isFalse);
      expect(ones.files['a.jpg']!.favorite, isFalse);
    });

    test('non-string schema and unknown keys behave tolerantly', () {
      expect(SidecarManifest.fromJson(<String, dynamic>{'schema': 42}), isNull);
      final withExtra = <String, dynamic>{
        'schema': kSidecarManifestSchema,
        'version': kSidecarManifestVersion,
        'generatedAt': DateTime.utc(2026).toIso8601String(),
        'unknownFutureKey': <dynamic>[1, 2, 3],
        'tags': <String, dynamic>{},
        'files': <String, dynamic>{},
      };
      final manifest = SidecarManifest.fromJson(withExtra)!;
      expect(manifest.tags, isEmpty);
      expect(manifest.files, isEmpty);
    });
  });

  group('large-payload decode workload', () {
    test('decodes thousands of entries with exact counts and values', () {
      const rootCount = 8;
      const foldersPerRoot = 12;
      const filesPerFolder = 15;
      final roots = <dynamic>[];
      for (var r = 0; r < rootCount; r++) {
        final manifests = <String, dynamic>{};
        for (var f = 0; f < foldersPerRoot; f++) {
          final files = <String, dynamic>{};
          for (var i = 0; i < filesPerFolder; i++) {
            files['file_$i.jpg'] = <String, dynamic>{
              'size': r * 100000 + f * 1000 + i,
              'mtimeMs': 1700000000000 + i,
              'tags': <dynamic>['tag_$f'],
            };
          }
          manifests['folder_$f'] = <String, dynamic>{
            'schema': kSidecarManifestSchema,
            'version': kSidecarManifestVersion,
            'generatedAt': DateTime.utc(2026).toIso8601String(),
            'tags': <String, dynamic>{
              'tag_$f': <String, dynamic>{'color': f},
            },
            'files': files,
          };
        }
        roots.add(<String, dynamic>{
          'originalPath': '/libraries/root_$r',
          'name': 'root_$r',
          'manifests': manifests,
        });
      }
      final raw = jsonEncode(<String, dynamic>{
        'schema': kSidecarBackupSchema,
        'version': kSidecarBackupVersion,
        'generatedAt': DateTime.utc(2026).toIso8601String(),
        'roots': roots,
      });

      final backup = serializer.decodeBackup(raw)!;

      expect(backup.roots.length, rootCount);
      expect(backup.manifestCount, rootCount * foldersPerRoot);
      var fileCount = 0;
      for (final root in backup.roots) {
        fileCount += root.manifestsByRelativeFolder.values.fold<int>(
          0,
          (sum, manifest) => sum + manifest.files.length,
        );
      }
      expect(fileCount, rootCount * foldersPerRoot * filesPerFolder);
      // Spot-check exact values deep inside the payload.
      final spot = backup.roots[5].manifestsByRelativeFolder['folder_7']!;
      expect(spot.tags['tag_7']!.color, 7);
      expect(spot.files['file_9.jpg']!.size, 5 * 100000 + 7 * 1000 + 9);
      expect(spot.files['file_9.jpg']!.tags, <String>['tag_7']);
    });
  });
}
