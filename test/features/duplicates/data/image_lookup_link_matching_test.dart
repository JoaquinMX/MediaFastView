import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/models/media_lookup_mode.dart';
import 'package:media_fast_view/core/models/video_frame_lookup_precision.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/dismissed_group_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/perceptual_hash_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/video_frame_hash_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/video_maximum_frame_index_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/repositories/duplicate_repository_impl.dart';
import 'package:media_fast_view/features/duplicates/data/services/native_compact_descriptor_generator.dart';
import 'package:media_fast_view/features/duplicates/data/services/native_vision_frame_matcher.dart';
import 'package:media_fast_view/features/duplicates/data/services/perceptual_hasher.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_scan_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_sensitivity.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_batch.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_source.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/maximum_video_frame_descriptor.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/perceptual_hash.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_frame_hash.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_frame_presentation_time.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_maximum_frame_index_chunk.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_maximum_frame_index_status.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';

/// These tests exercise the repository's Dart dispatch boundary. A linked
/// source is the same staged local file plus URL/asset metadata; matching must
/// continue to use [ImageLookupSource.path] and produce the same result.

class _FakeMediaRepository implements MediaRepository {
  _FakeMediaRepository(this.media);

  final List<MediaEntity> media;

  @override
  Future<List<MediaEntity>> getAllMedia() async => media;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _FakeHashDataSource implements PerceptualHashDataSource {
  _FakeHashDataSource(this.hashes);

  final Map<String, PerceptualHash> hashes;

  @override
  Future<Map<String, PerceptualHash>> getByMediaIds(
    Iterable<String> mediaIds,
  ) async {
    return <String, PerceptualHash>{
      for (final mediaId in mediaIds)
        if (hashes[mediaId] case final hash?) mediaId: hash,
    };
  }

  @override
  Future<void> putAll(List<PerceptualHash> hashes) async {}
}

class _FakeDismissedDataSource implements DismissedGroupDataSource {
  @override
  Future<Set<String>> getSignatures() async => <String>{};

  @override
  Future<void> add(String signature) async {}
}

class _RecordingHasher extends PerceptualHasher {
  _RecordingHasher(this.results);

  final Map<String, ImageHashResult?> results;
  final List<String> paths = <String>[];

  @override
  Future<ImageHashResult?> hashFile(String path) async {
    paths.add(path);
    return results[path];
  }
}

class _FakeVideoFrameHashDataSource implements VideoFrameHashDataSource {
  _FakeVideoFrameHashDataSource(this.framesByMediaId);

  final Map<String, List<VideoFrameHash>> framesByMediaId;

  @override
  Future<Map<String, List<VideoFrameHash>>> getByMediaIds(
    Iterable<String> mediaIds,
  ) async {
    return <String, List<VideoFrameHash>>{
      for (final mediaId in mediaIds)
        if (framesByMediaId[mediaId] case final frames?) mediaId: frames,
    };
  }

  @override
  Future<void> replaceAll(
    Map<String, List<VideoFrameHash>> hashesByMediaId,
  ) async {}
}

class _FakeMaximumIndexDataSource implements VideoMaximumFrameIndexDataSource {
  _FakeMaximumIndexDataSource(this.statuses, this.chunksByMediaId);

  final Map<String, VideoMaximumFrameIndexStatus> statuses;
  final Map<String, List<VideoMaximumFrameIndexChunk>> chunksByMediaId;

  @override
  Future<Map<String, VideoMaximumFrameIndexStatus>> getStatuses(
    Iterable<String> mediaIds,
  ) async {
    return <String, VideoMaximumFrameIndexStatus>{
      for (final mediaId in mediaIds)
        if (statuses[mediaId] case final status?) mediaId: status,
    };
  }

  @override
  Stream<VideoMaximumFrameIndexChunk> streamChunks(String mediaId) async* {
    for (final chunk
        in chunksByMediaId[mediaId] ?? const <VideoMaximumFrameIndexChunk>[]) {
      yield chunk;
    }
  }

  @override
  Future<void> begin(VideoMaximumFrameIndexStatus status) async {}

