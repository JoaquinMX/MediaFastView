import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/tagging/domain/entities/tag_entity.dart';
import 'package:media_fast_view/features/tagging/presentation/view_models/tag_section_builder.dart';

void main() {
  group('extractTopLevelDirectories', () {
    DirectoryEntity root(String id, String path, String name) {
      return DirectoryEntity(
        id: id,
        path: path,
        name: name,
        thumbnailPath: null,
        tagIds: const [],
        lastModified: DateTime(2024),
      );
    }

    test('empty input stays empty', () {
      expect(extractTopLevelDirectories(const []), isEmpty);
    });

    test('nested directories collapse into the shortest root above them', () {
      final tops = extractTopLevelDirectories([
        root('c', '/Photos/2024/Trips', 'Trips'),
        root('a', '/Photos', 'Photos'),
        root('b', '/Photos/2024', '2024'),
      ]);

      expect(tops.map((directory) => directory.path), ['/Photos']);
      expect(tops.single.id, 'a');
    });

    test('sibling roots are all kept in name order', () {
      final tops = extractTopLevelDirectories([
        root('b', '/Videos', 'Videos'),
        root('a', '/Photos', 'Photos'),
      ]);

      expect(
        tops.map((directory) => directory.path),
        ['/Photos', '/Videos'],
      );
    });

    test('the first directory wins a duplicate path', () {
      final tops = extractTopLevelDirectories([
        root('first', '/Photos', 'Photos'),
        root('second', '/Photos', 'Photos again'),
      ]);

      expect(tops, hasLength(1));
      expect(tops.single.id, 'first');
    });

    test('a nested directory never knocks out a shorter root listed later',
        () {
      final tops = extractTopLevelDirectories([
        root('child', '/Photos/2024', '2024'),
        root('parent', '/Photos', 'Photos'),
      ]);

      expect(tops.map((directory) => directory.path), ['/Photos']);
      expect(tops.single.id, 'parent');
    });

    test('prefix collisions are siblings, not ancestors', () {
      final tops = extractTopLevelDirectories([
        root('a', '/Photos', 'Photos'),
        root('b', '/Photos2', 'Photos2'),
        root('c', '/Photos2/2024', '2024'),
      ]);

      expect(
        tops.map((directory) => directory.path),
        ['/Photos', '/Photos2'],
      );
    });

    test('trailing separators normalize before comparing', () {
      final tops = extractTopLevelDirectories([
        root('child', '/Photos/2024', '2024'),
        root('parent', '/Photos/', 'Photos'),
      ]);

      expect(tops.map((directory) => directory.path), ['/Photos']);
    });
  });

  group('TagSectionGrouping', () {
    DirectoryEntity root(String id, String path) {
      return DirectoryEntity(
        id: id,
        path: path,
        name: path.split('/').last,
        thumbnailPath: null,
        tagIds: const [],
        lastModified: DateTime(2024),
      );
    }

    TagEntity tag(String id, String name) {
      return TagEntity(
        id: id,
        name: name,
        color: 0xFF2196F3,
        createdAt: DateTime(2024),
      );
    }

    test('buckets follow source order, not name order', () {
      final photos = root('photos', '/Photos');
      final grouping = TagSectionGrouping(rootsInDisplayOrder: [photos]);
      // Fed newest-name-first: a name sort would emit [a, b], source says else.
      grouping.add('m-b', const ['beach'], 'photos');
      grouping.add('m-a', const ['beach'], 'photos');

      final section = grouping.buildSections([tag('beach', 'Beach')]).single;

      expect(section.itemCount, 2);
      expect(section.directories.single.mediaIds, ['m-b', 'm-a']);
      expect(section.mediaIds, isEmpty);
    });

    test('duplicate assignments and duplicate rows count once', () {
      final photos = root('photos', '/Photos');
      final grouping = TagSectionGrouping(rootsInDisplayOrder: [photos]);
      grouping.add('m-1', const ['beach', 'beach'], 'photos');
      grouping.add('m-1', const ['beach'], 'photos');

      final section = grouping.buildSections([tag('beach', 'Beach')]).single;

      expect(section.itemCount, 1);
      expect(section.directories.single.mediaIds, ['m-1']);
    });

    test('media outside every root lands standalone, in source order', () {
      final photos = root('photos', '/Photos');
      final videos = root('videos', '/Videos');
      final grouping = TagSectionGrouping(
        rootsInDisplayOrder: [photos, videos],
      );
      grouping.add('m-out-1', const ['beach'], null);
      grouping.add('m-in', const ['beach'], 'videos');
      grouping.add('m-out-2', const ['beach'], 'unknown-root');
      grouping.add('m-photos', const ['beach'], 'photos');

      final section = grouping.buildSections([tag('beach', 'Beach')]).single;

      // Root buckets assemble in root display order, each in source order.
      expect(
        grouping.buildSections([tag('beach', 'Beach')]).single.directories
            .map((content) => content.directory.id),
        ['photos', 'videos'],
      );
      expect(section.directories[0].mediaIds, ['m-photos']);
      expect(section.directories[1].mediaIds, ['m-in']);
      expect(section.mediaIds, ['m-out-1', 'm-out-2']);
      expect(section.itemCount, 4);
      expect(section.color, isNotNull);
    });

    test('empty tags still produce empty sections', () {
      final photos = root('photos', '/Photos');
      final grouping = TagSectionGrouping(rootsInDisplayOrder: [photos]);
      grouping.add('m-1', const ['beach'], 'photos');

      final sections = grouping.buildSections([
        tag('beach', 'Beach'),
        tag('lonely', 'Lonely'),
      ]);

      expect(sections.map((section) => section.id), ['beach', 'lonely']);
      final lonely = sections[1];
      expect(lonely.itemCount, 0);
      expect(lonely.directories, isEmpty);
      expect(lonely.mediaIds, isEmpty);
      expect(lonely.isFavorites, isFalse);
    });

    test('untagged groups by root in display order plus standalone', () {
      final photos = root('photos', '/Photos');
      final videos = root('videos', '/Videos');
      final grouping = TagSectionGrouping(
        // Display order is videos-first here, whatever the feed order is.
        rootsInDisplayOrder: [videos, photos],
      );
      grouping.add('m-tagged', const ['beach'], 'photos');
      grouping.add('m-u1', const [], 'photos');
      grouping.add('m-u2', const [], null);
      grouping.add('m-u3', const [], 'videos');

      final untagged = grouping.buildUntaggedSection();

      expect(untagged, isNotNull);
      expect(untagged!.id, 'untagged');
      expect(
        untagged.directories.map((content) => content.directory.id),
        ['videos', 'photos'],
      );
      expect(untagged.directories[0].mediaIds, ['m-u3']);
      expect(untagged.directories[1].mediaIds, ['m-u1']);
      expect(untagged.mediaIds, ['m-u2']);
      expect(untagged.itemCount, 3);

      // Tagged media never leaks into the untagged bucket.
      final beach = grouping.buildSections([tag('beach', 'Beach')]).single;
      expect(beach.itemCount, 1);
    });

    test('untagged is null when every item carries a tag', () {
      final photos = root('photos', '/Photos');
      final grouping = TagSectionGrouping(rootsInDisplayOrder: [photos]);
      grouping.add('m-1', const ['beach'], 'photos');

      expect(grouping.buildUntaggedSection(), isNull);
    });

    test('one media row feeds every named tag', () {
      final photos = root('photos', '/Photos');
      final grouping = TagSectionGrouping(rootsInDisplayOrder: [photos]);
      grouping.add('m-1', const ['beach', 'family'], 'photos');

      final sections = grouping.buildSections([
        tag('beach', 'Beach'),
        tag('family', 'Family'),
      ]);

      expect(sections[0].itemCount, 1);
      expect(sections[1].itemCount, 1);
    });
  });

  group('TagOrderCache', () {
    test('the same sections list reuses the identical order snapshot', () {
      final cache = TagOrderCache();
      final grouping = TagSectionGrouping(rootsInDisplayOrder: const []);
      grouping.add('m-1', const ['b'], null);
      final sections = grouping.buildSections([
        TagEntity(
          id: 'b',
          name: 'b',
          color: 0xFF2196F3,
          createdAt: DateTime(2024),
        ),
      ]);

      final first = cache.orderFor(sections);
      final second = cache.orderFor(sections);

      expect(first, ['b']);
      expect(identical(first, second), isTrue);
    });

    test('a new sections list recomputes, even with equal content', () {
      final cache = TagOrderCache();
      final grouping = TagSectionGrouping(rootsInDisplayOrder: const []);
      final firstSections = grouping.buildSections(const []);
      final secondSections = grouping.buildSections(const []);

      final first = cache.orderFor(firstSections);
      final second = cache.orderFor(secondSections);

      expect(first, isEmpty);
      expect(second, isEmpty);
      expect(identical(first, second), isFalse);
    });

    test('invalidate drops the snapshot', () {
      final cache = TagOrderCache();
      final grouping = TagSectionGrouping(rootsInDisplayOrder: const []);
      final sections = grouping.buildSections(const []);

      final first = cache.orderFor(sections);
      cache.invalidate();
      final second = cache.orderFor(sections);

      expect(first, second);
      expect(identical(first, second), isFalse);
    });
  });
}
