import 'package:flutter_test/flutter_test.dart';

import 'package:media_fast_view/features/media_library/domain/entities/tag_entity.dart';
import 'package:media_fast_view/features/tagging/presentation/states/tag_state.dart';

TagEntity _tag(String id, {String name = 'Tag', int color = 0xFF2196F3}) =>
    TagEntity(
      id: id,
      name: name,
      color: color,
      createdAt: DateTime(2024, 1, 1),
    );

void main() {
  group('TagLoaded equality and hashCode', () {
    test('separately constructed equal states are interchangeable', () {
      final first = TagLoaded([_tag('t1'), _tag('t2')]);
      // Distinct list, distinct entity instances, same content.
      final second = TagLoaded([
        _tag('t1', name: 'Renamed elsewhere'),
        _tag('t2'),
      ]);

      // TagEntity equality is id-based, so these hold the same content.
      expect(first, equals(second));
      expect(first.hashCode, equals(second.hashCode));
    });

    test('equal states share Set membership and Map lookup', () {
      final first = TagLoaded([_tag('t1'), _tag('t2')]);
      final second = TagLoaded([_tag('t1'), _tag('t2')]);

      expect({first}.contains(second), isTrue);
      expect({first: 'loaded'}[second], equals('loaded'));
    });

    test('order, length, and content distinguish states', () {
      final base = TagLoaded([_tag('t1'), _tag('t2')]);

      expect(base == TagLoaded([_tag('t2'), _tag('t1')]), isFalse);
      expect(base == TagLoaded([_tag('t1')]), isFalse);
      expect(base == TagLoaded([_tag('t1'), _tag('t3')]), isFalse);
      expect(base == const TagLoading(), isFalse);
    });

    test('empty lists compare equal with matching hashCodes', () {
      expect(const TagLoaded([]), equals(const TagLoaded([])));
      expect(
        const TagLoaded([]).hashCode,
        equals(const TagLoaded([]).hashCode),
      );
    });
  });

  group('other tag states', () {
    test('TagError matches on message', () {
      expect(const TagError('boom'), equals(const TagError('boom')));
      expect(
        const TagError('boom').hashCode,
        equals(const TagError('boom').hashCode),
      );
      expect(const TagError('boom') == const TagError('bam'), isFalse);
    });

    test('TagLoading and TagEmpty have value equality', () {
      expect(const TagLoading(), equals(const TagLoading()));
      expect(const TagEmpty(), equals(const TagEmpty()));
      expect(const TagLoading() == const TagEmpty(), isFalse);
    });
  });
}
