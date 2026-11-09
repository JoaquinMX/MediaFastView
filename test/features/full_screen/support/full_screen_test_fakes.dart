import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'package:media_fast_view/features/full_screen/domain/paged_media_viewer_source.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/tag_entity.dart';

MediaEntity testMedia({
  required String id,
  String? path,
  String? name,
  MediaType type = MediaType.image,
  List<String> tagIds = const <String>[],
  String directoryId = 'dir-1',
  String? bookmarkData,
}) {
  final resolvedPath = path ?? '/root/$id.jpg';
  return MediaEntity(
    id: id,
    path: resolvedPath,
    name: name ?? '$id.jpg',
    type: type,
    size: 10,
    lastModified: DateTime.utc(2026),
    tagIds: List<String>.unmodifiable(tagIds),
    directoryId: directoryId,
    bookmarkData: bookmarkData,
  );
}

TagEntity testTag(String id, [String? name]) {
  return TagEntity(
    id: id,
    name: name ?? id,
    color: 0xFF0000FF,
    createdAt: DateTime.utc(2023),
  );
}

List<MediaEntity> testMediaList(
  int count, {
  String idPrefix = 'media',
  MediaType type = MediaType.image,
}) {
  return <MediaEntity>[
    for (var i = 0; i < count; i++)
      testMedia(id: '$idPrefix-$i', path: '/root/$idPrefix-$i.jpg', type: type),
  ];
}

PagedMediaViewerItem testWindowItem(
  int index, {
  String idPrefix = 'media',
  bool available = true,
  MediaType type = MediaType.image,
}) {
  return PagedMediaViewerItem(
    assetId: 'asset-$index',
    available: available,
    media: testMedia(
      id: '$idPrefix-$index',
      path: '/root/$index.jpg',
      type: type,
    ),
  );
}

PagedMediaViewerWindow windowAround({
  required int total,
  required int anchor,
  int radius = 100,
  Set<int> unavailable = const <int>{},
  MediaType type = MediaType.image,
}) {
  final start = (anchor - radius).clamp(0, total);
  final end = (anchor + radius + 1).clamp(0, total);
  return PagedMediaViewerWindow(
    items: <PagedMediaViewerItem>[
      for (var i = start; i < end; i++)
        testWindowItem(i, available: !unavailable.contains(i), type: type),
    ],
    currentIndex: anchor - start,
    hasEarlier: start > 0,
    hasLater: end < total,
  );
}

final class CountingPagedSource implements PagedMediaViewerSource {
  CountingPagedSource({
    required Future<PagedMediaViewerWindow> Function(String anchor) onLoad,
  }) : _onLoad = onLoad;

  final Future<PagedMediaViewerWindow> Function(String anchor) _onLoad;
  final List<String> anchors = <String>[];
  int get loads => anchors.length;

  @override
  Future<PagedMediaViewerWindow> loadWindow(String anchorAssetId) {
    anchors.add(anchorAssetId);
    return _onLoad(anchorAssetId);
  }
}

final class ControllableOrgSource
    implements OrganizationalPagedMediaViewerSource {
  ControllableOrgSource({
    required Future<PagedMediaViewerWindow> Function(String anchor) onLoad,
    this.profileId = 'profile',
  }) : _onLoad = onLoad;

  final Future<PagedMediaViewerWindow> Function(String anchor) _onLoad;
  @override
  final String profileId;
  final List<String> anchors = <String>[];
  final List<String> removedAssets = <String>[];
  Completer<void>? removalGate;

  @override
  Future<PagedMediaViewerWindow> loadWindow(String anchorAssetId) {
    anchors.add(anchorAssetId);
    return _onLoad(anchorAssetId);
  }

  @override
  Future<void> removeMember(String assetId) {
    removedAssets.add(assetId);
    final gate = removalGate;
    if (gate != null) {
      return gate.future;
    }
    return Future<void>.value();
  }
}

final Uint8List kFixturePngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

Future<File> writeFixtureImage(Directory dir, String name) async {
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(kFixturePngBytes, flush: true);
  return file;
}

final class ControllableVideoBackend extends VideoPlayerPlatform {
  ControllableVideoBackend();

