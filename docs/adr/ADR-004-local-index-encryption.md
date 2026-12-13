# ADR-004 Local index protection

Status. Open. Decision owed before the Drift schema locks in Phase 1.

Context. The local SQLite index is a cache on the owner device. Telegram holds only ciphertext and the metadata channel holds encrypted names. Search as you type needs fast name lookup locally.

Options.
- Plain SQLite in app-private storage. Fast and simple. Names sit readable if the device storage is extracted from an unlocked or rooted device.
- SQLCipher with a key from the source keystore. Names stay encrypted at rest. Search still works after unlock because FTS runs on the decrypted cache in memory and on disk under the cipher.

Partial decision already safe either way. The durable copy in Telegram never holds plaintext names. This ADR only governs the on-device cache.

Leaning. SQLCipher, because a lost phone should not hand over a readable filename tree. Performance cost gets measured in the Phase 2 benchmark harness before the schema freezes.
