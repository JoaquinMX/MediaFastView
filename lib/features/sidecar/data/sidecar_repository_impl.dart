import 'package:path/path.dart' as p;

import '../../../core/services/logging_service.dart';
import '../../media_library/domain/entities/directory_entity.dart';
import '../domain/entities/sidecar_backup.dart';
import '../domain/entities/sidecar_file_stat.dart';
import '../domain/entities/sidecar_folder_data.dart';
import '../domain/entities/sidecar_read_report.dart';
import '../domain/entities/sidecar_manifest.dart';
import '../domain/repositories/sidecar_repository.dart';
import 'sidecar_file_service.dart';

/// [SidecarRepository] backed by scoped filesystem metadata reads.
class SidecarRepositoryImpl implements SidecarRepository {
  const SidecarRepositoryImpl({required this.fileService});

  final SidecarFileService fileService;

  /// Maximum concurrent [SidecarFileService.statFile] calls in flight.
  /// One aggregate budget shared across ALL folders in a single
  /// resolveBackupRoot invocation (not per folder): folders launch in
  /// manifest order into the shared queue and a freed slot is reused by
  /// the next pending file via Future.any, so small folders overlap.
  /// Failure isolation and report ordering still match manifest iteration
  /// order because assembly (phase 3) is manifest-ordered regardless of
  /// completion order. Progress callbacks ([onFolderProcessed]) fire in
  /// stat-completion order, not manifest order — only the count is
  /// manifest-meaningful, which is all the import progress counter needs.
  static const int maxConcurrentStats = 8;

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
      // Phase 1: resolve every folder path and fully validate its file names
      // before launching any stat, so an unsafe name never causes IO.
      final entries = backupRoot.manifestsByRelativeFolder.entries.toList(
        growable: false,
      );
      final folderPaths = <String>[];
      final manifests = <SidecarManifest?>[];
      final fileNameLists = <List<String>?>[];
      final validationErrors = <Object?>[];
      for (final entry in entries) {
        final relativeFolder = entry.key;
        final folderPath = relativeFolder == '.'
            ? normalizedRoot
            : p.normalize(
                p.joinAll(<String>[
                  normalizedRoot,
                  ...relativeFolder.split('/'),
                ]),
              );
        folderPaths.add(folderPath);
        final staysInsideRoot =
            p.equals(normalizedRoot, folderPath) ||
            p.isWithin(normalizedRoot, folderPath);
        if (!SidecarBackupRoot.isSafeRelativeFolder(relativeFolder) ||
            !staysInsideRoot) {
          // Log the refusal: a traversal-shaped folder key is the highest-
          // severity rejection path, so it gets the same path-only warning
          // as unsafe file names (phase 3 cannot log it because
          // validationErrors is null for this branch).
          LoggingService.instance.warning(
            '[Sidecar] Refusing unsafe or out-of-root backup folder '
            '"${sanitizeForLog(folderPath)}".',
          );
          manifests.add(null);
          fileNameLists.add(null);
          validationErrors.add(null);
          continue;
        }
        final fileNames = entry.value.files.keys.toList(growable: false);
        var unsafe = false;
        for (final fileName in fileNames) {
          if (!SidecarBackupRoot.isSafeFileName(fileName)) {
            unsafe = true;
            break;
          }
        }
        if (unsafe) {
          manifests.add(null);
          fileNameLists.add(null);
          validationErrors.add(
            const FormatException(
              'A backup file name contains an unsafe path.',
            ),
          );
          continue;
        }
        manifests.add(entry.value);
        fileNameLists.add(fileNames);
        validationErrors.add(null);
      }

      // Phase 2: rolling scheduler over one aggregate eight-stat budget.
      // Tasks launch in manifest order; each completion frees a slot for the
      // next pending file (same or later folder), so small folders overlap
      // instead of waiting for full per-folder waves.
      final liveStatsByFolder = List<Map<String, SidecarFileStat>>.generate(
        entries.length,
        (_) => <String, SidecarFileStat>{},
      );
      final missingByFolder = List<Set<String>>.generate(
        entries.length,
        (_) => <String>{},
      );
      final failed = List<bool>.filled(entries.length, false);
      final firstErrors = List<Object?>.filled(entries.length, null);
      // Settle tracking so progress callbacks fire incrementally during the
      // stat phase (restoring per-folder progress) instead of bunching at
      // the end: each folder fires exactly once — when its last queued stat
      // settles in phase 2, or in phase 3 when it had nothing queued
      // (validation failures, empty folders).
      final remaining = List<int>.filled(entries.length, 0);
      final callbackFired = List<bool>.filled(entries.length, false);
      // A throwing progress callback is captured, not thrown inline: a
      // second error in the same completion window would otherwise be
      // swallowed by an already-resolved Future.any (which ignores
      // post-completion errors) and the run would wrongly complete
      // normally. Capturing stops new launches, drains in flight, then
      // rethrows the FIRST failure with its stack after the drain.
      Object? callbackError;
      StackTrace? callbackStack;
      void fireCallbackOnce(int i) {
        if (!callbackFired[i]) {
          callbackFired[i] = true;
          if (callbackError == null) {
            try {
              onFolderProcessed?.call();
            } catch (error, stack) {
              callbackError = error;
              callbackStack = stack;
            }
          }
        }
      }

