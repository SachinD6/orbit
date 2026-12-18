# Benchmarks and synthetic data

Status. Targets from the brief. Harness lands with Phase 1 code.

## Targets on a mid-range 2021 phone class device

- Folder open at or under 50 ms p95 for a 1,000,000 node vault index.
- Search as you type at or under 100 ms p95 with FTS5.
- Smooth scroll of a 100,000 item folder.
- Warm cold start to interactive at or under 1 second.
- Steady memory at or under 250 MB.
- A 50,000 small file queue does not degrade the UI.

## Harness plan

- Synthetic generator writes a seeded vault index. Seeded means every run builds the same tree, so regressions compare cleanly.
- Generator scales. Small runs for CI speed. Large runs for the 1M node target on demand.
- Benchmarks run as Dart tests with recorded numbers. CI fails when a target regresses past an agreed margin.
- Crypto benchmarks measure block encrypt and decrypt throughput per block size on the pure Dart package first. Device numbers replace emulator numbers as soon as a device exists.

## Measured, 2026-12-14, desktop, pure Dart crypto

Surface. This dev machine, Linux x64, Flutter 3.24.5, `dart run tool/benchmark.dart`. Not a phone.

- XChaCha20-Poly1305 encrypt about 16.8 MB/s, decrypt about 16.5 MB/s. Block size 256 KiB to 4 MiB did not change it. Cipher bound.
- Native libsodium through FFI, same surface, same 64 MiB corpus. Encrypt 257 to 298 MB/s, decrypt 366 to 443 MB/s across 1, 2, and 4 MiB blocks, two runs. That is 15 to 26 times the pure Dart backend. Ciphertext is byte identical between backends for the same key, nonce, and AAD, and each backend decrypts the other's output.
- In-memory index, 200k nodes, children query about 3.6 ms per query, prefix search about 30.7 ms per query. Full scan per query, so Drift indexes will replace this.
- Loopback range server, 50 requests of 16 KiB, mean 18.4 ms, p95 32.6 ms. Bound by decrypting one 256 KiB block per touched block.

Consequence. Native crypto is required. See ADR-006.

## Rule for numbers

Every reported number names its device surface. Emulator numbers are labelled as such and never passed off as phone numbers.

## Measured, 2026-12-15, desktop_v1, real Drift database

Surface. This dev machine, Linux x64, 12 cores, Flutter 3.24.5, Dart 3.5.4. Tool runs used a file-backed SQLCipher `OrbitDatabase` in a temp file. The gate test used a memory database. Desktop only. No phone or emulator numbers appear in this section. Load average on 12 cores rose from 2.9 at the start of the 1M run to 7.6 at the end, so read the wide folder and recent p95 values as single-run desktop readings with variance. Their mean and p50 values sit in the same lines.

How to run. `dart run tool/benchmark.dart --quick` seeds 20,000 nodes. Plain `dart run tool/benchmark.dart` seeds 200,000. `--scale=1000000` seeds 1M and exists to keep normal runs fast. The gate runs with `ORBIT_BENCH=1 flutter test test/benchmark_gate_test.dart` and skips with a reason when the variable is absent. Plain Dart can load `lib/db/database.dart` because that file selects `lib/db/cipher_loader_stub.dart` when `dart.library.ui` is unavailable. Flutter paths import the real `sqlcipher_flutter_libs` loader.

Tree shape. `lib/bench/drift_seed.dart` writes a deterministic tree (seed 42, fanout 32) in batches of 5,000 rows. FTS triggers fire per row, as they do for app writes. The root folder holds 33 children. A deep folder (`root > deep-1 > deep-2 > wide-folder`) holds `nodeCount / 10` children, capped at 100,000: 2,000 at 20k nodes, 20,000 at 200k, 100,000 at 1M. Remaining nodes fill a breadth-first tree under the root. Seeding time is printed on its own line and excluded from query timings. Each query loop ran one untimed warmup, then 50 timed runs, except recent (20 runs) and broad search (10 runs). The harness throws when returned row counts differ from seeded counts, so a fast line cannot hide skipped work.

