import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/models/media_lookup_mode.dart';
import 'package:media_fast_view/core/models/video_frame_lookup_precision.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/image_lookup_history_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/isar/image_lookup_history_collection.dart';
import 'package:media_fast_view/features/duplicates/data/repositories/image_lookup_history_repository_impl.dart';
import 'package:media_fast_view/features/duplicates/data/services/image_lookup_session_serializer.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_candidate.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_sensitivity.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_match.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_preparation_summary.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_query.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_result.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_session.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_source.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_verification_summary.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/matched_video_frame.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_frame_presentation_time.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_preparation_failure.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

class _FakeHistoryDataSource implements ImageLookupHistoryDataSource {
  final Map<String, ImageLookupHistoryCollection> rows =
      <String, ImageLookupHistoryCollection>{};

  @override
  Future<void> clearProfile(String profileId) async {
    rows.removeWhere((_, row) => row.profileId == profileId);
  }

  @override
  Future<void> delete(String sessionId) async {
    rows.remove(sessionId);
  }

  @override
  Future<List<ImageLookupHistoryCollection>> getForProfile(
    String profileId,
  ) async {
    final scoped = rows.values
        .where((row) => row.profileId == profileId)
        .toList(growable: false);
    scoped.sort((first, second) => second.createdAt.compareTo(first.createdAt));
    return scoped;
  }

  @override
  Future<void> put(ImageLookupHistoryCollection session) async {
    rows[session.sessionId] = session;
  }
}

ImageLookupSession _session(
  String id, {
  String profileId = 'profile-a',
  int day = 1,
  MediaType mediaType = MediaType.image,
  MediaLookupMode lookupMode = MediaLookupMode.mediaMatches,
  VideoFrameLookupPrecision lookupPrecision =
      VideoFrameLookupPrecision.standard,
  double? visionDistance,
  ImageLookupPreparationSummary? preparationSummary,
  ImageLookupVerificationSummary? verificationSummary,
}) {
  final extension = mediaType == MediaType.video ? 'mov' : 'jpg';
  final source = ImageLookupSource(
    path: '/queries/$id.$extension',
    name: '$id.$extension',
    size: 123,
    lastModified: DateTime(2024, 1, day),
    mediaType: mediaType,
    bookmarkData: 'bookmark-$id',
  );
  final media = MediaEntity(
    id: 'media-$id',
    path: '/library/$id.$extension',
    name: '$id.$extension',
    type: mediaType,
    size: 456,
    lastModified: DateTime(2024, 1, day),
    tagIds: const <String>['tag'],
    directoryId: 'directory',
  );
  return ImageLookupSession(
    id: id,
    profileId: profileId,
    createdAt: DateTime(2024, 1, day),
    sensitivity: DuplicateSensitivity.balanced,
    lookupMode: lookupMode,
    lookupPrecision: lookupPrecision,
    hasPartialCoverage: true,
    searchedLibraryImages: 42,
    preparationSummary: preparationSummary,
    verificationSummary: verificationSummary,
    results: <ImageLookupResult>[
      ImageLookupResult(
        source: source,
        query: ImageLookupQuery(
          source: source,
          hash: 7,
          width: 800,
          height: 600,
        ),
        matches: <ImageLookupMatch>[
          ImageLookupMatch(
            candidate: DuplicateCandidate(
              media: media,
              width: 400,
              height: 300,
              hash: 3,
            ),
            distance: 1,
            visionDistance: visionDistance,
            matchedVideoFrame: lookupMode == MediaLookupMode.videoFromFrame
                ? const MatchedVideoFrame(
                    positionPercent: 30,
                    timestamp: Duration(seconds: 42),
                    presentationTime: VideoFramePresentationTime(
                      value: 1260000,
                      timescale: 30000,
                    ),
                  )
                : null,
          ),
        ],
      ),
    ],
  );
}

