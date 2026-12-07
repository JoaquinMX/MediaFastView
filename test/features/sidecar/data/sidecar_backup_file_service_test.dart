import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/sidecar/data/sidecar_backup_file_service.dart';

/// File-local scripted stand-in for the native picker boundary. Only
/// [FilePicker.platform] is replaced; every read and write below goes to real
/// temporary files, and production [FilePickerSidecarBackupFileService] code
/// performs all encoding, decoding, and filesystem work.
///
/// Platform coverage: this suite runs on macOS and executes the macOS
/// branches. The iOS branch hands pre-encoded bytes to the picker itself and
/// cannot run under tests because `Platform.isIOS` is always false here; it
/// is deliberately left unexecuted rather than misreported as covered.
/// Groups below carry a declaration-time skip so non-macOS hosts report
/// skipped (not failed): setUp-time markTestSkipped alone would not stop
/// the bodies from running.
String? get _unlessMacOS => Platform.isMacOS
    ? null
    : 'Sidecar backup picker paths require macOS (iOS is untestable here).';

class _ScriptedFilePicker extends FilePicker {
  String? saveFileResult;
  FilePickerResult? pickFilesResult;
  int saveFileCalls = 0;

  /// Bytes handed to the picker by `saveFile`, if any. The macOS branch must
  /// never pass bytes (encoding is deferred until after a destination is
  /// chosen); only the iOS branch hands bytes to the picker.
  Uint8List? lastSaveFileBytes;

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    saveFileCalls++;
    lastSaveFileBytes = bytes;
    return saveFileResult;
  }

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    return pickFilesResult;
  }
}

