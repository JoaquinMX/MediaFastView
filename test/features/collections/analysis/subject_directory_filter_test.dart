import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_directory_filter.dart';

void main() {
  test('normalizes, sorts, deduplicates, and removes nested directories', () {
    expect(
      canonicalSubjectDirectoryPaths(<String>[
        '/photos/animals/cats/',
        '/photos/animals/../animals',
        '/photos/animals/cats',
        '/photos/people/./portraits',
      ]),
      <String>['/photos/animals', '/photos/people/portraits'],
    );
  });

  test('matches selected roots and descendants as an OR filter', () {
    const directories = <String>['/photos/animals', '/archive/holidays'];

    expect(
      isPathInSubjectDirectoryFilter(
        '/photos/animals/cats/cat.jpg',
        directories,
      ),
      isTrue,
    );
    expect(
      isPathInSubjectDirectoryFilter(
        '/archive/holidays/winter/snow.jpg',
        directories,
      ),
      isTrue,
    );
    expect(
      isPathInSubjectDirectoryFilter('/photos/people/person.jpg', directories),
      isFalse,
    );
  });

  test('uses case-preserving segment-safe containment', () {
    expect(
      isPathInSubjectDirectoryFilter('/photos/animals/cat.jpg', const <String>[
        '/photos/animal',
      ]),
      isFalse,
    );
    expect(
      isPathInSubjectDirectoryFilter('/Photos/animals/cat.jpg', const <String>[
        '/photos/animals',
      ]),
      isFalse,
    );
    expect(
      canonicalSubjectDirectoryPaths(const <String>['/Photos', '/photos']),
      <String>['/Photos', '/photos'],
    );
  });

  test(
    'empty selection is unrestricted and relative selections are rejected',
    () {
      expect(
        isPathInSubjectDirectoryFilter('/anything/file.jpg', const []),
        isTrue,
      );
      expect(
        () => canonicalSubjectDirectoryPaths(const <String>['relative/path']),
        throwsArgumentError,
      );
    },
  );
}
