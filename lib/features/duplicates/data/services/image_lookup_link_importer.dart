import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:path/path.dart' as p;

import '../../domain/entities/image_lookup_source.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import 'image_lookup_asset_store.dart';

/// The maximum number of bytes one linked image may occupy on disk.
const int maximumImageLookupLinkBytes = 20 * 1024 * 1024;

/// The maximum decoded pixel count accepted for one linked image.
const int maximumImageLookupLinkPixels = 50 * 1000 * 1000;

/// The maximum aggregate download budget for one links dialog.
const int maximumImageLookupLinkBatchBytes = 100 * 1024 * 1024;

/// A bounded byte budget shared by the links draft that owns this object.
class ImageLookupLinkBudget {
  ImageLookupLinkBudget({int maximumBytes = maximumImageLookupLinkBatchBytes})
    : _maximumBytes = maximumBytes {
    if (maximumBytes <= 0) {
      throw ArgumentError.value(maximumBytes, 'maximumBytes');
    }
  }

  final int _maximumBytes;
  int _consumedBytes = 0;

  /// The maximum number of bytes this budget permits.
  int get maximumBytes => _maximumBytes;

  /// The bytes currently retained by successful or in-flight imports.
  int get consumedBytes => _consumedBytes;

  /// Reserves bytes for a streamed response chunk.
  void consume(int byteCount) {
    if (byteCount < 0 || _consumedBytes > _maximumBytes - byteCount) {
      throw const ImageLookupLinkException(
        ImageLookupLinkFailure.budgetExceeded,
        'The image-link download budget was exceeded.',
      );
    }
    _consumedBytes += byteCount;
  }

  /// Releases bytes when an import fails, is cancelled, or its owner disposes.
  void release(int byteCount) {
    if (byteCount < 0 || byteCount > _consumedBytes) {
      throw ArgumentError.value(byteCount, 'byteCount');
    }
    _consumedBytes -= byteCount;
  }
}

/// Cancellation shared by one importer operation and its transport.
class ImageLookupLinkCancellation {
  bool _isCancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  /// Whether the operation has been cancelled.
  bool get isCancelled => _isCancelled;

  /// Cancels the operation and notifies its transport listener immediately.
  void cancel() {
    if (_isCancelled) {
      return;
    }
    _isCancelled = true;
    final listeners = List<void Function()>.from(_listeners);
    for (final listener in listeners) {
      try {
        listener();
      } catch (_) {
        // Cancellation is best effort; the operation still observes the flag.
      }
    }
  }

  /// Registers a transport abort callback and returns its removal function.
  void Function() addListener(void Function() listener) {
    if (_isCancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }
}

/// Progress emitted for one link while bytes are streamed and checked.
class ImageLookupLinkProgress {
  const ImageLookupLinkProgress({
    this.bytesReceived = 0,
    this.totalBytes,
    this.isChecking = false,
  });

  final int bytesReceived;
  final int? totalBytes;
  final bool isChecking;
}

/// A completed link import and the lease that keeps its managed bytes alive.
class ImageLookupLinkImport {
  const ImageLookupLinkImport({
    required this.source,
    required this.lease,
    required this.byteCount,
  });

  final ImageLookupSource source;
  final ImageLookupAssetLease lease;
  final int byteCount;
}

/// Failure categories exposed without including a URL or response body.
enum ImageLookupLinkFailure {
  invalidUrl,
  credentialsNotAllowed,
  redirectLimitExceeded,
  insecureRedirect,
  requestFailed,
  responseNotImage,
  responseTooLarge,
  budgetExceeded,
  invalidImage,
  imageTooLarge,
  timedOut,
  cancelled,
}

/// A bounded, user-safe linked-image import error.
class ImageLookupLinkException implements Exception {
  const ImageLookupLinkException(this.failure, this.message);

  final ImageLookupLinkFailure failure;
  final String message;

