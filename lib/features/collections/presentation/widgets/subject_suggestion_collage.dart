import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:media_fast_view/features/collections/presentation/providers/subject_suggestion_preview_providers.dart';
import 'package:media_fast_view/features/collections/presentation/subject_suggestion_preview_media.dart';
import 'package:media_fast_view/features/media_library/presentation/widgets/directory_thumbnail.dart';

/// Shows a suggestion's first four current matches through the shared collage.
class SubjectSuggestionCollage extends ConsumerWidget {
  const SubjectSuggestionCollage({
    super.key,
    required this.profileId,
    required this.visionLabel,
    required this.recipe,
    required this.rootScopeKey,
    this.directoryPaths = const <String>[],
    this.height = 116,
  });

  final String profileId;
  final String visionLabel;
  final String recipe;
  final String rootScopeKey;
  final List<String> directoryPaths;
  final double? height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = SubjectSuggestionCandidatePageRequest(
      profileId: profileId,
      visionLabel: visionLabel,
      recipe: recipe,
      rootScopeKey: rootScopeKey,
      directoryPaths: directoryPaths,
      limit: 4,
    );
    final page = ref.watch(subjectSuggestionCandidatePageProvider(request));
    return SizedBox(
      height: height,
      width: double.infinity,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: page.when(
          data: (value) {
            final previews = subjectCandidatePreviews(value.items);
            if (previews.isEmpty) {
              return _emptyPreview(context);
            }
            return DirectoryPreviewCollage(
              previews: previews,
              fit: BoxFit.cover,
            );
          },
          loading: () => _emptyPreview(context, loading: true),
          error: (_, __) => _emptyPreview(context, error: true),
        ),
      ),
    );
  }

  Widget _emptyPreview(
    BuildContext context, {
    bool loading = false,
    bool error = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colorScheme.surfaceContainerHighest,
      child: Center(
        child: loading
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(
                error ? Icons.broken_image_outlined : Icons.photo_outlined,
                color: colorScheme.onSurfaceVariant,
              ),
      ),
    );
  }
}
