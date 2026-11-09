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
}
