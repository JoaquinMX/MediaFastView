import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

/// Opens native macOS/iOS pickers for portable sidecar backup files.
abstract interface class SidecarBackupFileService {
  /// Lets the user choose a destination and writes [contents] there.
  ///
  /// Returns false when the picker is cancelled.
  Future<bool> saveBackup(String contents, {required String suggestedName});

  /// Lets the user choose a JSON backup and returns its UTF-8 contents.
  ///
  /// Returns null when the picker is cancelled.
  Future<String?> pickBackup();
}

/// [SidecarBackupFileService] backed by `file_picker`.
class FilePickerSidecarBackupFileService implements SidecarBackupFileService {
  const FilePickerSidecarBackupFileService() : _encodeUtf8 = null;

  /// Test seam: selects the UTF-8 encoder so tests can count or stub
  /// encoding and prove deferral-until-selection without timing.
  /// Production code always uses the default constructor ([utf8.encode]).
  /// Annotated test-only so production call sites stand out in review;
  /// the seam changes no validation and grants no extra capability.
  @visibleForTesting
  FilePickerSidecarBackupFileService.withEncoder(
    List<int> Function(String contents) encodeUtf8,
  ) : _encodeUtf8 = encodeUtf8;

  final List<int> Function(String contents)? _encodeUtf8;

  List<int> _encode(String contents) =>
      (_encodeUtf8 ?? utf8.encode)(contents);

  @override
  Future<bool> saveBackup(
    String contents, {
    required String suggestedName,
  }) async {
    if (Platform.isIOS) {
      final bytes = Uint8List.fromList(_encode(contents));
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Save Tags & Favorites Backup',
        fileName: suggestedName,
        type: FileType.custom,
        allowedExtensions: const <String>['json'],
        bytes: bytes,
      );
      return path != null;
    }

    if (Platform.isMacOS) {
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Save Tags & Favorites Backup',
        fileName: suggestedName,
        type: FileType.custom,
        allowedExtensions: const <String>['json'],
      );
      if (path == null) {
        return false;
      }
      // UTF-8 encoding is deferred until a destination is selected: a
      // canceled dialog returns above and performs no encoding work at all.
      // The iOS branch above keeps encoding first because its bytes are
      // handed to the picker itself.
      final bytes = Uint8List.fromList(_encode(contents));
      await File(path).writeAsBytes(bytes, flush: true);
      return true;
    }

    throw UnsupportedError(
      'Sidecar backups are only supported on macOS and iOS.',
    );
  }

  @override
  Future<String?> pickBackup() async {
    if (!Platform.isMacOS && !Platform.isIOS) {
      throw UnsupportedError(
        'Sidecar backups are only supported on macOS and iOS.',
      );
    }

    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Load Tags & Favorites Backup',
      type: FileType.custom,
      allowedExtensions: const <String>['json'],
      allowMultiple: false,
      withData: true,
    );
    if (result == null || result.files.isEmpty) {
      return null;
    }

    final selected = result.files.single;
    final bytes = selected.bytes;
    if (bytes != null) {
      return utf8.decode(bytes);
    }
    final path = selected.path;
    if (path == null) {
      throw const FormatException('The selected backup could not be read.');
    }
    return File(path).readAsString();
  }
}
