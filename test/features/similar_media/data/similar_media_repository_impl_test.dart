import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_scan_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_source.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/directory_repository.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/similar_media/data/repositories/similar_media_repository_impl.dart';
import 'package:media_fast_view/features/similar_media/data/services/native_similar_media_bridge.dart';
import 'package:media_fast_view/features/similar_media/data/services/similar_media_cache_store.dart';
import 'package:media_fast_view/features/similar_media/data/services/similar_media_file_metadata_reader.dart';
import 'package:media_fast_view/features/similar_media/data/services/similar_media_history_store.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_descriptor.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_issue.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_mode.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_query.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'resolves bookmarks, excludes source, and publishes each candidate',
    () async {
      final root = await Directory.systemTemp.createTemp('similar-repository-');
      addTearDown(() => root.delete(recursive: true));
      final source = _source('/tmp/similar-library/source.jpg');
      final candidate = _media(
        'candidate',
        '/tmp/similar-library/candidate.jpg',
      );
      final native = _FakeNativeBridge();
      final repository = _repository(root, native, <MediaEntity>[
        _media('source', source.path),
        candidate,
      ]);
      final updates = <SimilarMediaUpdateCapture>[];

      final result = await repository.search(
        SimilarMediaQuery(
          source: SimilarMediaSource(media: source),
          mode: SimilarMediaMode.visual,
        ),
        onUpdate: (update) => updates.add(
          SimilarMediaUpdateCapture(
            path: update.progress.currentMediaPath,
            processed: update.progress.processed,
            total: update.progress.total,
          ),
        ),
      );

      expect(result.issues, isEmpty);
      expect(result.matches, hasLength(1));
      expect(result.query.source.media.bookmarkData, 'library-bookmark');
      expect(result.matches.single.media.bookmarkData, 'library-bookmark');
      expect(native.describedPaths, <String>[source.path, candidate.path]);
      expect(updates.first.path, candidate.path);
      expect(updates.last.processed, 1);
      expect(updates.last.total, 1);
    },
  );

  test('suppresses a cached native failure until explicit retry', () async {
    final root = await Directory.systemTemp.createTemp(
      'similar-repository-failure-',
    );
    addTearDown(() => root.delete(recursive: true));
    final source = _source('/tmp/similar-library/source.jpg');
    final candidate = _media('candidate', '/tmp/similar-library/candidate.jpg');
    final native = _FakeNativeBridge()..failCandidate = true;
    final repository = _repository(root, native, <MediaEntity>[candidate]);
    final query = SimilarMediaQuery(
      source: SimilarMediaSource(media: source),
      mode: SimilarMediaMode.visual,
    );

    final first = await repository.search(query);
    expect(first.matches, isEmpty);
    expect(first.issues.single.mediaId, candidate.id);
    expect(first.issues.single.nativeErrorDomain, 'Vision');

    final suppressed = await repository.search(query);
    expect(suppressed.issues.single.wasPreviouslySuppressed, isTrue);
    expect(suppressed.issues.single.isNew, isFalse);
    expect(suppressed.issues.single.nativeErrorCode, 42);

    native.failCandidate = false;
    final recovered = await repository.search(query, retryFailed: true);
    expect(recovered.issues, isEmpty);
    expect(recovered.matches, hasLength(1));
  });

  test('reports a visual comparison failure as one operation issue', () async {
    final root = await Directory.systemTemp.createTemp(
      'similar-repository-compare-',
    );
    addTearDown(() => root.delete(recursive: true));
    final source = _source('/tmp/similar-library/source.jpg');
    final first = _media('candidate-1', '/tmp/similar-library/one.jpg');
    final second = _media('candidate-2', '/tmp/similar-library/two.jpg');
    final native = _FakeNativeBridge()..failComparison = true;
    final repository = _repository(root, native, <MediaEntity>[first, second]);

    final result = await repository.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.visual,
      ),
    );

    expect(result.issues, hasLength(1));
    expect(result.issues.single.isOperationIssue, isTrue);
    expect(result.issues.single.mediaId, isNull);
    expect(native.describedPaths, <String>[source.path, first.path]);
  });

  test(
    'uses current tempfile metadata and reuses unchanged cached analysis',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'similar-current-cache-',
      );
      final files = await _createMediaFiles(root);
      addTearDown(() => root.delete(recursive: true));
      final source = _source(files.source.path, size: 1);
      final candidate = _media('candidate', files.candidate.path, size: 1);
      final native = _FakeNativeBridge();
      final repository = _repository(root, native, <MediaEntity>[
        _media('source', source.path, size: 1),
        candidate,
      ], metadataReader: const LocalSimilarMediaFileMetadataReader());
      final query = SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.visual,
      );

      final first = await repository.search(query);
      expect(first.issues, isEmpty);
      expect(first.query.source.media.size, files.sourceStat.size);
      expect(first.matches.single.media.size, files.candidateStat.size);
      expect(native.describedPaths, <String>[source.path, candidate.path]);

      native.describedPaths.clear();
      final second = await repository.search(query);
      expect(second.issues, isEmpty);
      expect(second.matches.single.media.size, files.candidateStat.size);
      expect(native.describedPaths, isEmpty);
    },
  );

  test('replaced source and candidate do not reuse old fingerprints', () async {
    final root = await Directory.systemTemp.createTemp('similar-replaced-');
    final files = await _createMediaFiles(root);
    addTearDown(() => root.delete(recursive: true));
    final source = _source(files.source.path, size: 1);
    final candidate = _media('candidate', files.candidate.path, size: 1);
    final native = _FakeNativeBridge();
    final repository = _repository(root, native, <MediaEntity>[
      _media('source', source.path, size: 1),
      candidate,
    ], metadataReader: const LocalSimilarMediaFileMetadataReader());
    final query = SimilarMediaQuery(
      source: SimilarMediaSource(media: source),
      mode: SimilarMediaMode.visual,
    );

    await repository.search(query);
    native.describedPaths.clear();
    await files.source.writeAsString('source replaced with new bytes');
    await files.candidate.writeAsString('candidate replaced with new bytes');
    final replacementSourceStat = await files.source.stat();
    final replacementCandidateStat = await files.candidate.stat();

    final result = await repository.search(query);
    expect(result.issues, isEmpty);
    expect(result.query.source.media.size, replacementSourceStat.size);
    expect(result.matches.single.media.size, replacementCandidateStat.size);
    expect(
      native.describedPaths,
      containsAll(<String>[files.source.path, files.candidate.path]),
    );
  });

  test('replaced media bypasses a stale suppressed failure', () async {
    final root = await Directory.systemTemp.createTemp(
      'similar-failure-replaced-',
    );
    final files = await _createMediaFiles(root);
    addTearDown(() => root.delete(recursive: true));
    final source = _source(files.source.path);
    final candidate = _media('candidate', files.candidate.path);
    final native = _FakeNativeBridge()..failCandidate = true;
    final repository = _repository(root, native, <MediaEntity>[
      _media('source', source.path),
      candidate,
    ], metadataReader: const LocalSimilarMediaFileMetadataReader());
    final query = SimilarMediaQuery(
      source: SimilarMediaSource(media: source),
      mode: SimilarMediaMode.visual,
    );

    final first = await repository.search(query);
    expect(first.matches, isEmpty);
    await files.candidate.writeAsString('candidate replacement');
    native.failCandidate = false;

    final recovered = await repository.search(query);
    expect(recovered.issues, isEmpty);
    expect(recovered.matches, hasLength(1));
  });

  test('deleting a cached candidate produces an actionable issue', () async {
    final root = await Directory.systemTemp.createTemp('similar-deleted-');
    final files = await _createMediaFiles(root);
    addTearDown(() => root.delete(recursive: true));
    final source = _source(files.source.path);
    final candidate = _media('candidate', files.candidate.path);
    final native = _FakeNativeBridge();
    final repository = _repository(root, native, <MediaEntity>[
      _media('source', source.path),
      candidate,
    ], metadataReader: const LocalSimilarMediaFileMetadataReader());
    final query = SimilarMediaQuery(
      source: SimilarMediaSource(media: source),
      mode: SimilarMediaMode.visual,
    );
    await repository.search(query);
    await files.candidate.delete();
    native.describedPaths.clear();

    final result = await repository.search(query);
    expect(result.matches, isEmpty);
    expect(result.issues, hasLength(1));
    expect(result.issues.single.kind, SimilarMediaIssueKind.sourceUnavailable);
    expect(result.issues.single.mediaId, candidate.id);
    expect(result.issues.single.message, contains('no longer available'));
    expect(native.describedPaths, isEmpty);
  });

  test('cancellation after metadata read does not start native work', () async {
    final root = await Directory.systemTemp.createTemp('similar-cancel-meta-');
    final files = await _createMediaFiles(root);
    addTearDown(() => root.delete(recursive: true));
    final metadataReader = _DelayedMetadataReader(
      size: (await files.source.stat()).size,
      lastModified: (await files.source.stat()).modified,
    );
    final native = _FakeNativeBridge();
    final repository = _repository(root, native, <MediaEntity>[
      _media('source', files.source.path),
    ], metadataReader: metadataReader);
    final cancellation = DuplicateScanCancellation();
    final search = repository.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: _source(files.source.path)),
        mode: SimilarMediaMode.visual,
      ),
      cancellation: cancellation,
    );
    await metadataReader.started.future;
    cancellation.cancel();
    metadataReader.release();

    final result = await search;
    expect(result.progress.isCancelled, isTrue);
    expect(native.describedPaths, isEmpty);
    expect(metadataReader.activeLeases, 0);
  });

  test(
    'security-scoped metadata access is balanced on success and missing files',
    () async {
      if (!Platform.isMacOS) {
        return;
      }
      final root = await Directory.systemTemp.createTemp('similar-bookmark-');
      final files = await _createMediaFiles(root);
      addTearDown(() => root.delete(recursive: true));
      var starts = 0;
      var stops = 0;
      const channel = MethodChannel('com.joaquinmx.media_fast_view/bookmarks');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'startAccessingBookmark') {
              starts++;
              return files.source.path;
            }
            if (call.method == 'stopAccessingBookmark') {
              stops++;
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      const reader = LocalSimilarMediaFileMetadataReader();

      expect(
        await reader.read(path: files.source.path, bookmarkData: 'bookmark'),
        isNotNull,
      );
      expect(
        await reader.read(
          path: '${root.path}/deleted.jpg',
          bookmarkData: 'bookmark',
        ),
        isNull,
      );
      expect(await reader.read(path: root.path), isNull);
      expect(starts, 2);
      expect(stops, 2);
    },
  );
}