  @override
  String toString() => message;
}

/// Validates a completed managed file without changing its bytes.
typedef ImageLookupLinkValidator = Future<void> Function(File file);

/// Imports direct HTTP(S) image links into profile-scoped managed assets.
abstract interface class ImageLookupLinkImporter {
  Future<ImageLookupLinkImport> importLink(
    String url, {
    required String profileId,
    required String ownerId,
    required ImageLookupLinkCancellation cancellation,
    required ImageLookupLinkBudget budget,
    void Function(ImageLookupLinkProgress progress)? onProgress,
  });
}

/// Streaming HTTP implementation used by the image-link lookup workflow.
class HttpImageLookupLinkImporter implements ImageLookupLinkImporter {
  HttpImageLookupLinkImporter({
    required Future<ImageLookupAssetStore> assetStore,
    HttpClient Function()? clientFactory,
    Duration connectTimeout = const Duration(seconds: 15),
    Duration inactivityTimeout = const Duration(seconds: 15),
    Duration overallTimeout = const Duration(seconds: 60),
    ImageLookupLinkValidator? validator,
    int maximumRedirects = 5,
    int maximumBytes = maximumImageLookupLinkBytes,
  }) : _assetStore = assetStore,
       _clientFactory = clientFactory ?? _newClient,
       _connectTimeout = connectTimeout,
       _inactivityTimeout = inactivityTimeout,
       _overallTimeout = overallTimeout,
       _validator = validator ?? _validateImageFile,
       _maximumRedirects = maximumRedirects,
       _maximumBytes = maximumBytes {
    if (connectTimeout <= Duration.zero ||
        inactivityTimeout <= Duration.zero ||
        overallTimeout <= Duration.zero) {
      throw ArgumentError('HTTP timeouts must be positive.');
    }
    if (maximumRedirects < 0) {
      throw ArgumentError.value(maximumRedirects, 'maximumRedirects');
    }
    if (maximumBytes <= 0 || maximumBytes > maximumImageLookupLinkBytes) {
      throw ArgumentError.value(maximumBytes, 'maximumBytes');
    }
  }

  final Future<ImageLookupAssetStore> _assetStore;
  final HttpClient Function() _clientFactory;
  final Duration _connectTimeout;
  final Duration _inactivityTimeout;
  final Duration _overallTimeout;
  final ImageLookupLinkValidator _validator;
  final int _maximumRedirects;
  final int _maximumBytes;

