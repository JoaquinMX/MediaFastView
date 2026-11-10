import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/sidecar/data/sidecar_file_service.dart';

void main() {
  late Directory tempRoot;
  const BookmarkSidecarFileService service = BookmarkSidecarFileService();

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('sidecar_file_service');
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test('stats a regular file with its exact size and mtime', () async {
    final file = File('${tempRoot.path}/a.bin');
    await file.writeAsBytes(<int>[1, 2, 3, 4]);

    final stat = await service.statFile(file.path);

    expect(stat, isNotNull);
    expect(stat!.size, 4);
    expect(
      stat.mtimeMs,
      (await file.lastModified()).millisecondsSinceEpoch,
    );
  });

  test('returns null for a missing path', () async {
    final stat = await service.statFile('${tempRoot.path}/missing.jpg');

    expect(stat, isNull);
  });

  test('returns null for a directory', () async {
    final stat = await service.statFile(tempRoot.path);

    expect(stat, isNull);
  });

  test('follows a symlink to a file and reports the target metadata',
      () async {
    final target = File('${tempRoot.path}/target.bin');
    await target.writeAsBytes(<int>[1, 2, 3]);
    final link = Link('${tempRoot.path}/link.bin');
    await link.create(target.path);

    final stat = await service.statFile(link.path);

    expect(stat, isNotNull);
    expect(stat!.size, 3);
    expect(
      stat.mtimeMs,
      (await target.lastModified()).millisecondsSinceEpoch,
    );
  });

  test('returns null for a symlink to a directory', () async {
    final link = Link('${tempRoot.path}/linkdir');
    await link.create(tempRoot.path);

    final stat = await service.statFile(link.path);

    expect(stat, isNull);
  });

  test('returns null for a dangling symlink', () async {
    final link = Link('${tempRoot.path}/dangling');
    await link.create('${tempRoot.path}/no-such-target.bin');

    final stat = await service.statFile(link.path);

    expect(stat, isNull);
  });
}
