import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/providers/active_profile_provider.dart';
import '../../../../shared/providers/profile_providers.dart';
import '../../domain/entities/profile_entity.dart';
import '../../../../core/error/app_error.dart';
import '../../../../core/services/logging_service.dart';
import '../../domain/profile_validation.dart';

/// Create, rename and delete profiles.
///
/// Reached from "Manage profiles…" at the bottom of the app-bar switcher.
class ProfileManagementDialog extends ConsumerStatefulWidget {
  const ProfileManagementDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const ProfileManagementDialog(),
    );
  }

  @override
  ConsumerState<ProfileManagementDialog> createState() =>
      _ProfileManagementDialogState();

  static Future<void> createProfile(BuildContext context, WidgetRef ref) async {
    final guard = _guardOf(context);
    if (guard != null) {
      if (!guard.tryAcquire()) {
        LoggingService.instance.debug(
          'Profile create already in progress; ignoring duplicate request',
        );
        return;
      }
      try {
        await _createInner(context, guard.container);
      } finally {
        guard.release();
      }
      return;
    }
    if (!_staticAcquire()) {
      LoggingService.instance.debug(
        'Profile create already in progress (static); '
        'ignoring duplicate request',
      );
      return;
    }
    try {
      final container = ProviderScope.containerOf(context, listen: false);
      await _createInner(context, container);
    } finally {
      _staticRelease();
    }
  }

  static Future<void> _createInner(
    BuildContext context,
    ProviderContainer container,
  ) async {
    final name = await promptForName(context, title: 'New profile');
    if (name == null) {
      return;
    }

    await runGuarded(context, () async {
      await container.read(createProfileUseCaseProvider)(name);
      container.invalidate(profilesProvider);
    });
  }

  static Future<void> renameProfile(
    BuildContext context,
    WidgetRef ref,
    String profileId,
    String currentName,
  ) async {
    final guard = _guardOf(context);
    if (guard != null) {
      if (!guard.tryAcquire()) {
        LoggingService.instance.debug(
          'Profile rename already in progress; ignoring duplicate request',
        );
        return;
      }
      try {
        await _renameInner(context, guard.container, profileId, currentName);
      } finally {
        guard.release();
      }
      return;
    }
    if (!_staticAcquire()) {
      LoggingService.instance.debug(
        'Profile rename already in progress (static); '
        'ignoring duplicate request',
      );
      return;
    }
    try {
      final container = ProviderScope.containerOf(context, listen: false);
      await _renameInner(context, container, profileId, currentName);
    } finally {
      _staticRelease();
    }
  }

  static Future<void> _renameInner(
    BuildContext context,
    ProviderContainer container,
    String profileId,
    String currentName,
  ) async {
    final name = await promptForName(
      context,
      title: 'Rename profile',
      initial: currentName,
    );
    if (name == null) {
      return;
    }

    await runGuarded(context, () async {
      await container.read(renameProfileUseCaseProvider)(profileId, name);
      container.invalidate(profilesProvider);
    });
  }

  static Future<void> deleteProfile(
    BuildContext context,
    WidgetRef ref,
    String profileId,
    String profileName,
  ) async {
    final guard = _guardOf(context);
    if (guard != null) {
      if (!guard.tryAcquire()) {
        LoggingService.instance.debug(
          'Profile delete already in progress; ignoring duplicate request',
        );
        return;
      }
      try {
        await _deleteInner(context, guard.container, profileId, profileName);
      } finally {
        guard.release();
      }
      return;
    }
    if (!_staticAcquire()) {
      LoggingService.instance.debug(
        'Profile delete already in progress (static); '
        'ignoring duplicate request',
      );
      return;
    }
    try {
      final container = ProviderScope.containerOf(context, listen: false);
      await _deleteInner(context, container, profileId, profileName);
    } finally {
      _staticRelease();
    }
  }

  static Future<void> _deleteInner(
    BuildContext context,
    ProviderContainer container,
    String profileId,
    String profileName,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "$profileName"?'),
        content: const Text(
          'Its tags, favorites and saved filters will be deleted. Folders it '
          'shares with another profile stay in the library; folders only it '
          'tracks are removed from the library.\n\n'
          'Your original files are not deleted. Saved lookup history and '
          'its downloaded image copies are removed.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }

    await runGuarded(context, () async {
      final report =
          await container.read(deleteProfileUseCaseProvider)(profileId);

      // The membership write above is committed at this point. Report it first
      // and independently of the active-switch below: a failed switch must
      // never leave a committed delete unreported with a stale list.
      final wasActive =
          container.read(activeProfileIdProvider) == profileId;
      container.invalidate(profilesProvider);

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Deleted "$profileName". '
              '${report.directoriesDropped} folder(s) removed from the library, '
              '${report.directoriesKept} kept.',
            ),
          ),
        );
      }

      // Deleting the active profile leaves nothing scoped, so move to a
      // remaining one. This step has its own guard: the switch persists
      // through SharedPreferences (which can throw non-AppError failures),
      // and a failure here must not un-report the committed delete above.
      if (wasActive) {
        try {
          final remaining =
              await container.read(getProfilesUseCaseProvider)();
          if (remaining.isEmpty) {
            // Defensive-only: the domain guard refuses to delete the last
            // profile and the dialog disables that delete button, so
            // production cannot reach this branch. It exists so a committed
            // delete is still reported instead of throwing on `.first`,
            // keeping the stale active id rather than switching nowhere.
            LoggingService.instance.warning(
              'Deleted active profile $profileId with no remaining profiles; '
              'keeping the active id and refreshing the list',
            );
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Select a profile to continue.'),
                ),
              );
            }
          } else {
            await container
                .read(activeProfileIdProvider.notifier)
                .switchTo(remaining.first.id);
          }
        } catch (error) {
          LoggingService.instance.warning(
            'Profile switch after delete failed (${error.runtimeType}): '
            '${_redactPaths('$error')}',
          );
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Could not save changes. Please try again.'),
              ),
            );
          }
        }
      }
    });
  }

  /// Redacts absolute-path-looking segments down to their basename, so
  /// directory paths (home directory/username) never reach device logs.
  ///
  /// Covers Unix absolutes (including segments with interior spaces such as
  /// `My Photos`), backslash/UNC forms and drive-letter forms. Every log arm
  /// below routes through this helper; snackbars keep the human message.
  static String _redactPaths(String message) {
    final withoutWindows = message.replaceAllMapped(
      _windowsAbsolutePattern,
      (match) => _basenameOf(match.group(0)!),
    );
    return withoutWindows.replaceAllMapped(
      _unixAbsolutePattern,
      (match) => _basenameOf(match.group(0)!),
    );
  }

  static String _basenameOf(String path) {
    final parts = path
        .split(RegExp(r'[/\\]'))
        .where((segment) => segment.isNotEmpty)
        .toList(growable: false);
    return parts.isEmpty ? path : parts.last;
  }

  /// One path segment: no separators, whitespace limited to interior single
  /// spaces, and no `:;,()[]` or quotes, so a trailing `: cause` never merges
  /// into the redacted span while `My Photos`-style spaces stay one segment.
  static const String _pathSegment =
      "[^/\\\\\\s:'\";,\\[\\]()]+(?: +[^/\\\\\\s:'\";,\\[\\]()]+)*";

  /// Matches `C:\...`, `C:/...`, `\\server\share\...` and `\rooted\...` forms.
  static final RegExp _windowsAbsolutePattern = RegExp(
    "(?:[A-Za-z]:[\\\\/]|\\\\\\\\|\\\\)"
    "(?:$_pathSegment)"
    "(?:[\\\\/](?:$_pathSegment))*",
  );

  /// Matches `/`-rooted runs, including segments with interior spaces.
  static final RegExp _unixAbsolutePattern = RegExp(
    "/(?:$_pathSegment)(?:/(?:$_pathSegment))*",
  );

  /// Surfaces a validation failure instead of letting it die in the console.
  ///
  /// Persistence failures get a generic retry snackbar (the storage detail is
  /// internal); the validation path keeps reporting its own message.
  static Future<void> runGuarded(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } on ProfileValidationException catch (error) {
      // Names/ids ride inside the interpolated message, so the log carries a
      // stable operation code + error class only; the snackbar keeps the
      // human-readable message.
      LoggingService.instance.warning(
        'Profile validation failed (code=profile-validation, '
        'error=${error.runtimeType})',
      );
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on PersistenceError catch (error) {
      LoggingService.instance.warning(
        'Profile save failed: ${_redactPaths('$error')}',
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save changes. Please try again.'),
          ),
        );
      }
    } on StateError catch (error, stackTrace) {
      // StateError here usually means post-dispose provider use: the dialog
      // was dismissed mid-save and the write touched a disposed
      // container/scope. Anything else (a genuine programming error) is
      // rethrown to stay loud — but only after an error-level log, since the
      // rethrow exits into the unawaited onPressed future where it would
      // otherwise die as console noise with zero signal.
      if (!error.message.contains('dispos')) {
        LoggingService.instance.error(
          'Profile operation failed (code=profile-state-error, '
          'error=${error.runtimeType}): ${_redactPaths('$error')}',
          <String, dynamic>{'stackTrace': _redactPaths('$stackTrace')},
        );
        rethrow;
      }
      LoggingService.instance.warning(
        'Profile operation failed (code=profile-state-error, '
        'error=${error.runtimeType}): ${_redactPaths('$error')}',
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save changes. Please try again.'),
          ),
        );
      }
    } catch (error, stackTrace) {
      // Any other throw (for example a FileSystemException from ancillary
      // cleanup after the main write): an unawaited onPressed future must not
      // die as an unhandled zone error with zero feedback, so log at error
      // level and show the generic retry snackbar.
      LoggingService.instance.error(
        'Profile operation failed (${error.runtimeType}): '
        '${_redactPaths('$error')}',
        <String, dynamic>{'stackTrace': _redactPaths('$stackTrace')},
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save changes. Please try again.'),
          ),
        );
      }
    }
  }

  static Future<String?> promptForName(
    BuildContext context, {
    required String title,
    String? initial,
  }) {
    // The prompt owns its controller through a StatefulWidget so the route
    // disposes it; a bare TextEditingController created here would never get
    // dispose() called.
    return showDialog<String>(
      context: context,
      builder: (_) => _NamePromptDialog(title: title, initial: initial),
    );
  }

  // Serializes overlapping operations within one dialog instance: New/Rename/
  // Delete acquire it through the static entry points, and row switches
  // acquire it synchronously in onTap (a stale `busy` prop cannot serialize
  // two rapid taps before rebuild; the state guard can). Refusals only log;
  // the static fallback below covers stray out-of-dialog callers with no
  // dialog state.
  static bool _staticBusy = false;

  static bool _staticAcquire() {
    if (_staticBusy) {
      return false;
    }
    _staticBusy = true;
    return true;
  }

  static void _staticRelease() {
    _staticBusy = false;
  }

  static _ProfileManagementDialogState? _guardOf(BuildContext context) {
    return context
        .findAncestorStateOfType<_ProfileManagementDialogState>();
  }
}

