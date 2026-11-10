import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import 'package:media_fast_view/features/full_screen/domain/use_cases/load_media_for_viewing_use_case.dart';
import 'package:media_fast_view/core/services/bookmark_service.dart';
import 'package:media_fast_view/core/services/permission_service.dart';
import 'package:media_fast_view/features/media_library/data/data_sources/filesystem_media_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_data_source.dart';
import 'package:media_fast_view/features/media_library/data/models/media_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

import 'load_media_for_viewing_use_case_test.mocks.dart';

@GenerateMocks([IsarMediaDataSource])
class _StubFilesystemMediaDataSource extends FilesystemMediaDataSource {
  _StubFilesystemMediaDataSource(
    super.bookmarkService,
    super.permissionService, {
    required this.mediaToReturn,
    PermissionValidationResult? validationResult,
    this.scanError,
  }) : _validationResult =
           validationResult ??
           const PermissionValidationResult(
             canAccess: true,
             requiresRecovery: false,
           );

  final List<MediaModel> mediaToReturn;
  final PermissionValidationResult _validationResult;
  final Object? scanError;

  String? lastValidatePath;
  String? lastValidateBookmark;
  String? lastScanPath;
  String? lastScanDirectoryId;
  String? lastScanBookmark;
  int validateCalls = 0;
  int scanCalls = 0;

  @override
  Future<PermissionValidationResult> validateDirectoryAccess(
    String directoryPath, {
    String? bookmarkData,
  }) async {
    validateCalls++;
    lastValidatePath = directoryPath;
    lastValidateBookmark = bookmarkData;
    return _validationResult;
  }

  @override
  Future<List<MediaModel>> scanMediaForDirectory(
    String directoryPath,
    String directoryId, {
    String? bookmarkData,
  }) async {
    scanCalls++;
    lastScanPath = directoryPath;
    lastScanDirectoryId = directoryId;
    lastScanBookmark = bookmarkData;
    final error = scanError;
    if (error != null) {
      throw error;
    }
    return mediaToReturn;
  }
}

MediaModel _model(
  String id, {
  List<String> tagIds = const <String>[],
  String directoryId = 'directory-1',
}) {
  return MediaModel(
    id: id,
    path: '/tmp/$id.jpg',
    name: '$id.jpg',
    type: MediaType.image,
    size: 1024,
    lastModified: DateTime(2024, 1, 1),
    directoryId: directoryId,
    tagIds: tagIds,
  );
}

