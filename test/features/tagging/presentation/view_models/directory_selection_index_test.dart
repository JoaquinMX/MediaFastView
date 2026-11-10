import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/tagging/presentation/view_models/directory_selection_index.dart';
import 'package:path/path.dart' as p;

void main() {
  group('DirectorySelectionIndex', () {
    test('an empty index misses every lookup', () {
      final index = DirectorySelectionIndex.empty();

      expect(index.contains('/Photos'), isFalse);
      expect(index.subtreeOf('/Photos'), isEmpty);
      expect(index.allPaths, isEmpty);
    });

    test('build exposes the known paths and roots resolve to themselves',
        () {
      const known = {'/Photos', '/Photos/2024', '/Photos/2024/Trips'};
      final index = DirectorySelectionIndex.build(known);

      expect(index.allPaths, known);
      for (final path in known) {
        expect(index.contains(path), isTrue);
      }
      expect(index.subtreeOf('/Photos/2024/Trips'), {'/Photos/2024/Trips'});
    });

    test('toggling a root enumerates its whole subtree, inclusive', () {
      final index = DirectorySelectionIndex.build({
        '/Photos',
        '/Photos/loose-parent',
        '/Photos/2024',
        '/Photos/2024/Trips',
        '/Photos/Archive',
      });

      expect(
        index.subtreeOf('/Photos'),
        {
          '/Photos',
          '/Photos/loose-parent',
          '/Photos/2024',
          '/Photos/2024/Trips',
          '/Photos/Archive',
        },
      );
      expect(
        index.subtreeOf('/Photos/2024'),
        {'/Photos/2024', '/Photos/2024/Trips'},
      );
    });

    test('a partially selected parent still enumerates the full subtree', () {
      // The view model decides fill-vs-clear from this set; the index must
      // return every descendant either way so a partial toggle fills.
      final index = DirectorySelectionIndex.build({
        '/Photos',
        '/Photos/2024',
        '/Photos/2024/Trips',
      });

      expect(
        index.subtreeOf('/Photos/2024'),
        {'/Photos/2024', '/Photos/2024/Trips'},
      );
    });

    test('unknown paths enumerate to nothing', () {
      final index = DirectorySelectionIndex.build({
        '/Photos',
        '/Photos/2024',
      });

      expect(index.subtreeOf('/Elsewhere'), isEmpty);
      expect(index.subtreeOf('/Photos/2025'), isEmpty);
      expect(index.contains('/Elsewhere'), isFalse);
    });

    test('prefix collisions stay out of each others subtrees', () {
      // A naive startsWith scan would fold /Photos2 into /Photos.
      final index = DirectorySelectionIndex.build({
        '/Photos',
        '/Photos/2024',
        '/Photos2',
        '/Photos2/2024',
      });

      expect(index.subtreeOf('/Photos'), {'/Photos', '/Photos/2024'});
      expect(index.subtreeOf('/Photos2'), {'/Photos2', '/Photos2/2024'});
    });

    test('deep chains enumerate exactly their own descendants', () {
      final known = <String>{'/Root'};
      var cursor = '/Root';
      for (var depth = 0; depth < 50; depth += 1) {
        cursor = '$cursor/d$depth';
        known.add(cursor);
      }
      known.addAll({'/Root/side', '/Other', '/Other/child'});
      final index = DirectorySelectionIndex.build(known);

      final subtree = index.subtreeOf('/Root');
      expect(subtree, known.difference({'/Other', '/Other/child'}));
      expect(subtree.length, known.length - 2);

      final leaf = index.subtreeOf(cursor);
      expect(leaf, {cursor});
    });

    test('a wide level enumerates every sibling exactly once', () {
      final known = <String>{'/Root'};
      for (var i = 0; i < 200; i += 1) {
        known.add('/Root/child-$i');
      }
      final index = DirectorySelectionIndex.build(known);

      final subtree = index.subtreeOf('/Root');
      expect(subtree, known);
      expect(subtree.length, 201);
    });

    test('a gapped set still resolves the full transitive subtree', () {
      // /Photos/2024 is NOT known: the old isWithin scan still treated the
      // Trips subtree as part of /Photos. The index must match that scan
      // without assuming ancestor-closed input.
      final known = <String>{
        '/Photos',
        '/Photos/2024/Trips',
        '/Photos/2024/Trips/Alps',
        '/Photos/Archive',
      };
      final index = DirectorySelectionIndex.build(known);

      Set<String> oldScan(String root) => known
          .where((candidate) => candidate == root || p.isWithin(root, candidate))
          .toSet();

      expect(index.subtreeOf('/Photos'), oldScan('/Photos'));
      expect(
        index.subtreeOf('/Photos'),
        {
          '/Photos',
          '/Photos/2024/Trips',
          '/Photos/2024/Trips/Alps',
          '/Photos/Archive',
        },
      );
      // The intermediate gap is unknown, so it enumerates to nothing while
      // the known descendant below it still resolves to itself.
      expect(index.subtreeOf('/Photos/2024'), isEmpty);
      expect(
        index.subtreeOf('/Photos/2024/Trips'),
        {'/Photos/2024/Trips', '/Photos/2024/Trips/Alps'},
      );
    });
  });
}
