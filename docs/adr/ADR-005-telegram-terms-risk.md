# ADR-005 Telegram terms risk

Status. Reviewed 2026-12-16 against the official Telegram API Terms of Service and Sponsored Messages documentation, updated 2026-12-26 for guided BYO sign-in defaults and rate-limit hardening. Risk remains open. No written confirmation from Telegram.

## Official text checked

Source. https://core.telegram.org/api/terms and https://core.telegram.org/api/sponsored-messages, read 2026-12-16.

- Clause 1.3. Client developers must make all basic features of the main Telegram apps work in their app and when their users talk to other Telegram users. Forcing users of other Telegram clients to install the app to view content is forbidden.
- Clause 1.5. Data obtained from Telegram may not be used to train or develop AI or machine learning models.
- Clause 2.1. The app must obtain its own `api_id`.
- Clause 2.2. Users must be told the app uses the Telegram API and is part of the Telegram ecosystem, prominently in store listings and any in-app intro.
- Clause 2.3. The app title must not contain "Telegram" unless prefixed with "Unofficial".
- Clause 2.4. Do not use the official Telegram logo.
- Clause 3.3. If an app allows access to content from Telegram channels, it must include support for official sponsored messages and must not interfere with them. Telegram's sponsored messages page says third-party apps that allow access to Telegram channel content must display official sponsored messages or be disconnected.
- Clause 4. Account bans. Flooding, spam, and faking counters lead to a permanent ban. Accounts that log in through unofficial API clients are automatically observed.

## Reading for Orbit

Orbit is a storage client, not a chat client. It uses MTProto through TDLib only to sign in, create or find the user's own `Orbit Vault` channel, post encrypted documents, and read those documents back. It has no public channel directory, does not browse or show public channels, and shows no readable Telegram content to other users.

Risk 1. Clause 1.3 could be read to require any app built on the Telegram API to implement the basic feature set of the main Telegram apps. Orbit does not. A narrow storage-client reading is arguable, but no official exemption for storage-only clients was found.

Risk 2. Clause 3.3 literally covers apps that allow accessing content from Telegram channels. Orbit accesses the user's own channel through the API to read back ciphertext. It does not render channel feeds or sponsored messages. Telegram could still treat that channel access as covered and require sponsored message support. That reading needs Telegram's written answer.

Risk 3. Official release builds still compile `ORBIT_TELEGRAM_API_ID` / `ORBIT_TELEGRAM_API_HASH` via `--dart-define` so existing users who already signed in with the shared pair stay uninterrupted and Settings can detect shared-key sessions. Shared credentials pool traffic and abuse reputation across all users, raise rate-limit and revocation blast radius, and can be extracted from a public client binary. Starting with this change, all new Telegram sign-ins default to a guided Bring Your Own `api_id` / `api_hash` flow (my.telegram.org) so each user runs under their own developer credentials, and existing shared-key users receive a dedicated Settings → Backup "Bring your own Telegram API key" card explaining why switching is safer and migrating their session without deleting any files or channel data.

## Mitigations applied

- App title is Orbit with no Telegram word or logo.
- In-app disclosures appear on the Telegram sign-in flow and Settings: Orbit uses the Telegram API, is not affiliated with Telegram, recommends a secondary account and keeping another backup, and notes that personal API keys isolate traffic from shared builds.
- New sign-ins default to guided per-user `api_id` / `api_hash` setup (3-step guide + automatic clipboard fill + 1-tap paste). Existing shared-key users remain unaffected and can switch keys safely in Settings → Backup with zero data loss.
- The API login remains optional. Local vaults do not touch Telegram.
- Proactive baseline pacing and unified global limiting: all Telegram writes (uploads, metadata posts, part/metadata deletes, channel creation) and reads/discovery share one `AdaptiveUploadScheduler` per vault. Telegram defaults use conservative concurrency (`fast = 2`, `heavy = 1`), proactive baseline commit spacing (`1500 ms` + `200–500 ms` jitter from commit #1, stepping up to `3100 ms` on FloodWait and never relaxing below baseline), persisted FloodWait cooldowns across restarts in SQLCipher `settings` (`telegram.flood_wait_until_ms_v1`), and a hard-pause escalation circuit breaker (`>= 3600 s` FloodWait or `>= 5` consecutive global floods) requiring manual Resume in Transfers.
- TDLib `setTdlibParameters` populates accurate platform device label, OS version, app version (`0.32.0`), and language code instead of blank version fields.
- Small files (`< 4 MiB`) bundle into up to `32 MiB` blobs and metadata operations batch into `"t":"ops"` documents, cutting API commit velocity by an order of magnitude. No public channel crawling or periodic server-search loops exist.
- No Telegram data is sent to AI training or analytics.
- Telegram testing uses a secondary account only. Docs warn that account ban risk is real.
- Account deletion guidance: users can revoke the API app at my.telegram.org after testing.

## Decision

Keep the Telegram backend as an early preview and default new users to their own `api_id` / `api_hash` while keeping existing shared-key sessions working with an explicit zero-data-loss migration path. Do not promote Telegram as a zero-risk public cloud-drive service until Telegram answers whether a storage-only client that accesses only the user's own channel falls under clauses 1.3 and 3.3. The local encrypted vault remains the default safe path. Non-Telegram storage backends behind the same gateway interface (e.g., S3-compatible R2/B2, WebDAV, or Google Drive) are planned as a separate follow-up to provide cloud backup with zero Telegram ban risk.

Plaintext "open folders readable inside Telegram" is not implemented or shipped. It would upload plaintext files to Telegram and requires a written terms review and explicit per-folder opt-in before any implementation lands.

Open item. Send a concise question to Telegram about storage-only clients using private owner-only channels and sponsored messages. Store the reply here when it arrives.
