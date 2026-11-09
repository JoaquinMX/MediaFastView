import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
// Direct platform-interface import: video_player re-exports only a subset
// of this package, and adding it to the pubspec is out of scope.
// ignore: depend_on_referenced_packages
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

/// Bounded frame settle for widget tests: pumps until no frame is scheduled
/// for [quietNeeded] consecutive pumps or [maxSteps] is reached. Never hangs
/// on perpetual animations the way [WidgetTester.pumpAndSettle] does.
Future<void> pumpBoundedSettle(
  WidgetTester tester, {
  int maxSteps = 100,
  Duration step = const Duration(milliseconds: 100),
  int quietNeeded = 3,
}) async {
  var quiet = 0;
  for (var i = 0; i < maxSteps; i++) {
    await tester.pump(step);
    if (!tester.binding.hasScheduledFrame) {
      quiet++;
      if (quiet >= quietNeeded) {
        return;
      }
    } else {
      quiet = 0;
    }
  }
}

/// Real-IO settle for widget tests: like [pumpBoundedSettle], but every
/// fake-clock pump is followed by a short real delay, so OS file reads,
/// image decodes, and their error paths (which complete on real time) can
/// finish. Call inside `tester.runAsync` when driving real IO so the delay
/// is real; the bounded frame cap still prevents infinite waiting.
Future<void> pumpRealSettle(
  WidgetTester tester, {
  int maxSteps = 100,
  Duration step = const Duration(milliseconds: 100),
  int quietNeeded = 3,
  Duration realDelay = const Duration(milliseconds: 10),
}) async {
  var quiet = 0;
  for (var i = 0; i < maxSteps; i++) {
    await tester.pump(step);
    await Future<void>.delayed(realDelay);
    if (!tester.binding.hasScheduledFrame) {
      quiet++;
      if (quiet >= quietNeeded) {
        return;
      }
    } else {
      quiet = 0;
    }
  }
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

  final Set<int> _emittedInitIds = <int>{};
  final Set<int> _pendingEmitOnListenIds = <int>{};

  void _emitInitialized(int id) {
    if (!_emittedInitIds.add(id)) {
      return;
    }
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

  void _onFirstListen(int id) {
    if (gatedIds.contains(id)) {
      return;
    }
    if (_pendingEmitOnListenIds.remove(id)) {
      _emitInitialized(id);
      return;
    }
    _emitInitialized(id);
  }

  void releaseInit(int id) {
    if (gatedIds.remove(id)) {
      final controller = _events[id];
      if (controller != null &&
          !controller.isClosed &&
          controller.hasListener) {
        _emitInitialized(id);
      } else {
        _pendingEmitOnListenIds.add(id);
      }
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
    _events[id] = StreamController<VideoEvent>.broadcast(
      sync: true,
      onListen: () => _onFirstListen(id),
    );
    if (gateInit) {
      gatedIds.add(id);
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
    // ignore: avoid_print
    print('FAKE setSpeed($playerId, $speed)');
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
