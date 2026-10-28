import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/services/bookmark_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const bookmarkChannel = MethodChannel(
    'com.joaquinmx.media_fast_view/bookmarks',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final service = BookmarkService.instance;

  tearDown(() {
    messenger.setMockMethodCallHandler(bookmarkChannel, null);
  });

  test(
    'inspection sends one native call and returns the path and stale flag',
    () async {
      var callCount = 0;
      messenger.setMockMethodCallHandler(bookmarkChannel, (call) async {
        callCount++;
        expect(call.method, 'inspectBookmark');
        expect(call.arguments, <String, Object?>{'bookmarkData': 'bookmark'});
        return <String, Object?>{
          'resolvedPath': '/resolved/directory',
          'isStale': true,
        };
      });

      final result = await service.inspectBookmark('bookmark');

      expect(callCount, 1);
      expect(result.resolvedPath, '/resolved/directory');
      expect(result.isStale, isTrue);
    },
    skip: !Platform.isMacOS,
  );

  test('inspection rejects malformed native results', () async {
    messenger.setMockMethodCallHandler(
      bookmarkChannel,
      (_) async => <String, Object?>{
        'resolvedPath': '/resolved/directory',
        'isStale': 'true',
      },
    );

    await expectLater(
      service.inspectBookmark('bookmark'),
      throwsA(isA<FormatException>()),
    );
  }, skip: !Platform.isMacOS);

  test('inspection surfaces native resolution errors', () async {
    messenger.setMockMethodCallHandler(bookmarkChannel, (_) async {
      throw PlatformException(
        code: 'BOOKMARK_RESOLUTION_FAILED',
        message: 'The bookmark could not be resolved',
      );
    });

    await expectLater(
      service.inspectBookmark('broken-bookmark'),
      throwsA(
        isA<Exception>().having(
          (error) => error.toString(),
          'message',
          contains('The bookmark could not be resolved'),
        ),
      ),
    );
  }, skip: !Platform.isMacOS);
}
