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
  }) : visualDescriptors = List<Uint8List>.unmodifiable(
         visualDescriptors.map(Uint8List.fromList),
       ),
       subjects = Map<String, double>.unmodifiable(subjects),
       frameTimestampsMs = List<int?>.unmodifiable(
         frameTimestampsMs ?? List<int?>.filled(visualDescriptors.length, null),
       ),
       frameSubjects = List<Map<String, double>>.unmodifiable(
         (frameSubjects ??
                 List<Map<String, double>>.filled(
                   visualDescriptors.length,
                   const <String, double>{},
                 ))
             .map((entry) => Map<String, double>.unmodifiable(entry)),
       );

  final String recipe;
  final List<Uint8List> visualDescriptors;
  final Map<String, double> subjects;
  final List<int?> frameTimestampsMs;
  final List<Map<String, double>> frameSubjects;
  final int? durationMs;
  final int? timestampMs;

  bool get isComplete => visualDescriptors.isNotEmpty || subjects.isNotEmpty;
}
