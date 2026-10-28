import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A settled visibility change; files may remain physically present.
final class LibraryScopeChange {
  LibraryScopeChange({
    required Iterable<String> profileIds,
    required this.generation,
  }) : profileIds = Set<String>.unmodifiable(profileIds);

  final Set<String> profileIds;
  final int generation;
}

/// App-scoped directory scope events for incremental organization analysis.
final class LibraryCatalogEventBus {
  final StreamController<LibraryScopeChange> _changes =
      StreamController<LibraryScopeChange>.broadcast();
  var _generation = 0;

  Stream<LibraryScopeChange> get scopeChanges => _changes.stream;
  int get generation => _generation;

  void scopeChanged(Iterable<String> profileIds) {
    if (_changes.isClosed) {
      return;
    }
    _changes.add(
      LibraryScopeChange(profileIds: profileIds, generation: ++_generation),
    );
  }

  Future<void> dispose() => _changes.close();
}

final libraryCatalogEventBusProvider = Provider<LibraryCatalogEventBus>((ref) {
  final bus = LibraryCatalogEventBus();
  ref.onDispose(bus.dispose);
  return bus;
});
