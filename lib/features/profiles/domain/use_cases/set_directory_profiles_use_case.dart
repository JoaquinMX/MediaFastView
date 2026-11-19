import '../profile_scoped_sources.dart';
import '../profile_validation.dart';

/// Sets which profiles track a directory.
///
/// The membership list on the row is the whole mechanism: one directory record,
/// one bookmark, one scan cache, and a set of profiles that can see it. Adding a
/// profile here is what makes a folder appear in it — with no folder picker and
/// no rescan.
///
/// Files on disk are never touched.
class SetDirectoryProfilesUseCase {
  const SetDirectoryProfilesUseCase(
    this._sourcesFor, {
    void Function(Set<String> profileIds)? onScopeChanged,
  }) : _onScopeChanged = onScopeChanged;

  final ProfileScopedSourcesBuilder _sourcesFor;
  final void Function(Set<String> profileIds)? _onScopeChanged;

  Future<void> call(String directoryPath, Set<String> profileIds) async {
    // Defensive copy BEFORE the first await: `profileIds` is caller-owned and
    // may be mutated across awaits. Snapshot it so the membership write,
    // the removed-set computation, and the notification all agree.
    final requested = Set.of(profileIds);
    if (requested.isEmpty) {
      throw const ProfileValidationException(
        'A directory must belong to at least one profile. Remove it from the '
        'library instead.',
      );
    }

    // Check-then-act on the membership row. This assumes a single modal
    // writer: the directory dialog is the only writer of the membership list,
    // so no other writer can slip in between the lookup above and the update
    // below. (The dialog serializes saves with its _saving guard.)
    final reader = _sourcesFor(requested.first);
    final existing = await reader.directories.getDirectoryByPathUnscoped(
      directoryPath,
    );
    if (existing == null) {
      throw ProfileValidationException(
        'No directory in the library at $directoryPath',
      );
    }

    final current = existing.profileIds.toSet();
    // Compare SET to SET: the stored list length (not the deduped set length)
    // must not gate the early-out, so stored ['a','b','a'] against requested
    // {a,b,c} (3-vs-3 with different sets) still proceeds to the normalising
    // write instead of early-outing as "unchanged". An equal set with a
    // duplicates-bearing row still normalises for the same reason; only a
    // duplicate-free row whose set already equals the request skips the write.
    if (current.length == existing.profileIds.length &&
        current.length == requested.length &&
        current.containsAll(requested)) {
      return;
    }

    final removed = current.difference(requested);

    await reader.directories.updateDirectory(
      existing.copyWith(profileIds: requested.toList(growable: false)),
    );

    // Visibility is already committed. Notify even if ancillary tag cleanup
    // later fails, so revoked analysis cannot commit a late suggestion.
    _onScopeChanged?.call(<String>{...existing.profileIds, ...requested});

    // A profile that loses the directory loses its tag assignments on it too.
    // Otherwise re-adding the folder later would resurrect tags the user last
    // saw when they took it out.
    //
    // The per-profile cleanup below MUST stay sequential (plain `for` + await):
    // the directory and media rows are shared, and each profile's tag-batch
    // write is a read-modify-write that merges only its own ids. Running those
    // concurrently would let two profiles interleave their reads and have the
    // later write clobber the earlier one's merge — a lost-update on the tag
    // list. Sequential awaits keep each merge strictly ordered.
    for (final profileId in removed) {
      final scoped = _sourcesFor(profileId);

      await scoped.directories.updateDirectoryTagsBatch(<String, List<String>>{
        existing.id: const <String>[],
      });

      final cached = await scoped.media.getMediaForDirectory(existing.id);
      if (cached.isEmpty) {
        continue;
      }
      await scoped.media.updateMediaTagsBatch(<String, List<String>>{
        for (final item in cached) item.id: const <String>[],
      });
    }
  }
}
