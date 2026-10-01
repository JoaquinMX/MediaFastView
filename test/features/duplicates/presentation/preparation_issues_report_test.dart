import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_scan_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_preparation_summary.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_preparation_failure.dart';
import 'package:media_fast_view/features/duplicates/presentation/models/preparation_issue_view_data.dart';
import 'package:media_fast_view/features/duplicates/presentation/widgets/preparation_issues_report.dart';

VideoPreparationFailure _failure({
  required String id,
  bool previouslyFailed = false,
  String? underlyingErrorDomain,
  int? underlyingErrorCode,
  String? underlyingErrorMessage,
  String? details,
}) {
  return VideoPreparationFailure(
    mediaId: id,
    path: '/Library/$id.mp4',
    name: '$id.mp4',
    pipeline: VideoPreparationPipeline.standard,
    stage: VideoPreparationStage.opening,
    sourceFingerprint: 'fingerprint-$id',
    attemptedAt: DateTime(2026, 1, 2, 3, 4),
    explanation: 'The video reader could not open this file.',
    frameCount: 3,
    lastTimestamp: const Duration(seconds: 4),
    nativeErrorDomain: 'AVFoundation',
    nativeErrorCode: -11829,
    underlyingErrorDomain: underlyingErrorDomain,
    underlyingErrorCode: underlyingErrorCode,
    underlyingErrorMessage: underlyingErrorMessage,
    details: details,
    previouslyFailed: previouslyFailed,
  );
}

void main() {
  testWidgets('report shows complete failure details and recovery actions', (
    tester,
  ) async {
    final first = _failure(id: 'new-video');
    final second = _failure(id: 'old-video', previouslyFailed: true);
    final data = PreparationIssuesViewData.fromProgress(
      DuplicateScanProgress(
        processed: 2,
        total: 2,
        failed: 2,
        failures: <VideoPreparationFailure>[first, second],
        previousFailureCount: 1,
        excludedFailureCount: 1,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PreparationIssuesReport(data: data)),
      ),
    );

    expect(find.text('Preparation issues'), findsOneWidget);
    expect(
      find.textContaining(
        '1 new failure · 1 previously failed and not retried',
      ),
      findsOneWidget,
    );
    expect(find.text('new-video.mp4'), findsOneWidget);
    expect(find.text('/Library/new-video.mp4'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -420));
    await tester.pump();
    expect(find.text('old-video.mp4'), findsOneWidget);
    expect(find.text('New failure'), findsOneWidget);
    expect(find.text('Previously failed'), findsOneWidget);
    expect(find.text('Go to directory'), findsNWidgets(2));
    expect(find.text('Copy path'), findsNWidgets(2));
    expect(find.text('Copy diagnostic details'), findsNWidgets(2));
    expect(find.textContaining('AVFoundation'), findsNWidgets(2));
  });

  testWidgets('history report keeps snapshot read only', (tester) async {
    final summary = ImageLookupPreparationSummary(
      failedItemCount: 1,
      excludedFailureCount: 1,
      failures: <VideoPreparationFailureSummary>[
        _failure(id: 'history-video', previouslyFailed: true).toSummary(),
      ],
    );
    final data = PreparationIssuesViewData.fromSummary(
      summary,
      isHistorySnapshot: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PreparationIssuesReport(data: data, onRetry: () {}),
        ),
      ),
    );

    expect(find.text('Retry failed'), findsNothing);
    expect(find.text('history-video.mp4'), findsOneWidget);
    expect(find.text('Previously failed'), findsOneWidget);
  });

  testWidgets('storage warning remains reportable without failures', (
    tester,
  ) async {
    const data = PreparationIssuesViewData(
      storageWarning: 'Diagnostic storage is unavailable.',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PreparationIssuesReport(data: data)),
      ),
    );

    expect(
      find.text(
        'Preparation completed, but diagnostic details could not '
        'be fully saved.',
      ),
      findsOneWidget,
    );
    expect(find.text('Diagnostic storage is unavailable.'), findsOneWidget);
    expect(
      find.text(
        'Retry suppression may not survive an app restart until diagnostic '
        'storage is available again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Preparation diagnostics'), findsNothing);
  });

  testWidgets('report actions copy details and navigate to the directory', (
    tester,
  ) async {
    PreparationIssueViewData? navigatedIssue;
    await tester.binding.setSurfaceSize(const Size(900, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final data = PreparationIssuesViewData.fromProgress(
      DuplicateScanProgress(
        processed: 1,
        total: 1,
        failed: 1,
        failures: <VideoPreparationFailure>[_failure(id: 'action-video')],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PreparationIssuesReport(
            data: data,
            onGoToDirectory: (issue) async => navigatedIssue = issue,
          ),
        ),
      ),
    );

    final goToDirectory = find.widgetWithText(
      OutlinedButton,
      'Go to directory',
    );
    await tester.tap(goToDirectory);
    await tester.pump();
    expect(navigatedIssue?.name, 'action-video.mp4');

    final copyPath = find.widgetWithText(OutlinedButton, 'Copy path');
    await tester.tap(copyPath);
    await tester.pump();
    expect(tester.takeException(), isNull);

    await tester.binding.setSurfaceSize(const Size(320, 760));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('completed-result summary copy keeps native diagnostics', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    String? copiedText;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData' && call.arguments is Map) {
        copiedText =
            (call.arguments as Map<Object?, Object?>)['text'] as String?;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final failure = _failure(
      id: 'completed-result-video',
      underlyingErrorDomain: 'NSOSStatusErrorDomain',
      underlyingErrorCode: -12848,
      underlyingErrorMessage: 'The media could not be opened.',
      details: '{"assetStatus":"failed"}',
    );
    final data = PreparationIssuesViewData.fromSummary(
      ImageLookupPreparationSummary(
        failedItemCount: 1,
        failures: <VideoPreparationFailureSummary>[failure.toSummary()],
      ),
    );
    expect(
      data.issues.single.diagnosticDetails,
      allOf(
        contains('Native error: AVFoundation (-11829)'),
        contains('Underlying error: NSOSStatusErrorDomain (-12848)'),
        contains('Underlying message: The media could not be opened.'),
        contains('Details: {"assetStatus":"failed"}'),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PreparationIssuesReport(data: data)),
      ),
    );
    await tester.pumpAndSettle();

    final copyButton = find.widgetWithText(
      OutlinedButton,
      'Copy diagnostic details',
    );
    await tester.tap(copyButton);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(copiedText, data.issues.single.diagnosticDetails);
  });
}
