# Status

Public release. The repo is public at https://github.com/SachinD6/orbit. Orbit 0.1.0 is downloadable without an account at https://sachind6.github.io/orbit/ or directly at https://github.com/SachinD6/orbit/releases/latest/download/Orbit.apk. The APK is 17.5 MB, arm64-v8a and x86_64 only, signed with the Orbit release key, SHA-256 `3a18936a27ea6a3a4cea3bec9641bea26868e5c320ca57f8ca0f00d00c9a5f0c`. Install steps are in docs/INSTALL.md. The release build was installed on an emulator, created a vault, and imported a file with native crypto.

Product name. Orbit. Repo is the private SachinD6/orbit repository on GitHub. Local working folder still carries the placeholder name until the running core unit finishes. Rename happens in review, not mid unit.

## Current phase. Phase 1 complete on Android with a local demo backend. Live Telegram blocked on credentials.

On-device proof, 2026-12-14. Debug APK on the x86_64 emulator. Created a vault through the 24 word ceremony, imported a 360 KiB text file through the Android picker, opened it in the viewer, deleted it to Trash, restored it, force stopped, and relaunched with the file intact. The local backend holds ciphertext only.

Not Phase 1 complete in the strict sense. Phrase restore across a real reinstall requires the live channel. The automated restore test proves the protocol against the fake gateway; the live TDLib path is not wired.

Phase 1 result. 99 tests pass, 1 TDLib host test skipped by env gate, analyzer clean, debug APK builds and runs on the emulator. Fresh install restore is proven by an automated test. Restore phrase UI is in the app. Review fixed a snapshot replay flaw and added a regression test.

## Done so far

- Scope set to Android only with Flutter. Desktop and iOS deferred by the owner.
- ADR-001, ADR-002, and ADR-003 drafted.
- DATA_FORMAT.md v1 draft written. Block crypto, bundling, envelope, op log, and local tables defined.
- THREAT_MODEL.md draft written.

## In progress

- Core unit landed. Block crypto, bundling, fake gateway transfer with resume, op log replay, and in-memory index. 36 tests green and analyzer clean on my own run. Review fixed three flaws. Chunking no longer copies per block, key wrapping no longer derives from the file key, and dedup no longer falls back to a per file secret.
- Streaming unit landed. Loopback HTTP server with a session token, single range parser, cipher block source, and a benchmark tool with a synthetic index generator. Review fixed unbounded buffering. Large or open-ended responses now stream in bounded chunks, token compare is constant time, and versions can be unregistered. 38 streaming tests green.
- Measured on desktop. Pure Dart crypto about 16.8 MB/s. In-memory index prefix search about 30 ms at 200k nodes. Range server p95 about 33 ms. Native crypto via libsodium is now a decided unit, ADR-006.
- libsodium built for arm64-v8a and x86_64, hashes verified, packaged in jniLibs. Not wired to Dart yet.
- Native crypto landed. libsodium through FFI measured 257 to 298 MB/s encrypt and 366 to 443 MB/s decrypt on desktop over 64 MiB, 15 to 26 times pure Dart. Both backends cross decrypt the same format. Android libsodium .so files are committed and packaged; the APK compiles. ADR-006 accepted.
- CI added. Ubuntu runner installs libsodium, runs analyze, full tests, a native crypto floor test, and a debug APK build. The floor test fails if the app silently falls back to the slower Dart cipher.
- Two device conflict simulation tests added. Per field LWW converges in any delivery order, including delete plus rename and restore.
- Local demo slice landed. LocalGateway stores ciphertext parts atomically, LocalMetadataGateway stores encrypted messages in order, VaultService owns import/read/trash/restore/purge/export, and the UI has import, viewer, Trash, export.
- Part header envelope landed. Encrypted caption header, maximum 241 characters, no names, 17 tests.
- TDLib auth state machine landed. Typed states, phone, code, 2FA, registration, QR, redaction, 13 tests.
- Search, Rewind, and Undo landed. FTS5 search screen, timeline replay with ghosted deleted rows, rename restore, delete Undo.
- Health scan core landed. Samples one block per part, reports missing and unreadable parts, 4 tests.
- Vault-scoped bootstrap landed. No database or gateway opens before a session exists. Data lives under `orbit/<vaultId>/`, so two phrases on one install never share rows. Failure screen offers Retry and a safe Start over. 189 tests pass, 1 skipped, analyzer clean, CI green.
- The old shared `orbit-demo` folder from the pre-bootstrap build is not migrated. It contains only demo ciphertext.
- Next. Vault-scoped bootstrap, live gateway once credentials arrive, transfers, streaming viewer, Health UI.
- TDLib FFI spike passed. TDLib 1.8.72 built from pinned source for arm64-v8a and x86_64. On the x86_64 emulator, td_json_client_create returned non-null and getOption version returned 1.8.72 through Dart FFI. Live sign in stays blocked on credentials. Details in app/docs/TDLIB_FFI_SPIKE.md.
- Debug APK builds on Android. First Gradle attempt failed to resolve the Android Gradle plugin marker. A direct Java fetch of the same artifact returned 200, so the miss looked transient or cache related. Retry succeeded.
- Android debug build retry after fixing application id to com.sachind6.orbit and label Orbit. First attempt failed to resolve the Android Gradle plugin marker. A direct Java fetch of the same artifact returned 200, so the miss looked transient or cache related.
- Telegram and TDLib verification landed in docs/TELEGRAM_CONSTRAINTS.md with pinned sources. Key facts are range download support, runtime caption limit reads, part based upload ceilings near 2 GB plain, and remote file id persistence rules. Terms risks around clauses 1.3 and 3.3 stay flagged as unverified legal interpretation.

## Blockers

- Telegram API id and hash are required for any live sign-in test. None provided yet.
- Terms risk. No explicit ban found for encrypted storage in your own channels. Clauses 1.3 and 3.3 readings stay unverified. See ADR-005. Treat account observation and ban risk as real until a definitive reading exists.
- No Android device attached to the dev machine yet. Emulator remains an option.

## Phase 0 acceptance still owed

- TDLib through FFI builds and runs on Android.
- Sign in with a throwaway account.
- Multi-GB upload and download round trip.
- Resume after process kill.
- FloodWait handling against the real error shape.
- Range download support confirmed or the streaming design revised.
- Part size benchmark recorded.

## Known limitations

- Nothing here is a shipped product yet. Core code lands in Phase 1 with tests against a fake gateway.
