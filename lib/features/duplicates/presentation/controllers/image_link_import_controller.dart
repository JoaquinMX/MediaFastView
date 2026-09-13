import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/services/image_lookup_asset_store.dart';
import '../../data/services/image_lookup_link_importer.dart';
import '../../domain/entities/image_lookup_source.dart';

/// The lifecycle state of one image URL in the links draft.
enum ImageLinkImportStatus { queued, downloading, checking, ready, failed }

typedef ImageLinkImportProgress = ImageLookupLinkProgress;
typedef ImageLinkImportBudget = ImageLookupLinkBudget;
typedef ImageLinkImportCancellation = ImageLookupLinkCancellation;
typedef ImageLinkImportResult = ImageLookupLinkImport;
typedef ImageLinkImporter = ImageLookupLinkImporter;

/// One URL and its current state in the links draft.
class ImageLinkImportItem {
  const ImageLinkImportItem({
    required this.id,
    required this.url,
    required this.status,
    this.progress = const ImageLinkImportProgress(),
    this.source,
    this.errorMessage,
  });

  final String id;
  final String url;
  final ImageLinkImportStatus status;
  final ImageLinkImportProgress progress;
  final ImageLookupSource? source;
  final String? errorMessage;

  bool get isPending => switch (status) {
    ImageLinkImportStatus.queued ||
    ImageLinkImportStatus.downloading ||
    ImageLinkImportStatus.checking => true,
    ImageLinkImportStatus.ready || ImageLinkImportStatus.failed => false,
  };

  ImageLinkImportItem copyWith({
    ImageLinkImportStatus? status,
    ImageLinkImportProgress? progress,
    ImageLookupSource? source,
    String? errorMessage,
    bool clearSource = false,
    bool clearError = false,
  }) {
    return ImageLinkImportItem(
      id: id,
      url: url,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      source: clearSource ? null : source ?? this.source,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
    );
  }
}

/// Mutable, testable coordinator for a links-only lookup draft.
///
/// Adding a link only queues its import. Searching is an explicit operation so
/// the caller can keep the existing lookup results visible until ownership has
/// been transferred to the active lookup.
class ImageLinkImportController extends ChangeNotifier {
  ImageLinkImportController({
    required String profileId,
    required ImageLinkImporter importer,
    required Future<ImageLookupAssetStore> assetStore,
    int maximumLinks = maximumLinkCount,
    int maximumConcurrentImports = maximumConcurrentImportCount,
    ImageLinkImportBudget? budget,
  }) : _profileId = profileId,
       _importer = importer,
       _assetStore = assetStore,
       _maximumLinks = maximumLinks,
       _maximumConcurrentImports = maximumConcurrentImports,
       budget = budget ?? ImageLinkImportBudget();

  static const int maximumLinkCount = 20;
  static const int maximumConcurrentImportCount = 2;

  final String _profileId;
  final ImageLinkImporter _importer;
  final Future<ImageLookupAssetStore> _assetStore;
  final int _maximumLinks;
  final int _maximumConcurrentImports;
  final ImageLinkImportBudget budget;
  final List<ImageLinkImportItem> _items = <ImageLinkImportItem>[];
  final Map<String, ImageLinkImportCancellation> _cancellations =
      <String, ImageLinkImportCancellation>{};
  final Set<String> _running = <String>{};
  final Map<String, int> _generations = <String, int>{};
  final Map<String, ImageLookupAssetLease> _leases =
      <String, ImageLookupAssetLease>{};
  final Map<String, int> _leaseByteCounts = <String, int>{};
  final Map<String, ImageLookupAssetLease> _transferredLeases =
      <String, ImageLookupAssetLease>{};
  int _nextId = 0;
  bool _isClosed = false;
  bool _isDisposed = false;
  bool _ownershipTransferred = false;
  Future<void>? _transferInFlight;
  Future<void>? _discardInFlight;

  List<ImageLinkImportItem> get items =>
      List<ImageLinkImportItem>.unmodifiable(_items);

  int get readyCount =>
      _items.where((item) => item.status == ImageLinkImportStatus.ready).length;

  int get excludedFailureCount => _items
      .where((item) => item.status == ImageLinkImportStatus.failed)
      .length;

  bool get hasPending => _items.any((item) => item.isPending);

  bool get canSearch =>
      !_isClosed &&
      !_ownershipTransferred &&
      _transferInFlight == null &&
      readyCount > 0 &&
      !hasPending;

  /// Whether this draft has been closed or discarded.
  bool get isClosed => _isClosed;

