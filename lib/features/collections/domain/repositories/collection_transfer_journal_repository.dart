import 'package:media_fast_view/features/collections/domain/entities/collection_transfer_journal_entry.dart';

/// Persists transfer intent before a physical move and supports replay.
abstract interface class CollectionTransferJournalRepository {
  Future<void> beginTransfer(CollectionTransferJournalEntry entry);

  Future<CollectionTransferJournalPage> pagePendingTransfers({
    required String profileId,
    String? afterOperationId,
    int limit = 256,
  });

  Future<void> updateTransfer({
    required String profileId,
    required CollectionTransferJournalEntry entry,
  });
}

/// A bounded page of pending transfer-journal entries.
class CollectionTransferJournalPage {
  const CollectionTransferJournalPage({
    required this.entries,
    required this.nextCursor,
    required this.hasMore,
  });

  final List<CollectionTransferJournalEntry> entries;
  final String? nextCursor;
  final bool hasMore;
}
