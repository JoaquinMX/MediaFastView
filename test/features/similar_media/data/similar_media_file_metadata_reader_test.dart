import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/similar_media/data/services/similar_media_file_metadata_reader.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Syscall counting is intentionally unasserted here: File.stat is a
  // platform call whose invocation count is an implementation detail. The
  // asserted contract is outcomes (size/mtime) plus the file-type matrix
  // below: missing paths, directories, and broken links resolve to null,
  // while valid files (and valid symlinks) return real metadata.

  test('returns real size and mtime for an existing file', () async {
    final root = await Directory.systemTemp.createTemp('similar-metadata-');
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/photo.jpg');
    const contents = 'photo bytes here';
    await file.writeAsString(contents);
    final expected = await file.stat();

    const reader = LocalSimilarMediaFileMetadataReader();
    final metadata = await reader.read(path: file.path);

    expect(metadata, isNotNull);
    expect(metadata!.size, expected.size);
    expect(metadata.lastModified, expected.modified);
    expect(metadata.size, contents.length);
  });

  test('returns null for missing paths', () async {
    final root = await Directory.systemTemp.createTemp(
      'similar-metadata-missing-',
    );
    addTearDown(() => root.delete(recursive: true));

    const reader = LocalSimilarMediaFileMetadataReader();
    expect(await reader.read(path: '${root.path}/gone.jpg'), isNull);
  });

  test('returns null for directories', () async {
    final root = await Directory.systemTemp.createTemp('similar-metadata-dir-');
    addTearDown(() => root.delete(recursive: true));

    const reader = LocalSimilarMediaFileMetadataReader();
    expect(await reader.read(path: root.path), isNull);
  });

  test('resolves valid symlinks and rejects broken links', () async {
    final root = await Directory.systemTemp.createTemp(
      'similar-metadata-link-',
    );
    addTearDown(() => root.delete(recursive: true));
    final target = File('${root.path}/target.jpg');
    await target.writeAsString('target bytes');
    final link = Link('${root.path}/alias.jpg');
    await link.create(target.path);
    final broken = Link('${root.path}/broken.jpg');
    await broken.create('${root.path}/nope.jpg');

    const reader = LocalSimilarMediaFileMetadataReader();
    final viaLink = await reader.read(path: link.path);

    expect(viaLink, isNotNull);
    expect(viaLink!.size, (await target.stat()).size);
    expect(viaLink.lastModified, (await target.stat()).modified);
    expect(await reader.read(path: broken.path), isNull);
  });
}