Actual lines, `--quick`, 20,000 nodes:

```
bench drift_seed surface=desktop_v1 nodes=20000 fanout=32 wide_children=2000 seed=42 batch=5000 ms=1235.982 nodes_per_s=16181.465
bench drift_folder_open surface=desktop_v1 nodes=20000 fanout=32 wide_children=2000 seed=42 folder=root rows=33 queries=50 warmup=1 hits=1650 mean_ms=0.584 p50_ms=0.524 p95_ms=0.826 target_ms=50
bench drift_folder_open surface=desktop_v1 nodes=20000 fanout=32 wide_children=2000 seed=42 folder=wide_deep rows=2000 queries=50 warmup=1 hits=100000 mean_ms=15.060 p50_ms=14.747 p95_ms=16.877 target_ms=50
bench drift_search surface=desktop_v1 nodes=20000 fanout=32 wide_children=2000 seed=42 kind=selective prefix_source=sample_name_drop_last_char queries=50 warmup=1 hits=150 mean_ms=0.354 p50_ms=0.352 p95_ms=0.446 target_ms=100
bench drift_search surface=desktop_v1 nodes=20000 fanout=32 wide_children=2000 seed=42 kind=broad_prefix2 prefix_len=2 queries=10 warmup=1 hits=12380 mean_ms=9.660 p50_ms=9.706 p95_ms=10.409
bench drift_recent surface=desktop_v1 nodes=20000 fanout=32 wide_children=2000 seed=42 kind=one_shot_limit100_bench_only rows=100 queries=20 warmup=1 hits=2000 mean_ms=79.924 p50_ms=79.748 p95_ms=81.229
bench drift_children_page surface=desktop_v1 nodes=20000 fanout=32 wide_children=2000 seed=42 kind=bench_only_limit100_offset page_size=100 folder_rows=2000 queries=50 warmup=1 hits=5000 mean_ms=3.239 p50_ms=3.518 p95_ms=3.731
bench drift_cold_open surface=desktop_v1 nodes=20000 fanout=32 wide_children=2000 query=childrenOf_root_folder rows=33 ms=3.589 cache=os_warm_same_process
bench drift_memory_rss surface=desktop_v1 nodes=20000 fanout=32 wide_children=2000 vmrss_mb=385.641 measured=true source=proc_self_status_VmRSS
```

Actual lines, default run, 200,000 nodes:

```
bench drift_seed surface=desktop_v1 nodes=200000 fanout=32 wide_children=20000 seed=42 batch=5000 ms=10443.592 nodes_per_s=19150.499
bench drift_folder_open surface=desktop_v1 nodes=200000 fanout=32 wide_children=20000 seed=42 folder=root rows=33 queries=50 warmup=1 hits=1650 mean_ms=0.566 p50_ms=0.524 p95_ms=0.842 target_ms=50
bench drift_folder_open surface=desktop_v1 nodes=200000 fanout=32 wide_children=20000 seed=42 folder=wide_deep rows=20000 queries=50 warmup=1 hits=1000000 mean_ms=245.948 p50_ms=227.658 p95_ms=392.597 target_ms=50
bench drift_search surface=desktop_v1 nodes=200000 fanout=32 wide_children=20000 seed=42 kind=selective prefix_source=sample_name_drop_last_char queries=50 warmup=1 hits=1401 mean_ms=1.152 p50_ms=0.926 p95_ms=2.715 target_ms=100
bench drift_search surface=desktop_v1 nodes=200000 fanout=32 wide_children=20000 seed=42 kind=broad_prefix2 prefix_len=2 queries=10 warmup=1 hits=124009 mean_ms=185.901 p50_ms=183.892 p95_ms=210.401
bench drift_recent surface=desktop_v1 nodes=200000 fanout=32 wide_children=20000 seed=42 kind=one_shot_limit100_bench_only rows=100 queries=20 warmup=1 hits=2000 mean_ms=1043.688 p50_ms=1040.991 p95_ms=1074.501
bench drift_children_page surface=desktop_v1 nodes=200000 fanout=32 wide_children=20000 seed=42 kind=bench_only_limit100_offset page_size=100 folder_rows=20000 queries=50 warmup=1 hits=5000 mean_ms=33.236 p50_ms=43.778 p95_ms=48.715
bench drift_cold_open surface=desktop_v1 nodes=200000 fanout=32 wide_children=20000 query=childrenOf_root_folder rows=33 ms=5.600 cache=os_warm_same_process
bench drift_memory_rss surface=desktop_v1 nodes=200000 fanout=32 wide_children=20000 vmrss_mb=297.176 measured=true source=proc_self_status_VmRSS
```