  @override
  Future<ImageLookupLinkImport> importLink(
    String url, {
    required String profileId,
    required String ownerId,
    required ImageLookupLinkCancellation cancellation,
    required ImageLookupLinkBudget budget,
    void Function(ImageLookupLinkProgress progress)? onProgress,
  }) async {
    final normalizedUrl = normalizeImageLookupLinkUrl(url);
    if (normalizedUrl == null) {
      throw const ImageLookupLinkException(
        ImageLookupLinkFailure.invalidUrl,
        'Enter a direct HTTP or HTTPS image link.',
      );
    }
    if (cancellation.isCancelled) {
      throw const ImageLookupLinkException(
        ImageLookupLinkFailure.cancelled,
        'The image-link download was cancelled.',
      );
    }
    var timedOut = false;
    final operationDeadline = DateTime.now().add(_overallTimeout);
    final deadlineTimer = Timer(_overallTimeout, () {
      timedOut = true;
      cancellation.cancel();
    });
    ImageLookupAssetStore? store;
    ImageLookupAssetStaging? staging;
    HttpClient? client;
    RandomAccessFile? file;
    ImageLookupAssetLease? lease;
    var committed = false;
    var reservedBytes = 0;
    void releaseBudget() {
      if (reservedBytes > 0) {
        budget.release(reservedBytes);
        reservedBytes = 0;
      }
    }

    try {
      store = await _assetStore;
      _throwIfDeadline(cancellation, timedOut);
      staging = await store.beginAsset(
        profileId: profileId,
        originalUrl: normalizedUrl,
      );
      client = _clientFactory();
      client
        ..connectionTimeout = _connectTimeout
        ..autoUncompress = true;
      final removeCancellation = cancellation.addListener(
        () => client!.close(force: true),
      );
      try {
        file = await staging.file.open(mode: FileMode.write);
        final download = await _download(
          client,
          normalizedUrl,
          cancellation: cancellation,
          output: file,
          budget: budget,
          onBytes: (received, total) {
            reservedBytes = received;
            onProgress?.call(
              ImageLookupLinkProgress(
                bytesReceived: received,
                totalBytes: total,
              ),
            );
          },
        );
        await file.close();
        file = null;
        _throwIfDeadline(cancellation, timedOut);
        onProgress?.call(
          ImageLookupLinkProgress(
            bytesReceived: download.byteCount,
            totalBytes: download.totalBytes,
            isChecking: true,
          ),
        );
        await _validateWithDeadline(
          staging.file,
          cancellation: cancellation,
          deadline: operationDeadline,
          timedOut: () => timedOut,
        );
        _throwIfDeadline(cancellation, timedOut);

        final asset = await store.commitAsset(staging);
        committed = true;
        _throwIfDeadline(cancellation, timedOut);
        try {
          lease = await store.acquire(
            profileId: profileId,
            assetId: asset.assetId,
            ownerId: ownerId,
          );
        } catch (_) {
          rethrow;
        }
        _throwIfDeadline(cancellation, timedOut);
        final stat = await File(asset.path).stat();
        _throwIfDeadline(cancellation, timedOut);
        return ImageLookupLinkImport(
          source: ImageLookupSource(
            path: asset.path,
            name: _sourceName(normalizedUrl),
            size: stat.size,
            lastModified: stat.modified,
            mediaType: MediaType.image,
            originalUrl: normalizedUrl,
            cachedAssetId: asset.assetId,
          ),
          lease: lease,
          byteCount: download.byteCount,
        );
      } finally {
        removeCancellation();
        await file?.close();
      }
    } catch (error) {
      final failure = timedOut
          ? const ImageLookupLinkException(
              ImageLookupLinkFailure.timedOut,
              'The image-link download timed out.',
            )
          : _friendlyError(error);
      final resolvedStore = store;
      final resolvedStaging = staging;
      final resolvedLease = lease;
      if (resolvedStore != null) {
        if (resolvedLease != null) {
          try {
            await resolvedStore.release(resolvedLease);
          } catch (_) {
            // Preserve the original import error; cleanup is retried by the
            // profile asset reconciler if the lease release itself fails.
          }
        } else if (committed) {
          try {
            await resolvedStore.discardCommittedAsset(
              profileId: profileId,
              assetId: resolvedStaging!.assetId,
            );
          } catch (_) {
            // Preserve the original import error.
          }
        } else if (resolvedStaging != null) {
          try {
            await resolvedStore.discardAsset(resolvedStaging);
          } catch (_) {
            // Preserve the original import error.
          }
        }
      }
      releaseBudget();
      throw failure;
    } finally {
      client?.close(force: true);
      deadlineTimer.cancel();
    }
  }

  static HttpClient _newClient() => HttpClient();

  Future<void> _validateWithDeadline(
    File file, {
    required ImageLookupLinkCancellation cancellation,
    required DateTime deadline,
    required bool Function() timedOut,
  }) async {
    if (timedOut()) {
      throw const ImageLookupLinkException(
        ImageLookupLinkFailure.timedOut,
        'The image-link download timed out.',
      );
    }
    final cancellationCompleter = Completer<void>();
    final removeCancellation = cancellation.addListener(() {
      if (!cancellationCompleter.isCompleted) {
        cancellationCompleter.completeError(
          const ImageLookupLinkException(
            ImageLookupLinkFailure.cancelled,
            'The image-link download was cancelled.',
          ),
        );
      }
    });
    final validation = _validator(file);
    final timeoutCompleter = Completer<void>();
    final remaining = deadline.difference(DateTime.now());
    final timeoutTimer = Timer(
      remaining <= Duration.zero ? Duration.zero : remaining,
      () {
        if (!timeoutCompleter.isCompleted) {
          timeoutCompleter.completeError(
            const ImageLookupLinkException(
              ImageLookupLinkFailure.timedOut,
              'The image-link download timed out.',
            ),
          );
        }
      },
    );
    try {
      await Future.any<void>(<Future<void>>[
        validation,
        cancellationCompleter.future,
        timeoutCompleter.future,
      ]);
    } finally {
      timeoutTimer.cancel();
      removeCancellation();
    }
  }

