# Image-link lookup

## Behavior

Add direct HTTP/HTTPS image links one at a time in the **Add image links** dialog
in Find Media Matches. Review their previews, then search the ready images in
Media matches or Video from frame (Standard or Maximum precision). The existing
local-file selection workflow remains separate.

Only fetching a link uses the network. Image matching remains local and scoped
to the active profile. Web-page extraction, signed-in browser sessions, video
links, and mixed link/file batches are not supported. Signed image URL query
parameters must be preserved, but must not appear in routine logs.

Downloads retain original bytes and use the existing matching algorithms. There
is no change to hashes, Vision thresholds, candidate policy, or matched times.
Downloaded inputs are not added to the media library or stored as database blobs.

## Resource and lifecycle requirements

- Maximum 20 links, two concurrent downloads, 20 MiB per image, and 100 MiB per
  batch. Reject images over 50 megapixels before full-resolution decoding.
- Maximum five redirects, with no HTTPS downgrade; normal TLS validation.
- Connection/inactivity timeout of 15 seconds and overall timeout of 60 seconds.
- Show queued, downloading, checking, ready, and failed states. Retry or remove
  failures; explicitly exclude them when searching the ready inputs.
- Closing the dialog cancels requests and releases its draft. Search transfers
  ownership before releasing the draft; late callbacks cannot restore removed
  inputs or replace another profile's state.
- Managed assets use profile-scoped generated IDs. Active queries/previews and
  saved history protect files from cleanup. Only unreferenced app-owned files
  may be deleted, never user-selected originals.
- Saved history keeps an offline copy, including after a source URL expires.
  Deletion, replacement, ten-session eviction, profile deletion, and abandoned
  downloads must release unreferenced assets. Missing assets do not erase saved
  matches, and reopening history must never silently download again.

## Verification

On September 12, 2026, the integrated Flutter suite passed 838 tests (771 before
this feature). Analysis remained at the 114-finding pre-existing baseline, with
no new findings. Formatting checks passed for all 28 changed Dart files, and
`git diff --check` passed. No Isar schema changes or source regeneration were
needed.

The macOS Runner suite passed 15 tests, including
`testVisionQueryBytesMatchIdenticallyFromTwoPaths`, which checks identical
feature-print distances and actual presentation timestamps for unchanged PNG
query bytes stored at different local paths. This is an equivalence check, not
a download or end-to-end performance benchmark. Native fixture runs continue to
emit Apple's existing synchronous AVFoundation performance diagnostics.

The isolated macOS integration test passed with the production HTTP importer,
real Flutter image decoding, and the native compact-descriptor method channel.
It serves a local HTTP fixture, verifies unchanged bytes/SHA-256 and equal
descriptors, then releases the managed file. It boots a test-only widget rather
than `main.dart`, and never opens the user's application database. The built
debug app retains App Sandbox and has the outbound network-client entitlement.

Normal debug and release applications built successfully, with App Sandbox and
outbound network-client entitlements verified in both built applications.

Independent review confirmed two asynchronous state-publication races after
managed-asset cleanup: cancellation could reset a newer lookup, and opening
history could publish after another operation or disposal. These findings are
accepted and repaired with delayed-cleanup regression tests. Review
also found that a filesystem error during temporary history-lease acquisition
or release could skip cleanup of other leases. That finding was repaired and
covered with failure-injection tests. Local-only history and lookups bypass
managed-cache initialization unless an operation must release linked assets.
History saves pin all input assets before joining the mutation queue, including
with the production future-backed store after initialization. Regression tests
release the last UI leases while another save holds that same queue. Saved
references also survive post-write readback and eviction failures, and a malformed
asset ID cannot hide otherwise valid history sources.

The full Flutter suite and analyzer results above are from after these repairs.
The final fresh-context independent review found no remaining actionable defects.
The primary agent inspected the integrated changes, accepted and verified the
review-driven repairs, and confirmed the feature's acceptance criteria against
the implementation and verification evidence.

After running the Flutter integration test, rebuild the normal application with
`flutter build macos --debug --target lib/main.dart` before invoking Xcode
directly. Otherwise Flutter's generated configuration can still reference the
integration runner's deleted temporary entrypoint.

Run the isolated real-download check with:

```sh
flutter test integration_test/image_link_lookup_macos_test.dart -d macos
```
