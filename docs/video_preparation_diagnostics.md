# Video preparation diagnostics and explicit retry

## Scope

Video preparation in Media matches, Standard frame lookup, and Maximum precision
must explain excluded videos and avoid automatically decoding unchanged failures
again. Standalone duplicate scans and image preparation retain their behavior.
Conversion, changes to original media, matching thresholds, and matching
algorithms are outside this change.

## Acceptance checks

- Preparation identifies the current video and shows opening, frame analysis,
  index saving, and validation stages with progress reset between videos.
- A virtualized Preparation issues report is available during preparation and
  from results. It distinguishes failures from this attempt and prior failures
  excluded without retry, and provides directory navigation and copy actions.
- Failure records retain pipeline, source fingerprint, stage, attempt time,
  available frame progress, readable recovery guidance, and bounded native
  error details. Opening diagnostics inspect only a bounded file header.
- Profile-scoped diagnostic files use atomic writes independently of Isar.
  Storage failure leaves session diagnostics available and surfaces a warning.
- Normal lookup suppresses unchanged recorded failures. Explicit Retry failed
  retries them and reruns current queries while retaining linked-image leases.
- Valid indexes remain reusable. Source metadata or recipe changes permit a new
  attempt; success and relevant clearing remove obsolete failure records.
- Cancellation, Skip & Search, and stale work cannot record new failures or
  replace newer outcomes. Incomplete indexes remain unsearchable.
- History stores diagnostic snapshots and remains compatible with older history.
  Historical reports cannot trigger retries.

## Implementation and verification

Work is divided into diagnostics/persistence, native error preservation, and
UI/history packages with separate file ownership. Integrated verification is
followed by a fresh-context read-only review and any necessary repair cycle.

The starting worktree was clean. The analyzer baseline is 114 existing findings.
Required verification includes focused regression tests, the full Flutter suite,
targeted macOS tests using a generated MPEG-TS fixture named `.mp4`, formatting,
analyzer comparison, `git diff --check`, and a macOS debug build. The supplied
video also requires a manual check through the app's normal bookmark path when
its location is available.

## Review repair checklist

Review and integration checks identified the following accepted defects.
Completion requires regression coverage and a fresh review after repair:

- Maximum precision's cleanup removed its attempt token before the caller
  recorded the failure, causing ordinary failures to be mistaken for stale work.
- Native stage updates in Maximum precision were buffered until a chunk arrived.
- Track loading could block the native main thread, preventing progress and
  cancellation from being handled promptly.
- Native representative-frame callbacks read mutable frame state outside its
  serial queue when constructing an error.
- Database write failures did not persist a diagnostic for the active video
  before aborting the operation; untouched videos must remain unclassified.
- Completed result summaries dropped underlying native diagnostic details.
- An open live report reverted to its initial contents after preparation ended.
- Concurrent native progress subscriptions replaced each other's channel handler.
- The merged live-progress stream needed to preserve native chunk backpressure
  while index writes were pending.
- Real Isar regression tests exposed rejection of a new attempt before its build
  token was registered. Cancellation cleanup also required a regression repair.
- A later independent review found that cancelling Media matches or Standard
  lookup during a database write could still record a suppression failure if
  that write subsequently failed. Cancellation must win over that failure.
- Inspection of the same write paths found completion could be reported before
  the final batch was saved, with current-video identity absent during saving.
  Saving progress must retain identity and completion must follow persistence.
- A subsequent review exposed cancellation or supersession from the final
  validation progress listener before an exact batch's completion event. The
  repair consolidates completion at a single guarded stream exit and checks
  operation state after asynchronous boundaries before publishing outcomes.
  The same publication guard also applies after Maximum precision's diagnostic
  store awaits.
- A later review identified queued diagnostic saves that could outlive their
  preparation operation. Store mutations must check operation validity inside
  serialization and before committing, preserving earlier records if abandoned.
  Database-error publication must also recheck validity after diagnostic I/O.

Validation failures for one video's chunks remain item-level failures. Actual
database outages abort the operation after recording the active video's failure;
they must not label the remaining videos as defective.

## Integrated verification evidence

- Native macOS workspace tests: 20 passed, including the bundled MPEG-TS fixture
  using the test bookmark registry, and cancellation during track loading.
- macOS debug app: built successfully with `flutter build macos --debug`.
- Analyzer: 114 findings, exactly matching the clean HEAD baseline after
  normalizing source line numbers and checkout paths; no new diagnostics.
- Full Flutter suite: 907 tests passed, including native progress fanout,
  backpressure, persistent retry behavior in all preparation modes, real Isar
  validation, cancellation, stale attempts, reports, history, and retry leases.
- Formatting: all 42 changed or new Dart files checked; `git diff --check` clean.
- The cancellation/write race and premature completion were repaired. Tests
  cover rejected and successful writes, cancellation, and superseded operations.
  The full-suite result above includes those repairs and the final-validation
  listener boundary repair. All modes use guarded completion publication.
  Queued diagnostic writes now validate operation state within serialization
  and before atomic commit, with prior records preserved on abandonment and
  guarded memory fallback. The suite includes cancellation/supersession tests
  for these writes. The final fresh-context independent review found no
  actionable issues in the integrated implementation.
- The reviewer suggested an optional test cancelling after staging begins but
  before rename. This is not a completion blocker: queued cancellation and
  supersession are covered, and the pre-rename validity guard was inspected.
  No implementation defect was identified at that boundary.

The actual supplied video has not been manually tested through the application:
its location was not provided in this resumed implementation context. The
repository fixture exercises native opening diagnostics with a test bookmark
registry; it does not substitute for that requested manual check.

## Remaining original-video manual check

1. Add the video's parent directory using the app's normal directory picker so
   access uses its saved security-scoped bookmark, then refresh the library.
2. Run a lookup and open Preparation issues. Verify the video's path, opening
   stage, native error details, container mismatch, and compatible-copy guidance.
3. Run the same lookup again. Verify the report says the prior failure was not
   retried and that the video is not decoded again.
4. Choose Retry failed from current results. Verify another attempt occurs and
   its new attempt time is reported. Reopening history should keep the original
   snapshot and offer no retry action.

Implementation used the requested GPT-5.6 Luna/xhigh overrides. Independent
reviews use fresh GPT-6 Astra/low contexts. The host accepts these configuration
requests but does not expose effective configuration for separate verification.
