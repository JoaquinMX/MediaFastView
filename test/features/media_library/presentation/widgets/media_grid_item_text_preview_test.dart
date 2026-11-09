import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/constants/ui_constants.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/presentation/widgets/media_grid_item.dart';
import 'package:visibility_detector/visibility_detector.dart';

MediaEntity _textMedia({
  required String path,
  required int size,
  required DateTime lastModified,
  String? bookmarkData,
}) {
  return MediaEntity(
    id: 'text-item',
    path: path,
    name: 'notes.txt',
    type: MediaType.text,
    size: size,
    lastModified: lastModified,
    tagIds: const <String>[],
    directoryId: 'directory',
    bookmarkData: bookmarkData,
  );
}

Widget _subject(MediaEntity media) {
  return ProviderScope(
    child: MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 200,
          height: 250,
          child: MediaGridItem(
            media: media,
            onTap: () {},
            onSelectionToggle: () {},
            isSelected: false,
            isSelectionMode: false,
          ),
        ),
      ),
    ),
  );
}

Future<MediaEntity> _writeTextFile(
  WidgetTester tester,
  Directory directory,
  String content,
) async {
  final file = File('${directory.path}/notes.txt');
  await tester.runAsync(() => file.writeAsString(content));
  final stat = (await tester.runAsync(() => file.stat()))!;
  return _textMedia(
    path: file.path,
    size: stat.size,
    lastModified: stat.modified,
  );
}

Future<void> _settleTextPreview(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(seconds: 2)),
  );
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() {
    final previousInterval =
        VisibilityDetectorController.instance.updateInterval;
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    addTearDown(
      () => VisibilityDetectorController.instance.updateInterval =
          previousInterval,
    );
  });

  testWidgets('reads only a bounded prefix of a large text file', (
    tester,
  ) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp(
        'media-grid-item-text-prefix-',
      ),
    ))!;
    addTearDown(() async {
      await tester.runAsync(() => directory.delete(recursive: true));
    });
    final media = await _writeTextFile(tester, directory, 'a' * 100000);

    await tester.runAsync(() => tester.pumpWidget(_subject(media)));
    await _settleTextPreview(tester);

    expect(
      find.text('${'a' * UiContent.textPreviewMaxLength}...'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('decodes a multibyte prefix without replacement corruption', (
    tester,
  ) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp(
        'media-grid-item-text-multibyte-',
      ),
    ))!;
    addTearDown(() async {
      await tester.runAsync(() => directory.delete(recursive: true));
    });
    // The byte budget ends inside the first emoji; the truncated sequence
    // must be dropped, not rendered as a replacement character.
    final media = await _writeTextFile(
      tester,
      directory,
      '${'a' * 1823}${'🎉' * 100}',
    );

    await tester.runAsync(() => tester.pumpWidget(_subject(media)));
    await _settleTextPreview(tester);

    expect(
      find.text('${'a' * UiContent.textPreviewMaxLength}...'),
      findsOneWidget,
    );
    expect(find.textContaining('�'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('refreshes the preview when file size and mtime change', (
    tester,
  ) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp(
        'media-grid-item-text-refresh-',
      ),
    ))!;
    addTearDown(() async {
      await tester.runAsync(() => directory.delete(recursive: true));
    });
    var media = await _writeTextFile(
      tester,
      directory,
      'first version alpha content',
    );

    await tester.runAsync(() => tester.pumpWidget(_subject(media)));
    await _settleTextPreview(tester);
    expect(find.textContaining('first version alpha'), findsOneWidget);

    media = await _writeTextFile(tester, directory, 'second version beta content');
    await tester.runAsync(() => tester.pumpWidget(_subject(media)));
    await _settleTextPreview(tester);

    expect(find.textContaining('second version beta'), findsOneWidget);
    expect(find.textContaining('first version alpha'), findsNothing);
  });

  testWidgets('refreshes the preview when the bookmark changes', (
    tester,
  ) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp(
        'media-grid-item-text-bookmark-',
      ),
    ))!;
    addTearDown(() async {
      await tester.runAsync(() => directory.delete(recursive: true));
    });
    final first = await _writeTextFile(
      tester,
      directory,
      'bookmark first content',
    );

    await tester.runAsync(() => tester.pumpWidget(_subject(first)));
    await _settleTextPreview(tester);
    expect(find.textContaining('bookmark first'), findsOneWidget);

    final file = File('${directory.path}/notes.txt');
    await tester.runAsync(() => file.writeAsString('bookmark second content'));
    final stat = (await tester.runAsync(() => file.stat()))!;
    final second = _textMedia(
      path: file.path,
      size: stat.size,
      lastModified: stat.modified,
      bookmarkData: 'updated-bookmark',
    );
    await tester.runAsync(() => tester.pumpWidget(_subject(second)));
    await _settleTextPreview(tester);

    expect(find.textContaining('bookmark second'), findsOneWidget);
    expect(find.textContaining('bookmark first'), findsNothing);
  });

  testWidgets('retains its preview future across unrelated rebuilds', (
    tester,
  ) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp(
        'media-grid-item-text-retained-',
      ),
    ))!;
    addTearDown(() async {
      await tester.runAsync(() => directory.delete(recursive: true));
    });
    final media = await _writeTextFile(tester, directory, 'a' * 500);

    await tester.runAsync(() => tester.pumpWidget(_subject(media)));
    await _settleTextPreview(tester);
    expect(
      find.text('${'a' * UiContent.textPreviewMaxLength}...'),
      findsOneWidget,
    );

    // Rewrite the file without changing the observed source fingerprint.
    final file = File('${directory.path}/notes.txt');
    await tester.runAsync(() => file.writeAsString('b' * 500));
    await tester.runAsync(() => tester.pumpWidget(_subject(media)));
    await _settleTextPreview(tester);

    // The retained future still shows the original prefix.
    expect(
      find.text('${'a' * UiContent.textPreviewMaxLength}...'),
      findsOneWidget,
    );
    expect(find.textContaining('b'), findsNothing);
  });

  testWidgets('shows an error for an unreadable text file', (tester) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp(
        'media-grid-item-text-error-',
      ),
    ))!;
    addTearDown(() async {
      await tester.runAsync(() => directory.delete(recursive: true));
    });
    final media = _textMedia(
      path: '${directory.path}/missing.txt',
      size: 0,
      lastModified: DateTime(2025),
    );

    await tester.runAsync(() => tester.pumpWidget(_subject(media)));
    await _settleTextPreview(tester);

    expect(find.byIcon(Icons.error), findsOneWidget);
  });
}