void main() {
  test('serializer preserves diagnostic summaries and legacy omissions', () {
    const serializer = ImageLookupSessionSerializer();
    final failure = VideoPreparationFailureSummary(
      mediaId: 'video-1',
      path: '/library/video-1.mp4',
      name: 'video-1.mp4',
      pipeline: VideoPreparationPipeline.standard,
      stage: VideoPreparationStage.chunkPersistence,
      sourceFingerprint: 'fingerprint-1',
      attemptedAt: DateTime(2026, 1, 2),
      frameCount: 17,
      lastTimestamp: const Duration(seconds: 23),
      explanation: 'The index could not be saved.',
      nativeErrorDomain: 'AVFoundation',
      nativeErrorCode: -11829,
      underlyingErrorDomain: 'NSOSStatusErrorDomain',
      underlyingErrorCode: -12848,
      underlyingErrorMessage: 'The media could not be opened.',
      details: '{"assetStatus":"failed"}',
      previouslyFailed: true,
    );
    final original = _session(
      'diagnostics',
      preparationSummary: ImageLookupPreparationSummary(
        totalItemCount: 4,
        failedItemCount: 2,
        excludedFailureCount: 1,
        storageWarning: 'Diagnostic storage is unavailable.',
        failures: <VideoPreparationFailureSummary>[failure],
      ),
    );

    final decoded = serializer.decode(serializer.encode(original));
    final summary = decoded.preparationSummary!;
    expect(summary.excludedFailureCount, 1);
    expect(summary.storageWarning, 'Diagnostic storage is unavailable.');
    expect(summary.failures, hasLength(1));
    expect(summary.failures.single.mediaId, 'video-1');
    expect(
      summary.failures.single.stage,
      VideoPreparationStage.chunkPersistence,
    );
    expect(summary.failures.single.frameCount, 17);
    expect(summary.failures.single.nativeErrorCode, -11829);
    expect(
      summary.failures.single.underlyingErrorDomain,
      'NSOSStatusErrorDomain',
    );
    expect(summary.failures.single.underlyingErrorCode, -12848);
    expect(
      summary.failures.single.underlyingErrorMessage,
      'The media could not be opened.',
    );
    expect(summary.failures.single.details, '{"assetStatus":"failed"}');
    expect(summary.failures.single.previouslyFailed, isTrue);

    final legacyJson = Map<String, dynamic>.from(
      jsonDecode(serializer.encode(original)) as Map<dynamic, dynamic>,
    );
    final legacySummary =
        Map<String, dynamic>.from(
            legacyJson['preparationSummary'] as Map<dynamic, dynamic>,
          )
          ..remove('failures')
          ..remove('excludedFailureCount')
          ..remove('storageWarning');
    legacyJson['preparationSummary'] = legacySummary;
    final legacy = serializer.decode(jsonEncode(legacyJson));
    expect(legacy.preparationSummary!.failures, isEmpty);
    expect(legacy.preparationSummary!.excludedFailureCount, 0);
    expect(legacy.preparationSummary!.storageWarning, isNull);
  });

  test('serializer preserves the lookup snapshot and bookmark', () {
    const serializer = ImageLookupSessionSerializer();
    final original = _session(
      'session',
      mediaType: MediaType.video,
      lookupMode: MediaLookupMode.videoFromFrame,
      lookupPrecision: VideoFrameLookupPrecision.maximum,
      visionDistance: 0.25,
      preparationSummary: const ImageLookupPreparationSummary(
        totalItemCount: 12,
        failedItemCount: 2,
        wasSkipped: true,
      ),
      verificationSummary: const ImageLookupVerificationSummary(
        eligibleVideoCount: 20,
        verifiedVideoCount: 7,
        failedVideoCount: 2,
        invalidIndexVideoCount: 1,
        stopped: true,
        candidatePolicyVersion: 1,
      ),
    );

    final decoded = serializer.decode(serializer.encode(original));

    expect(decoded.id, original.id);
    expect(decoded.profileId, original.profileId);
    expect(decoded.hasPartialCoverage, isTrue);
    expect(decoded.searchedLibraryImages, 42);
    expect(decoded.preparationSummary?.totalItemCount, 12);
    expect(decoded.preparationSummary?.failedItemCount, 2);
    expect(decoded.preparationSummary?.wasSkipped, isTrue);
    expect(decoded.lookupMode, MediaLookupMode.videoFromFrame);
    expect(decoded.lookupPrecision, VideoFrameLookupPrecision.maximum);
    expect(decoded.verificationSummary?.eligibleVideoCount, 20);
    expect(decoded.verificationSummary?.verifiedVideoCount, 7);
    expect(decoded.verificationSummary?.failedVideoCount, 2);
    expect(decoded.verificationSummary?.invalidIndexVideoCount, 1);
    expect(decoded.verificationSummary?.stopped, isTrue);
    expect(decoded.results.single.source.bookmarkData, 'bookmark-session');
    expect(decoded.results.single.source.mediaType, MediaType.video);
    expect(
      decoded.results.single.matches.single.candidate.media.type,
      MediaType.video,
    );
    expect(decoded.results.single.query!.hash, 7);
    expect(decoded.results.single.matches.single.distance, 1);
    expect(
      decoded.results.single.matches.single.visionDistance,
      closeTo(0.25, 0.0001),
    );
    expect(
      decoded.results.single.matches.single.matchedVideoFrame?.positionPercent,
      30,
    );
    expect(
      decoded.results.single.matches.single.matchedVideoFrame?.timestamp,
      const Duration(seconds: 42),
    );
    expect(
      decoded.results.single.matches.single.matchedVideoFrame?.presentationTime,
      const VideoFramePresentationTime(value: 1260000, timescale: 30000),
    );
    expect(
      decoded.results.single.matches.single.candidate.media.tagIds,
      const <String>['tag'],
    );
  });

  test('legacy snapshots default precision and Vision score safely', () {
    const serializer = ImageLookupSessionSerializer();
    final json = Map<String, dynamic>.from(
      jsonDecode(serializer.encode(_session('legacy-precision'))) as Map,
    )..remove('lookupPrecision');

    final decoded = serializer.decode(jsonEncode(json));

    expect(decoded.lookupPrecision, VideoFrameLookupPrecision.standard);
    expect(decoded.results.single.matches.single.visionDistance, isNull);
  });

  test('legacy snapshots without verification summary remain compatible', () {
    const serializer = ImageLookupSessionSerializer();
    final json = Map<String, dynamic>.from(
      jsonDecode(serializer.encode(_session('legacy-summary'))) as Map,
    )..remove('verificationSummary');

    final decoded = serializer.decode(jsonEncode(json));

    expect(decoded.verificationSummary, isNull);
    expect(decoded.hasStoppedVerification, isFalse);
  });

  test('legacy snapshots without preparation summary remain compatible', () {
    const serializer = ImageLookupSessionSerializer();
    final json = Map<String, dynamic>.from(
      jsonDecode(serializer.encode(_session('legacy-preparation'))) as Map,
    )..remove('preparationSummary');

    final decoded = serializer.decode(jsonEncode(json));

    expect(decoded.preparationSummary, isNull);
    expect(decoded.preparationFailureCount, 0);
  });

  test('serializer defaults legacy snapshots to media matches', () {
    const serializer = ImageLookupSessionSerializer();
    final json = Map<String, dynamic>.from(
      jsonDecode(serializer.encode(_session('legacy'))) as Map,
    )..remove('lookupMode');

    final decoded = serializer.decode(jsonEncode(json));

    expect(decoded.lookupMode, MediaLookupMode.mediaMatches);
    expect(decoded.results.single.matches.single.matchedVideoFrame, isNull);
  });

  test('repository retains only the newest ten sessions per profile', () async {
    final dataSource = _FakeHistoryDataSource();
    final repository = ImageLookupHistoryRepositoryImpl(dataSource);

    for (var day = 1; day <= 11; day++) {
      await repository.save(_session('session-$day', day: day));
    }
    await repository.save(
      _session('other-profile', profileId: 'profile-b', day: 1),
    );

    final profileA = await repository.load('profile-a');
    final profileB = await repository.load('profile-b');

    expect(profileA, hasLength(10));
    expect(profileA.first.id, 'session-11');
    expect(profileA.map((session) => session.id), isNot(contains('session-1')));
    expect(profileB.single.id, 'other-profile');
  });

  test('delete and clear affect only their intended history', () async {
    final dataSource = _FakeHistoryDataSource();
    final repository = ImageLookupHistoryRepositoryImpl(dataSource);
    await repository.save(_session('one'));
    await repository.save(_session('two'));
    await repository.save(_session('other', profileId: 'profile-b'));

    await repository.delete('one');
    expect((await repository.load('profile-a')).single.id, 'two');

    await repository.clear('profile-a');
    expect(await repository.load('profile-a'), isEmpty);
    expect((await repository.load('profile-b')).single.id, 'other');
  });
}