      // Queue positions only: folder paths are joined at launch from the
      // already-retained folderPaths, so no per-file absolute path string
      // is held for the whole phase.
      final pendingFolder = <int>[];
      final pendingName = <String>[];
      for (var i = 0; i < entries.length; i++) {
        final fileNames = fileNameLists[i];
        if (fileNames == null) {
          continue;
        }
        for (final fileName in fileNames) {
          pendingFolder.add(i);
          pendingName.add(fileName);
        }
      }
      for (final folderIndex in pendingFolder) {
        remaining[folderIndex]++;
      }
      if (pendingFolder.isNotEmpty) {
        var next = 0;
        final inFlight = <Future<void>>{};
        Future<void> runOne(int index) async {
          final folderIndex = pendingFolder[index];
          final fileName = pendingName[index];
          final filePath = p.join(folderPaths[folderIndex], fileName);
          try {
            final stat = await fileService.statFile(filePath);
            if (failed[folderIndex]) {
              return;
            }
            if (stat == null) {
              missingByFolder[folderIndex].add(fileName);
            } else {
              liveStatsByFolder[folderIndex][fileName] = stat;
            }
          } catch (error) {
            if (!failed[folderIndex]) {
              failed[folderIndex] = true;
              firstErrors[folderIndex] = error;
            }
          } finally {
            remaining[folderIndex]--;
            if (remaining[folderIndex] == 0) {
              fireCallbackOnce(folderIndex);
            }
          }
        }

        // A throwing progress callback must not strand in-flight stats
        // outside the bookmark scope, and a second error in the same
        // completion window must not be swallowed by an already-resolved
        // Future.any: callbacks are captured, launching stops, in-flight
        // requests drain, and the first failure is rethrown with its
        // original stack after the drain.
        try {
          while ((next < pendingFolder.length || inFlight.isNotEmpty) &&
              callbackError == null) {
            while (next < pendingFolder.length &&
                inFlight.length < maxConcurrentStats &&
                callbackError == null) {
              final taskIndex = next++;
              // A folder that already failed stops competing for the shared
              // budget: its remaining queued files are skipped at dequeue
              // time instead of consuming slots whose results would be
              // discarded. Skipped entries still count down the folder so its
              // callback fires when the last one is passed over.
              if (failed[pendingFolder[taskIndex]]) {
                final skippedFolder = pendingFolder[taskIndex];
                remaining[skippedFolder]--;
                if (remaining[skippedFolder] == 0) {
                  fireCallbackOnce(skippedFolder);
                }
                continue;
              }
              final task = runOne(taskIndex);
              inFlight.add(task);
              task.whenComplete(() => inFlight.remove(task)).ignore();
            }
            if (inFlight.isNotEmpty) {
              await Future.any(inFlight.toList(growable: false));
            }
          }
        } finally {
          if (inFlight.isNotEmpty) {
            await Future.wait(inFlight.toList(growable: false));
          }
        }
        if (callbackError != null) {
          Error.throwWithStackTrace(callbackError!, callbackStack!);
        }
      }

      // Phase 3: assemble in manifest order; discard partial results for
      // failed folders, keep going after errors. Folders whose stats all
      // settled already fired in phase 2; the rest (validation failures,
      // empty folders) fire here, exactly once each.
      for (var i = 0; i < entries.length; i++) {
        try {
          final fileNames = fileNameLists[i];
          if (fileNames == null) {
            final validationError = validationErrors[i];
            if (validationError != null) {
              LoggingService.instance.warning(
                '[Sidecar] Failed to resolve backup folder '
                '"${sanitizeForLog(folderPaths[i])}": $validationError',
              );
            }
            failures.add(folderPaths[i]);
            continue;
          }
          if (failed[i]) {
            LoggingService.instance.warning(
              '[Sidecar] Failed to resolve backup folder '
              '"${sanitizeForLog(folderPaths[i])}": ${firstErrors[i]}',
            );
            failures.add(folderPaths[i]);
            continue;
          }
          folders.add(
            SidecarFolderData(
              folderPath: folderPaths[i],
              manifest: manifests[i]!,
              liveStats: liveStatsByFolder[i],
              missingFileNames: missingByFolder[i],
            ),
          );
        } catch (error) {
          LoggingService.instance.warning(
            '[Sidecar] Failed to resolve backup folder '
            '"${sanitizeForLog(folderPaths[i])}": $error',
          );
          failures.add(folderPaths[i]);
        } finally {
          fireCallbackOnce(i);
        }
      }
      // A callback that throws on a validation-failed or empty folder
      // is captured, not propagated, by the assembly loop above — rethrow
      // it here so phase-3-only failures propagate exactly like phase-2
      // ones (still inside withAccess, after every launched stat drained).
      if (callbackError != null) {
        Error.throwWithStackTrace(callbackError!, callbackStack!);
      }
    });
    return SidecarReadReport(folders: folders, failures: failures);
  }
}
