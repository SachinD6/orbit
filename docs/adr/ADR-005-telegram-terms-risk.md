# ADR-005 Telegram terms risk

Status. Reviewed 2026-12-16 against the official Telegram API Terms of Service and Sponsored Messages documentation. Risk remains open. No written confirmation from Telegram.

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

Risk 3. Per-user API credentials are the current flow. That satisfies clause 2.1 for each user acting as their own developer. A future bundled Orbit API ID would satisfy 2.1 only for the Orbit developer and raises shared credential abuse risk. Do not bundle official or borrowed credentials.

## Mitigations applied

- App title is Orbit with no Telegram word or logo.
- In-app disclosure added to the Telegram credential step and Settings: Orbit uses the Telegram API and is not affiliated with Telegram.
- The API login remains optional. Local vaults do not touch Telegram.
- FloodWait is honored exactly. Uploads are capped at 3 jobs with 2 parts each, and no public channel crawling exists.
- No Telegram data is sent to AI training or analytics.
- Telegram testing uses a throwaway account only. Docs warn that account ban risk is real.
- Account deletion guidance: users can revoke the API app at my.telegram.org after testing.

## Decision

Keep the Telegram backend as an early preview for personal testing and self-hosted builds. Do not promote it as a public cloud-drive service or seek broad non-technical adoption until Telegram answers whether a storage-only client that accesses only the user's own channel falls under clauses 1.3 and 3.3. The local encrypted vault remains the default safe path. If Telegram requires full client features or sponsored message rendering, either add them behind an explicit Telegram client mode or keep the Telegram storage backend out of public builds.

Plaintext "open folders readable inside Telegram" is not implemented or shipped. It would upload plaintext files to Telegram and requires a written terms review and explicit per-folder opt-in before any implementation lands.

Open item. Send a concise question to Telegram about storage-only clients using private owner-only channels and sponsored messages. Store the reply here when it arrives.