Actual lines, `--scale=1000000`, 1M nodes:

```
bench drift_seed surface=desktop_v1 nodes=1000000 fanout=32 wide_children=100000 seed=42 batch=5000 ms=53172.359 nodes_per_s=18806.764
bench drift_folder_open surface=desktop_v1 nodes=1000000 fanout=32 wide_children=100000 seed=42 folder=root rows=33 queries=50 warmup=1 hits=1650 mean_ms=0.604 p50_ms=0.457 p95_ms=0.848 target_ms=50
bench drift_folder_open surface=desktop_v1 nodes=1000000 fanout=32 wide_children=100000 seed=42 folder=wide_deep rows=100000 queries=50 warmup=1 hits=5000000 mean_ms=1053.067 p50_ms=1061.741 p95_ms=1138.010 target_ms=50
bench drift_search surface=desktop_v1 nodes=1000000 fanout=32 wide_children=100000 seed=42 kind=selective prefix_source=sample_name_drop_last_char queries=50 warmup=1 hits=1158 mean_ms=1.085 p50_ms=0.837 p95_ms=2.998 target_ms=100
bench drift_search surface=desktop_v1 nodes=1000000 fanout=32 wide_children=100000 seed=42 kind=broad_prefix2 prefix_len=2 queries=10 warmup=1 hits=625055 mean_ms=1007.705 p50_ms=984.913 p95_ms=1318.058
bench drift_recent surface=desktop_v1 nodes=1000000 fanout=32 wide_children=100000 seed=42 kind=one_shot_limit100_bench_only rows=100 queries=20 warmup=1 hits=2000 mean_ms=6547.921 p50_ms=6040.211 p95_ms=9162.000
bench drift_children_page surface=desktop_v1 nodes=1000000 fanout=32 wide_children=100000 seed=42 kind=bench_only_limit100_offset page_size=100 folder_rows=100000 queries=50 warmup=1 hits=5000 mean_ms=246.979 p50_ms=258.211 p95_ms=322.855
bench drift_cold_open surface=desktop_v1 nodes=1000000 fanout=32 wide_children=100000 query=childrenOf_root_folder rows=33 ms=30.654 cache=os_warm_same_process
bench drift_memory_rss surface=desktop_v1 nodes=1000000 fanout=32 wide_children=100000 vmrss_mb=77.758 measured=true source=proc_self_status_VmRSS
```

Verdict against the 1M targets, desktop_v1 only:

