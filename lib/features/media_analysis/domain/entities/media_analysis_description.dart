import 'dart:typed_data';

/// A Vision description shared by media analysis features.
class MediaAnalysisDescription {
  MediaAnalysisDescription({
    required this.recipe,
    required List<Uint8List> visualDescriptors,
    required Map<String, double> subjects,
    List<int?>? frameTimestampsMs,
    List<Map<String, double>>? frameSubjects,
    this.durationMs,
    this.timestampMs,
  }) : visualDescriptors = visualDescriptors.isEmpty
            ? const <Uint8List>[]
            : List<Uint8List>.unmodifiable(
                visualDescriptors.map(Uint8List.fromList),
              ),
        subjects = subjects.isEmpty
            ? const <String, double>{}
            : Map<String, double>.unmodifiable(subjects),
        frameTimestampsMs = _copyFrameTimestamps(
          frameTimestampsMs,
          visualDescriptors.length,
        ),
        frameSubjects = _copyFrameSubjects(
          frameSubjects,
          visualDescriptors.length,
        );

  final String recipe;
  final List<Uint8List> visualDescriptors;
  final Map<String, double> subjects;
  final List<int?> frameTimestampsMs;
  final List<Map<String, double>> frameSubjects;
  final int? durationMs;
  final int? timestampMs;

  bool get isComplete => visualDescriptors.isNotEmpty || subjects.isNotEmpty;

  /// Snapshots caller-owned timestamps; omitted input defaults to one null
  /// per descriptor without staging an intermediate filled list.
  static List<int?> _copyFrameTimestamps(List<int?>? value, int count) {
    if (value == null) {
      if (count == 0) {
        return const <int?>[];
      }
      return List<int?>.unmodifiable(
        Iterable<int?>.generate(count, (_) => null),
      );
    }
    if (value.isEmpty) {
      return const <int?>[];
    }
    return List<int?>.unmodifiable(value);
  }

  /// Snapshots caller-owned per-frame subject maps; omitted input reuses one
  /// shared immutable empty entry per frame instead of copying N empties.
  static List<Map<String, double>> _copyFrameSubjects(
    List<Map<String, double>>? value,
    int count,
  ) {
    if (value == null) {
      if (count == 0) {
        return const <Map<String, double>>[];
      }
      return List<Map<String, double>>.unmodifiable(
        Iterable<Map<String, double>>.generate(
          count,
          (_) => const <String, double>{},
        ),
      );
    }
    if (value.isEmpty) {
      return const <Map<String, double>>[];
    }
    return List<Map<String, double>>.unmodifiable(
      value.map(
        (entry) => entry.isEmpty
            ? const <String, double>{}
            : Map<String, double>.unmodifiable(entry),
      ),
    );
  }
}
