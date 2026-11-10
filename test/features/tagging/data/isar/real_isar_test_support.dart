import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:isar/isar.dart';

/// Repo-relative copy of the bundled Isar core, present after a macOS
/// `flutter build`. Sibling real-Isar tests use this path first.
const String _repoCorePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/'
    'isar_flutter_libs/macos/libisar.dylib';

/// Initializes the Isar native core from the bundled `isar_flutter_libs`
/// binary so tagging storage tests execute against a real Isar instance.
///
/// Prefers the macOS ephemeral symlink tree; falls back to the
/// `isar_flutter_libs` package directory resolved through
/// `.dart_tool/package_config.json`, which works regardless of the pub-cache
/// layout (including puro's shared cache).
///
/// Throws a [StateError] when no binary is found instead of skipping: a skip
/// would let query-shape regressions hide behind an unexecuted test.
Future<void> ensureIsarCoreInitialized() async {
  final path = await resolveIsarCorePath();
  if (path == null) {
    throw StateError(
      'Isar native core (libisar.dylib) not found; refusing to skip '
      'real-Isar tagging tests.',
    );
  }
  await Isar.initializeIsarCore(
    libraries: <Abi, String>{
      Abi.macosArm64: path,
      Abi.macosX64: path,
    },
  );
}

/// Returns the absolute path of the Isar native core binary, or null when it
/// cannot be located.
Future<String?> resolveIsarCorePath() async {
  final repoFile = File(_repoCorePath);
  if (await repoFile.exists()) {
    return repoFile.absolute.path;
  }
  final configFile = File('.dart_tool/package_config.json');
  if (!await configFile.exists()) {
    return null;
  }
  final config =
      jsonDecode(await configFile.readAsString()) as Map<String, dynamic>;
  final packages = config['packages'] as List<dynamic>;
  for (final entry in packages) {
    final package = entry as Map<String, dynamic>;
    if (package['name'] != 'isar_flutter_libs') {
      continue;
    }
    final rootUri = Uri.parse(package['rootUri'] as String);
    final packageDir = Directory.fromUri(
      configFile.uri.resolveUri(rootUri),
    );
    final candidate = File('${packageDir.path}/macos/libisar.dylib');
    if (await candidate.exists()) {
      return candidate.absolute.path;
    }
  }
  return null;
}
