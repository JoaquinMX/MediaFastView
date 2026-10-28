import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/people/people_analysis_bridge.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collection_analysis_providers.dart';
import 'package:media_fast_view/shared/providers/collection_lifecycle_providers.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';

/// Opens the explicit, profile-scoped analysis opt-in flow.
Future<bool> showCollectionAnalysisSetup(
  BuildContext context,
  WidgetRef ref, {
  bool allowPeopleAnalysis = false,
}) async {
  final profileId = ref.read(activeProfileIdProvider);
  try {
    final lifecycle = await ref.read(collectionLifecycleStatusProvider.future);
    if (lifecycle.profileId != profileId || !lifecycle.ready) {
      final message = lifecycle.issues.isNotEmpty
          ? lifecycle.issues.join('\n')
          : lifecycle.error?.toString() ??
                'Wait for collection file recovery to finish before enabling analysis.';
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
      return false;
    }
    final directories = await ref
        .read(directoryRepositoryProvider)
        .getDirectories();
    final capabilities = await ref.read(
      peopleAnalysisCapabilitiesProvider.future,
    );
    final coordinator = ref.read(collectionAnalysisCoordinatorProvider);
    final saved = await coordinator.getSelection(profileId: profileId);
    if (!context.mounted || ref.read(activeProfileIdProvider) != profileId) {
      return false;
    }
    if (!Platform.isMacOS) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Analysis unavailable'),
          content: const Text(
            'On-device collection analysis is available on macOS only.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      return false;
    }
    final started = await showDialog<bool>(
      context: context,
      builder: (_) => CollectionAnalysisSetupDialog(
        directories: directories,
        initialSelection: saved,
        peopleCapabilities: capabilities,
        allowPeopleAnalysis: allowPeopleAnalysis,
        onStart: (selection) async {
          if (ref.read(activeProfileIdProvider) != profileId) {
            throw StateError('The active profile changed.');
          }
          final currentLifecycle = await ref.read(
            collectionLifecycleStatusProvider.future,
          );
          if (currentLifecycle.profileId != profileId ||
              !currentLifecycle.ready) {
            throw StateError(
              'Collection recovery must finish before analysis can start.',
            );
          }
          await coordinator.saveSelection(
            profileId: profileId,
            selection: selection,
          );
          await coordinator.start(profileId: profileId, selection: selection);
        },
      ),
    );
    return started ?? false;
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load analysis setup: $error')),
      );
    }
    return false;
  }
}

/// Captures a deliberate choice of analysis capabilities and visible roots.
class CollectionAnalysisSetupDialog extends StatefulWidget {
  const CollectionAnalysisSetupDialog({
    super.key,
    required this.directories,
    required this.initialSelection,
    required this.peopleCapabilities,
    required this.allowPeopleAnalysis,
    required this.onStart,
  });

  final List<DirectoryEntity> directories;
  final CollectionAnalysisSelection? initialSelection;
  final PeopleAnalysisCapabilities peopleCapabilities;
  final bool allowPeopleAnalysis;
  final Future<void> Function(CollectionAnalysisSelection selection) onStart;

  @override
  State<CollectionAnalysisSetupDialog> createState() =>
      _CollectionAnalysisSetupDialogState();
}