  Future<_DownloadResult> _download(
    HttpClient client,
    String normalizedUrl, {
    required ImageLookupLinkCancellation cancellation,
    required RandomAccessFile output,
    required ImageLookupLinkBudget budget,
    required void Function(int received, int? total) onBytes,
  }) async {
    var uri = Uri.parse(normalizedUrl);
    for (var redirect = 0; ; redirect++) {
      _throwIfCancelled(cancellation);
      if (uri.userInfo.isNotEmpty) {
        throw const ImageLookupLinkException(
          ImageLookupLinkFailure.credentialsNotAllowed,
          'Image links with embedded credentials are not supported.',
        );
      }
      final request = await client
          .getUrl(uri)
          .timeout(_connectTimeout)
          .catchError((Object error) => throw _friendlyError(error));
      request.followRedirects = false;
      final response = await request
          .close()
          .timeout(_connectTimeout)
          .catchError((Object error) => throw _friendlyError(error));
      if (_isRedirect(response.statusCode)) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        _abortResponse(response);
        if (location == null || redirect >= _maximumRedirects) {
          throw const ImageLookupLinkException(
            ImageLookupLinkFailure.redirectLimitExceeded,
            'The image link redirected too many times.',
          );
        }
        final next = uri.resolve(location);
        if (next.scheme != 'http' && next.scheme != 'https') {
          throw const ImageLookupLinkException(
            ImageLookupLinkFailure.requestFailed,
            'The image link returned an unsupported redirect.',
          );
        }
        if (uri.scheme == 'https' && next.scheme != 'https') {
          throw const ImageLookupLinkException(
            ImageLookupLinkFailure.insecureRedirect,
            'Secure image links cannot redirect to an insecure connection.',
          );
        }
        if (next.userInfo.isNotEmpty) {
          throw const ImageLookupLinkException(
            ImageLookupLinkFailure.credentialsNotAllowed,
            'Image links with embedded credentials are not supported.',
          );
        }
        uri = next;
        continue;
      }
      if (response.statusCode != HttpStatus.ok) {
        _abortResponse(response);
        throw const ImageLookupLinkException(
          ImageLookupLinkFailure.requestFailed,
          'The image link could not be downloaded.',
        );
      }
      final contentLength = response.contentLength >= 0
          ? response.contentLength
          : null;
      if (contentLength != null && contentLength > _maximumBytes) {
        _abortResponse(response);
        throw const ImageLookupLinkException(
          ImageLookupLinkFailure.responseTooLarge,
          'The linked image is larger than the supported limit.',
        );
      }
      var received = 0;
      try {
        await for (final chunk in response.timeout(_inactivityTimeout)) {
          _throwIfCancelled(cancellation);
          if (chunk.isEmpty) {
            continue;
          }
          if (chunk.length > _maximumBytes - received) {
            throw const ImageLookupLinkException(
              ImageLookupLinkFailure.responseTooLarge,
              'The linked image is larger than the supported limit.',
            );
          }
          budget.consume(chunk.length);
          try {
            await output.writeFrom(chunk);
          } catch (_) {
            budget.release(chunk.length);
            rethrow;
          }
          received += chunk.length;
          onBytes(received, contentLength);
        }
      } on ImageLookupLinkException {
        rethrow;
      } on TimeoutException {
        throw const ImageLookupLinkException(
          ImageLookupLinkFailure.timedOut,
          'The image-link download timed out.',
        );
      } on SocketException catch (error) {
        throw ImageLookupLinkException(
          ImageLookupLinkFailure.requestFailed,
          _safeNetworkMessage(error),
        );
      }
      return _DownloadResult(byteCount: received, totalBytes: contentLength);
    }
  }