void main() {
  const service = FilePickerSidecarBackupFileService();
  late _ScriptedFilePicker picker;
  FilePicker? originalPicker;
  bool hadOriginal = false;

  setUp(() {
    if (!Platform.isMacOS) {
      markTestSkipped('Sidecar backup picker paths require macOS or iOS.');
    }
    try {
      originalPicker = FilePicker.platform;
      hadOriginal = true;
    } catch (_) {
      hadOriginal = false;
    }
    picker = _ScriptedFilePicker();
    FilePicker.platform = picker;
  });

  tearDown(() {
    if (hadOriginal) {
      FilePicker.platform = originalPicker!;
    }
  });

  group('macOS saveBackup', () {
    testWidgets('canceled save returns false and writes nothing', (
      tester,
    ) async {
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('codec_save_cancel'),
      ))!;
      try {
        picker.saveFileResult = null;

        final saved = await tester.runAsync(
          () => service.saveBackup(
            '{"schema":"media-fast-view/backup"}',
            suggestedName: 'backup.json',
          ),
        );

        expect(saved, isFalse);
        expect(picker.saveFileCalls, 1);
        // Deferred encoding: the macOS dialog is never handed bytes, so a
        // cancellation performs no encoding work at all. (iOS differs by
        // design: its bytes are the picker's input, so it encodes first.)
        expect(picker.lastSaveFileBytes, isNull);
        final entries = (await tester.runAsync(() async => dir.listSync()))!;
        expect(entries, isEmpty);
      } finally {
        await tester.runAsync(() => dir.delete(recursive: true));
      }
    });

    testWidgets('canceled save performs zero UTF-8 encoding work', (
      tester,
    ) async {
      // A counting encoder makes deferral observable without timing: the
      // old eager implementation encoded before picker selection, so it
      // would record one call even on cancellation and fail this test.
      var encodeCalls = 0;
      final counting = FilePickerSidecarBackupFileService.withEncoder((
        contents,
      ) {
        encodeCalls++;
        return utf8.encode(contents);
      });
      picker.saveFileResult = null;

      final saved = await tester.runAsync(
        () => counting.saveBackup(
          '{"schema":"media-fast-view/backup"}',
          suggestedName: 'backup.json',
        ),
      );

      expect(saved, isFalse);
      expect(picker.saveFileCalls, 1);
      expect(
        encodeCalls,
        0,
        reason:
            'encoding is deferred until after a destination '
            'is selected',
      );
    });

    testWidgets('selected save writes exact Unicode UTF-8 bytes', (
      tester,
    ) async {
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('codec_save_unicode'),
      ))!;
      try {
        const contents =
            'tags: Familia 🎄, 日本語, café "quoted" \\ ✓\nsecond line 💾';
        final dest = '${dir.path}/backup.json';
        picker.saveFileResult = dest;
        // The success path encodes exactly once, after selection.
        var encodeCalls = 0;
        final counting = FilePickerSidecarBackupFileService.withEncoder((
          payload,
        ) {
          encodeCalls++;
          return utf8.encode(payload);
        });

        final saved = await tester.runAsync(
          () => counting.saveBackup(contents, suggestedName: 'backup.json'),
        );

        expect(saved, isTrue);
        expect(encodeCalls, 1);
        expect(picker.saveFileCalls, 1);
        // Encoding happens after selection, into the file — never via the
        // picker on macOS.
        expect(picker.lastSaveFileBytes, isNull);
        final raw = (await tester.runAsync(() => File(dest).readAsBytes()))!;
        expect(raw, utf8.encode(contents));
        final text = (await tester.runAsync(() => File(dest).readAsString()))!;
        expect(text, contents);
      } finally {
        await tester.runAsync(() => dir.delete(recursive: true));
      }
    });
  }, skip: _unlessMacOS);

  group('pickBackup', () {
    testWidgets('picker cancellation (null result) returns null', (
      tester,
    ) async {
      picker.pickFilesResult = null;

      final contents = await tester.runAsync(() => service.pickBackup());

      expect(contents, isNull);
    });

    testWidgets('empty file list returns null', (tester) async {
      picker.pickFilesResult = FilePickerResult(const <PlatformFile>[]);

      final contents = await tester.runAsync(() => service.pickBackup());

      expect(contents, isNull);
    });

    testWidgets('selected bytes decode to exact Unicode contents', (
      tester,
    ) async {
      const expected = 'Familia 🎄 日本語 café ✓\n{"nested":true}';
      picker.pickFilesResult = FilePickerResult(<PlatformFile>[
        PlatformFile(
          name: 'backup.json',
          size: utf8.encode(expected).length,
          bytes: Uint8List.fromList(utf8.encode(expected)),
        ),
      ]);

      final contents = await tester.runAsync(() => service.pickBackup());

      expect(contents, expected);
    });

    testWidgets('in-memory bytes take precedence over the file path', (
      tester,
    ) async {
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('codec_pick_precedence'),
      ))!;
      try {
        final decoy = File('${dir.path}/decoy.json');
        await tester.runAsync(() => decoy.writeAsString('{"from":"path"}'));
        const fromBytes = '{"from":"bytes ✓"}';
        picker.pickFilesResult = FilePickerResult(<PlatformFile>[
          PlatformFile(
            name: 'backup.json',
            size: utf8.encode(fromBytes).length,
            path: decoy.path,
            bytes: Uint8List.fromList(utf8.encode(fromBytes)),
          ),
        ]);

        final contents = await tester.runAsync(() => service.pickBackup());

        expect(contents, fromBytes);
        // The path file is untouched: bytes won without any read fallback.
        final decoyText = (await tester.runAsync(() => decoy.readAsString()))!;
        expect(decoyText, '{"from":"path"}');
      } finally {
        await tester.runAsync(() => dir.delete(recursive: true));
      }
    });

    testWidgets('path fallback reads the actual file when bytes are absent', (
      tester,
    ) async {
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('codec_pick_fallback'),
      ))!;
      try {
        const expected = 'fallback content café 🎄\nline 2';
        final file = File('${dir.path}/backup.json');
        await tester.runAsync(() => file.writeAsString(expected));
        picker.pickFilesResult = FilePickerResult(<PlatformFile>[
          PlatformFile(
            name: 'backup.json',
            size: expected.length,
            path: file.path,
          ),
        ]);

        final contents = await tester.runAsync(() => service.pickBackup());

        expect(contents, expected);
      } finally {
        await tester.runAsync(() => dir.delete(recursive: true));
      }
    });

    testWidgets('invalid UTF-8 bytes throw FormatException', (tester) async {
      picker.pickFilesResult = FilePickerResult(<PlatformFile>[
        PlatformFile(
          name: 'backup.json',
          size: 3,
          bytes: Uint8List.fromList(<int>[0xFF, 0xFE, 0x41]),
        ),
      ]);

      // No runAsync here: the bytes path performs no real I/O, and runAsync
      // reports async errors to the framework instead of propagating them to
      // expectLater, so the throw must be awaited directly.
      await expectLater(service.pickBackup(), throwsFormatException);
    });

    testWidgets('missing bytes and path throw FormatException', (tester) async {
      picker.pickFilesResult = FilePickerResult(<PlatformFile>[
        PlatformFile(name: 'backup.json', size: 0),
      ]);

      // Same as above: no real I/O on this path, await directly so the
      // FormatException reaches the matcher.
      await expectLater(service.pickBackup(), throwsFormatException);
    });
  }, skip: _unlessMacOS);
}
