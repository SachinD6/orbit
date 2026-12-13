# ADR-003 Per-block AEAD encryption and small file bundling

Status. Proposed. Benchmark in Phase 0 confirms or revises part size and the exact Dart crypto binding.

Context. Video must seek without full download. Thousands of tiny files must not mean thousands of Telegram messages.

Decision.
- Each file version gets a fresh random 32-byte file key. The file key is wrapped with a key derived from the master key by HKDF-SHA256.
- Content is cut into fixed size plaintext blocks. Part size in Phase 0 benchmarking chooses the block size. Block size is stored per file version, never assumed.
- Each block is encrypted with XChaCha20-Poly1305. The nonce is 24 bytes derived by HMAC-SHA256 over the file key and block index under a versioned label. One file key serves one file version only, so a key and nonce pair never repeats.
- Associated data binds format version, block index, total block count, a final-block flag, and plaintext length. A missing final block or a changed length fails decryption. That detects truncation.
- Parts split only at block boundaries. A part holds whole blocks.
- Small files pack into a bundle. The bundle is encrypted as one block stream. An encrypted offset table in metadata maps each bundled file to bundle part, offset, and length. Each file stays addressable and streamable.
- Dedup uses a keyed HMAC-SHA256 of content with a vault secret. Telegram stores only ciphertext. Equal plaintexts inside one vault map to one stored copy.

Crypto binding. The brief names libsodium. Phase 0 must compare the libsodium Dart binding against the pure Dart cryptography package for correctness and speed on a mid-range phone class device. All crypto sits behind one internal interface so the binding can swap without touching callers.

Key derivation. HKDF-SHA256 from the 256-bit master key derives a metadata key, a snapshot key, a file wrapping key, and a dedup secret, each under its own label.