SimilarMediaRepositoryImpl _repository(
  Directory root,
  _FakeNativeBridge native,
  List<MediaEntity> media, {
  SimilarMediaFileMetadataReader? metadataReader,
}) {
  return SimilarMediaRepositoryImpl(
    profileId: 'profile-a',
    mediaRepository: _FakeMediaRepository(media),
    directoryRepository: _FakeDirectoryRepository(<DirectoryEntity>[
      DirectoryEntity(
        id: 'library',
        path: '/tmp/similar-library',
        name: 'Library',
        thumbnailPath: null,
        tagIds: const <String>[],
        lastModified: DateTime(2026),
        bookmarkData: 'library-bookmark',
      ),
    ]),
    nativeBridge: native,
    cacheStore: SimilarMediaCacheStore(rootDirectory: root),
    historyStore: SimilarMediaHistoryStore(rootDirectory: root),
    metadataReader: metadataReader ?? _FakeMetadataReader(media),
  );
}

ImageLookupSource _source(String path, {int size = 10}) => ImageLookupSource(
  path: path,
  name: path.split('/').last,
  size: size,
  lastModified: DateTime(2026),
  mediaType: MediaType.image,
);

MediaEntity _media(String id, String path, {int size = 10}) => MediaEntity(
  id: id,
  path: path,
  name: path.split('/').last,
  type: MediaType.image,
  size: size,
  lastModified: DateTime(2026),
  tagIds: const <String>[],
  directoryId: 'library',
);

