import 'package:isar/isar.dart';

import 'package:media_fast_view/core/services/isar_id.dart';

part 'people_group_review_decision_record.g.dart';

/// Durable user rejection of a particular pair of face anchors.
@collection
class PeopleGroupReviewDecisionRecord {
  PeopleGroupReviewDecisionRecord({
    required this.decisionKey,
    required this.profileId,
    required this.suggestionId,
    required this.firstAnchorId,
    required this.secondAnchorId,
    required this.dismissedAt,
  });

  Id get id => isarIdFromKey('people-group-review:$decisionKey');
  set id(Id value) {}

  @Index(unique: true, replace: true, type: IndexType.hash)
  String decisionKey;

  @Index()
  String profileId;

  String suggestionId;
  String firstAnchorId;
  String secondAnchorId;
  DateTime dismissedAt;
}
