import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_description.dart';

void main() {
  test('omitted frame metadata defaults to one entry per descriptor', () {
    final description = MediaAnalysisDescription(
      recipe: 'recipe-1',
      visualDescriptors: <Uint8List>[
        Uint8List.fromList(<int>[1, 2, 3]),
        Uint8List.fromList(<int>[4, 5]),
      ],
      subjects: const <String, double>{'cat': 0.9},
    );

    expect(description.frameTimestampsMs, <int?>[null, null]);
    expect(description.frameSubjects, hasLength(2));
    expect(description.frameSubjects[0], isEmpty);
    expect(description.frameSubjects[1], isEmpty);
    expect(description.durationMs, isNull);
    expect(description.timestampMs, isNull);
    expect(description.isComplete, isTrue);
  });

  test('empty inputs stay empty and report incomplete', () {
    final description = MediaAnalysisDescription(
      recipe: 'recipe-1',
      visualDescriptors: const <Uint8List>[],
      subjects: const <String, double>{},
    );

    expect(description.visualDescriptors, isEmpty);
    expect(description.subjects, isEmpty);
    expect(description.frameTimestampsMs, isEmpty);
    expect(description.frameSubjects, isEmpty);
    expect(description.isComplete, isFalse);
  });

  test('empty defaults reuse shared immutable values', () {
    MediaAnalysisDescription build() => MediaAnalysisDescription(
      recipe: 'recipe-1',
      visualDescriptors: const <Uint8List>[],
      subjects: const <String, double>{},
    );

    final first = build();
    final second = build();
    expect(
      identical(first.visualDescriptors, second.visualDescriptors),
      isTrue,
    );
    expect(identical(first.subjects, second.subjects), isTrue);
    expect(
      identical(first.frameTimestampsMs, second.frameTimestampsMs),
      isTrue,
    );
    expect(identical(first.frameSubjects, second.frameSubjects), isTrue);
  });

  test('mutating input descriptor bytes after construction has no effect', () {
    final input = Uint8List.fromList(<int>[1, 2, 3]);
    final description = MediaAnalysisDescription(
      recipe: 'recipe-1',
      visualDescriptors: <Uint8List>[input],
      subjects: const <String, double>{},
    );

    input[0] = 99;
    input[1] = 98;

    expect(description.visualDescriptors.single, <int>[1, 2, 3]);
  });

  test(
    'mutating the outer descriptor list after construction has no effect',
    () {
      final inputs = <Uint8List>[
        Uint8List.fromList(<int>[1]),
        Uint8List.fromList(<int>[2]),
      ];
      final description = MediaAnalysisDescription(
        recipe: 'recipe-1',
        visualDescriptors: inputs,
        subjects: const <String, double>{},
      );

      inputs.removeLast();
      inputs.add(Uint8List.fromList(<int>[9, 9, 9]));

      expect(description.visualDescriptors, hasLength(2));
      expect(description.visualDescriptors[0], <int>[1]);
      expect(description.visualDescriptors[1], <int>[2]);
    },
  );

  test('mutating the input subjects map after construction has no effect', () {
    final inputs = <String, double>{'cat': 0.9};
    final description = MediaAnalysisDescription(
      recipe: 'recipe-1',
      visualDescriptors: const <Uint8List>[],
      subjects: inputs,
    );

    inputs['cat'] = 0.1;
    inputs['dog'] = 0.5;

    expect(description.subjects, <String, double>{'cat': 0.9});
  });

  test('mutating input timestamps after construction has no effect', () {
    final inputs = <int?>[1200, null];
    final description = MediaAnalysisDescription(
      recipe: 'recipe-1',
      visualDescriptors: <Uint8List>[
        Uint8List.fromList(<int>[1]),
        Uint8List.fromList(<int>[2]),
      ],
      subjects: const <String, double>{},
      frameTimestampsMs: inputs,
    );

    inputs[0] = 9999;
    inputs.add(42);

    expect(description.frameTimestampsMs, <int?>[1200, null]);
  });

  test('mutating input frame maps after construction has no effect', () {
    final inner = <String, double>{'cat': 0.9};
    final inputs = <Map<String, double>>[inner, <String, double>{}];
    final description = MediaAnalysisDescription(
      recipe: 'recipe-1',
      visualDescriptors: <Uint8List>[
        Uint8List.fromList(<int>[1]),
        Uint8List.fromList(<int>[2]),
      ],
      subjects: const <String, double>{},
      frameSubjects: inputs,
    );

    inner['cat'] = 0.1;
    inner['dog'] = 0.7;
    inputs.add(<String, double>{'bird': 1.0});

    expect(description.frameSubjects, hasLength(2));
    expect(description.frameSubjects[0], <String, double>{'cat': 0.9});
    expect(description.frameSubjects[1], isEmpty);
  });

  test('exposed collections reject mutation', () {
    final description = MediaAnalysisDescription(
      recipe: 'recipe-1',
      visualDescriptors: <Uint8List>[
        Uint8List.fromList(<int>[1, 2, 3]),
      ],
      subjects: const <String, double>{'cat': 0.9},
      frameTimestampsMs: const <int?>[1200],
      frameSubjects: const <Map<String, double>>[
        <String, double>{'cat': 0.9},
      ],
    );

    expect(
      () => description.visualDescriptors.add(Uint8List.fromList(<int>[0])),
      throwsUnsupportedError,
    );
    expect(() => description.subjects['dog'] = 0.5, throwsUnsupportedError);
    expect(() => description.frameTimestampsMs[0] = 7, throwsUnsupportedError);
    expect(
      () => description.frameSubjects.add(const <String, double>{}),
      throwsUnsupportedError,
    );
    expect(
      () => description.frameSubjects[0]['dog'] = 0.5,
      throwsUnsupportedError,
    );
  });

  test('owned descriptor buffers stay mutable through the description', () {
    final description = MediaAnalysisDescription(
      recipe: 'recipe-1',
      visualDescriptors: <Uint8List>[
        Uint8List.fromList(<int>[1, 2, 3]),
      ],
      subjects: const <String, double>{},
    );

    description.visualDescriptors.single[0] = 42;

    expect(description.visualDescriptors.single, <int>[42, 2, 3]);
  });

  test('explicit empty frame subjects keep empty entries immutable', () {
    final description = MediaAnalysisDescription(
      recipe: 'recipe-1',
      visualDescriptors: <Uint8List>[
        Uint8List.fromList(<int>[1]),
      ],
      subjects: const <String, double>{},
      frameSubjects: <Map<String, double>>[<String, double>{}],
    );

    expect(description.frameSubjects, hasLength(1));
    expect(description.frameSubjects.single, isEmpty);
    expect(
      () => description.frameSubjects.single['cat'] = 0.9,
      throwsUnsupportedError,
    );
  });
}
