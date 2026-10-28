# Collections scan pause diagnosis — 2026-10-26

This is a read-only investigation, not a scan-engine repair. No jobs were paused, resumed, retried, cleared or restarted, and no private media was copied into the repository.

## Observed running app

- The existing debug app showed People **running / indexing**, with 10,117 reused files, 73 failures and no current filename. A category job was queued behind it.
- A process-state snapshot reported approximately 50.5% CPU. A three-second stack sample showed active bookmark resolution/start/stop callbacks on the macOS main thread and People `searchIndexWithArguments` / `ReadShard` / HNSW `loadIndex` work on the native People queue. Face detection/recognition inference was not a sampled hotspot.
- This supports slow finalization work without granular progress rather than an idle worker. One sample cannot prove forward progress over time or rule out every stall.
- The process had been open for roughly 3.5 days; that is **app uptime, not the duration of this job**. Its sampled whole-process footprint was 21.8 GB (peak 21.9 GB). This warrants separate memory profiling but does not establish a leak or measure additional analysis memory. It is not comparable to the isolated Release benchmark's allocation delta.
- The raw sample remains a temporary local diagnostic at `/tmp/media-fast-view-scan-sample.txt`, not a checked-in media fixture or heap dump.

## Why the screen can appear stopped

| Displayed stage | Work still being awaited | Missing feedback |
| --- | --- | --- |
| Starting | Restoring or rebuilding the confirmed-person index. | Index preparation subtasks and elapsed time. |
| Counting | Paging the profile-visible catalog. Catalog mutations can restart the count. | Pages/files counted so far. |
| People / Vision | File access, source validation, decoding and inference; videos sample several frames. | A slow current operation has no deadline. |
| Indexing | Validating cached assets, building/loading shards and grouping faces in query batches. | Shard/query/validation counters and heartbeat. |
| Reconciling | Paging existing classification projections, validating sources and refreshing category evidence. | Per-page reconciliation progress. |

The coordinator deliberately runs one People/category job at a time. A category job staying queued while People finishes is not evidence that the second job has stalled. Navigation alone does not cancel this app-scoped worker.

## Concrete bottlenecks and risks

1. **Bookmark churn:** source metadata checks repeatedly start access, stat a file and stop access. The native registry can resolve the same bookmark again once its active reference count returns to zero. These platform calls, bookmark-agent IPC and success logging execute on the main thread. The live sample confirms this overhead is material during the observed indexing phase.
2. **Repeated shard loading:** native `searchIndex` reads applicable shards for each query request. The unnamed-group pass issues batches of up to 128 faces, so graph/vector loading can recur many times. The sample confirms shard loading/search activity, not a dead native queue.
3. **Strict foreground priority:** the shared inference scheduler sorts queued foreground work ahead of background work without aging. Sustained interactive searches can postpone background inference indefinitely; this is a possible starvation mechanism, not proof it caused the observed indexing interval.
4. **Unbounded waits:** file, repository and native futures have no per-operation deadlines. A genuinely non-returning operation can hold the sole worker, and Pause waits for that worker to settle. No unconditional queue deadlock was found in the inspected control flow.
5. **Consistency retries:** catalog mutations can restart enumeration, and organization changes can invalidate a People index build. These loops advance under stable data, but continuous changes can postpone completion.

Relevant implementation: `collection_analysis_coordinator_impl.dart`, `people_grouping_service_impl.dart`, `media_analysis_inference_scheduler.dart`, `similar_media_file_metadata_reader.dart`, `BookmarkHandler.swift`, `SecurityScopedAccessRegistry.swift`, `PeopleAnalysisEngine.mm`, and `SimilarMediaHandler.swift`.

## Recommended repair sequence

1. Add stage-local elapsed time, a heartbeat and bounded counters for manifest validation, shard loading, group searches and reconciliation. Collect a short sequence of measurements to distinguish advancing work from a stuck operation.
2. Reduce bookmark round-trips: combine a correctly scoped native metadata read into one background-queue call, then assess bounded per-page/per-bookmark leases or resolved-URL reuse. Preserve source revalidation, revoked-profile checks and exact start/stop balance. Remove or sample/redact per-file success logging rather than logging every resolved path.
3. Avoid loading the same shard for every query batch through a bounded generation-validated shard cache or a native multi-batch operation. Measure memory first; do not retain all library shards in memory.
4. Add bounded background fairness while preserving foreground responsiveness, plus targeted regressions for sustained foreground traffic and never-returning operations.
5. Design stall recovery with native cancellation/serialization guarantees. **A Dart `Future.timeout` alone is not a safe fix:** it does not stop native work, and releasing the inference slot could overlap the next operation with the timed-out one.

These repairs were proposed, not implemented as part of the People layout/filter update.

The follow-up [bookmark validation investigation](collections_bookmark_performance.md) identifies the concrete repeated call sites and ranks bounded batching, source deduplication, and native metadata reads by expected impact.
