# ADR-004 Local index protection

Status. Decided and implemented in 0.7.0. SQLCipher with a raw HKDF-derived key.

Context. The local SQLite index is a cache on the owner device. Telegram holds only ciphertext and the metadata channel holds encrypted names. Search as you type needs fast name lookup locally.

Options.
- Plain SQLite in app-private storage. Fast and simple. Names sit readable if the device storage is extracted from an unlocked or rooted device.
- SQLCipher with a key from the source keystore. Names stay encrypted at rest. Search still works after unlock because FTS runs on the decrypted cache in memory and on disk under the cipher.

Partial decision already safe either way. The durable copy in Telegram never holds plaintext names. This ADR only governs the on-device cache.

Decision taken. SQLCipher, because a lost phone should not hand over a readable filename tree. Key is HKDF-SHA256 label database, hex form, PRAGMA key x'<hex>'. Legacy plaintext databases migrate in place through an attached copy with row counts verified before replacement. The cipher_version guard makes a plain sqlite3 fallback throw instead of storing plaintext. Host tests need a system libsqlcipher or the bundled build output. Android on-device open was not run in the implementing pass.
