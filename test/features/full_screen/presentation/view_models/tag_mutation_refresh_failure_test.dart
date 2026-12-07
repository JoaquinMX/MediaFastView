import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:media_fast_view/core/services/logging_service.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/tagging/domain/entities/tag_entity.dart';
import 'package:media_fast_view/shared/utils/tag_mutation_service.dart';

import '../mocks.dart';

class _LogCapture implements LogOutput {
  final List<String> errors = <String>[];

  @override
  void write(LogLevel level, String message, Map<String, dynamic>? context) {
    if (level == LogLevel.error) {
      errors.add(message);
    }
  }
}

void main() {
  test(
    'background refresh failure is logged without an uncaught error',
    () async {
      final useCase = MockAssignTagUseCase();
      final lookup = MockTagLookup();
      final refresher = MockTagCacheRefresher();
      final gate = Completer<void>();
      final captured = _LogCapture();
      LoggingService.instance.addOutput(captured);
      addTearDown(() => LoggingService.instance.removeOutput(captured));
      final tag = TagEntity(
        id: 'tag',
        name: 'Tag',
        color: 0,
        createdAt: DateTime(2024),
      );
      final media = MediaEntity(
        id: 'media',
        path: '/media',
        name: 'media',
        type: MediaType.image,
        size: 0,
        lastModified: DateTime(2024),
        tagIds: const [],
        directoryId: 'dir',
      );
      when(useCase.assignTagToMedia('media', tag)).thenAnswer((_) async {});
      when(lookup.getTagsByIds(any)).thenAnswer((_) async => <TagEntity>[tag]);
      when(lookup.refresh()).thenAnswer((_) => gate.future);
      when(refresher.refresh()).thenAnswer((_) async {});
      final service = TagMutationService(
        assignTagUseCase: useCase,
        tagLookup: lookup,
        tagCacheRefresher: refresher,
      );
      final result = await service.toggleTagForMedia(media, tag);
      expect(result.updatedMedia!.tagIds, <String>['tag']);
      gate.completeError(StateError('refresh failed'));
      await Future<void>.delayed(Duration.zero);
      expect(captured.errors, contains(contains('Tag cache refresh failed')));
    },
  );
}
