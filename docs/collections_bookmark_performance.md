# macOS bookmark validation performance — 2026-10-26

The original investigation below was read-only. The selected recommendations from the conversation were subsequently implemented; see the implementation section at the end for scope and verification. The original stack sample is historical evidence, not a measurement of the updated code.

## Evidence and current cost

The live three-second sample described in [the scan diagnosis](collections_scan_pause_diagnosis.md) showed substantial main-thread bookmark resolution and start/stop callback work. HNSW shard loading was active on a separate native queue, so bookmark work does not explain all indexing time. Sample hits are not API call counts or a measured speedup.

The code explains how bookmark work multiplies:

- A cached People photo is physically validated before and after the face-cache lookup in [`analyzeAsset`](../lib/features/collections/data/grouping/people_grouping_service_impl.dart). Each [`LocalSimilarMediaFileMetadataReader.read`](../lib/features/similar_media/data/services/similar_media_file_metadata_reader.dart) invokes start access, checks `exists`, reads `stat`, then invokes stop access. Two validations therefore issue four bookmark platform invocations, in addition to filesystem I/O. The two metadata observations protect against changes across asynchronous work; their correctness purpose must be retained.
- [`SecurityScopedAccessRegistry`](../macos/Runner/SecurityScopedAccessRegistry.swift) already shares a resolved URL while acquisitions overlap. Its final release removes the entry and stops that same URL. Sequential validations ordinarily resolve the same bookmark again. Its lock also covers resolution and OS acquisition, so a slow acquisition can delay other registry users.
- [`BookmarkHandler`](../macos/Runner/BookmarkHandler.swift) performs these operations synchronously in its method-channel callback. The live sample confirms main-thread work. Every successful start and stop also prints a message; start includes the path.
- [`IsarLibraryMediaCatalog`](../lib/features/collections/data/catalog/isar_library_media_catalog.dart) already deduplicates root access and canonical-path work within one catalog request and releases it in `finally`. Singleton catalog calls in a loop lose that reuse between requests. Indexed media receives the requesting profile's containing-root bookmark, rather than requiring a new bookmark for every file.

Apple documents that a selected folder's sandbox grant includes nested content, and that resolving a persisted security-scoped bookmark still requires explicit access. It also requires refreshing stored bookmark data when resolution reports it stale. These support reusing a valid root grant for bounded work, while keeping file metadata and profile visibility checks. [Apple's macOS sandbox guidance](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox).

## Recommendations, in priority order

| Priority | Change | Expected benefit |
| --- | --- | --- |
| 1 | Deduplicate candidate validation and batch catalog resolution by distinct photo. | Removes repeated filesystem checks, bookmark cycles, root resolution, and database work when many faces/candidates reference the same photos. |
| 2 | Add a bounded native metadata-batch API that groups files by their authorized bookmark and runs on a utility queue. | Amortizes bookmark resolution and platform calls across a page; removes blocking resolution from the main thread. |
| 3 | Reuse the access already held by native analysis for its metadata checks. | Avoids opening a second scope around the same operation, while retaining checks before persistence. |
| 4 | Combine legacy resolve/validity operations, refresh stale bookmarks, and reduce success logging. | Reduces duplicate root checks and log overhead; improves long-tail behavior on unavailable storage. |

### 1. Reduce repeated work at its callers

Concrete sites in `PeopleGroupingServiceImpl`:

- `_writeNamedSuggestions` resolves and stats a neighbor's photo individually for each returned face. Collect distinct media IDs from the bounded query result, resolve in chunks of at most 256, and validate each distinct source once for candidate scoring. The final query-photo and winning-exemplar checks before saving are separate commit guards and should stay fresh.
- `_processUnnamedSeedBatch` already has a bounded source cache, but `_cachedFaceForAnchor` resolves and validates the source again per anchor. Pass the batch's validated source into that step, then revalidate the distinct sources needed at the final write boundary.
- `_collectPersonExemplars` checks metadata before its duplicate-photo check. Skip photos that already supplied a usable exemplar before further I/O, and use a page-local validation map for other repeats. An unusable first face must not hide a later usable face in the same photo. `_eligibleDirectoryPage` already provides a per-media validation-map pattern.
- `_verifyCurrentAnchors` can validate distinct photos once per review batch even when several selected faces come from one photo.
- `_finishUnnamedAnalysis` can call `_hasStaleUnnamedAsset`, which pages the entire unnamed manifest and physically validates each indexed asset. This can add another full pass over those assets after a reused scan. It is a particularly relevant target for native metadata batching and separate progress/timing counters; keep the stale-source guarantee rather than skipping the pass blindly.

