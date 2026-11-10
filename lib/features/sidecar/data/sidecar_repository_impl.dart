import 'package:path/path.dart' as p;

import '../../../core/services/logging_service.dart';
import '../../media_library/domain/entities/directory_entity.dart';
import '../domain/entities/sidecar_backup.dart';
import '../domain/entities/sidecar_file_stat.dart';
import '../domain/entities/sidecar_folder_data.dart';
import '../domain/entities/sidecar_read_report.dart';
import '../domain/repositories/sidecar_repository.dart';
import 'sidecar_file_service.dart';

/// [SidecarRepository] backed by scoped filesystem metadata reads.
class SidecarRepositoryImpl implements SidecarRepository {
  const SidecarRepositoryImpl({required this.fileService});

  final SidecarFileService fileService;

  /// Maximum concurrent [SidecarFileService.statFile] calls within one folder.
  /// Folders stay sequential so failure isolation and report ordering match
  /// manifest iteration order.
  static const int maxConcurrentStatsPerFolder = 8;

  @override
  Future<SidecarReadReport> resolveBackupRoot(
    SidecarBackupRoot backupRoot,
    DirectoryEntity currentRoot, {
    void Function()? onFolderProcessed,
  }) async {
    final folders = <SidecarFolderData>[];
    final failures = <String>[];
    final normalizedRoot = p.normalize(currentRoot.path);
    await fileService.withAccess(currentRoot.bookmarkData, () async {
      for (final entry in backupRoot.manifestsByRelativeFolder.entries) {
        final relativeFolder = entry.key;
        final folderPath = relativeFolder == '.'
            ? normalizedRoot
            : p.normalize(
                p.joinAll(<String>[
                  normalizedRoot,
                  ...relativeFolder.split('/'),
                ]),
              );
        try {
          final staysInsideRoot =
              p.equals(normalizedRoot, folderPath) ||
              p.isWithin(normalizedRoot, folderPath);
          if (!SidecarBackupRoot.isSafeRelativeFolder(relativeFolder) ||
              !staysInsideRoot) {
            failures.add(folderPath);
            continue;
          }

          // Validate every file name before issuing any stat so an unsafe
          // name never causes a stat request outside the mapped root.
          final fileNames = entry.value.files.keys.toList(growable: false);
          for (final fileName in fileNames) {
            if (!SidecarBackupRoot.isSafeFileName(fileName)) {
              throw const FormatException(
                'A backup file name contains an unsafe path.',
              );
            }
          }

          final liveStats = <String, SidecarFileStat>{};
          final missing = <String>{};
          // Bounded concurrency: at most eight stats in flight per folder,
          // issued in ceil(n/8) waves. eagerError:false drains the in-flight
          // wave before the folder-level catch records the failure, so no
          // stat outlives the bookmark scope held by withAccess.
          for (
            var offset = 0;
            offset < fileNames.length;
            offset += maxConcurrentStatsPerFolder
          ) {
            final end =
                offset + maxConcurrentStatsPerFolder > fileNames.length
                    ? fileNames.length
                    : offset + maxConcurrentStatsPerFolder;
            final wave = fileNames.sublist(offset, end);
            final results = await Future.wait(
              <Future<MapEntry<String, SidecarFileStat?>>>[
                for (final fileName in wave)
                  fileService
                      .statFile(p.join(folderPath, fileName))
                      .then<MapEntry<String, SidecarFileStat?>>(
                        (stat) => MapEntry<String, SidecarFileStat?>(
                          fileName,
                          stat,
                        ),
                      ),
              ],
              eagerError: false,
            );
            for (final result in results) {
              if (result.value == null) {
                missing.add(result.key);
              } else {
                liveStats[result.key] = result.value!;
              }
            }
          }

          folders.add(
            SidecarFolderData(
              folderPath: folderPath,
              manifest: entry.value,
              liveStats: liveStats,
              missingFileNames: missing,
            ),
          );
        } catch (error) {
          LoggingService.instance.warning(
            '[Sidecar] Failed to resolve backup folder "$folderPath": $error',
          );
          failures.add(folderPath);
        } finally {
          onFolderProcessed?.call();
        }
      }
    });
    return SidecarReadReport(folders: folders, failures: failures);
  }
}
