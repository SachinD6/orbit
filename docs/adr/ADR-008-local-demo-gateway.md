# ADR-008 Local demo gateway

Status. Accepted for the pre credential phase. Not the production remote.

Context. Live Telegram needs an api_id, api_hash, and a throwaway account. None exist yet. The owner chose a usable local demo first. The UI and use cases still must go through the same gateway interface the live path will use.

Decision. A LocalGateway and LocalMetadataGateway implement the existing gateway interfaces on top of app private files.

- Parts are ciphertext under app support. Plaintext never reaches the gateway.
- Metadata messages are the same encrypted bytes the live channel will hold.
- Atomic temp plus rename for parts, index, and metadata messages.
- The local store is not durable across an uninstall. It exists to prove flows, not to replace Telegram.

Consequences.

- Local state must be vault scoped. The database file and gateway root live under `orbit/<vaultId>/` so a different phrase on the same install cannot read or mix another vault's rows. The bootstrap opens the environment only after a session exists, including a session created by onboarding in the same process.
- Import is capped at 32 MiB because the current upload path holds the whole file in memory. Live work needs streaming upload.
- Local file operations are synchronous, which is fine for demo sizes and widget tests but can block the UI for large parts.
- Release builds should not silently present the local store as a backup. Until live sync lands, the demo must say so. The onboarding copy currently promises phrase based restore, which only works against the live channel; with the local store, a reinstall loses ciphertext.
- When live TDLib becomes the default, keep LocalGateway behind a debug build flag or delete it to avoid shipping a fake remote.