  /// Adds one URL and schedules its import. The returned item is null when the
  /// input is invalid, duplicated, or the draft already contains 20 links.
  ImageLinkImportItem? addUrl(String value) {
    if (_isClosed || _ownershipTransferred) {
      return null;
    }
    final normalizedUrl = normalizeImageLinkUrl(value);
    if (normalizedUrl == null ||
        _items.any((item) => item.url == normalizedUrl) ||
        _items.length >= _maximumLinks) {
      return null;
    }
    final item = ImageLinkImportItem(
      id: 'link-${_nextId++}',
      url: normalizedUrl,
      status: ImageLinkImportStatus.queued,
    );
    _generations[item.id] = 0;
    _items.add(item);
    _notifyListeners();
    _pump();
    return item;
  }

  /// Retries a failed row without creating a second row for its URL.
  void retry(String id) {
    final index = _indexOf(id);
    if (_isClosed || index < 0) {
      return;
    }
    final item = _items[index];
    if (item.status != ImageLinkImportStatus.failed) {
      return;
    }
    _generations[id] = (_generations[id] ?? 0) + 1;
    _items[index] = item.copyWith(
      status: ImageLinkImportStatus.queued,
      progress: const ImageLinkImportProgress(),
      clearSource: true,
      clearError: true,
    );
    _notifyListeners();
    _pump();
  }

  /// Removes a row, cancelling it if necessary and releasing its draft asset.
  void remove(String id) {
    final index = _indexOf(id);
    if (_isClosed || _ownershipTransferred || index < 0) {
      return;
    }
    final item = _items.removeAt(index);
    _generations[id] = (_generations[id] ?? 0) + 1;
    final cancellation = _cancellations[id];
    cancellation?.cancel();
    if (_running.contains(id)) {
      // Keep the slot occupied until the import future settles. This prevents
      // a fast retry/queue pump from exceeding the two-request limit while a
      // cancellation is still unwinding.
      // The cancellation remains in the map until the import's finally block.
    }
    final lease = _leases.remove(item.id);
    final byteCount = _leaseByteCounts.remove(item.id) ?? 0;
    if (lease != null) {
      unawaited(_releaseLeaseAndBudget(lease, byteCount));
    } else {
      _releaseBudget(byteCount);
    }
    _notifyListeners();
    _pump();
  }

  /// Moves all ready sources to the active lookup's ownership.
  Future<List<ImageLookupSource>> transferReadySources() async {
    if (_isClosed || !canSearch) {
      return const <ImageLookupSource>[];
    }
    final readyItems = _items
        .where(
          (item) =>
              item.status == ImageLinkImportStatus.ready &&
              item.source != null &&
              _leases[item.id] != null,
        )
        .toList(growable: false);
    final sources = readyItems
        .map((item) => item.source!)
        .toList(growable: false);
    if (sources.isEmpty) {
      return const <ImageLookupSource>[];
    }
    // Set this before awaiting the store. A close/profile switch racing this
    // call must wait for the transfer and release the final lease state.
    _ownershipTransferred = true;
    final transfer = _transferReadyLeases(readyItems);
    _transferInFlight = transfer;
    try {
      await transfer;
      if (_isClosed) {
        return const <ImageLookupSource>[];
      }
    } catch (_) {
      _ownershipTransferred = false;
      rethrow;
    } finally {
      if (identical(_transferInFlight, transfer)) {
        _transferInFlight = null;
      }
    }
    return sources;
  }

  Future<void> _transferReadyLeases(
    List<ImageLinkImportItem> readyItems,
  ) async {
    final store = await _assetStore;
    for (final item in readyItems) {
      if (_isClosed) {
        return;
      }
      final lease = _leases[item.id];
      if (lease == null) {
        continue;
      }
      final transferred = await store.transfer(
        lease,
        ownerId: 'image-lookup:$_profileId',
      );
      _leases[item.id] = transferred;
      _transferredLeases[item.id] = transferred;
    }
  }

  /// Takes leases transferred to the active lookup owner.
  ///
  /// The caller must retain these until the lookup has stopped using the
  /// native matcher and then release them through its lifecycle owner.
  List<ImageLookupAssetLease> takeTransferredLeases() {
    final leases = _transferredLeases.values.toList(growable: false);
    for (final id in _transferredLeases.keys) {
      _leases.remove(id);
      _releaseBudget(_leaseByteCounts.remove(id) ?? 0);
    }
    _transferredLeases.clear();
    return leases;
  }

  /// Cancels queued work and releases every asset still owned by this draft.
  Future<void> discard() {
    final existing = _discardInFlight;
    if (existing != null) {
      return existing;
    }
    final operation = _discardNow();
    _discardInFlight = operation;
    return operation;
  }

