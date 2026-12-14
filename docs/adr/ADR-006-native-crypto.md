# ADR-006 Native crypto through libsodium

Status. Accepted and implemented. Measured 15 to 26 times pure Dart on the same desktop corpus. Android artifacts are packaged and the FFI path is compiled into the APK. On-device encryption is still unrun.

Context. The pure Dart XChaCha20-Poly1305 binding measured 16.8 MB/s encrypt and 16.5 MB/s decrypt on this desktop through the benchmark harness. Block size from 256 KiB to 4 MiB barely moved the number, so the cipher is the limit, not chunking. A mid-range phone will be slower.

Consequences of staying pure Dart. A 4 GB backup costs about four minutes of CPU on this desktop, more on a phone. Battery drain and heat are real. Seeking video decrypts a block at a time, so 256 KiB at 16 MB/s is about 16 ms per block on desktop. Phone latency likely triples.

Decision. Move block AEAD to libsodium through `dart:ffi`. libsodium is small, stable, and ships XChaCha20-Poly1305 as `crypto_aead_xchacha20poly1305_ietf_encrypt` and its decrypt counterpart. Keep the pure Dart implementation as a test oracle and fallback behind one interface.

Contract that must not change. Nonce derivation, AAD layout, tag placement, block sizes, and the HKDF labels stay exactly as DATA_FORMAT.md defines. Only the primitive implementation swaps.

Benchmark gate. Measure the same benchmark lines on desktop and then on the emulator or phone. Accept native crypto only when it beats pure Dart on the same surface. Record numbers in docs/BENCHMARKS.md.
