import 'package:flutter/material.dart';

import '../../duplicates/domain/entities/image_lookup_source.dart';
import '../../media_library/domain/entities/media_entity.dart';
import '../domain/entities/similar_media_source.dart';
import 'screens/similar_media_screen.dart';

/// Opens similarity search with the selected library item or the file chooser.
Future<void> openSimilarMediaSearch(
  BuildContext context, {
  MediaEntity? media,
  Duration? sourceTimestamp,
}) async {
  final source = media == null
      ? null
      : SimilarMediaSource(
          media: ImageLookupSource(
            path: media.path,
            name: media.name,
            size: media.size,
            lastModified: media.lastModified,
            mediaType: media.type,
            bookmarkData: media.bookmarkData,
          ),
          timestampMs: sourceTimestamp?.inMilliseconds,
        );
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => SimilarMediaScreen(initialSource: source),
    ),
  );
}
