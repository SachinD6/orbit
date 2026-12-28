# Orbit data format (schema v6)

Status. Reflects the current implementation in `app/lib/`. Changes to existing formats or schema tables need a migration and a test vector so existing vaults stay readable.

## Keys

- Master key. 32 random bytes generated on device.
- Recovery phrase. The master key encoded as 24 BIP39 words. Restore encodes the phrase back to the same 32 bytes.
- Derived keys. HKDF-SHA256 with zero salt, info = UTF-8 label, 32-byte output (`deriveOrbitKey`):
  - `metadata` — encrypted operation log messages and part caption envelopes.
  - `snapshot` — encrypted compacted vault snapshots.
  - `filewrap` — wraps per-file and per-bundle 32-byte content keys.
  - `dedup` — keyed HMAC-SHA256 content deduplication hash.
  - `vaultid` — first 16 bytes, lowercase hex (128-bit deterministic vault ID).
  - `thumb` — encrypted on-device thumbnail cache.
  - `database` — raw 32-byte SQLCipher key (64 lowercase hex characters).

## Identifiers

- Vault / Orbit ID. 128-bit value derived from the master key with HKDF-SHA256 label `vaultid`, first 16 bytes, lowercase hex. A new device with only the phrase can address the metadata channel. It is never random for a given phrase.
- Node ID. Random 128-bit value per file or folder.
- Version ID. Random 128-bit value (or `version-<uploadId>` / `bundle-<uploadId>` tokens, `[A-Za-z0-9_-]`, max 64 chars) per file content version.
- Upload ID. Random 128-bit value per upload attempt series. It makes resume idempotent.
- Device ID. Random 128-bit hex value generated per `deviceClockProvider` instance (currently in-memory per app session/provider lifetime rather than persisted across restarts; see `app/lib/main.dart`).

## Content blocks

- Plaintext block size. Stored per file version (`block_size`). App import default (`importBlockSize`) is **256 KiB** (`256 * 1024`).
- Block ciphertext. 24-byte nonce || XChaCha20-Poly1305 ciphertext || 16-byte tag (`cipherBlockOverhead = 40`).
- Nonce derivation. First 24 bytes of `HMAC-SHA256(fileKey, 'orbit-block-nonce-v1' || blockIndex u64 BE)`.
- Associated data. Format version byte (`0x01`), block index as unsigned 64-bit big endian, total blocks as unsigned 64-bit big endian, final flag byte (`0x01`/`0x00`), plaintext length as unsigned 32-bit big endian.
- Empty files. Stored as one sole final empty block (`totalBlocks == 1`). Non-final empty blocks are rejected.
- Parts. A part is a contiguous range of whole blocks (`part_block_count`, stored per file version) uploaded as one Telegram message.

## Bundles

- A bundle holds many small files back to back in one encrypted block stream.
- `bundles` and `bundle_entries` record each bundle's stream geometry and each member version's `(bundle_id, bundle_offset, length)`.
- Reading one file decrypts only the bundle blocks overlapping its entry range (`decryptBundleRange`).

## Message envelope (`PartHeader`)

Each part message carries an encrypted header in its caption prefixed with `o1:` (`partHeaderMarker`).

- Envelope fields (`formatVersion = 1`). `formatVersion`, `vaultId` (32 hex), `uploadId` (32 hex), `fileId` (32 hex), `versionId` (bounded `[A-Za-z0-9_-]`, max 64 chars), `partNumber` (1-based), `partCount`, `blockSize`, `partSize` (ciphertext byte length), `blockCount` (whole blocks in this part).
- The header is encrypted with the `metadata` key and encoded to fit the current Telegram caption limit read at runtime. It contains no file or folder names.
- A channel scan that decrypts these headers rebuilds the file to parts mapping even with no local database.

## Metadata channel

- Append-only encrypted operation log. One operation per entry.
- Operations. `create_folder`, `put_version`, `rename`, `move`, `delete_tombstone`, `restore`, `purge`.
- Each operation carries a hybrid logical clock stamp: physical milliseconds, logical counter, and `device_id` as the tiebreak.
- Periodic compacted snapshots. A snapshot is one encrypted blob with full node, version, bundle, bundle-entry, and applied op-id state.
- Restore. Load the latest snapshot, seed the reducer, then replay operations in clock order.
- Conflicts. Last write wins per field, decided by the hybrid clock.

## Local index

SQLCipher through Drift in WAL mode at **schema version 6**. The database is a cache; Telegram holds the durable copy for Telegram-backed vaults.

Schema history: v2 added `parity_sets` and `parity_shards`; v4 added `nodes.ext`, tie-break composite indexes, and partial indexes; v5 added `node_ocr` and `node_tags`; v6 added `favorites`, `hidden_nodes`, `recent_searches`, and `playback_positions`.

Tables:
- `nodes`: `id`, `parent_id`, `name`, `kind`, `created_physical`, `created_counter`, `created_device`, `updated_physical`, `updated_counter`, `updated_device`, `deleted_physical`, `deleted_counter`, `deleted_device`, `ext`.
- `file_versions`: `id`, `node_id`, `size`, `block_size`, `part_block_count`, `total_blocks`, `wrapped_file_key` (72 bytes: 24-byte nonce || 32-byte key || 16-byte tag), `dedup_hash`, `created_physical`, `created_counter`, `created_device`.
- `parts`: `id`, `version_id`, `part_number`, `chat_id`, `message_id`, `remote_file_id`, `remote_unique_id`, `offset`, `size`, `block_count`, `bundle_id` (nullable). The local TDLib int32 file id is never the durable reference.
- `bundles`: `id`, `size`, `block_size`, `total_blocks`.
- `bundle_entries`: `version_id`, `bundle_id`, `bundle_offset`, `length`.
- `ops`: `id`, `physical`, `counter`, `device_id`, `kind`, `payload`, `applied_at`.
- `jobs`: `id`, `kind`, `state`, `payload`, `attempts`, `next_run_at`, `created_at`, `updated_at`.
- `cache_blocks`: `part_id`, `block_index`, `file_path`, `size`, `last_accessed_at`.
- `settings`: `key`, `value`.
- `parity_sets`: `version_id`, `k`, `parity_count`, `shard_size`, `total_size`.
- `parity_shards`: `version_id`, `shard_index`, `path`.
- `node_ocr`: `node_id`, `version_id` (nullable), `text`, `updated_at`.
- `node_tags`: `node_id`, `tag`, `source`, `created_at`.
- `favorites`: `node_id`, `created_at`.
- `hidden_nodes`: `node_id`.
- `recent_searches`: `query`, `used_at`.
- `playback_positions`: `node_id`, `position_ms`, `updated_at`.

Virtual table and indexes:
- `nodes_fts` (FTS5 over `nodes.name`, synced by `nodes_ai`, `nodes_ad`, `nodes_au` triggers).
- Indexes: `nodes_parent_id`, `nodes_name`, `nodes_parent_kind_name`, `nodes_kind_updated`, `nodes_live_kind_ext` (partial where `deleted_physical IS NULL`), `nodes_trashed` (partial where `deleted_physical IS NOT NULL`), `file_versions_node_created`, `parts_version_number`, `node_tags_tag`.

## Streaming

A loopback HTTP server on 127.0.0.1 with a random port and a per-session token serves Range requests.

- Byte range maps to block range.
- Only needed blocks download by part offset and length through the gateway.
- TDLib downloadFile supports offset and limit, but docs guarantee only one contiguous downloaded prefix from the download offset. Each range read downloads its own range and verifies decrypted bytes before serving.
- Ciphertext blocks may cache on disk. Plaintext never caches.