class _CollectionAnalysisSetupDialogState
    extends State<CollectionAnalysisSetupDialog> {
  late bool _subjectsEnabled;
  late bool _peopleEnabled;
  late bool _allRoots;
  late final Set<String> _selectedRootIds;
  bool _starting = false;
  String? _error;

  bool get _peopleSupported =>
      widget.allowPeopleAnalysis && widget.peopleCapabilities.supported;
  bool get _subjectsSupported => Platform.isMacOS;

  @override
  void initState() {
    super.initState();
    final saved = widget.initialSelection;
    _subjectsEnabled = saved?.subjectsEnabled ?? _subjectsSupported;
    _peopleEnabled =
        (saved?.peopleEnabled ?? _peopleSupported) && _peopleSupported;
    _allRoots = saved == null || saved.rootDirectoryIds.isEmpty;
    _selectedRootIds =
        saved?.rootDirectoryIds.toSet() ??
        widget.directories.map((directory) => directory.id).toSet();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.sizeOf(context);
    final noRoots = widget.directories.isEmpty;
    final selectedRootCount = _allRoots
        ? widget.directories.length
        : _selectedRootIds.length;
    return AlertDialog(
      title: const Text('Enable collection suggestions'),
      content: SizedBox(
        width: (media.width - 80).clamp(0.0, 620.0).toDouble(),
        height: (media.height - 260).clamp(200.0, 620.0).toDouble(),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text(
                'Nothing runs until you confirm. Analysis runs on this device and uses only profile-visible files. Every suggestion stays reviewable and must be approved by you.',
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _subjectsEnabled,
                onChanged: _subjectsSupported
                    ? (value) =>
                          setState(() => _subjectsEnabled = value ?? false)
                    : null,
                title: const Text('Subjects and scenes'),
                subtitle: Text(
                  _subjectsSupported
                      ? 'Use on-device image labels to propose reviewable collections.'
                      : 'Unavailable outside macOS.',
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _peopleEnabled,
                onChanged: _peopleSupported
                    ? (value) => setState(() => _peopleEnabled = value ?? false)
                    : null,
                title: const Text('People in photos'),
                subtitle: Text(
                  _peopleSupported
                      ? 'Group detected faces for explicit review.'
                      : widget.peopleCapabilities.supported
                      ? 'Waiting for the native feasibility gate to pass.'
                      : widget.peopleCapabilities.unsupportedReason ??
                            'Bundled offline face models are unavailable on this build.',
                ),
              ),
              const Divider(),
              Text(
                'Files to include · $selectedRootCount ${selectedRootCount == 1 ? 'root' : 'roots'}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              RadioGroup<bool>(
                groupValue: _allRoots,
                onChanged: (value) {
                  if (value == null) {
                    return;
                  }
                  setState(() {
                    _allRoots = value;
                    if (!_allRoots && _selectedRootIds.isEmpty) {
                      _selectedRootIds.addAll(
                        widget.directories.map((directory) => directory.id),
                      );
                    }
                  });
                },
                child: Column(
                  children: <Widget>[
                    RadioListTile<bool>(
                      contentPadding: EdgeInsets.zero,
                      value: true,
                      title: const Text('All profile-visible roots'),
                      dense: true,
                    ),
                    RadioListTile<bool>(
                      contentPadding: EdgeInsets.zero,
                      value: false,
                      title: const Text('Choose roots'),
                      dense: true,
                    ),
                  ],
                ),
              ),
              if (noRoots)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text('Add a library folder before enabling analysis.'),
                ),
              if (!_allRoots)
                SizedBox(
                  height: 160,
                  child: ListView.builder(
                    itemCount: widget.directories.length,
                    itemBuilder: (context, index) {
                      final directory = widget.directories[index];
                      return CheckboxListTile(
                        contentPadding: const EdgeInsets.only(left: 8),
                        dense: true,
                        value: _selectedRootIds.contains(directory.id),
                        onChanged: (value) => setState(() {
                          if (value ?? false) {
                            _selectedRootIds.add(directory.id);
                          } else {
                            _selectedRootIds.remove(directory.id);
                          }
                        }),
                        title: Text(
                          directory.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          directory.path,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    },
                  ),
                ),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _starting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: !_canStart || _starting ? null : _start,
          child: _starting
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Enable and start'),
        ),
      ],
    );
  }

  bool get _canStart =>
      (_subjectsEnabled || _peopleEnabled) &&
      (_allRoots ? widget.directories.isNotEmpty : _selectedRootIds.isNotEmpty);

  Future<void> _start() async {
    setState(() {
      _starting = true;
      _error = null;
    });
    final selection = CollectionAnalysisSelection(
      subjectsEnabled: _subjectsEnabled,
      peopleEnabled: _peopleEnabled,
      rootDirectoryIds: _allRoots
          ? const <String>[]
          : _selectedRootIds.toList(growable: false),
    );
    try {
      await widget.onStart(selection);
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not start analysis: $error');
      }
    } finally {
      if (mounted) {
        setState(() => _starting = false);
      }
    }
  }
}