  @override
  Future<void> putChunk(VideoMaximumFrameIndexChunk chunk) async {}

  @override
  Future<void> complete(VideoMaximumFrameIndexStatus status) async {}

  @override
  Future<void> delete(String mediaId) async {}

  @override
  Future<void> clear() async {}

  @override
  Future<int> getCacheSize() async => 0;
}

class _RecordingCompactDescriptorGenerator
    implements CompactImageDescriptorGenerator {
  _RecordingCompactDescriptorGenerator({required this.descriptor});

  final NativeCompactImageDescriptor descriptor;
  final List<String> paths = <String>[];

  @override
  Future<NativeCompactImageDescriptor?> generate({
    required String path,
    String? bookmarkData,
  }) async {
    paths.add(path);
    return descriptor;
  }
}

class _DeterministicVisionMatcher implements VisionFrameMatcher {
  _DeterministicVisionMatcher(this.distanceByMediaId);

  final Map<String, double> distanceByMediaId;
  final List<String> queryPaths = <String>[];

  @override
  Future<List<VisionFrameMatch>> match({
    required String queryPath,
    String? queryBookmarkData,
    required List<VisionFrameCandidateRequest> candidates,
    DuplicateScanCancellation? cancellation,
  }) async {
    queryPaths.add(queryPath);
    // Return in reverse order so equal Vision scores must use the repository's
    // deterministic presentation-time tie-breaker rather than call order.
    return <VisionFrameMatch>[
      for (final candidate in candidates.reversed)
        VisionFrameMatch(
          mediaId: candidate.mediaId,
          distance: distanceByMediaId[candidate.mediaId] ?? 0,
          timestamp: candidate.timestamp,
          positionPercent: 50,
          presentationTime: candidate.presentationTime,
        ),
    ];
  }
}

MediaEntity _media(
  String id, {
  MediaType type = MediaType.image,
  int size = 1000,
  String? path,
}) {
  final extension = type == MediaType.video ? 'mp4' : 'jpg';
  return MediaEntity(
    id: id,
    path: path ?? '/library/$id.$extension',
    name: '$id.$extension',
    type: type,
    size: size,
    lastModified: DateTime(2024),
    tagIds: const <String>[],
    directoryId: 'directory',
  );
}

PerceptualHash _perceptualHash(MediaEntity media, int hash) {
  return PerceptualHash(
    mediaId: media.id,
    hash: hash,
    width: 1920,
    height: 1080,
    fingerprint: visualPerceptualFingerprint(
      mediaType: media.type,
      size: media.size,
      lastModified: media.lastModified,
    ),
  );
}

List<VideoFrameHash> _videoFrames(MediaEntity video, List<int> hashes) {
  return <VideoFrameHash>[
    for (var index = 0; index < videoFrameSamplePercents.length; index++)
      VideoFrameHash(
        mediaId: video.id,
        positionPercent: videoFrameSamplePercents[index],
        timestamp: Duration(seconds: index + 1),
        hash: hashes[index],
        width: 1920,
        height: 1080,
        fingerprint: videoFrameLookupFingerprint(
          size: video.size,
          lastModified: video.lastModified,
        ),
      ),
  ];
}

ImageLookupSource _source(String name, {bool linked = false}) {
  return ImageLookupSource(
    path: '/queries/$name.jpg',
    name: '$name.jpg',
    size: 200,
    lastModified: DateTime(2024),
    originalUrl: linked ? 'https://example.test/$name' : null,
    cachedAssetId: linked ? 'asset-$name' : null,
  );
}

String _matchSignature(ImageLookupBatch batch) {
  return batch.results
      .expand(
        (result) => result.matches.map((match) {
          final frame = match.matchedVideoFrame;
          final presentationTime = frame?.presentationTime;
          return <Object?>[
            result.source.path,
            match.candidate.media.id,
            match.candidate.hash,
            match.distance,
            match.visionDistance,
            frame?.positionPercent,
            frame?.timestamp.inMicroseconds,
            presentationTime?.value,
            presentationTime?.timescale,
          ].join(':');
        }),
      )
      .join('|');
}

void _expectLinkedSourceMetadata(ImageLookupBatch batch, List<String> names) {
  expect(
    batch.results.map((result) => result.source.originalUrl),
    names.map((name) => 'https://example.test/$name'),
  );
  expect(
    batch.results.map((result) => result.source.cachedAssetId),
    names.map((name) => 'asset-$name'),
  );
}

VideoMaximumFrameIndexStatus _completeMaximumStatus(MediaEntity video) {
  return VideoMaximumFrameIndexStatus(
    mediaId: video.id,
    fingerprint: maximumVideoFrameLookupFingerprint(
      size: video.size,
      lastModified: video.lastModified,
    ),
    sourceSize: video.size,
    sourceLastModified: video.lastModified,
    descriptorVersion: maximumVideoFrameDescriptorVersion,
    visionRevision: maximumVideoFrameVisionRevision,
    frameCount: 2,
    chunkCount: 1,
    state: MaximumVideoFrameIndexState.complete,
    computedAt: DateTime(2024),
  );
}

MaximumVideoFrameDescriptor _maximumDescriptor(
  MediaEntity video,
  int frameIndex,
  int hash, {
  required Duration timestamp,
  required VideoFramePresentationTime presentationTime,
}) {
  return MaximumVideoFrameDescriptor(
    mediaId: video.id,
    frameIndex: frameIndex,
    timestamp: timestamp,
    fullFrameHash: hash,
    centerCropHash: hash,
    width: 1920,
    height: 1080,
    presentationTime: presentationTime,
  );
}

DuplicateRepositoryImpl _repository({
  required List<MediaEntity> media,
  required PerceptualHasher hasher,
  PerceptualHashDataSource? hashDataSource,
  VideoFrameHashDataSource? videoFrameHashDataSource,
  VideoMaximumFrameIndexDataSource? videoMaximumFrameIndexDataSource,
  CompactImageDescriptorGenerator? compactDescriptorGenerator,
  VisionFrameMatcher? visionFrameMatcher,
}) {
  return DuplicateRepositoryImpl(
    mediaRepository: _FakeMediaRepository(media),
    hashDataSource:
        hashDataSource ?? _FakeHashDataSource(<String, PerceptualHash>{}),
    dismissedDataSource: _FakeDismissedDataSource(),
    videoFrameHashDataSource: videoFrameHashDataSource,
    videoMaximumFrameIndexDataSource: videoMaximumFrameIndexDataSource,
    compactDescriptorGenerator: compactDescriptorGenerator,
    visionFrameMatcher: visionFrameMatcher,
    hasher: hasher,
  );
}

void main() {
  test(
    'mediaMatches keeps deterministic multi-query matches for linked sources',
    () async {
      final first = _media('first');
      final second = _media('second');
      final third = _media('third');
      final hashDataSource = _FakeHashDataSource(<String, PerceptualHash>{
        first.id: _perceptualHash(first, 0),
        second.id: _perceptualHash(second, 3),
        third.id: _perceptualHash(third, 3),
      });
      final queryHashes = <String, ImageHashResult?>{
        '/queries/one.jpg': const ImageHashResult(
          hash: 0,
          width: 800,
          height: 600,
        ),
        '/queries/two.jpg': const ImageHashResult(
          hash: 3,
          width: 800,
          height: 600,
        ),
      };
      final localHasher = _RecordingHasher(queryHashes);
      final linkedHasher = _RecordingHasher(queryHashes);
      final localSources = <ImageLookupSource>[_source('one'), _source('two')];
      final linkedSources = <ImageLookupSource>[
        _source('one', linked: true),
        _source('two', linked: true),
      ];

      final local =
          await _repository(
            media: <MediaEntity>[first, second, third],
            hasher: localHasher,
            hashDataSource: hashDataSource,
          ).findImageMatches(
            sources: localSources,
            sensitivity: DuplicateSensitivity.strict,
          );
      final linked =
          await _repository(
            media: <MediaEntity>[first, second, third],
            hasher: linkedHasher,
            hashDataSource: hashDataSource,
          ).findImageMatches(
            sources: linkedSources,
            sensitivity: DuplicateSensitivity.strict,
          );

      expect(_matchSignature(linked), _matchSignature(local));
      expect(
        local.results.map(
          (result) => result.matches
              .map((match) => '${match.candidate.media.id}:${match.distance}')
              .join(','),
        ),
        <String>['first:0,second:2,third:2', 'second:0,third:0,first:2'],
      );
      expect(localHasher.paths, <String>[
        '/queries/one.jpg',
        '/queries/two.jpg',
      ]);
      expect(linkedHasher.paths, localHasher.paths);
      _expectLinkedSourceMetadata(linked, <String>['one', 'two']);
    },
  );

  test(
    'videoFromFrame standard keeps candidate IDs distances and timestamps for linked source',
    () async {
      final closest = _media('closest-video', type: MediaType.video);
      final next = _media('next-video', type: MediaType.video);
      final frames = _FakeVideoFrameHashDataSource(
        <String, List<VideoFrameHash>>{
          closest.id: _videoFrames(closest, <int>[0, 0x3, 0x3, 0x3, 0x3]),
          next.id: _videoFrames(next, <int>[0x3, 0x3, 0x3, 0x3, 0x3]),
        },
      );
      final queryHashes = <String, ImageHashResult?>{
        '/queries/frame.jpg': const ImageHashResult(
          hash: 0,
          width: 800,
          height: 600,
        ),
      };
      final localHasher = _RecordingHasher(queryHashes);
      final linkedHasher = _RecordingHasher(queryHashes);
      final local =
          await _repository(
            media: <MediaEntity>[closest, next],
            hasher: localHasher,
            videoFrameHashDataSource: frames,
          ).findImageMatches(
            sources: <ImageLookupSource>[_source('frame')],
            sensitivity: DuplicateSensitivity.strict,
            lookupMode: MediaLookupMode.videoFromFrame,
          );
      final linked =
          await _repository(
            media: <MediaEntity>[closest, next],
            hasher: linkedHasher,
            videoFrameHashDataSource: frames,
          ).findImageMatches(
            sources: <ImageLookupSource>[_source('frame', linked: true)],
            sensitivity: DuplicateSensitivity.strict,
            lookupMode: MediaLookupMode.videoFromFrame,
          );

      expect(_matchSignature(local), _matchSignature(linked));
      expect(
        _matchSignature(local),
        '/queries/frame.jpg:closest-video:0:0:null:10:1000000:null:null|'
        '/queries/frame.jpg:next-video:3:2:null:10:1000000:null:null',
      );
      expect(localHasher.paths, <String>['/queries/frame.jpg']);
      expect(linkedHasher.paths, localHasher.paths);
      _expectLinkedSourceMetadata(linked, <String>['frame']);
    },
  );

  test(
    'videoFromFrame maximum keeps Vision distances and timestamp tie-breaks for linked source',
    () async {
      final firstVideo = _media('first-video', type: MediaType.video);
      final secondVideo = _media('second-video', type: MediaType.video);
      final firstStatus = _completeMaximumStatus(firstVideo);
      final secondStatus = _completeMaximumStatus(secondVideo);
      final firstFrames = <MaximumVideoFrameDescriptor>[
        _maximumDescriptor(
          firstVideo,
          0,
          0,
          timestamp: const Duration(seconds: 10),
          presentationTime: const VideoFramePresentationTime(
            value: 300000,
            timescale: 30000,
          ),
        ),
        _maximumDescriptor(
          firstVideo,
          1,
          0,
          timestamp: const Duration(seconds: 1),
          presentationTime: const VideoFramePresentationTime(
            value: 30000,
            timescale: 30000,
          ),
        ),
      ];
      final secondFrames = <MaximumVideoFrameDescriptor>[
        _maximumDescriptor(
          secondVideo,
          0,
          3,
          timestamp: const Duration(seconds: 4),
          presentationTime: const VideoFramePresentationTime(
            value: 120000,
            timescale: 30000,
          ),
        ),
        _maximumDescriptor(
          secondVideo,
          1,
          3,
          timestamp: const Duration(seconds: 5),
          presentationTime: const VideoFramePresentationTime(
            value: 150000,
            timescale: 30000,
          ),
        ),
      ];
      final dataSource = _FakeMaximumIndexDataSource(
        <String, VideoMaximumFrameIndexStatus>{
          firstVideo.id: firstStatus,
          secondVideo.id: secondStatus,
        },
        <String, List<VideoMaximumFrameIndexChunk>>{
          firstVideo.id: <VideoMaximumFrameIndexChunk>[
            VideoMaximumFrameIndexChunk(
              mediaId: firstVideo.id,
              chunkIndex: 0,
              fingerprint: firstStatus.fingerprint,
              descriptors: firstFrames,
              computedAt: DateTime(2024),
            ),
          ],
          secondVideo.id: <VideoMaximumFrameIndexChunk>[
            VideoMaximumFrameIndexChunk(
              mediaId: secondVideo.id,
              chunkIndex: 0,
              fingerprint: secondStatus.fingerprint,
              descriptors: secondFrames,
              computedAt: DateTime(2024),
            ),
          ],
        },
      );
      final queryHashes = <String, ImageHashResult?>{
        '/queries/maximum.jpg': const ImageHashResult(
          hash: 0,
          width: 800,
          height: 600,
        ),
      };
      final localHasher = _RecordingHasher(queryHashes);
      final linkedHasher = _RecordingHasher(queryHashes);
      final localDescriptorGenerator = _RecordingCompactDescriptorGenerator(
        descriptor: const NativeCompactImageDescriptor(
          fullFrameHash: 0,
          centerCropHash: 0,
          width: 800,
          height: 600,
        ),
      );
      final linkedDescriptorGenerator = _RecordingCompactDescriptorGenerator(
        descriptor: const NativeCompactImageDescriptor(
          fullFrameHash: 0,
          centerCropHash: 0,
          width: 800,
          height: 600,
        ),
      );
      final localVision = _DeterministicVisionMatcher(<String, double>{
        firstVideo.id: 5,
        secondVideo.id: 5,
      });
      final linkedVision = _DeterministicVisionMatcher(<String, double>{
        firstVideo.id: 5,
        secondVideo.id: 5,
      });
      final local =
          await _repository(
            media: <MediaEntity>[firstVideo, secondVideo],
            hasher: localHasher,
            videoMaximumFrameIndexDataSource: dataSource,
            compactDescriptorGenerator: localDescriptorGenerator,
            visionFrameMatcher: localVision,
          ).findImageMatches(
            sources: <ImageLookupSource>[_source('maximum')],
            sensitivity: DuplicateSensitivity.strict,
            lookupMode: MediaLookupMode.videoFromFrame,
            lookupPrecision: VideoFrameLookupPrecision.maximum,
          );
      final linked =
          await _repository(
            media: <MediaEntity>[firstVideo, secondVideo],
            hasher: linkedHasher,
            videoMaximumFrameIndexDataSource: dataSource,
            compactDescriptorGenerator: linkedDescriptorGenerator,
            visionFrameMatcher: linkedVision,
          ).findImageMatches(
            sources: <ImageLookupSource>[_source('maximum', linked: true)],
            sensitivity: DuplicateSensitivity.strict,
            lookupMode: MediaLookupMode.videoFromFrame,
            lookupPrecision: VideoFrameLookupPrecision.maximum,
          );

      expect(_matchSignature(local), _matchSignature(linked));
      expect(
        _matchSignature(local),
        '/queries/maximum.jpg:first-video:0:0:5.0:50:1000000:30000:30000|'
        '/queries/maximum.jpg:second-video:3:2:5.0:50:4000000:120000:30000',
      );
      expect(localHasher.paths, <String>['/queries/maximum.jpg']);
      expect(linkedHasher.paths, localHasher.paths);
      expect(localDescriptorGenerator.paths, <String>['/queries/maximum.jpg']);
      expect(linkedDescriptorGenerator.paths, localDescriptorGenerator.paths);
      expect(localVision.queryPaths, <String>[
        '/queries/maximum.jpg',
        '/queries/maximum.jpg',
      ]);
      expect(linkedVision.queryPaths, localVision.queryPaths);
      _expectLinkedSourceMetadata(linked, <String>['maximum']);
    },
  );
}