void main() {
  group('LoadMediaForViewingUseCase', () {
    late MockIsarMediaDataSource mediaDataSource;

    setUp(() {
      mediaDataSource = MockIsarMediaDataSource();
    });

    LoadMediaForViewingUseCase useCaseWith(
      _StubFilesystemMediaDataSource filesystem,
    ) {
      return LoadMediaForViewingUseCase(
        mediaDataSource,
        filesystemDataSourceFactory: (bookmarkService, permissionService) =>
            filesystem,
      );
    }

    test('preserves persisted tag assignments when scanning media', () async {
      const directoryId = 'directory-1';
      final scannedModel = _model('media-1', directoryId: directoryId);
      final persistedModel = scannedModel.copyWith(tagIds: const ['tag-a']);

      when(
        mediaDataSource.getMediaForDirectory(directoryId),
      ).thenAnswer((_) async => [persistedModel]);
      when(mediaDataSource.upsertMedia(any)).thenAnswer((_) async {});

      final filesystem = _StubFilesystemMediaDataSource(
        // ignore: invalid_use_of_visible_for_testing_member
        BookmarkService.instance,
        PermissionService(),
        mediaToReturn: [scannedModel],
      );
      final useCase = useCaseWith(filesystem);

      final result = await useCase('/tmp', directoryId);

      verify(mediaDataSource.getMediaForDirectory(directoryId)).called(1);
      final capturedModels =
          verify(mediaDataSource.upsertMedia(captureAny)).captured.single
              as List<MediaModel>;

      expect(result, hasLength(1));
      expect(result.first.tagIds, ['tag-a']);
      expect(capturedModels, hasLength(1));
      expect(capturedModels.first.tagIds, ['tag-a']);
    });

    test('merges new scan tags with persisted tags', () async {
      const directoryId = 'directory-1';
      final scannedModel = _model(
        'media-1',
        directoryId: directoryId,
        tagIds: const ['fresh-tag'],
      );
      final persistedModel = scannedModel.copyWith(tagIds: const ['saved-tag']);

      when(
        mediaDataSource.getMediaForDirectory(directoryId),
      ).thenAnswer((_) async => [persistedModel]);
      when(mediaDataSource.upsertMedia(any)).thenAnswer((_) async {});

      final filesystem = _StubFilesystemMediaDataSource(
        // ignore: invalid_use_of_visible_for_testing_member
        BookmarkService.instance,
        PermissionService(),
        mediaToReturn: [scannedModel],
      );
      final useCase = useCaseWith(filesystem);

      final result = await useCase('/tmp', directoryId);

      final capturedModels =
          verify(mediaDataSource.upsertMedia(captureAny)).captured.single
              as List<MediaModel>;

      expect(result, hasLength(1));
      expect(result.first.tagIds, ['fresh-tag', 'saved-tag']);
      expect(capturedModels, hasLength(1));
      expect(capturedModels.first.tagIds, ['fresh-tag', 'saved-tag']);
    });

    test('deduplicates overlapping tags preserving scan order', () async {
      const directoryId = 'directory-1';
      final scanned = _model(
        'media-1',
        directoryId: directoryId,
        tagIds: const ['fresh', 'shared'],
      );
      final persisted = _model(
        'media-1',
        directoryId: directoryId,
        tagIds: const ['shared', 'saved', 'shared'],
      );

      when(
        mediaDataSource.getMediaForDirectory(directoryId),
      ).thenAnswer((_) async => [persisted]);
      when(mediaDataSource.upsertMedia(any)).thenAnswer((_) async {});

      final filesystem = _StubFilesystemMediaDataSource(
        // ignore: invalid_use_of_visible_for_testing_member
        BookmarkService.instance,
        PermissionService(),
        mediaToReturn: [scanned],
      );
      final result = await useCaseWith(filesystem)('/tmp', directoryId);

      expect(result.single.tagIds, ['fresh', 'shared', 'saved']);
      final captured =
          verify(mediaDataSource.upsertMedia(captureAny)).captured.single
              as List<MediaModel>;
      expect(captured.single.tagIds, ['fresh', 'shared', 'saved']);
    });

    test(
      'keeps duplicate scan tags stable while appending persisted',
      () async {
        const directoryId = 'directory-1';
        final scanned = _model(
          'media-1',
          directoryId: directoryId,
          tagIds: const ['kept', 'kept'],
        );
        final persisted = _model(
          'media-1',
          directoryId: directoryId,
          tagIds: const ['saved'],
        );

        when(
          mediaDataSource.getMediaForDirectory(directoryId),
        ).thenAnswer((_) async => [persisted]);
        when(mediaDataSource.upsertMedia(any)).thenAnswer((_) async {});

        final filesystem = _StubFilesystemMediaDataSource(
          // ignore: invalid_use_of_visible_for_testing_member
          BookmarkService.instance,
          PermissionService(),
          mediaToReturn: [scanned],
        );
        final result = await useCaseWith(filesystem)('/tmp', directoryId);

        expect(result.single.tagIds, ['kept', 'kept', 'saved']);
      },
    );

    test('forwards bookmark data to validation and scan', () async {
      const directoryId = 'directory-1';
      final scanned = _model('media-1', directoryId: directoryId);

      when(
        mediaDataSource.getMediaForDirectory(directoryId),
      ).thenAnswer((_) async => const <MediaModel>[]);
      when(mediaDataSource.upsertMedia(any)).thenAnswer((_) async {});

      final filesystem = _StubFilesystemMediaDataSource(
        // ignore: invalid_use_of_visible_for_testing_member
        BookmarkService.instance,
        PermissionService(),
        mediaToReturn: [scanned],
      );
      final result = await useCaseWith(filesystem)(
        '/tmp',
        directoryId,
        bookmarkData: 'bookmark-1',
      );

      expect(result, hasLength(1));
      expect(filesystem.validateCalls, 1);
      expect(filesystem.lastValidatePath, '/tmp');
      expect(filesystem.lastValidateBookmark, 'bookmark-1');
      expect(filesystem.scanCalls, 1);
      expect(filesystem.lastScanBookmark, 'bookmark-1');
      expect(filesystem.lastScanDirectoryId, directoryId);
    });

    test('denied access throws without scanning or persisting', () async {
      const directoryId = 'directory-1';
      final filesystem = _StubFilesystemMediaDataSource(
        // ignore: invalid_use_of_visible_for_testing_member
        BookmarkService.instance,
        PermissionService(),
        mediaToReturn: [_model('media-1', directoryId: directoryId)],
        validationResult: const PermissionValidationResult(
          canAccess: false,
          requiresRecovery: true,
          reason: 'bookmark expired',
        ),
      );

      await expectLater(
        useCaseWith(filesystem)('/tmp', directoryId),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('Directory access denied'),
          ),
        ),
      );
      expect(filesystem.scanCalls, 0);
      verifyZeroInteractions(mediaDataSource);
    });

    test('empty scan returns empty without persisting', () async {
      const directoryId = 'directory-1';
      when(
        mediaDataSource.getMediaForDirectory(directoryId),
      ).thenAnswer((_) async => [_model('old', directoryId: directoryId)]);

      final filesystem = _StubFilesystemMediaDataSource(
        // ignore: invalid_use_of_visible_for_testing_member
        BookmarkService.instance,
        PermissionService(),
        mediaToReturn: const <MediaModel>[],
      );
      final result = await useCaseWith(filesystem)('/tmp', directoryId);

      expect(result, isEmpty);
      verify(mediaDataSource.getMediaForDirectory(directoryId)).called(1);
      verifyNever(mediaDataSource.upsertMedia(any));
    });

    test('persistence failure is wrapped, scan failure is wrapped', () async {
      const directoryId = 'directory-1';
      final scanned = _model('media-1', directoryId: directoryId);
      when(
        mediaDataSource.getMediaForDirectory(directoryId),
      ).thenAnswer((_) async => const <MediaModel>[]);
      when(
        mediaDataSource.upsertMedia(any),
      ).thenAnswer((_) async => throw StateError('isar full'));

      final persisting = _StubFilesystemMediaDataSource(
        // ignore: invalid_use_of_visible_for_testing_member
        BookmarkService.instance,
        PermissionService(),
        mediaToReturn: [scanned],
      );
      await expectLater(
        useCaseWith(persisting)('/tmp', directoryId),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('Failed to load media for viewing'),
          ),
        ),
      );

      final failingScan = _StubFilesystemMediaDataSource(
        // ignore: invalid_use_of_visible_for_testing_member
        BookmarkService.instance,
        PermissionService(),
        mediaToReturn: const <MediaModel>[],
        scanError: StateError('disk unreadable'),
      );
      await expectLater(
        useCaseWith(failingScan)('/tmp', directoryId),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('Failed to load media for viewing'),
          ),
        ),
      );
    });
  });
}
