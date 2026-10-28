/// Builds a path- and name-independent revision from indexed size and mtime.
///
/// Unlike the filename-sensitive library media ID, this revision lets analysis
/// and review decisions survive a rename of the same indexed file metadata.
String collectionAssetRevision({
  required int size,
  required DateTime lastModified,
}) {
  return '${size}_${lastModified.millisecondsSinceEpoch}';
}
