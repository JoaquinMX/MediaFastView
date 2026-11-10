import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../../media_library/domain/entities/directory_entity.dart';
import '../../domain/entities/tag_entity.dart';
import 'tags_view_model.dart';

/// Picks the top-level library roots out of every known directory.
///
/// Nested directories collapse into the shortest root above them, compared by
/// normalized ancestor membership rather than pairwise `isWithin` scans, so
/// this costs O(D * depth) instead of O(D^2). Duplicate paths keep the first
/// directory in shortest-then-input order. The survivors are returned in
/// display (name) order, matching the previous behavior the sections rely on.
List<DirectoryEntity> extractTopLevelDirectories(
  List<DirectoryEntity> directories,
) {
  if (directories.isEmpty) {
    return const [];
  }
  final normalized = List<DirectoryEntity>.generate(
    directories.length,
    (index) => directories[index].copyWith(
      path: p.normalize(directories[index].path),
    ),
    growable: false,
  );
  final byShortestFirst = List<int>.generate(normalized.length, (index) => index)
    ..sort((a, b) {
      final byLength =
          normalized[a].path.length.compareTo(normalized[b].path.length);
      if (byLength != 0) {
        return byLength;
      }
      return a.compareTo(b);
    });

  final topByPath = <String, DirectoryEntity>{};
  for (final index in byShortestFirst) {
    final directory = normalized[index];
    if (topByPath.containsKey(directory.path)) {
      // Duplicate root: the shortest-then-first directory wins.
      continue;
    }
    if (_hasTopAncestor(directory.path, topByPath)) {
      continue;
    }
    topByPath[directory.path] = directory;
  }

  final tops = topByPath.values.toList(growable: false)
    ..sort((a, b) => a.name.compareTo(b.name));
  return tops;
}

/// Whether any ancestor of [path] (excluding [path] itself) is already a top.
bool _hasTopAncestor(String path, Map<String, DirectoryEntity> topByPath) {
  var current = path;
  while (true) {
    final parent = p.dirname(current);
    if (parent == current) {
      return false;
    }
    if (topByPath.containsKey(parent)) {
      return true;
    }
    current = parent;
  }
}

/// Groups media ids by tag and library root in a single source-order pass.
///
/// The view model feeds every cached media item once, in source order, and
/// each bucket therefore arrives already ordered — no per-bucket re-sorts.
/// Assembly walks T tags x R roots in display order and appends each root's
/// bucket (O(1) map lookup per pair), so grouping costs O(M + A + T*R + G)
/// for M media, A tag assignments, T tags, R roots, and G nonempty groups
/// (the per-group section/directory wrappers). Excluded from that bound are
/// the inner media-id lists themselves, the caller's per-media root
/// resolution, the tag display-name sort feeding [buildSections], the O(D log
/// D) length-then-index and display-name sorts over D directories in
/// [extractTopLevelDirectories], and the O(K*depth) selection-index build
/// over K known paths.
class TagSectionGrouping {
  /// Roots must already be in display order; their buckets assemble in it.
  TagSectionGrouping({required List<DirectoryEntity> rootsInDisplayOrder})
    : _rootsInDisplayOrder = rootsInDisplayOrder,
      _rootIds = <String>{
        for (final root in rootsInDisplayOrder) root.id,
      };

  final List<DirectoryEntity> _rootsInDisplayOrder;
  final Set<String> _rootIds;

  final Set<String> _seenMediaIds = <String>{};
  final Map<String, Map<String, List<String>>> _mediaIdsByTagAndRoot = {};
  final Map<String, List<String>> _standaloneMediaIdsByTag = {};
  final Map<String, List<String>> _untaggedMediaIdsByRoot = {};
  final List<String> _untaggedStandalone = <String>[];

  /// Records one media item; [rootId] is null when it sits outside every root.
  ///
  /// Duplicate media ids and duplicate tag assignments on one row are kept
  /// only once, matching the set-based behavior this replaces.
  void add(String mediaId, List<String> tagIds, String? rootId) {
    if (!_seenMediaIds.add(mediaId)) {
      return;
    }
    if (tagIds.isEmpty) {
      _addUntagged(mediaId, rootId);
      return;
    }
    if (tagIds.length == 1) {
      _addAssignment(tagIds.single, mediaId, rootId);
      return;
    }
    final seen = <String>{};
    for (final tagId in tagIds) {
      if (seen.add(tagId)) {
        _addAssignment(tagId, mediaId, rootId);
      }
    }
  }