- Folder open on a normal folder passes on this desktop. Root folder open measured p95 0.848 ms at 1M nodes (33 rows, 1,650 hits verified), under the 50 ms phone target. Phone behaviour stays unproven.
- Search with a selective prefix passes on this desktop. Measured p95 2.998 ms at 1M (23 hits per query on average), under the 100 ms phone target. A broad two-character prefix measured p95 1,318.058 ms at 1M and returned about 62,500 hits per query. Cost scales with hits returned and `searchByName` has no LIMIT, so short broad prefixes miss the 100 ms target on this desktop as well.
- Reading every child of the 100,000 item folder fails the 50 ms figure by a wide margin. Measured p95 1,138.010 ms at 1M, bound by sorting and mapping 100,000 rows per query (5,000,000 hits verified over 50 queries, about 10.5 microseconds per row at the mean). The DAO returns all children and has no paging, so smooth scroll of a 100,000 item folder stays unproven. A bench-only LIMIT 100 OFFSET page measured p95 322.855 ms because SQLite sorts the whole folder for every page.
- Recent is slow at 1M even in bench-only form. A one-shot LIMIT 100 version of the recent CTE measured p95 9,162.000 ms. The recursive live-folder CTE walks the whole tree and the sort covers every file on each query. The DAO `watchRecentFiles` returns every file with no limit, so its first emission costs more than the line above. Recent needs a limited, index-ordered DAO query before it can meet any latency target at 1M. This task excluded DAO edits, so the finding stands as measured.
- Cold open measured 30.654 ms at 1M for reopening the seeded file and running one root folder query. The OS cache stayed warm in the same process (`cache=os_warm_same_process`), so the line measures a new connection and SQLCipher unlock on an existing file, not a cold disk cache.
- Memory is a point-in-time reading, not a steady state. `VmRSS` at the end of the same process read 385.641 MB at 20k nodes, 297.176 MB at 200k and 77.758 MB at 1M. That spread on one machine points at GC timing and buffers retained from the crypto and index benches that run earlier in the same process. No steady-state or phone memory claim follows from these lines.

Gate. `test/benchmark_gate_test.dart` seeds 200,000 nodes in a memory database and asserts root folder open p95 under 250 ms, wide folder p95 under 1,000 ms and search p95 under 500 ms. Phone targets are 50 ms and 100 ms. The ceilings sit above measured desktop baselines and catch order-of-magnitude regressions on shared runners. Measured gate line from 2026-12-15:

```
benchmark_gate surface=desktop_v1 nodes=200000 wide_children=20000 folder_open_p95_ms=1.462 wide_folder_p95_ms=220.761 search_p95_ms=1.563 folder_ceiling_ms=250.0 wide_ceiling_ms=1000.0 search_ceiling_ms=500.0
```

## Measured, 2026-12-16, desktop_v2 performance pass

Surface. Same 12 core Linux x64 dev machine, Flutter 3.24.5, Dart 3.5.4, host SQLCipher. Default runs use the 200,000 node deterministic Drift seed (20,000 wide-folder children, 20,000 row seed batch). Load average during the final default tool run was 2.95. Numbers compare against the 2026-12-15 `desktop_v1` section above and the pre-fix audit probes run on the same machine. These are desktop readings, not phone results.

How to rerun. `dart run tool/benchmark.dart`, the targeted index probe `dart run tool/perf_probe.dart`, and `/tmp/opencode/bench_after_crypto.dart` for the crypto and HMAC probes (the last is a scratch script, not committed). `ORBIT_BENCH=1 flutter test test/benchmark_gate_test.dart` still runs the CI regression gate.

Crypto. Tool output, one default run per side, 64 MiB per block size, `encryptBlock` through the default libsodium backend:

```
                                    before 2026-12-15   after 2026-12-16
crypto_encrypt 256 KiB block        161.96 MB/s         255.20 MB/s
crypto_encrypt 1 MiB block          280.32 MB/s         396.72 MB/s
crypto_encrypt 4 MiB block          290.10 MB/s         440.54 MB/s
explicit libsodium backend 1 MiB    307.72 MB/s         433.39 MB/s
```

Limiter and what changed. `SodiumCrypto` now reuses native input, output, key, nonce, and AAD buffers instead of six malloc/free calls per block, and `BlockCipher.seal(prefix:)` writes the 24 byte nonce directly into the returned allocation, removing one full ciphertext allocation and copy per block. Both runs used the same tool and machine; they were single tool runs separated by load average 2.77 before and 2.95 after, so treat the exact percentages as soft and the direction and removal of copies as structural. Decrypt path changed only its buffers; the final run read 308 to 404 MB/s across block sizes and is not claimed as an improvement because the earlier run varied 366 to 443 MB/s.