class _ProfileManagementDialogState
    extends ConsumerState<ProfileManagementDialog> {
  bool _busy = false;

  ProviderContainer get container =>
      ProviderScope.containerOf(context, listen: false);

  bool tryAcquire() {
    if (_busy) {
      return false;
    }
    _busy = true;
    if (mounted) {
      setState(() {});
    }
    return true;
  }

  void release() {
    _busy = false;
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _create() async {
    if (!tryAcquire()) {
      LoggingService.instance.debug(
        'Profile create already in progress; ignoring duplicate request',
      );
      return;
    }
    try {
      await ProfileManagementDialog._createInner(context, container);
    } finally {
      release();
    }
  }

  @override
  Widget build(BuildContext context) {
    // The full-list watch stays where the whole list renders: loading/error
    // scaffolding and the row set. Per-row selects isolate active switches
    // and list-untouched refreshes from row/dialog rebuilds; list changes
    // (rename/reorder/add/remove) rebuild the dialog and rows through this
    // parent list watch.
    final profiles = ref.watch(profilesProvider);

    return AlertDialog(
      title: const Text('Profiles'),
      content: SizedBox(
        width: 420,
        child: profiles.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Text('Could not load profiles: $error'),
          data: (list) => ListView(
            shrinkWrap: true,
            children: <Widget>[
              for (final profile in list)
                _ProfileRow(
                  key: ValueKey(profile.id),
                  profileId: profile.id,
                  busy: _busy,
                ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => _create(),
          child: const Text('New profile'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

/// Switches the active profile, reporting a store failure as a retry snackbar
/// instead of letting it die in the console.
Future<void> _switchToProfile(
  BuildContext context,
  WidgetRef ref,
  String profileId,
) async {
  try {
    await ref.read(activeProfileIdProvider.notifier).switchTo(profileId);
  } catch (error) {
    LoggingService.instance.warning(
      'Profile switch failed: '
      '${ProfileManagementDialog._redactPaths('$error')}',
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not switch profile. Please try again.'),
        ),
      );
    }
  }
}

/// One profile row.
///
/// Subscribes to its own slices only: the row's name string and its own
/// active bit (`id == activeId`). Both selects use scalar equality, so provider
/// updates for other rows (a rename elsewhere, an active switch between two
/// other rows, a background refresh that changes nothing rendered) do not
/// rebuild this row. The dialog itself carries no active-state subscription,
/// so switching profiles never rebuilds the dialog or the untouched rows.
class _ProfileRow extends ConsumerWidget {
  const _ProfileRow({super.key, required this.profileId, this.busy = false});

  final String profileId;
  final bool busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Select rendered strings, never entities: ProfileEntity.== compares ids
    // only, so an entity select would swallow renames.
    final name = ref.watch(
      profilesProvider.select(
        (profiles) =>
            profiles.whenData((list) => _nameFor(list, profileId)),
      ),
    );
    final isActive = ref.watch(
      activeProfileIdProvider.select((activeId) => activeId == profileId),
    );
    final profileCount = ref.watch(
      profilesProvider.select(
        (profiles) => profiles.whenData((list) => list.length),
      ),
    );

    final currentName = name.valueOrNull;
    // The id dropped out of the list between the dialog's build and this
    // row's; the parent's next build removes the row.
    if (currentName == null) {
      return const SizedBox.shrink();
    }

    return ListTile(
      leading: Icon(
        isActive ? Icons.radio_button_checked : Icons.radio_button_unchecked,
      ),
      title: Text(currentName),
      onTap: busy
          ? null
          : () {
              // Sync-acquire the dialog guard: two rapid taps on different
              // rows before rebuild would both see a stale `busy == false`,
              // so only the state guard serializes them. Same
              // tryAcquire/finally discipline as New/Rename/Delete.
              final guard = ProfileManagementDialog._guardOf(context);
              if (guard == null) {
                unawaited(_switchToProfile(context, ref, profileId));
                return;
              }
              if (!guard.tryAcquire()) {
                LoggingService.instance.debug(
                  'Profile switch already in progress; '
                  'ignoring duplicate request',
                );
                return;
              }
              unawaited(() async {
                try {
                  await _switchToProfile(context, ref, profileId);
                } finally {
                  guard.release();
                }
              }());
            },
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Rename',
            onPressed: busy
                ? null
                : () => ProfileManagementDialog.renameProfile(
                      context,
                      ref,
                      profileId,
                      currentName,
                    ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Delete',
            // The app always needs a profile to be scoped to, so the
            // last one cannot go.
            onPressed: busy || (profileCount.valueOrNull ?? 1) <= 1
                ? null
                : () => ProfileManagementDialog.deleteProfile(
                      context,
                      ref,
                      profileId,
                      currentName,
                    ),
          ),
        ],
      ),
    );
  }
}

/// Name prompt that owns its [TextEditingController] and disposes it with the
/// route, instead of leaking a controller created alongside the showDialog
/// call.
class _NamePromptDialog extends StatefulWidget {
  const _NamePromptDialog({required this.title, this.initial});

  final String title;
  final String? initial;

  @override
  State<_NamePromptDialog> createState() => _NamePromptDialogState();
}

/// Looks up one row's rendered name without the collection package: the
/// dialog selects strings per row, and this stays a plain loop so no new
/// dependency edge is introduced.
String? _nameFor(List<ProfileEntity> profiles, String id) {
  for (final profile in profiles) {
    if (profile.id == id) {
      return profile.name;
    }
  }
  return null;
}

class _NamePromptDialogState extends State<_NamePromptDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial ?? '',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Name'),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
