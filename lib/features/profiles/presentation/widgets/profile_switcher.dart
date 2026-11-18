import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/logging_service.dart';
import '../../../../shared/providers/active_profile_provider.dart';
import '../../../../shared/providers/profile_providers.dart';
import '../../domain/entities/profile_entity.dart';
import 'profile_management_dialog.dart';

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
///
/// Intentionally duplicated verbatim from the profile dialogs (no shared
/// helper): every widget file owns its redaction locally.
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

/// The app-bar profile selector.
///
/// Sits in the `title` slot of the Library and Tags app bars — the two tabs whose
/// contents a profile actually scopes. Deliberately absent from the selection app
/// bars: switching profile mid-selection would strand a selection of items the
/// new profile cannot see.
class ProfileSwitcher extends ConsumerWidget {
  const ProfileSwitcher({super.key, required this.fallbackTitle});

  /// Shown while the profile list is still loading, so the app bar does not pop
  /// in. It is the title the screen had before profiles existed.
  final String fallbackTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Narrow: the closed state renders ONLY the active name, so select that
    // rendered scalar. A list refresh that leaves the active name untouched
    // compares equal and skips this rebuild. Never select an entity here:
    // ProfileEntity.== compares ids only, so an entity select would swallow
    // renames and the closed button would go stale.
    final activeId = ref.watch(activeProfileIdProvider);
    final activeName = ref.watch(
      profilesProvider.select(
        (profiles) => profiles.whenData(
          (list) =>
              list.firstWhereOrNull((profile) => profile.id == activeId)?.name,
        ),
      ),
    );

    return activeName.when(
      loading: () => Text(fallbackTitle),
      error: (_, __) => _unavailable(context, fallbackTitle),
      data: (name) {
        if (name == null) {
          return _unavailable(context, fallbackTitle);
        }

        return PopupMenuButton<_SwitcherAction>(
          tooltip: 'Switch profile',
          position: PopupMenuPosition.under,
          onSelected: (action) => _onSelected(context, ref, action),
          // Runs when the menu OPENS: PopupMenuButton.showButtonMenu invokes
          // itemBuilder at tap time, not at build time. Read the ordered list
          // and the active id lazily so the menu always shows fresh
          // names/order/checkmarks instead of the values captured above.
          itemBuilder: (context) {
            final list =
                ref.read(profilesProvider).valueOrNull ??
                const <ProfileEntity>[];
            final currentActiveId = ref.read(activeProfileIdProvider);
            return <PopupMenuEntry<_SwitcherAction>>[
              for (final profile in list)
                CheckedPopupMenuItem<_SwitcherAction>(
                  value: _Switch(profile.id),
                  checked: profile.id == currentActiveId,
                  child: Text(profile.name),
                ),
              const PopupMenuDivider(),
              const PopupMenuItem<_SwitcherAction>(
                value: _Manage(),
                child: Text('Manage profiles…'),
              ),
            ];
          },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Flexible(
                child: Text(name, overflow: TextOverflow.ellipsis),
              ),
              const Icon(Icons.arrow_drop_down),
            ],
          ),
        );
      },
    );
  }

  Future<void> _onSelected(
    BuildContext context,
    WidgetRef ref,
    _SwitcherAction action,
  ) async {
    switch (action) {
      case _Switch(:final profileId):
        try {
          await ref
              .read(activeProfileIdProvider.notifier)
              .switchTo(profileId);
        } catch (error) {
          LoggingService.instance.warning(
            'Profile switch failed: ${_redactPaths('$error')}',
          );
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Could not switch profile. Please try again.'),
              ),
            );
          }
        }
      case _Manage():
        await ProfileManagementDialog.show(context);
    }
  }
}

sealed class _SwitcherAction {
  const _SwitcherAction();
}

/// Fallback with an accessible unavailable signal.
///
/// Keeps the fallback text verbatim (loading/error/missing-active all show it)
/// while exposing that profiles could not be resolved: a tappable indicator
/// with a semantic label, so screen readers announce the outage instead of
/// reading a plain title, and tapping it opens profile management so the app
/// is never left without an in-app recovery route. Loading keeps the bare
/// text; only error and missing-active states use this.
Widget _unavailable(
  BuildContext context,
  String fallbackTitle,
) {
  return Semantics(
    label: '$fallbackTitle (profiles unavailable)',
    button: true,
    enabled: true,
    excludeSemantics: false,
    child: InkWell(
      onTap: () => ProfileManagementDialog.show(context),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Flexible(
            child: Text(fallbackTitle, overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(width: 4),
          const Icon(
            Icons.cloud_off_outlined,
            size: 16,
            semanticLabel: 'Profiles unavailable',
          ),
        ],
      ),
    ),
  );
}

class _Switch extends _SwitcherAction {
  const _Switch(this.profileId);

  final String profileId;
}

class _Manage extends _SwitcherAction {
  const _Manage();
}
