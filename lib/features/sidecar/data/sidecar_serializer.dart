import 'dart:convert';

import '../domain/entities/sidecar_backup.dart';
import '../domain/entities/sidecar_manifest.dart';

/// Converts sidecar manifests and portable backups to and from JSON.
///
/// Standalone manifest encoding is pretty-printed so single-folder files stay
/// human-readable and diff cleanly. Portable backup encoding is compact JSON
/// (no extra whitespace) to keep single-file backups small. This whitespace
/// difference is deliberate: it changes no schema, versions, keys, values, or
/// key ordering. Decoding is tolerant: malformed or foreign JSON yields null,
/// and decoders accept both compact and historical pretty-printed backups.
class SidecarSerializer {
  const SidecarSerializer();

  static const JsonEncoder _prettyEncoder = JsonEncoder.withIndent('  ');
  static const JsonEncoder _compactEncoder = JsonEncoder();

  String encode(SidecarManifest manifest) =>
      _prettyEncoder.convert(manifest.toJson());

  String encodeBackup(SidecarBackup backup) =>
      _compactEncoder.convert(backup.toJson());

  SidecarManifest? decode(String contents) {
    final json = _decodeJsonObject(contents);
    if (json == null) {
      return null;
    }
    return SidecarManifest.fromJson(json);
  }

  SidecarBackup? decodeBackup(String contents) {
    final json = _decodeJsonObject(contents);
    if (json == null) {
      return null;
    }
    return SidecarBackup.fromJson(json);
  }

  /// Parses [contents] into a JSON object map, returning null for syntax
  /// errors or non-map JSON. Single shared tolerant-parse site for both
  /// decode entry points (one jsonDecode per decode/decodeBackup call; no
  /// parse-count reduction is claimed).
  ///
  /// Maps already keyed by strings (everything `jsonDecode` produces) are
  /// returned directly with no copy; other map implementations are eagerly
  /// converted with the same observable result as before.
  static Map<String, dynamic>? _decodeJsonObject(String contents) {
    dynamic decoded;
    try {
      decoded = jsonDecode(contents);
    } on FormatException {
      return null;
    }
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
    return null;
  }
}