  int _nextId = 0;
  final Map<int, StreamController<VideoEvent>> _events =
      <int, StreamController<VideoEvent>>{};
  final Map<int, VideoCreationOptions> creationsById =
      <int, VideoCreationOptions>{};

  final List<int> createdIds = <int>[];
  final List<int> disposedIds = <int>[];
  Set<int> get liveIds => createdIds.toSet().difference(disposedIds.toSet());

  final Map<int, int> playCalls = <int, int>{};
  final Map<int, int> pauseCalls = <int, int>{};
  final Map<int, List<double>> volumeCalls = <int, List<double>>{};
  final Map<int, List<double>> speedCalls = <int, List<double>>{};
  final Map<int, int> loopingCalls = <int, int>{};
  final Map<int, int> seekCalls = <int, int>{};

  bool failCreate = false;
  final Set<int> failPauseIds = <int>{};
  final Set<int> failVolumeIds = <int>{};
  final Set<double> failSpeeds = <double>{};
  bool gateInit = false;
  final Set<int> gatedIds = <int>{};

  Duration initDuration = const Duration(seconds: 10);
  Size initSize = const Size(640, 480);

  void _record(Map<int, int> calls, int id) {
    calls[id] = (calls[id] ?? 0) + 1;
  }

  void _emitInitialized(int id) {
    final controller = _events[id];
    if (controller == null || controller.isClosed) {
      return;
    }
    controller.add(
      VideoEvent(
        eventType: VideoEventType.initialized,
        duration: initDuration,
        size: initSize,
      ),
    );
  }

  void releaseInit(int id) {
    if (gatedIds.remove(id)) {
      _emitInitialized(id);
    }
  }

  void releaseAllInit() {
    for (final id in gatedIds.toList()) {
      releaseInit(id);
    }
  }

  void emitPlaying(int id, bool isPlaying) {
    _events[id]?.add(
      VideoEvent(
        eventType: VideoEventType.isPlayingStateUpdate,
        isPlaying: isPlaying,
      ),
    );
  }

  void disposeAll() {
    for (final controller in _events.values) {
      if (!controller.isClosed) {
        unawaited(controller.close());
      }
    }
    _events.clear();
  }

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    if (failCreate) {
      throw Exception('backend create failed');
    }
    final id = ++_nextId;
    createdIds.add(id);
    creationsById[id] = options;
    _events[id] = StreamController<VideoEvent>.broadcast();
    if (gateInit) {
      gatedIds.add(id);
    } else {
      scheduleMicrotask(() => _emitInitialized(id));
    }
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    final controller = _events[playerId];
    if (controller == null) {
      return Stream<VideoEvent>.empty();
    }
    return controller.stream;
  }

  @override
  Future<void> dispose(int playerId) async {
    disposedIds.add(playerId);
    gatedIds.remove(playerId);
    final controller = _events.remove(playerId);
    if (controller != null && !controller.isClosed) {
      unawaited(controller.close());
    }
  }

  @override
  Future<void> play(int playerId) async {
    _record(playCalls, playerId);
  }

  @override
  Future<void> pause(int playerId) async {
    _record(pauseCalls, playerId);
    if (failPauseIds.contains(playerId)) {
      throw Exception('backend pause failed for $playerId');
    }
  }

  @override
  Future<void> setVolume(int playerId, double volume) async {
    volumeCalls.putIfAbsent(playerId, () => <double>[]).add(volume);
    if (failVolumeIds.contains(playerId)) {
      throw Exception('backend volume failed for $playerId');
    }
  }

  @override
  Future<void> setLooping(int playerId, bool looping) async {
    _record(loopingCalls, playerId);
  }

  @override
  Future<void> seekTo(int playerId, Duration position) async {
    _record(seekCalls, playerId);
  }

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {
    speedCalls.putIfAbsent(playerId, () => <double>[]).add(speed);
    if (failSpeeds.contains(speed)) {
      throw Exception('backend speed $speed unsupported');
    }
  }

  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;

  @override
  Widget buildViewWithOptions(VideoViewOptions options) {
    return const SizedBox.shrink();
  }
}
