# People analysis process benchmark

Observed on 2026-10-15 in the sandboxed macOS **release Flutter application**,
using `test/features/collections/performance/people_analysis_memory_benchmark.dart`.
The harness uses the production People method channel, bundled models, native
index implementation, and standard Flutter method codec. It does not open the
user's library/profile database.

Machine: Mac14,12, Apple M2 Pro, 10 logical processors, 16 GiB RAM.
Process: `macos_arm64`; macOS 26.4.1 (25E253). A folder bookmark selected through
the real directory picker granted access to a disposable copy of the licensed
OpenCV Zoo `largest_selfie.jpg` fixture (`people-one.jpg`). No sandbox entitlement
was broadened. Models: OpenCV 4.13.0, YuNet 2023mar, SFace 2021dec, recipe
`opencv-4.13.0+yunet-2023mar+sface-2021dec+oriented-imageio-2048-v1`.

| Measurement | Observed value |
| --- | ---: |
| Photo inference | 389 ms; 14 detections, 13 groupable descriptors |
| Index size | 200,000 synthetic normalized 128D descriptors |
| Shards | 4 × 50,000 entries |
| Shard replacement times | 57,769; 44,903; 44,923; 45,021 ms |
| Query batch | 128 queries, 50 global neighbors each (6,400 returned) |
| Native search | 1,256 ms |
| Total measured interval | 194,461 ms |
| Initial current RSS | 103,677,952 bytes |
| Sampled peak current RSS | 625,590,272 bytes |
| Final current RSS | 367,427,584 bytes |
| Sampled current-RSS growth | 521,912,320 bytes (497.73 MiB) |
| Process lifetime peak before / after | 126,255,104 / 636,223,488 bytes |
| Lifetime peak growth | 509,968,384 bytes (486.34 MiB) |
| Largest 10 ms timer interval | 45.7 ms |
| Interactions recorded during measurement | 4 button taps and 4 scroll updates |

Both measured growth calculations are below the 512 MiB additional-analysis
target. The native work ran while the virtualized list scrolled from the first
items through item 74 and the button count advanced; the resulting report was
read from the app's accessibility tree. This is observed interactivity, not a
frame-time distribution or a guarantee for every image or machine.

Descriptor generation yields every 256 entries, matching paged production
loading. Only one 50k input shard and a 128-query batch are deliberately retained
by the harness. The scan coordinator, Isar projection workload, and a user's full
collection UI are not included in this measurement; the independent 100k Isar
catalog check is recorded in `collections_catalog_benchmark.md`. Synthetic
descriptors exercise index scale and transport memory, not recognition accuracy.
Native fixtures/evaluation and both-architecture build checks remain separate.

The benchmark deletes only its unique, self-created index directory after the
measurement. Public fixture copies remain in the disposable QA folder for
subsequent sandbox checks.