class SimilarMediaUpdateCapture {
  const SimilarMediaUpdateCapture({
    required this.path,
    required this.processed,
    required this.total,
  });

  final String? path;
  final int processed;
  final int total;
}

Future<_MediaFiles> _createMediaFiles(Directory root) async {
  final source = File('${root.path}/source.jpg');
  final candidate = File('${root.path}/candidate.jpg');
  await source.writeAsString('source bytes');
  await candidate.writeAsString('candidate bytes');
  return _MediaFiles(
    source: source,
    candidate: candidate,
    sourceStat: await source.stat(),
    candidateStat: await candidate.stat(),
  );
}

class _MediaFiles {
  const _MediaFiles({
    required this.source,
    required this.candidate,
    required this.sourceStat,
    required this.candidateStat,
  });

  final File source;
  final File candidate;
  final FileStat sourceStat;
  final FileStat candidateStat;
}

class _FakeMetadataReader implements SimilarMediaFileMetadataReader {
  _FakeMetadataReader(this.media);

  final List<MediaEntity> media;

  @override
  Future<SimilarMediaFileMetadata?> read({
    required String path,
    String? bookmarkData,
  }) async {
    final match = media.where((item) => item.path == path).firstOrNull;
    if (match != null) {
      return SimilarMediaFileMetadata(
        size: match.size,
        lastModified: match.lastModified,
      );
    }
    if (path.endsWith('source.jpg')) {
      return SimilarMediaFileMetadata(size: 10, lastModified: DateTime(2026));
    }
    return null;
  }
}

