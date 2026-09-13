import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/data/services/image_lookup_session_serializer.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_sensitivity.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_result.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_session.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_source.dart';

void main() {
  test(
    'serializes link metadata and keeps legacy source payloads nullable',
    () {
      const serializer = ImageLookupSessionSerializer();
      final source = ImageLookupSource(
        path: '/managed/profile/asset.asset',
        name: 'asset.asset',
        size: 12,
        lastModified: DateTime(2026, 1, 1),
        originalUrl: 'https://cdn.example/image?sig=a&x=1',
        cachedAssetId: 'asset-id-1234',
      );
      final session = ImageLookupSession(
        id: 'session',
        profileId: 'profile',
        createdAt: DateTime(2026, 1, 1),
        sensitivity: DuplicateSensitivity.balanced,
        results: <ImageLookupResult>[
          ImageLookupResult(source: source, matches: const []),
        ],
        hasPartialCoverage: false,
        searchedLibraryImages: 0,
      );

      final decoded = serializer.decode(serializer.encode(session));
      expect(decoded.results.single.source.originalUrl, source.originalUrl);
      expect(decoded.results.single.source.cachedAssetId, source.cachedAssetId);

      final legacyJson = Map<String, dynamic>.from(
        jsonDecode(serializer.encode(session)) as Map<dynamic, dynamic>,
      );
      final sourceJson =
          Map<String, dynamic>.from(
              (legacyJson['results'] as List<dynamic>).single['source']
                  as Map<dynamic, dynamic>,
            )
            ..remove('originalUrl')
            ..remove('cachedAssetId');
      (legacyJson['results'] as List<dynamic>).single['source'] = sourceJson;
      final legacySource = serializer
          .decode(jsonEncode(legacyJson))
          .results
          .single
          .source;
      expect(legacySource.originalUrl, isNull);
      expect(legacySource.cachedAssetId, isNull);
      expect(legacySource.path, source.path);
    },
  );
}
