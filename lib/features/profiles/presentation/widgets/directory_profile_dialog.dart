import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/app_error.dart';
import '../../../../core/services/logging_service.dart';
import '../../../../shared/providers/profile_providers.dart';
import '../../../../shared/providers/repository_providers.dart';
import '../../../media_library/domain/entities/directory_entity.dart';
import '../../domain/profile_validation.dart';

/// Chooses which profiles track a directory.
///
/// This is how a folder is shared: ticking another profile makes it appear there
/// with no folder picker and no rescan, because it is the same row underneath —
/// same bookmark, same scan cache.
/// Basename of [path] (the last non-empty `/`- or `\`-separated segment).
String _basenameOf(String path) {
  final parts = path
      .split(RegExp(r'[/\\]'))
      .where((segment) => segment.isNotEmpty)
      .toList(growable: false);
  return parts.isEmpty ? path : parts.last;
}

/// One path segment: no separators, whitespace limited to interior single
/// spaces, and no `:;,()[]` or quotes, so a trailing `: cause` or
/// `, path = '...'` never merges into the redacted span while
/// `My Photos`-style interior spaces stay one segment.
const String _pathSegment =
    "[^/\\\\\\s:'\";,\\[\\]()]+(?: +[^/\\\\\\s:'\";,\\[\\]()]+)*";

/// Matches `C:\...`, `C:/...`, `\\server\share\...` and `\rooted\...` forms.
final RegExp _windowsAbsolutePattern = RegExp(
  "(?:[A-Za-z]:[\\\\/]|\\\\\\\\|\\\\)"
  "(?:$_pathSegment)"
  "(?:[\\\\/](?:$_pathSegment))*",
);

/// Matches `/`-rooted runs, including segments with interior spaces.
final RegExp _unixAbsolutePattern = RegExp(
  "/(?:$_pathSegment)(?:/(?:$_pathSegment))*",
);

/// Redacts absolute paths in [message] down to their basenames. Log lines
/// stay greppable without carrying the home directory (and username) into
/// device logs. The user-facing snackbar keeps the full message.
String _redactPaths(String message) {
  final withoutWindows = message.replaceAllMapped(
    _windowsAbsolutePattern,
    (match) => _basenameOf(match.group(0)!),
  );
  return withoutWindows.replaceAllMapped(
    _unixAbsolutePattern,
    (match) => _basenameOf(match.group(0)!),
  );
}

class DirectoryProfileDialog extends ConsumerStatefulWidget {
  const DirectoryProfileDialog({super.key, required this.directory});

  final DirectoryEntity directory;

  static Future<void> show(BuildContext context, DirectoryEntity directory) {
    return showDialog<void>(
      context: context,
      builder: (_) => DirectoryProfileDialog(directory: directory),
    );
  }

  @override
  ConsumerState<DirectoryProfileDialog> createState() =>
      _DirectoryProfileDialogState();
}

class _DirectoryProfileDialogState
    extends ConsumerState<DirectoryProfileDialog> {
  late final Set<String> _selected = widget.directory.profileIds.toSet();

  /// A save is in flight. While true the Save button stays disabled, repeat
  /// taps are ignored, and selection edits are dropped: the pending save works
  /// from a snapshot, so later edits must not leak into it.
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final profiles = ref.watch(profilesProvider);

    return AlertDialog(
      title: Text('Profiles for "${widget.directory.name}"'),
      content: SizedBox(
        width: 420,
        child: profiles.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Text('Could not load profiles: $error'),
          data: (list) => ListView(
            shrinkWrap: true,
            children: <Widget>[
              for (final profile in list)
                CheckboxListTile(
                  value: _selected.contains(profile.id),
                  title: Text(profile.name),
                  // Disabled while saving so taps are visibly inert instead of
                  // silently dropped by the _saving guard in _toggle.
                  onChanged: _saving
                      ? null
                      : (checked) => _toggle(profile.id, checked ?? false),
                ),
              if (_selected.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'A folder must belong to at least one profile. To take it '
                    'out of the library entirely, remove it from the Library '
                    'tab instead.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: (_selected.isEmpty || _saving) ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }

  void _toggle(String profileId, bool checked) {
    if (_saving) {
      return;
    }
    setState(() {
      if (checked) {
        _selected.add(profileId);
      } else {
        _selected.remove(profileId);
      }
    });
  }

  Future<void> _save() async {
    // Snapshot the submitted set: _selected is mutable UI state and selection
    // edits (or a second tap) can land across the awaits below. The membership
    // write must agree with what the user saved.
    final submitted = Set<String>.of(_selected);
    if (submitted.isEmpty || _saving) {
      return;
    }
    // Capture the container before the first await. Dismissing the dialog
    // mid-save disposes ref, so `ref.invalidate` afterwards would throw;
    // the container outlives the dialog and stays safe to invalidate through.
    // Dismissal itself stays allowed: the write lands from its snapshot and
    // the library underneath still refreshes via the invalidation below.
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _saving = true);
    try {
      await container.read(setDirectoryProfilesUseCaseProvider)(
        widget.directory.path,
        submitted,
      );
    } on ProfileValidationException catch (error) {
      LoggingService.instance.warning(
        'Directory profiles validation failed: '
        '${_redactPaths('$error')}',
      );
      // Refresh even though nothing committed: the row may have been removed
      // concurrently, so converge the library instead of leaving it stale.
      container.invalidate(trackedDirectoriesProvider);
      // The dialog may have been dismissed mid-save, which disposes ref:
      // never touch ref (or setState) once unmounted.
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
      return;
    } on PersistenceError catch (error) {
      LoggingService.instance.warning(
        'Directory profiles save failed: ${_redactPaths('$error')}',
      );
      // The membership may already be committed below the storage failure, so
      // refresh through the captured container even on this path.
      container.invalidate(trackedDirectoriesProvider);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not save changes. Please try again.'),
        ),
      );
      return;
    } catch (error, stackTrace) {
      // Any other throw (a raw Isar open error from `_ensureReady()` before
      // the data-source try, or a scope notification after the committed
      // write): an unawaited onPressed future must not die as an unhandled
      // zone error with zero feedback. The membership may already be
      // committed, so refresh through the captured container even here.
      LoggingService.instance.error(
        'Directory profiles save failed (${error.runtimeType}): '
        '${_redactPaths('$error')}',
        <String, dynamic>{'stackTrace': _redactPaths('$stackTrace')},
      );
      container.invalidate(trackedDirectoriesProvider);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not save changes. Please try again.'),
        ),
      );
      return;
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
    // The active profile may have just lost — or gained — this folder.
    // Invalidating through the captured container is safe even when the
    // dialog was dismissed mid-save; only the pop needs a mounted widget.
    container.invalidate(trackedDirectoriesProvider);
    if (!mounted) {
      return;
    }
    Navigator.of(context).pop();
  }
}
