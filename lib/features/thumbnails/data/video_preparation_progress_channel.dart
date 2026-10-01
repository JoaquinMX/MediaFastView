import 'dart:async';

import 'package:flutter/services.dart';

/// One shared raw EventChannel broker for all native video preparations.
///
/// Calling [EventChannel.receiveBroadcastStream] for every request replaces
/// the platform message handler. Keeping one subscription here lets thumbnail,
/// representative-frame, and maximum-index requests run concurrently.
final class VideoPreparationProgressChannel {
  VideoPreparationProgressChannel._();

  static final VideoPreparationProgressChannel instance =
      VideoPreparationProgressChannel._();

  static const EventChannel _channel = EventChannel(
    'com.joaquinmx.media_fast_view/videoPreparationProgress',
  );
  static const MethodChannel _methodChannel = MethodChannel(
    'com.joaquinmx.media_fast_view/videoPreparationProgress',
  );

  final Map<int, void Function(Object? raw)> _listeners =
      <int, void Function(Object? raw)>{};
  int _nextListenerId = 0;
  bool _nativeStreamIsActive = false;
  int _nativeGeneration = 0;
  int? _platformGeneration;
  Future<void> _nativeOperation = Future<void>.value();

  VideoPreparationProgressSubscription listen(
    void Function(Object? raw) onEvent,
  ) {
    final id = _nextListenerId++;
    _listeners[id] = onEvent;
    if (!_nativeStreamIsActive) {
      _nativeStreamIsActive = true;
      final generation = ++_nativeGeneration;
      _nativeOperation = _nativeOperation.then(
        (_) => _activateNativeStream(generation),
      );
    }
    return VideoPreparationProgressSubscription._(this, id);
  }

  Future<void> _cancel(int id) async {
    _listeners.remove(id);
    if (_listeners.isNotEmpty) {
      return;
    }
    if (!_nativeStreamIsActive) {
      return;
    }
    _nativeStreamIsActive = false;
    ++_nativeGeneration;
    _nativeOperation = _nativeOperation.then((_) => _deactivateNativeStream());
    await _nativeOperation;
  }

  Future<void> _activateNativeStream(int generation) async {
    if (!_nativeStreamIsActive || generation != _nativeGeneration) {
      return;
    }
    _channel.binaryMessenger.setMessageHandler(
      _channel.name,
      _handlePlatformMessage,
    );
    _platformGeneration = generation;
    await _startNativeStream();
  }

  Future<void> _deactivateNativeStream() async {
    final platformGeneration = _platformGeneration;
    if (platformGeneration == null) {
      return;
    }
    _platformGeneration = null;
    _channel.binaryMessenger.setMessageHandler(_channel.name, null);
    await _stopNativeStream();
  }

  Future<void> _startNativeStream() async {
    try {
      await _methodChannel.invokeMethod<void>('listen');
    } catch (_) {
      // MissingPluginException is expected on unsupported platforms. Event
      // channel activation reports it through FlutterError, so it cannot be
      // handled by a stream onError callback.
    }
  }

  Future<void> _stopNativeStream() async {
    try {
      await _methodChannel.invokeMethod<void>('cancel');
    } catch (_) {
      // Native progress is best effort, including when the plugin is absent.
    }
  }

  Future<ByteData?> _handlePlatformMessage(ByteData? reply) async {
    if (reply == null) {
      return null;
    }
    try {
      _dispatch(_channel.codec.decodeEnvelope(reply));
    } catch (_) {
      // Event errors and malformed payloads are ignored by the raw broker;
      // each adapter validates and filters the events it receives.
    }
    return null;
  }

  void _dispatch(Object? raw) {
    for (final listener in List<void Function(Object?)>.of(_listeners.values)) {
      listener(raw);
    }
  }
}

/// Cancels one listener without affecting other video preparation requests.
final class VideoPreparationProgressSubscription {
  VideoPreparationProgressSubscription._(this._channel, this._id);

  final VideoPreparationProgressChannel _channel;
  final int _id;
  bool _isCancelled = false;

  Future<void> cancel() {
    if (_isCancelled) {
      return Future<void>.value();
    }
    _isCancelled = true;
    return _channel._cancel(_id);
  }
}
