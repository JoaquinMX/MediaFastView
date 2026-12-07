import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/sidecar/data/sidecar_serializer.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_file_entry.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_manifest.dart';

void main() {
  group('SidecarManifest JSON', () {
    test('round-trips through toJson/fromJson', () {
      final manifest = SidecarManifest(
        generatedAt: DateTime.utc(2026, 7, 18, 10),
        folderTags: const <String>['Family'],
        folderFavorite: true,
        tags: const <String, SidecarTagDef>{
          'Family': SidecarTagDef(color: 0xFFFF0000),
          '2024': SidecarTagDef(color: 0xFF00FF00),
        },
        files: const <String, SidecarFileEntry>{
          'IMG_001.jpg': SidecarFileEntry(
            size: 100,
            mtimeMs: 1699999999000,
            tags: <String>['Family'],
            favorite: true,
          ),
          'IMG_002.jpg': SidecarFileEntry(
            size: 200,
            mtimeMs: 1699999999000,
            tags: <String>['Family', '2024'],
          ),
        },
      );

      final restored = SidecarManifest.fromJson(manifest.toJson());

      expect(restored, isNotNull);
      expect(restored!.folderTags, <String>['Family']);
      expect(restored.folderFavorite, isTrue);
      expect(restored.tags.keys, containsAll(<String>['Family', '2024']));
      expect(restored.tags['Family']!.color, 0xFFFF0000);
      expect(restored.files['IMG_001.jpg']!.tags, <String>['Family']);
      expect(restored.files['IMG_001.jpg']!.favorite, isTrue);
      expect(restored.files['IMG_002.jpg']!.favorite, isFalse);
      expect(restored.files['IMG_002.jpg']!.size, 200);
    });

    test('rejects JSON without the manifest schema', () {
      final foreign = <String, dynamic>{'hello': 'world'};
      expect(SidecarManifest.fromJson(foreign), isNull);
    });

    test('isEmpty is true only when nothing is carried', () {
      expect(SidecarManifest(generatedAt: DateTime(2026)).isEmpty, isTrue);
      expect(
        SidecarManifest(
          generatedAt: DateTime(2026),
          folderTags: const <String>['x'],
        ).isEmpty,
        isFalse,
      );
    });
  });

  group('SidecarSerializer', () {
    const serializer = SidecarSerializer();

    test('encode then decode preserves the manifest', () {
      final manifest = SidecarManifest(
        generatedAt: DateTime.utc(2026, 7, 18),
        files: const <String, SidecarFileEntry>{
          'a.jpg': SidecarFileEntry(size: 1, mtimeMs: 2, tags: <String>['T']),
        },
        tags: const <String, SidecarTagDef>{'T': SidecarTagDef(color: 1)},
      );

      final decoded = serializer.decode(serializer.encode(manifest));

      expect(decoded, isNotNull);
      expect(decoded!.files['a.jpg']!.tags, <String>['T']);
    });

    test('decode returns null for non-JSON and for foreign JSON', () {
      expect(serializer.decode('not json {'), isNull);
      expect(serializer.decode('[]'), isNull);
      expect(serializer.decode('{"schema":"other"}'), isNull);
    });
  });

  group('SidecarManifest tolerant scalars', () {
    Map<String, dynamic> baseManifestJson() => <String, dynamic>{
      'schema': kSidecarManifestSchema,
      'version': kSidecarManifestVersion,
      'generatedAt': DateTime.utc(2026, 7, 18).toIso8601String(),
      'folderTags': <dynamic>['Family'],
      'folderFavorite': false,
      'tags': <String, dynamic>{
        'Family': <String, dynamic>{'color': 0xFFFF0000},
      },
      'files': <String, dynamic>{
        'a.jpg': <String, dynamic>{
          'size': 100,
          'mtimeMs': 200,
          'tags': <dynamic>['Family'],
        },
      },
    };

    test('malformed generatedAt falls back to epoch without throwing', () {
      for (final bad in <dynamic>[
        123,
        true,
        null,
        'not-a-date',
        <String>['x'],
      ]) {
        final json = baseManifestJson()..['generatedAt'] = bad;
        final manifest = SidecarManifest.fromJson(json);
        expect(manifest, isNotNull, reason: 'generatedAt=$bad');
        expect(
          manifest!.generatedAt,
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
          reason: 'generatedAt=$bad',
        );
      }
      final missing = baseManifestJson()..remove('generatedAt');
      expect(
        SidecarManifest.fromJson(missing)!.generatedAt,
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );
    });

    test('malformed tag colors fall back to zero and keep valid ones', () {
      final json = baseManifestJson()
        ..['tags'] = <String, dynamic>{
          'good': <String, dynamic>{'color': 42},
          'asString': <String, dynamic>{'color': 'red'},
          'asBool': <String, dynamic>{'color': true},
          'asNull': <String, dynamic>{'color': null},
          'asList': <String, dynamic>{
            'color': <dynamic>[1],
          },
          'missing': <String, dynamic>{},
        };
      final manifest = SidecarManifest.fromJson(json)!;
      expect(manifest.tags['good']!.color, 42);
      expect(manifest.tags['asString']!.color, 0);
      expect(manifest.tags['asBool']!.color, 0);
      expect(manifest.tags['asNull']!.color, 0);
      expect(manifest.tags['asList']!.color, 0);
      expect(manifest.tags['missing']!.color, 0);
    });

    test('malformed sizes and mtimes fall back to zero', () {
      final json = baseManifestJson()
        ..['files'] = <String, dynamic>{
          'good.jpg': <String, dynamic>{'size': 7, 'mtimeMs': 9},
          'bad.jpg': <String, dynamic>{'size': 'big', 'mtimeMs': true},
          'nulls.jpg': <String, dynamic>{'size': null, 'mtimeMs': null},
          'missing.jpg': <String, dynamic>{},
        };
      final manifest = SidecarManifest.fromJson(json)!;
      expect(manifest.files['good.jpg']!.size, 7);
      expect(manifest.files['good.jpg']!.mtimeMs, 9);
      expect(manifest.files['bad.jpg']!.size, 0);
      expect(manifest.files['bad.jpg']!.mtimeMs, 0);
      expect(manifest.files['nulls.jpg']!.size, 0);
      expect(manifest.files['nulls.jpg']!.mtimeMs, 0);
      expect(manifest.files['missing.jpg']!.size, 0);
      expect(manifest.files['missing.jpg']!.mtimeMs, 0);
    });

    test('mixed tag lists keep only strings', () {
      final json = baseManifestJson()
        ..['folderTags'] = <dynamic>['Family', 42, true, null, 'Travel']
        ..['files'] = <String, dynamic>{
          'a.jpg': <String, dynamic>{
            'size': 1,
            'mtimeMs': 2,
            'tags': <dynamic>['Family', 7, null, 'Travel'],
          },
        };
      final manifest = SidecarManifest.fromJson(json)!;
      expect(manifest.folderTags, <String>['Family', 'Travel']);
      expect(manifest.files['a.jpg']!.tags, <String>['Family', 'Travel']);
    });

    test('non-list tag collections fall back to empty', () {
      for (final bad in <dynamic>['Family', 42, true, <String, dynamic>{}]) {
        final json = baseManifestJson()
          ..['folderTags'] = bad
          ..['files'] = <String, dynamic>{
            'a.jpg': <String, dynamic>{'size': 1, 'mtimeMs': 2, 'tags': bad},
          };
        final manifest = SidecarManifest.fromJson(json)!;
        expect(manifest.folderTags, isEmpty, reason: 'folderTags=$bad');
        expect(manifest.files['a.jpg']!.tags, isEmpty, reason: 'tags=$bad');
      }
    });

    test('malformed nested tag/file values are skipped, valid kept', () {
      final json = baseManifestJson()
        ..['tags'] = <String, dynamic>{
          'good': <String, dynamic>{'color': 5},
          'badString': 'nope',
          'badNum': 7,
          'badNull': null,
          'badList': <dynamic>[],
        }
        ..['files'] = <String, dynamic>{
          'good.jpg': <String, dynamic>{'size': 3, 'mtimeMs': 4},
          'badString': 'nope',
          'badNum': 9,
          'badNull': null,
        };
      final manifest = SidecarManifest.fromJson(json)!;
      expect(manifest.tags.keys, <String>['good']);
      expect(manifest.tags['good']!.color, 5);
      expect(manifest.files.keys, <String>['good.jpg']);
      expect(manifest.files['good.jpg']!.size, 3);
    });

    test('non-map tags/files sections fall back to empty', () {
      for (final bad in <dynamic>[<dynamic>[], 'x', 42]) {
        final json = baseManifestJson()
          ..['tags'] = bad
          ..['files'] = bad;
        final manifest = SidecarManifest.fromJson(json)!;
        expect(manifest.tags, isEmpty, reason: 'tags=$bad');
        expect(manifest.files, isEmpty, reason: 'files=$bad');
      }
    });

    test('schema-only manifest accepted with missing/unknown versions', () {
      const serializer = SidecarSerializer();
      for (final version in <dynamic>[null, 999, 'v2']) {
        final raw = <String, dynamic>{
          'schema': kSidecarManifestSchema,
          if (version != null) 'version': version,
        };
        final manifest = SidecarManifest.fromJson(raw);
        expect(manifest, isNotNull, reason: 'version=$version');
        expect(manifest!.tags, isEmpty);
        expect(manifest.files, isEmpty);
        // Same acceptance through the tolerant top-level decoder.
        expect(serializer.decode(jsonEncode(raw)), isNotNull);
      }
    });
  });

  group('standalone-manifest permissive filenames and ordering', () {
    const serializer = SidecarSerializer();

    Map<String, dynamic> manifestWithFiles(Map<String, dynamic> files) =>
        <String, dynamic>{
          'schema': kSidecarManifestSchema,
          'version': kSidecarManifestVersion,
          'generatedAt': DateTime.utc(2026, 7, 18).toIso8601String(),
          'folderTags': <dynamic>[],
          'folderFavorite': false,
          'tags': <String, dynamic>{},
          'files': files,
        };

    test('unsafe file names stay accepted in standalone manifests', () {
      // Portable backups reject these same names; a standalone manifest is
      // permissive and keeps whatever keys it finds.
      final json = manifestWithFiles(<String, dynamic>{
        '../evil.jpg': <String, dynamic>{'size': 1, 'mtimeMs': 2},
        '/abs.jpg': <String, dynamic>{'size': 3, 'mtimeMs': 4},
        '': <String, dynamic>{'size': 5, 'mtimeMs': 6},
        'ok.jpg': <String, dynamic>{'size': 7, 'mtimeMs': 8},
      });

      final direct = SidecarManifest.fromJson(json)!;
      expect(direct.files.keys.toSet(), <String>{
        '../evil.jpg',
        '/abs.jpg',
        '',
        'ok.jpg',
      });
      expect(direct.files['../evil.jpg']!.size, 1);

      // Same permissiveness through the tolerant top-level decoder.
      final decoded = serializer.decode(jsonEncode(json))!;
      expect(decoded.files.keys.toSet(), <String>{
        '../evil.jpg',
        '/abs.jpg',
        '',
        'ok.jpg',
      });
      expect(decoded.files['/abs.jpg']!.mtimeMs, 4);
    });

    test('tag and file iteration order follows the JSON document order', () {
      const raw =
          '{"schema":"media-fast-view/tags","version":1,'
          '"generatedAt":"2026-07-18T00:00:00.000Z",'
          '"tags":{"zeta":{"color":1},"alpha":{"color":2},"mike":{"color":3}},'
          '"files":{"z.jpg":{"size":1,"mtimeMs":1},'
          '"a.jpg":{"size":2,"mtimeMs":2},"m.jpg":{"size":3,"mtimeMs":3}}}';

      final manifest = serializer.decode(raw)!;

      expect(manifest.tags.keys.toList(), <String>['zeta', 'alpha', 'mike']);
      expect(manifest.files.keys.toList(), <String>['z.jpg', 'a.jpg', 'm.jpg']);
    });

    test('runtime-generic nested maps parse like typed ones', () {
      final typed =
          manifestWithFiles(<String, dynamic>{
              'a.jpg': <String, dynamic>{
                'size': 4,
                'mtimeMs': 5,
                'tags': <dynamic>['T'],
              },
            })
            ..['tags'] = <String, dynamic>{
              'T': <String, dynamic>{'color': 6},
            };
      final generic =
          manifestWithFiles(<String, dynamic>{
              'a.jpg': <dynamic, dynamic>{
                'size': 4,
                'mtimeMs': 5,
                'tags': <dynamic>['T'],
              },
            })
            ..['tags'] = <String, dynamic>{
              'T': <dynamic, dynamic>{'color': 6},
            };

      final fromTyped = SidecarManifest.fromJson(typed)!;
      final fromGeneric = SidecarManifest.fromJson(generic)!;

      expect(fromGeneric.toJson(), equals(fromTyped.toJson()));
      expect(fromGeneric.tags['T']!.color, 6);
      expect(fromGeneric.files['a.jpg']!.tags, <String>['T']);
    });
  });
}
