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
