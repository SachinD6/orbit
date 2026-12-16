# Orbit 0.17.2

Fix video lag on weak phones and expand video container support. MP4, MKV, and MOV play smoothly on a software-decoded emulator.

## Fixed

- **No more whole-screen rebuilds every 100 ms.** The video player used to call `setState` on the whole media screen on every position tick. Playback chrome now listens through `ValueListenableBuilder`, the video texture sits in its own `RepaintBoundary`, and slider drags use a small draft `ValueNotifier`. Only the time label, play state, and controls update.
- **One gateway read per range instead of one per block.** `GatewayBlockSource` now decrypts and assembles contiguous ciphertext runs. A 1 MiB playback chunk makes one gateway or TDLib call instead of four 256 KiB calls. Offsets use a binary search over parts.
- **Plaintext block cache.** Up to 48 decrypted 256 KiB blocks (12 MiB) stay in an LRU per playback stream. Repeated ranges, small seeks, probes, and player retries hit memory with zero gateway calls and zero extra decrypts.
- **Bounded streaming backpressure.** The loopback server disables output buffering and flushes each 1 MiB chunk before decrypting the next one. A paused, buffering, or seeking player can no longer let the server decrypt the rest of the file into memory.
- **Decrypt yields between blocks.** Each 256 KiB block decrypt yields to the event loop so frames and controls keep running while a chunk fills on slow CPUs.
- **Faster Telegram range polling.** The default TDLib download prefix poll interval dropped from 100 ms to 40 ms.

## Video and audio format support

- Video extensions routed to the player with correct HTTP content types: `.mp4`, `.m4v`, `.f4v`, `.mov`, `.qt`, `.mkv`, `.mk3d`, `.webm`, `.3gp`, `.3g2`, `.ts`, `.m2ts`, `.mts`, `.flv`, `.avi`, `.divx`, `.wmv`, `.asf`, `.mpg`, `.mpeg`, `.m2v`, `.vob`, `.ogv`, plus existing camera formats.
- Audio extensions: `.mp3`, `.m4a`, `.m4b`, `.mka`, `.aac`, `.wav`, `.wave`, `.ogg`, `.oga`, `.opus`, `.flac`, `.amr`, `.awb`.
- MP4, MKV, and MOV use ExoPlayer/Media3 extractors and play through the encrypted loopback range stream. Playback of a specific file still depends on the device having an Android codec for its audio and video tracks. AVI and WMV now open in the player, but ExoPlayer has no default AVI/WMV demuxer, so those depend on future extractor support.

## Verified

- 438 tests pass, 2 skipped by design. `flutter analyze` is clean.
- New tests cover contiguous block reads, repeated-range cache hits with zero gateway reads, reads larger than the block cache, expanded media content types, and MKV/MOV/WebM/TS/3GP/FLV routing through the player.
- Android 14 x86_64 emulator debug build, software decoding. Imported `sample.mp4`, `sample.mkv`, and `sample.mov` through the native picker and played each to `0:12 / 0:12`. No ExoPlayer errors in logcat. Screenshot saved at `docs/img/video.png`.

## Still open

- Physical arm64 phone frames-per-second profiling is still pending. The emulator uses software decoding and is slower than real hardware.
- Live Telegram-backed video streaming was not run against a real account in this release. The TDLib path now makes four times fewer range downloads and polls faster, but network playback remains unproven live.
- AVI, WMV, DivX, and RealMedia containers need a demuxer outside ExoPlayer's default extractors.

## Install

1. Download `Orbit.apk`.
2. Open the file.
3. If Android asks, allow installs from this source.
4. Install and open.

Full steps: [docs/INSTALL.md](https://github.com/SachinD6/orbit/blob/main/docs/INSTALL.md)

## Requirements

Android 8 or newer on a 64-bit phone. About 37 MB.

## Verify the download

Size. About 37 MB. Android 8 or newer, 64-bit phone.

SHA-256 of `Orbit.apk`. `d9e802777455daebcdd3514fb25072c4bccbc0ecf0a62c9cfd172b64d04e0e2d`