  Future<void> _discardNow() async {
    if (_isClosed) {
      return;
    }
    _isClosed = true;
    for (final cancellation in _cancellations.values) {
      cancellation.cancel();
    }
    final transfer = _transferInFlight;
    if (transfer != null) {
      try {
        await transfer;
      } catch (_) {
        // The transfer failure is surfaced to its caller. Discard still owns
        // cleanup of every lease that was transferred before that failure.
      }
    }
    _cancellations.clear();
    _running.clear();
    for (final item in _items) {
      final lease = _leases.remove(item.id);
      final byteCount = _leaseByteCounts.remove(item.id) ?? 0;
      if (lease != null) {
        await _releaseLeaseAndBudget(lease, byteCount);
      } else {
        _releaseBudget(byteCount);
      }
    }
    // A stale completion must never leave accounting behind even if a row was
    // removed before its importer future settled.
    for (final byteCount in _leaseByteCounts.values) {
      _releaseBudget(byteCount);
    }
    _leaseByteCounts.clear();
    _transferredLeases.clear();
    _items.clear();
    _notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    unawaited(discard());
    super.dispose();
  }

  int _indexOf(String id) => _items.indexWhere((item) => item.id == id);

  void _pump() {
    if (_isClosed) {
      return;
    }
    while (_running.length < _maximumConcurrentImports) {
      final index = _items.indexWhere(
        (item) => item.status == ImageLinkImportStatus.queued,
      );
      if (index < 0) {
        return;
      }
      final item = _items[index];
      final generation = _generations[item.id] ?? 0;
      final cancellation = ImageLinkImportCancellation();
      _cancellations[item.id] = cancellation;
      _running.add(item.id);
      _items[index] = item.copyWith(status: ImageLinkImportStatus.downloading);
      _notifyListeners();
      unawaited(_runImport(item, generation, cancellation));
    }
  }

  Future<void> _runImport(
    ImageLinkImportItem item,
    int generation,
    ImageLinkImportCancellation cancellation,
  ) async {
    try {
      final result = await _importer.importLink(
        item.url,
        profileId: _profileId,
        ownerId: 'image-link-draft:$_profileId:${item.id}',
        cancellation: cancellation,
        budget: budget,
        onProgress: (progress) {
          _updateIfCurrent(
            item.id,
            generation,
            (current) => current.copyWith(
              progress: progress,
              status: progress.isChecking
                  ? ImageLinkImportStatus.checking
                  : ImageLinkImportStatus.downloading,
            ),
          );
        },
      );
      final isCurrent =
          !_isClosed &&
          _generations[item.id] == generation &&
          _indexOf(item.id) >= 0;
      if (!isCurrent) {
        // Importers are expected to observe cancellation, but transport and
        // validation can legally complete after a row or draft is gone.
        // Their lease and budget reservation still belong to this operation.
        _releaseBudget(result.byteCount);
        await _releaseLeaseSafely(result.lease);
        return;
      }
      _leases[item.id] = result.lease;
      _leaseByteCounts[item.id] = result.byteCount;
      _updateIfCurrent(
        item.id,
        generation,
        (current) => current.copyWith(
          status: ImageLinkImportStatus.ready,
          source: result.source,
          clearError: true,
        ),
      );
    } catch (error) {
      _updateIfCurrent(
        item.id,
        generation,
        (current) => current.copyWith(
          status: ImageLinkImportStatus.failed,
          errorMessage: '$error',
        ),
      );
    } finally {
      final isCurrent = _generations[item.id] == generation;
      _running.remove(item.id);
      _cancellations.remove(item.id);
      if (isCurrent || !_isClosed) {
        _pump();
      }
    }
  }

  void _updateIfCurrent(
    String id,
    int generation,
    ImageLinkImportItem Function(ImageLinkImportItem current) update,
  ) {
    if (_isClosed || _generations[id] != generation) {
      return;
    }
    final index = _indexOf(id);
    if (index < 0) {
      return;
    }
    _items[index] = update(_items[index]);
    _notifyListeners();
  }

  void _notifyListeners() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  Future<void> _releaseLeaseSafely(ImageLookupAssetLease lease) async {
    try {
      final store = await _assetStore;
      await store.release(lease);
    } catch (_) {
      // Cleanup is best effort; the asset store reconciles unreferenced files.
    }
  }

  Future<void> _releaseLeaseAndBudget(
    ImageLookupAssetLease lease,
    int byteCount,
  ) async {
    _releaseBudget(byteCount);
    await _releaseLeaseSafely(lease);
  }

  void _releaseBudget(int byteCount) {
    if (byteCount <= 0) {
      return;
    }
    try {
      budget.release(byteCount);
    } catch (_) {
      // Importers own their in-flight reservations. A defensive fake or an
      // older importer may not have consumed exactly result.byteCount.
    }
  }
}

/// Trims and validates a direct HTTP(S) image URL, dropping only its fragment.
String? normalizeImageLinkUrl(String value) {
  return normalizeImageLookupLinkUrl(value);
}