  static bool _isRedirect(int statusCode) => switch (statusCode) {
    HttpStatus.movedPermanently ||
    HttpStatus.found ||
    HttpStatus.seeOther ||
    HttpStatus.temporaryRedirect ||
    HttpStatus.permanentRedirect => true,
    _ => false,
  };

  static void _throwIfCancelled(ImageLookupLinkCancellation cancellation) {
    if (cancellation.isCancelled) {
      throw const ImageLookupLinkException(
        ImageLookupLinkFailure.cancelled,
        'The image-link download was cancelled.',
      );
    }
  }

  static void _throwIfDeadline(
    ImageLookupLinkCancellation cancellation,
    bool timedOut,
  ) {
    if (timedOut) {
      throw const ImageLookupLinkException(
        ImageLookupLinkFailure.timedOut,
        'The image-link download timed out.',
      );
    }
    _throwIfCancelled(cancellation);
  }

  static void _abortResponse(HttpClientResponse response) {
    // Do not drain an untrusted response body. The per-import client is closed
    // by the caller, while cancelling this subscription releases the response
    // stream immediately.
    unawaited(response.listen((_) {}).cancel());
  }

  static String _sourceName(String normalizedUrl) {
    final path = Uri.parse(normalizedUrl).path;
    final name = path.isEmpty ? '' : p.basename(path);
    return name.isEmpty ? 'linked-image' : name;
  }

  static ImageLookupLinkException _friendlyError(Object error) {
    if (error is ImageLookupLinkException) {
      return error;
    }
    if (error is TimeoutException) {
      return const ImageLookupLinkException(
        ImageLookupLinkFailure.timedOut,
        'The image-link download timed out.',
      );
    }
    return ImageLookupLinkException(
      ImageLookupLinkFailure.requestFailed,
      _safeNetworkMessage(error),
    );
  }

  static String _safeNetworkMessage(Object error) {
    if (error is SocketException) {
      return 'The image link could not be reached.';
    }
    return 'The image link could not be downloaded.';
  }
}

/// Trims whitespace, removes only the fragment, and preserves signed queries.
String? normalizeImageLookupLinkUrl(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  final uri = Uri.tryParse(trimmed);
  if (uri == null || uri.host.isEmpty) {
    return null;
  }
  if ((uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  return uri.removeFragment().toString();
}

Future<void> _validateImageFile(File file) async {
  try {
    final bytes = await file.readAsBytes();
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final width = descriptor.width;
      final height = descriptor.height;
      if (width <= 0 || height <= 0) {
        throw const ImageLookupLinkException(
          ImageLookupLinkFailure.invalidImage,
          'The downloaded file is not a readable image.',
        );
      }
      if (width > maximumImageLookupLinkPixels ~/ height) {
        throw const ImageLookupLinkException(
          ImageLookupLinkFailure.imageTooLarge,
          'The linked image has too many pixels.',
        );
      }
      final scale = math.min(1.0, 1024 / math.max(width, height));
      codec = await descriptor.instantiateCodec(
        targetWidth: math.max(1, (width * scale).round()),
        targetHeight: math.max(1, (height * scale).round()),
      );
      final frame = await codec.getNextFrame();
      frame.image.dispose();
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  } on ImageLookupLinkException {
    rethrow;
  } catch (_) {
    throw const ImageLookupLinkException(
      ImageLookupLinkFailure.invalidImage,
      'The downloaded file is not a readable image.',
    );
  }
}

class _DownloadResult {
  const _DownloadResult({required this.byteCount, required this.totalBytes});

  final int byteCount;
  final int? totalBytes;
}
