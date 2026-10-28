import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_grouping_rules.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';

void main() {
  test(
    'named matches use strong and possible bands with the required margin',
    () {
      final strong = classifyNamedPersonMatch(
        similarityByPerson: const <String, double>{'alex': 0.60},
        differentPeoplePairs: const <(String, String)>{},
        rejectedPersonIds: const <String>{},
      );
      expect(strong?.personCollectionId, 'alex');
      expect(strong?.confidence, PeopleSuggestionConfidence.strong);

      final possible = classifyNamedPersonMatch(
        similarityByPerson: const <String, double>{'alex': 0.40},
        differentPeoplePairs: const <(String, String)>{},
        rejectedPersonIds: const <String>{},
      );
      expect(possible?.confidence, PeopleSuggestionConfidence.possible);

      expect(
        classifyNamedPersonMatch(
          similarityByPerson: const <String, double>{'alex': 0.362},
          differentPeoplePairs: const <(String, String)>{},
          rejectedPersonIds: const <String>{},
        ),
        isNull,
      );
      expect(
        classifyNamedPersonMatch(
          similarityByPerson: const <String, double>{
            'alex': 0.60,
            'sam': 0.521,
          },
          differentPeoplePairs: const <(String, String)>{},
          rejectedPersonIds: const <String>{},
        ),
        isNull,
      );
    },
  );

  test(
    'explicit person separation and rejection override nearest candidates',
    () {
      expect(
        classifyNamedPersonMatch(
          similarityByPerson: const <String, double>{'alex': 0.70, 'sam': 0.58},
          differentPeoplePairs: const <(String, String)>{('alex', 'sam')},
          rejectedPersonIds: const <String>{},
        ),
        isNull,
      );

      final match = classifyNamedPersonMatch(
        similarityByPerson: const <String, double>{
          'rejected-alex': 0.80,
          'sam': 0.50,
        },
        differentPeoplePairs: const <(String, String)>{},
        rejectedPersonIds: const <String>{'rejected-alex'},
      );
      expect(match?.personCollectionId, 'sam');
    },
  );

  test(
    'confirmed exemplars are capped, cross-photo, and descriptor-diverse',
    () {
      final duplicate = _descriptor(1, 0);
      final distinct = _descriptor(0, 1);
      final anchors = <FaceAnchor>[
        _anchor('one', 'photo-1'),
        _anchor('duplicate', 'photo-2'),
        _anchor('same-photo', 'photo-1'),
        _anchor('distinct', 'photo-3'),
        _anchor('fifth', 'photo-4'),
        _anchor('sixth', 'photo-5'),
      ];
      final selected = selectDiverseConfirmedExemplars(
        anchors: anchors,
        descriptorsByAnchorId: <String, Float32List>{
          'one': duplicate,
          'duplicate': duplicate,
          'same-photo': distinct,
          'distinct': distinct,
          'fifth': _descriptor(-1, 0),
          'sixth': _descriptor(0, -1),
        },
        maximum: 5,
      );

      expect(selected.map((anchor) => anchor.id), <String>[
        'one',
        'distinct',
        'fifth',
        'sixth',
      ]);
      expect(selected.map((anchor) => anchor.mediaId).toSet(), hasLength(4));
    },
  );
}

FaceAnchor _anchor(String id, String mediaId) => FaceAnchor(
  id: id,
  profileId: 'profile-a',
  assetId: 'asset-$mediaId',
  mediaId: mediaId,
  path: '/$mediaId.jpg',
  revision: 'revision-1',
  modelVersion: 'model-1',
  left: 0.2,
  top: 0.2,
  width: 0.2,
  height: 0.2,
  createdAt: DateTime.utc(2026),
);

Float32List _descriptor(double first, double second) {
  final values = Float32List(128);
  values[0] = first;
  values[1] = second;
  return values;
}