  void _addUntagged(String mediaId, String? rootId) {
    if (rootId != null && _rootIds.contains(rootId)) {
      (_untaggedMediaIdsByRoot[rootId] ??= <String>[]).add(mediaId);
    } else {
      _untaggedStandalone.add(mediaId);
    }
  }

  void _addAssignment(String tagId, String mediaId, String? rootId) {
    if (rootId != null && _rootIds.contains(rootId)) {
      final byRoot =
          _mediaIdsByTagAndRoot[tagId] ??= <String, List<String>>{};
      (byRoot[rootId] ??= <String>[]).add(mediaId);
    } else {
      (_standaloneMediaIdsByTag[tagId] ??= <String>[]).add(mediaId);
    }
  }

  /// The untagged bucket, or null when every media item carries a tag.
  ///
  /// Root buckets assemble in root display order; buckets stay in the source
  /// order they were fed in. Media outside every root lands standalone.
  TagSection? buildUntaggedSection() {
    var itemCount = _untaggedStandalone.length;
    for (final ids in _untaggedMediaIdsByRoot.values) {
      itemCount += ids.length;
    }
    if (itemCount == 0) {
      return null;
    }
    final directories = <TagDirectoryContent>[];
    for (final root in _rootsInDisplayOrder) {
      final ids = _untaggedMediaIdsByRoot[root.id];
      if (ids == null || ids.isEmpty) {
        continue;
      }
      directories.add(
        TagDirectoryContent(
          directory: root,
          mediaIds: List<String>.unmodifiable(ids),
        ),
      );
    }
    return TagSection(
      id: 'untagged',
      name: 'Untagged',
      isFavorites: false,
      directories: directories,
      mediaIds: List<String>.unmodifiable(_untaggedStandalone),
      itemCount: itemCount,
    );
  }

  /// One section per tag in [tagsInDisplayOrder], including empty tags.
  List<TagSection> buildSections(List<TagEntity> tagsInDisplayOrder) {
    return <TagSection>[
      for (final tag in tagsInDisplayOrder) _buildSectionForTag(tag),
    ];
  }

  TagSection _buildSectionForTag(TagEntity tag) {
    final byRoot = _mediaIdsByTagAndRoot[tag.id];
    final standalone = _standaloneMediaIdsByTag[tag.id];
    final directories = <TagDirectoryContent>[];
    var itemCount = standalone?.length ?? 0;
    if (byRoot != null) {
      for (final root in _rootsInDisplayOrder) {
        final ids = byRoot[root.id];
        if (ids == null || ids.isEmpty) {
          continue;
        }
        itemCount += ids.length;
        directories.add(
          TagDirectoryContent(
            directory: root,
            mediaIds: List<String>.unmodifiable(ids),
          ),
        );
      }
    }
    return TagSection(
      id: tag.id,
      name: tag.name,
      isFavorites: false,
      directories: directories,
      mediaIds: standalone == null
          ? const <String>[]
          : List<String>.unmodifiable(standalone),
      itemCount: itemCount,
      color: Color(tag.color),
    );
  }
}

/// Caches the section-id order for one generation of sections.
///
/// The view model refreshes it whenever it builds a new sections list and
/// hands the snapshot to [TagsLoaded], which reuses it instead of scanning
/// its sections on every ordered-tag read. Keyed on list identity, so a new
/// generation invalidates it while selection-only updates (which keep the
/// same list via `copyWith`) keep reusing it. Bounded to a single generation.
class TagOrderCache {
  List<TagSection>? _sections;
  List<String>? _order;

  /// The section ids of [sections] in order, cached by list identity.
  List<String> orderFor(List<TagSection> sections) {
    if (!identical(sections, _sections) || _order == null) {
      _sections = sections;
      _order = List<String>.unmodifiable(
        <String>[for (final section in sections) section.id],
      );
    }
    return _order!;
  }

  /// Drops the snapshot, for states that carry no sections.
  void invalidate() {
    _sections = null;
    _order = null;
  }
}
