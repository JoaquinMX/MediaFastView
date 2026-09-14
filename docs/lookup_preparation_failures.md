# Continuing lookup after preparation failures

## Plan and scope

Find Media Matches should search the active profile's usable indexes even when
individual library items cannot be prepared. This applies to Media matches and
both Standard and Maximum precision Video from frame searches, regardless of
whether queries came from local files or image links.

The implementation must:

- Continue after a normally completed preparation pass with item-level failures.
- Show the failure count and incomplete coverage during search and in results.
- Preserve that information in history, sensitivity changes, and stopped results.
- Distinguish failed preparation from the user choosing Skip & Search.
- Explain when no indexed candidates were searchable and offer a new preparation
  attempt from current partial results.
- Preserve cancellation and stale-operation guards. A cancelled preparation must
  not start an automatic search, and an actual preparation-stream or search error
  must remain visible.

Matching algorithms, thresholds, native indexing, cache formats, and profile scope
are unchanged. Failed or incomplete indexes must never become searchable merely
because the workflow now continues.

## Work packages

1. Workflow, compatible session metadata, UI notices, and focused view-model,
   serialization, and widget regression tests.
2. Independent repository tests showing that successful indexes remain searchable
   after another item fails, while stale or incomplete indexes are excluded.
3. Integrated verification and fresh-context independent read-only review, followed
   by repairs and repeat verification if necessary.

## Verification

The starting workspace passed 838 Flutter tests. Its analyzer baseline contained
114 existing findings. Required checks are the focused regression tests, the full
Flutter suite, no new analyzer findings, formatting, `git diff --check`, and a
macOS debug build. No Isar schema or native implementation changes are planned.

The implemented behavior stores an optional preparation summary alongside the
existing partial-coverage flag. Legacy snapshots remain readable. Current partial
results offer Retry preparation; history snapshots remain read-only. A retry
reuses current indexes and retains leases for linked-image queries.

Final implementation checks:

- Full Flutter suite: 859 tests passed (21 more than baseline).
- Analyzer: the same 114 baseline diagnostics, with no new findings.
- Formatting: all 10 changed/new Dart files checked, no changes needed.
- `git diff --check`: passed.
- `flutter build macos --debug --target lib/main.dart`: passed.
- Widget coverage includes the default 800×600 window with both Retry preparation
  and Search again, live warnings, history reopening, and zero-search wording.
- Repository tests cover failed preparation followed by a successfully indexed
  and matched video in all three lookup paths.

These checks use test repositories and builds; they do not open the user's media
database. Native tests and code generation are unnecessary for this Dart-only
workflow change because native code and database schemas are unchanged.

## Review

An independent fresh-context review found no implementation defects. It checked
the real preparation streams, cancellation and stale-operation guards, linked
asset leases, metadata persistence, retries, and responsive controls. A suggested
test-only improvement was accepted: assert the current zero-search notice's
visibility for stopped and failed-query cases instead of relying solely on the
absence of obsolete wording.

The assertions were strengthened and the full 859-test suite passed again. A
second fresh-context review found no actionable findings. The primary agent
confirmed that the test-only repair left production code unchanged and that all
planned acceptance checks were satisfied.
