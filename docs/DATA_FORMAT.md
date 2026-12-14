# Orbit data format v1 draft

Status. Draft for Phase 0. Versioned. Changes after Phase 1 ship need a version bump and a migration note.

## Keys

- Master key. 32 random bytes generated on device.
- Recovery phrase. The master key encoded as 24 BIP39 words. Restore encodes the phrase back to the same 32 bytes.
- Derived keys. HKDF-SHA256 with distinct labels for metadata, snapshot, file wrapping, and dedup.

## Identifiers

- Orbit ID. 128-bit value derived from the master key with HKDF-SHA256 label `vaultid`, first 16 bytes, hex. A new device with only the phrase can address the metadata channel. It is never random for a given phrase.
- Node ID. Random 128-bit value per file or folder.
- Version ID. Random 128-bit value per file content version.
- Upload ID. Random 128-bit value per upload attempt series. It makes resume idempotent.
- Device ID. Random 128-bit value per install.

## Content blocks

- Plaintext block size. Stored per file version. Candidate default is 1 MiB pending Phase 0 benchmarks.
- Block ciphertext. Nonce 24 bytes, then XChaCha20-Poly1305 ciphertext including the 16-byte tag. Nonce is stored with the ciphertext.
- Associated data. Format version byte, block index as unsigned 64-bit big endian, total blocks as unsigned 64-bit big endian, final flag byte, plaintext length as unsigned 32-bit big endian.
- Parts. A part is a byte range of whole blocks uploaded as one Telegram message. Part size is stored per file version.

## Bundles

- A bundle holds many small files back to back in one block stream.
- The index stores bundle part reference, offset, and length per file.
- Reading one file decrypts only the blocks overlapping its range.

## Message envelope

Each part message carries an encrypted header in its caption.

- Envelope fields. Orbit ID, upload ID, file ID, part number, part count, block size, format version.
- The header is encrypted with the metadata key and encoded to fit the current Telegram caption limit. The limit itself is read at runtime and never hardcoded in the format.
- A channel scan that decrypts these headers rebuilds the file to parts mapping even with no local database.

## Metadata channel

- Append-only encrypted operation log. One operation per entry.
- Operations. create_folder, put_version, rename, move, delete tombstone, restore, purge.
- Each operation carries a hybrid logical clock stamp. Physical milliseconds, logical counter, device ID as the tiebreak.
- Periodic compacted snapshots. A snapshot is one encrypted blob with full node and version state at a clock stamp.
- Restore. Load the latest snapshot, then replay later operations in clock order.
- Conflicts. Last write wins per field, decided by the hybrid clock.

## Local index

SQLite through Drift in WAL mode. The database is a cache. Telegram holds the durable copy.

Tables.
- nodes. id, parent_id, name, kind, created_at, updated_at, deleted_at, version_clock.
- file_versions. id, node_id, size, block_size, part_size, total_blocks, wrapped_file_key, dedup_hash, content_hash, created_at.
- parts. id, version_id, part_number, channel_id, message_id, offset, size, block_count, bundle_id nullable, remote_file_id, remote_unique_id. The local TDLib int32 file id is never the durable reference. Telegram docs do not guarantee its lifetime across database wipes.
- bundles. id, size, block_size, total_blocks.
- bundle_entries. version_id, bundle_id, bundle_offset, length.
- ops. id, clock fields, device_id, kind, payload ciphertext, applied_at.
- jobs. id, kind, state, payload, attempts, next_run_at, created_at, updated_at.
- cache_blocks. part_id, block_index, file_path, size, last_accessed_at.
- settings. key, value.

Indexes sit on parent_id and name. FTS5 indexes names for search as you type.

## Streaming

A loopback HTTP server on 127.0.0.1 with a random port and a per-session token serves Range requests.

- Byte range maps to block range.
- Only needed blocks download by part offset and length through the gateway.
- TDLib downloadFile supports offset and limit, but docs guarantee only one contiguous downloaded prefix from the download offset. Each range read downloads its own range and verifies decrypted bytes before serving.
- Ciphertext blocks may cache on disk. Plaintext never caches.
