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

## Rule for numbers

Every reported number names its device surface. Emulator numbers are labelled as such and never passed off as phone numbers.
