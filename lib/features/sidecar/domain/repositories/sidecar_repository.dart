import '../../../media_library/domain/entities/directory_entity.dart';
import '../entities/sidecar_backup.dart';
import '../entities/sidecar_read_report.dart';

/// Resolves embedded backup manifests against mapped library roots.
abstract interface class SidecarRepository {
  /// Resolves [backupRoot]'s relative folders beneath [currentRoot] and captures
  /// live size/mtime values under [currentRoot]'s security-scoped access.
  ///
  /// Progress contract: [onFolderProcessed] fires once per folder, but in
  /// stat-completion order, not manifest order — only the count is
  /// manifest-meaningful. If the callback itself throws, in-flight stats
  /// are drained before the error propagates (no stat outlives the
  /// bookmark scope), and remaining folders never fire.
  Future<SidecarReadReport> resolveBackupRoot(
    SidecarBackupRoot backupRoot,
    DirectoryEntity currentRoot, {
    void Function()? onFolderProcessed,
  });
}