Dedup hashing. Scratch probe `/tmp/opencode/bench_after_crypto.dart`, 32 MiB in 256 KiB chunks, single run each path on this desktop. Dart `crypto.Hmac` read 54.8 MB/s; native `crypto_auth_hmacsha256_init/update/final` read 178.0 MB/s and matched the Dart digest byte for byte. Earlier audit runs put Dart at 53 to 55 MB/s; repeated post-fix runs read 176.4 to 180.4 MB/s. That is about 3.3 times faster and makes the pre-upload hash pass bounded by native HMAC rather than pure Dart SHA-256.

Drift index at 200k nodes. `tool/perf_probe.dart` seeds a fresh file-backed SQLCipher database and times one warmup plus the listed runs. Pre-fix values come from the audit probes on the same deterministic seed. Values below are from the committed probe run; an earlier probe run read 23.5 ms summary, 4.8 ms recent, 4.4 ms bounded search, 0.88 ms first page, and 0.91 ms deep page.

```
surface=desktop_v1 nodes=200000
operation                              before          after            runs
librarySummary (recursive CTE)         1090 ms median  23.914 ms median 10
watchRecentFiles first emission        93 ms median    7.010 ms median  10
searchByName broad 2-char, no limit    208.94 ms mean  195.70 ms median 5
searchByName broad 2-char, limit 200   n/a             3.741 ms median  10
searchByName selective prefix          1.45 ms median  1.477 ms median  20
childrenPageWithMeta first 100         n/a             1.157 ms median  20
childrenPageWithMeta deep cursor 100   n/a             1.192 ms median  20
```

How each win works. `librarySummary` now groups `(kind, ext)` over a partial live index instead of running `lower(name) LIKE` over a recursive tree, and subtracts live descendants of tombstones only when tombstones exist. `watchRecentFiles` fetches 1,000 indexed candidates, checks ancestors in batched IN queries per depth, and loads another candidate page only when trashed rows hide visible ones. Bounded search takes the first 1,000 matching FTS rowids, joins them, then sorts and limits 200; unbounded broad search is unchanged at about 209 ms, which is why the UI passes limit 200. Paged library rows carry child counts and newest sizes through correlated index seeks, removing the separate counts and sizes watchers and their growing IN lists.

Caveats. Desktop SQLCipher only. The seed stores one node shape and no file versions for most rows; the correlated size seek is bounded by the v4 `(node_id, created_physical, created_counter, created_device)` index, and watch queries were not measured with 100k live versions on Android. The 2 to 4x scan estimate from switching `temp_store=MEMORY` and `cache_size=-16 MiB` is not separately isolated here. Phone targets still need on-device gates. CI gate run with `ORBIT_BENCH=1 flutter test test/benchmark_gate_test.dart`: `benchmark_gate surface=desktop_v1 nodes=200000 wide_children=20000 folder_open_p95_ms=1.267 wide_folder_p95_ms=199.058 search_p95_ms=1.553 folder_ceiling_ms=250.0 wide_ceiling_ms=1000.0 search_ceiling_ms=500.0`. The wide folder line still measures the legacy all-rows `childrenOf` path, not the paged UI query.

Import pipeline. Verified by tests rather than a timed Android microbenchmark. Queue completion of a 2 part upload records parity with `downloadCalls == 0`. A cached share or picker source moves into staging and no longer copies bytes when rename succeeds on the same volume. A staging row with a surviving source restarts its copy and completes after queue recreation. The desktop `LocalGateway` is a demo backend and is not representative of Telegram network throughput, so no upload throughput claim is made from it.

## Media streaming path, 2026-12-16

No new phone frame-rate claim. The video path was changed at three structural points, each checked by tests and emulator playback rather than a new absolute throughput benchmark.