Keep reuse short-lived and bounded. Its identity must include profile/scope generation, media identity, path, source revision, and exact bookmark identity. Invalidate on catalog mutation, moves, grant rotation/revocation, profile changes, and access failure. Recheck source and visibility before committing. Do not introduce a persistent “this path is authorized” cache.

### 2. Batch metadata reads under bounded root leases

Introduce a native operation for at most 256 source records. For each distinct authorized root, acquire the shared registry once, verify each selected file's canonical containment under the resolved grant, read its current type/size/modification time, and release in `defer`. Preserve symlink handling as in the existing native selected-path validators. Return per-file errors/metadata and per-bookmark stale status in one response. Preserve existing source-revision precision and missing/denied/disconnected distinctions.

For 256 files using one bookmark, a single metadata sweep could reduce the scope acquisitions/releases from 256 pairs to one pair. This is a call-count opportunity, not a predicted elapsed-time improvement; filesystem checks still happen for every distinct file. A single-file form alone reduces two bookmark platform invocations to one metadata invocation, but still resolves per file when no lease overlaps. Batching produces the larger reduction.

Use a bounded serial or otherwise coordinated worker for registry acquisition and filesystem reads, with UI replies dispatched appropriately. Do not move blocking registry acquisition off-main in one path while other main-thread callers can still block on the same lock unnoticed. Preserve one successful OS start and matching stop on the same retained URL, including exceptions and cancellation. Close leases at the end of useful batch work and on interruption; do not keep all roots active indefinitely. [Apple's access-lifetime requirements](https://developer.apple.com/documentation/foundation/url/startaccessingsecurityscopedresource()).

Use a genuinely fresh filesystem metadata read for revision validation. Foundation resource-value APIs can return cached values from the URL instance; reusing a resolved URL must not accidentally reuse stale size/mtime. [Apple's resource-value caching behavior](https://developer.apple.com/documentation/foundation/url/resourcevalues(forkeys:)).

### 3. Fuse checks with native work where useful

People and Similar Media native handlers already acquire the shared registry and execute analysis off the main thread. Supplying the expected source revision lets them check metadata while holding that access, rather than adding another independent bookmark cycle. Retain a fresh post-work check and current profile/grant validation before durable persistence. Cache hits still need source validation, but do not need inference.

### 4. Improve secondary and slow-storage paths

`PermissionService.validateBookmark` calls `isBookmarkValid` and then `resolveBookmark`, each resolving the data. A combined result can return resolved path, stale status, and access error from one attempt. This is a real duplicate, but it is not the main People metadata-reader path.

Refresh and persist stale bookmarks once after successful resolution/access, with profile-aware updates and generation invalidation. The shared registry's current resolver logs staleness but does not return refreshed data; the app has separate permission-renewal paths. Connect that signal to renewal rather than repeatedly using the old data. A stale bookmark is not by itself proof that the file has expired or been deleted.

For unattended background resolution, evaluate `withoutUI` and `withoutMounting`, with a visible reconnect/retry path. These suppress resolution UI or mounting; they do not provide a hard deadline or cancel a stuck native call. [Apple's resolution options](https://developer.apple.com/documentation/corefoundation/bookmark-data-resolution-options).

Sample or disable successful per-file prints during routine scans, retaining errors and aggregate timing/counter data. Base64 conversion cleanup is secondary to eliminating resolution, IPC, and repeated filesystem work.

## How to demonstrate improvement

Measure the same sandboxed Release workload before and after each package, separately for cache-hit scans, fresh inference, and indexing/grouping. Record:

- Metadata reads by caller and distinct photo count per batch.
- Actual resolve/start/stop counts and durations, registry hits and queue wait.
- Main-thread time and responsiveness, plus stage-local elapsed/progress counters.
- End-to-end scan duration and memory; separate HNSW shard-load/search time.
- Stale-source rejection, revoked-grant behavior, and balanced acquisition/release after pause, cancellation, profile switching, and failure.

Use opaque or hashed identifiers in diagnostics rather than full media paths or bookmark data. No numeric speedup is claimed without these measurements. The best first package is bounded caller deduplication plus batched catalog resolution, followed by the shared native metadata-batch operation.

## Selected recommendations implemented — 2026-10-26

The user selected items **1, 3, and 4 from the conversation's four-item table**: deduplicate photo validation, move blocking bookmark work off the main thread, and combine duplicate validation/resolution while reducing routine success logging. The native metadata-batch API remains a future recommendation. Source metadata is still read through the existing asynchronous reader; matching thresholds, inference recipes, indexes, and analysis scheduling are unchanged.

- People candidate lookups resolve distinct media IDs in chunks of at most 256. Revision checks are reused only within bounded query/seed/page work and keyed by profile, scope, media ID, path, revision, bookmark identity, and directory. Catalog-generation changes discard or retry the snapshot. Named query/winner checks and unnamed group checks remain fresh before persistence. Review-batch and exemplar-page validation share repeated photo checks without skipping a later usable face.
- macOS bookmark inspection, resolution, legacy validity checks, and access start/stop execute on a serial utility queue, with replies dispatched to main. The existing registry still balances access on its exact retained URL. Trash, file-identity checks, and pre-reveal filesystem work use a separate utility queue so a slow file operation cannot hold up bookmark validation; Finder activation stays on main.
- The new `inspectBookmark` method returns `resolvedPath` and `isStale` from one resolution and does not acquire access. macOS `PermissionService.validateBookmark` uses that single call. Stale results remain invalid for existing renewal flows; iOS keeps its legacy handler and unsupported platforms retain their fallback. Routine successful resolve/validation/start/stop logs are removed, while errors and stale warnings remain.

Counter-based regressions demonstrate the reduction in work without claiming an elapsed-time speedup: four named query faces share one exemplar candidate check, followed by four fresh winner checks (five exemplar metadata reads); 300 distinct neighbor IDs use two catalog requests of 256 and 44. Other tests cover a catalog mutation between resolution and use, a winner disappearing before persistence, repeated source anchors, and a later usable face after an unusable one.

The complete Flutter suite passed **1,306 tests**, with one optional benchmark skipped; the late catalog-generation regression was included in that run. Direct configured-SDK `flutter analyze` exactly matches all **114 pre-existing diagnostic lines**, with no errors or new diagnostics. All 193 changed/new non-generated Dart files pass formatting without changes. The production-entry macOS Debug build passed. Fresh independent read-only review found no actionable findings.

The complete optimized Release native suite passed **54/54**, with no failures or skips, including the four new bookmark regressions and the existing 200k-face index gate. The native regressions verify that an injected slow resolver does not block the call, replies arrive on main exactly once, inspection resolves once, and concurrent/ordered registry clients balance access. Result bundle: `/tmp/bookmark-performance-native/Logs/Test/Test-Runner-2026.10.26_21-21-54--0600.xcresult`. Tests ran on arm64 macOS 26.4.1; the built Release executable contains both `x86_64` and `arm64` architectures.

Tooling recovery was required during implementation: a PATH Dart invocation selected Puro's newer SDK and invalidated generated outputs. Project resolution was restored offline to the configured Flutter 3.38.3 / Dart 3.10.1, including its six SDK-pinned dependency versions. Full generation restored current-source outputs, retained the backed-up outputs, and left no tracked deletions. A missing local CocoaPods manifest initially stopped native compilation; the normal Flutter build restored the pod setup and built successfully. No global SDK configuration or handwritten source was reset.

No full-library completion-time or memory improvement has been measured for these changes. Implementation checks used hosted native tests that skip Flutter startup and the user's database. The subsequent resumed manual check is recorded below.

## Resumed manual smoke check — 2026-10-26

The updated Debug app was opened after confirming that it was closed. Collections rendered successfully, existing enabled analysis continued, and cached category counts visibly advanced through 147, 221, 309, and 493 while navigating. This demonstrates continuation during that observation, not a full scan-duration comparison or proof that every possible stall is resolved.

Suggestions displayed the portrait grid, review/create actions, pagination, search, and shared folder control. People displayed its shared folder control, review/named sections, and confidence controls; the view was still loading when navigation continued, so a live face-card layout pass is not claimed. Flutter's accessibility tree was sparse, and screenshots supplied the visual evidence. No private screenshots were saved into the repository.

The app was left open on Suggestions with existing analysis running. No suggestions were confirmed, no folder filter was applied, and no original files or collection memberships were manually changed. No implementation source changed during this resumed check.