class _DelayedMetadataReader implements SimilarMediaFileMetadataReader {
  _DelayedMetadataReader({required this.size, required this.lastModified});

  final int size;
  final DateTime lastModified;
  final Completer<void> started = Completer<void>();
  final Completer<void> _release = Completer<void>();
  int activeLeases = 0;

  void release() => _release.complete();

  @override
  Future<SimilarMediaFileMetadata?> read({
    required String path,
    String? bookmarkData,
  }) async {
    activeLeases++;
    if (!started.isCompleted) {
      started.complete();
    }
    try {
      await _release.future;
      return SimilarMediaFileMetadata(size: size, lastModified: lastModified);
    } finally {
      activeLeases--;
    }
  }
}

class _FakeMediaRepository implements MediaRepository {
  _FakeMediaRepository(this.media);

  final List<MediaEntity> media;

  @override
  Future<List<MediaEntity>> getAllMedia() async => media;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _FakeDirectoryRepository implements DirectoryRepository {
  _FakeDirectoryRepository(this.directories);

  final List<DirectoryEntity> directories;

  @override
  Future<List<DirectoryEntity>> getDirectories() async => directories;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _FakeNativeBridge implements SimilarMediaNativeBridge {
  final List<String> describedPaths = <String>[];
  bool failCandidate = false;
  bool failComparison = false;

  @override
  Future<SimilarMediaDescriptor> describeMedia({
    required String requestId,
    required String path,
    required MediaType mediaType,
    String? bookmarkData,
    int? timestampMs,
  }) async {
    describedPaths.add(path);
    if (failCandidate && path.endsWith('candidate.jpg')) {
      throw const SimilarMediaNativeException(
        code: 'SIMILAR_MEDIA_FAILED',
        message: 'Vision failed',
        details: <String, Object>{
          'stage': 'describe',
          'nativeErrorDomain': 'Vision',
          'nativeErrorCode': 42,
          'underlyingError': 'decode failed',
        },
      );
    }
    return SimilarMediaDescriptor(
      recipe: similarMediaNativeRecipe,
      visualDescriptors: <Uint8List>[
        Uint8List.fromList(<int>[1, 2, 3]),
      ],
      subjects: const <String, double>{},
      frameTimestampsMs: <int?>[timestampMs],
      frameSubjects: const <Map<String, double>>[<String, double>{}],
      timestampMs: timestampMs,
    );
  }

  @override
  Future<SimilarMediaDescriptorComparison> compareVisualDescriptors({
    required String requestId,
    required List<Uint8List> sourceDescriptors,
    required List<Uint8List> candidateDescriptors,
  }) async {
    if (failComparison) {
      throw const SimilarMediaNativeException(
        code: 'SIMILAR_MEDIA_FAILED',
        message: 'Comparison failed',
        details: <String, Object>{
          'stage': 'compare',
          'nativeErrorDomain': 'Vision',
          'nativeErrorCode': 17,
        },
      );
    }
    return const SimilarMediaDescriptorComparison(
      bestDistance: 0.25,
      sourceIndex: 0,
      candidateIndex: 0,
    );
  }

  @override
  Future<void> cancel(String requestId) async {}
}
