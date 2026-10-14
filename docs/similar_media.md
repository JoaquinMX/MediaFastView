# Search for Similar Media

## Approved experience

Search starts with one image or video, either from its context menu or from a
file selection or drop. The active profile defines the library being searched.
The source file itself is excluded.

Two modes share a screen and retain separate results:

- **Visual similarity** finds related appearance and composition.
- **Subject & scene** finds related recognized categories even when appearance
  differs.

The first selection defaults to Visual similarity; subsequent searches remember
the selected mode. Both modes support image and video results, with All media,
Images, and Videos filters. Mode changes preserve the source and filters.

Videos use up to 12 sampled moments across their duration. The viewer also
offers a search using its current frame. A result represents one file and
identifies the source and result moments that produced its best comparison.
Playback opens at the matching result timestamp. A single matching scene does
not establish similarity of the entire videos.

Results appear progressively. Users can stop and keep partial results or leave
the search running in the background. Query navigation restores earlier results;
history entries retain their mode and completion status. Preparation issues
identify the file, reason, and whether the failure happened in this attempt or
was excluded because an earlier attempt failed. Retrying failures is explicit.

Each mode keeps up to 100 closest files. Result filters change the displayed
subset without preparing media again. Visual results show the closest available
files, even when the library has no strongly related item; Subject & scene
requires at least one shared confident category.

Saved history follows the existing **Save Media Lookup History** setting. The
last chosen similarity mode is remembered independently of that setting.

Selecting a new source from the library, chooser, or drop starts an independent
search. Its Back button returns to the screen that opened the search rather than
an unrelated earlier query. **Search similar to this** opens a child query whose Back
button restores its parent. When a new query or Back interrupts running work,
its partial results and coverage are automatically retained in history when
history saving is enabled. Background searches continue until completion or
until another query replaces them.

## Implementation boundaries

Matching runs on device using Apple's Vision framework. Visual ranking uses
feature-print distances. Subject & scene compares image classification confidence
vectors; its vocabulary is limited to categories supported by Vision. It is not
an unrestricted language embedding model, and it does not identify specific
people or guarantee that related abstract concepts share a category.

Rankings are relative to the available library. They are not calibrated
probabilities, and the interface must not display a percentage confidence.
Sampling can miss brief moments between sampled frames.

Sources and cached analysis are fingerprinted. Current file metadata is checked
under bookmark access before cache reuse, including when rerunning saved history.
Similar Media has a separate analysis cache from Find Duplicates, Media Matches,
and Video from frame. Its Visual similarity and Subject & scene modes share
the same cached descriptors and classifications. Preparing media for another
feature does not populate this cache; completed Similar Media analysis remains
reusable across later searches independently of saved search history.
Only completed analysis may enter the reusable cache. Unchanged failures are
excluded until explicit retry, a source change, or a recipe change. Cancellation
and superseded operations must not record a failure. Cache, failure diagnostics,
and history are profile scoped.
Storage failures retain session results and display a persistence warning.

Existing duplicate detection, Media Matches, Video from frame precision options,
and their matching thresholds remain unchanged. Original files are never
converted or modified. New cloud services and downloaded model dependencies are
outside this implementation.

## Verification criteria

- Native feature extraction, classification, distance comparisons, video sample
  timestamps, cancellation, and error details have targeted verification.
- Repository tests distinguish the two rankings, stream completed candidates,
  exclude the source, and preserve one best result per file.
- Persistence tests cover restart reuse, failure suppression, explicit retry,
  fingerprint changes, successful recovery, and profile isolation.
- State tests cover cancellation, superseded callbacks, mode changes, background
  operation, history snapshots, and query navigation.
- Widget tests cover entry points, source identity, mode/filter controls,
  progressive results, video evidence, diagnostics, history, and narrow layouts.
- Focused tests, the full Flutter suite, analyzer comparison, formatting checks,
  native tests, and a macOS debug build precede a fresh independent review.

## References

- [Vision image classification](https://developer.apple.com/documentation/vision/vnclassifyimagerequest)
- [Vision feature-print distance](https://developer.apple.com/documentation/vision/vnfeatureprintobservation/computedistance(_:to:))
