# Collections catalog scale check

The opt-in benchmark uses the bundled macOS Isar core and real Isar records;
it does not substitute a fake catalog or invoke native Vision/People inference.
The default test suite skips the 100k workload. Run it explicitly with:

```sh
flutter test --no-pub --dart-define=RUN_COLLECTIONS_100K_BENCHMARK=true --reporter expanded test/features/collections/performance/collections_catalog_100k_benchmark_test.dart
```

The fixture seeds 100,000 media rows under a profile-visible `/bench-library`
root and its profile-visible `/bench-library/nested` child. Both roots are
selected together, deliberately overlapping on nested media. It also seeds
100,000 stable profile asset references, 100,000 subject-classification cache
rows with small full-payload examples, and 100,000 collection members. Seeding
uses 1,000-row write batches. Timed query work uses page size 256 except the
bounded viewer window (100 on each side of an anchor). The viewer checks 201
members and both directional continuation flags.

## Recorded run

Latest command completed successfully on 2026-10-16, after the canonical-path
and per-row checkpoint-cursor changes:

| Operation | Rows / calls | Elapsed |
| --- | ---: | ---: |
| Profile-visible catalog keyset scan across overlapping roots | 100,000 rows | 4,991 ms |
| Batched visible-media resolution | 100,000 rows / 391 calls | 17,205 ms |
| Stable asset-reference startup paging | 100,000 rows / 391 pages | 635 ms |
| Cached subject-projection reconciliation paging | 100,000 rows / 391 pages | 9,930 ms |
| Collection viewer window | 201 members | 258 ms |

The media query returned exactly 100,000 unique catalog rows despite the
overlapping roots. Each paging path remained bounded to 256 returned rows; the
benchmark does not collect the full catalog or projection set in memory.

Machine: macOS host, `Mac14,12`, Apple M2 Pro, 10 logical processors, 16 GiB
RAM. Dart `ProcessInfo.currentRss` was 483,622,912 bytes (461.22 MiB) at the
start of measured query work and 363,298,816 bytes (346.47 MiB) at completion.
Process peak RSS was 536,412,160 bytes (511.56 MiB); this is process-lifetime
peak, including setup/seeding, not just the timed query interval.

The earlier 2026-10-14 scan took 770 ms without the later filesystem identity
checks; its other measured phases were 16,285 / 419 / 10,555 / 126 ms in the
same table order. The latest scan is slower, while still yielding bounded
pages. This fixture uses synthetic paths and does not measure a real disk's
bookmark, disconnection, or inference costs.

This is a local scale check, not a device-independent performance guarantee.
In particular, batched `resolveMediaIds` and full-payload projection pages are
the slower measured phases and should be monitored on representative user
hardware before increasing their page size or invoking them more frequently.