- **Gateway calls per playback chunk.** The loopback server streams in 1 MiB chunks. Before 0.17.2 a 1 MiB chunk of 256 KiB blocks made four `downloadRange` calls and four decrypts. `GatewayBlockSource` now fetches one contiguous ciphertext range and decrypts its overlapping blocks once. `test/stream_server_test.dart` proves a two-block range makes one 112-byte gateway read instead of two 56-byte reads; `test/media_stream_test.dart` proves an immediate repeat range makes zero gateway reads.
- **Cache and backpressure limits.** Plaintext block cache is capped at 48 blocks, 12 MiB per playback stream, with 256 KiB blocks. `test/stream_server_test.dart` covers requests larger than a small cache staying byte exact. `LocalStreamServer` sets `bufferOutput = false` and awaits `response.flush()` per 1 MiB chunk, so a paused or seeking client applies backpressure instead of allowing unbounded decrypt-ahead buffering.
- **UI update scope.** The old player called `setState` on the whole `MediaView` for every 100 ms video_player position tick. Controls and time now rebuild through `ValueListenableBuilder`, with the `VideoPlayer` texture and control bar in separate `RepaintBoundary` widgets. Emulator software playback verified MP4, MKV, and MOV reach `0:12 / 0:12`; per-format routing tests cover MKV, MOV, WebM, TS, 3GP, and FLV.
- **TDLib poll default.** Constructor default changed from 100 ms to 40 ms. This is a latency tune, not a measured live-network improvement; Telegram-backed video still needs live proof.

## Phone benchmark gate

Status. Harness landed in `app/integration_test/phone_benchmark_test.dart`. A 100,000-node smoke run (`--dart-define=ORBIT_BENCH_NODES=100000 --dart-define=ORBIT_BENCH_SURFACE=android_emulator`) passed on an Android 14 x86_64 emulator with the same 50 ms / 50 ms / 100 ms thresholds and `full_gate=false`. Full 1M-node numbers and physical arm64 proof are still required.

How to run. On a connected Android device:

```
cd app && flutter test integration_test/phone_benchmark_test.dart -d <device-id>
```

Smoke run with fewer nodes for build and harness checks:

```
cd app && flutter test integration_test/phone_benchmark_test.dart -d <device-id> --dart-define=ORBIT_BENCH_NODES=100000
```

Omit `ORBIT_BENCH_NODES` or set it to `1000000` for the full 1M gate. The smoke run asserts the same thresholds and prints `full_gate=false`, so it is not a 1M result. The desktop CI gate command is unchanged: `ORBIT_BENCH=1 flutter test test/benchmark_gate_test.dart` from `app/`.

What is measured. Each run seeds a fresh file-backed SQLCipher `OrbitDatabase.at` under a temp directory with `seedDriftDatabase` (`fanOut=32`, `seed=42`), 1,000,000 nodes by default. It runs one untimed warmup, then 50 timed runs each for:

- Root folder paged open: `childrenPageWithMeta(benchRootId, limit: 100, afterKindNameId: null)`. Target p95 under 50 ms.
- Wide folder first page: `childrenPageWithMeta(seed.wideFolderId, limit: 100, afterKindNameId: null)`. Target p95 under 50 ms. At 1M nodes the wide folder holds 100,000 children.
- Selective search: take a seeded sample name, drop the last character, run `searchByName(prefix, limit: 200)`. Target p95 under 100 ms.
- Recent first emission: first event from `watchRecentFiles()`. Informational only, printed as `recent_first_ms`, with no hard timing gate.

Every timed query must return rows or the harness throws. It prints one `bench phone_gate` line with the surface, node count, wide children count, p95 values, `targets=50/50/100`, `full_gate`, `phone_targets_met`, hit counts, and seed time. The temp database and directory are deleted in `finally`.

Surface naming. `ORBIT_BENCH_SURFACE` defaults to `android_device` and is printed on the result line. Pass `--dart-define=ORBIT_BENCH_SURFACE=<label>` on an emulator, for example `emulator_api34_software`, and never report emulator numbers as phone numbers. A phone claim needs a physical arm64 run with the device surface named.

Expectations. On `desktop_v1`, seeding 1M nodes took 53.2 s. Phone and emulator seeding will take longer, so the harness timeout is 20 minutes and the device should stay plugged in and awake. Budget hundreds of MB of free app-cache space for the 1M encrypted database plus FTS index, and transient process memory for seeding and the 50 query runs. Neither disk nor memory has been measured on a phone yet.
