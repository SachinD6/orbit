# Orbit internal security and robustness audit

**Internal audit only. This is a static review by a project worker, not an independent third-party security audit.** It does not replace the independent audit listed in `STATUS.md` and `SECURITY.md`.

Date: 2026-12-18. Snapshot: git HEAD `d7d4565` plus the local working tree, which other workers were editing during the review. Line numbers are from that snapshot and can drift. No source, config, or test files were changed by this audit. No builds or tests were run.

## Remediation status (verified against current branch)

The table below tracks which 2026-12-18 findings have been addressed on this branch and which remain open or partial.

| ID | Status | Current state |
|---|---|---|
| H1 | Partial | App lock (`app/lib/security/`, `AppLockBridge.kt`, `_AppLockGate`) and `FLAG_SECURE` are implemented; `VaultSession.lock()` runs on `Bootstrap` dispose and start-over reset, while lock-screen UI gating still keeps session keys alive in memory until process exit and three-word phrase confirmation is not yet wired |
| H2 | Resolved | `VaultService` tracks `_appliedOpIds` and skips compaction when unseen ops exist; `MetadataSync.compact()` preserves unseen ops and older snapshots referencing them |
| H3 | Resolved | `validateReusedPartRef`, `verifyStoredPart`, and `verifySinglePart` verify reused and single-part uploads before acceptance/finalization |
| M1 | Resolved | `UpdateService.download` requires a valid 64-hex `expectedSha256`, HTTPS allowlisted GitHub hosts, size limits, and timeouts |
| M2 | Resolved | `OrbitVersion.parse` validates pre-release identifiers and `UpdateService.download` enforces containment under `cache/updates` |
| M3 | Resolved | `app/lib/vault/startup_cleanup.dart` sweeps `<support>/orbit-tmp` and `<legacy>/orbit-ocr` / `orbit-pdf`, and `MainActivity.cleanupStaleCache` immediately sweeps `orbit-ocr` and `orbit-pdf` plus 24h cleanup for `shared`, `picked`, and `updates` |
| M4 | Resolved | `main.dart` calls `telegramStore.deleteTdlibDatabaseKey()` during start-over reset |
| M5 | Resolved | `tdlib_gateway.dart` and `metadata_gateway_tdlib.dart` enforce request timeouts and `maxPages` bounds on history scans |
| M6 | Open | `MetadataSync._loadAll` still throws `MetadataFormatError` on any unauthenticated document; `TdlibMetadataGateway` skips non-metadata documents |
| M7 | Partial | `sodium_memzero` is called in `sodium_crypto.dart` and `hmac_sha256.dart`, `orbit_recover.dart` zeroes keys in `finally`, and `VaultSession.lock()` runs on `Bootstrap` dispose and start-over reset; Dart heap copies still remain while unlocked or behind the UI-only app lock gate |
| M8 | Resolved | `_migratePlaintext` atomically renames `tempFile` over the target before verifying and scrubbing sidecars |
| L1 | Resolved | `UpdateController` checks `_isUsableApk` before launching the installer |
| L2 | Open | `LocalGateway` still writes `gateway/index.json` in plaintext |
| L3 | Partial | `LocalStreamServer.stop()` clears `_versions` and `openMediaStream` stops the server on setup error; `MediaView` still supports background playback |
| L4 | Resolved | `README.md` and `THREAT_MODEL.md` disclose the startup `api.github.com` update check |
| L5 | Resolved | `MainActivity.openAllowlistedUrl` restricts `openUrl` to `https` URLs |
| L6 | Open | `UpdateBridge.installApk` still uses an implicit `ACTION_VIEW` intent (with canonical path check and `FileProvider` grant) |
| L7 | Resolved | `DocumentPickerBridge` uses a bounded executor (`Executors.newFixedThreadPool(3)`), `ConcurrentHashMap`, `content://` scheme enforcement, and `releasePersistableUriPermission` |
| L8 | Partial | `tdlib_ffi.dart` checks `raw == nullptr` and enforces a NUL-terminator bound; `tdlib_transport.dart` enforces a queue cap |
| L9 | Open | Metadata AEAD entries do not yet include monotonic sequence / anti-rollback chaining |
| L10 | Partial | Foreground notification uses a generic title with `VISIBILITY_PRIVATE`; recovery phrase copy uses `AppLockBridge.copySensitive` (`EXTRA_IS_SENSITIVE` + 60s auto-clear) |
| L11 | Resolved | `network_security_config.xml` sets explicit `<base-config cleartextTrafficPermitted="false" />`; `VaultService` and `orbit_recover.dart` resolve symlinks and refuse symlink targets |
| L12 | Partial | FloodWait retry wraps uploads and some TDLib calls; metadata writes remain outside `_FloodWaitGateway` |
| L13 | Partial | Stale debug-key fallback note removed from `README.md` and workflow actions are SHA-pinned; CI still builds debug only |

## Scope and method

Static reading and greps across the Android shell, Dart core, updater, crypto, storage, streaming server, TDLib gateway, CLI, CI, and security docs. Dependency source was inspected in the local pub cache for `archive 4.7.1` and `xml 6.5.0`. The review assumed a non-rooted device, working Android package signature enforcement, valid TLS, and an unlocked device when the user has authenticated with Android. A compromise of the GitHub repository or its API release metadata is treated as a precondition for release-meta findings, not as a routine attacker capability.

Not checked dynamically: merged dependency manifests from Flutter plugins, real Android package installer behavior on OEM ROMs, live Telegram behavior, physical arm64 hardware, or false-positive rates of heuristic checks.

## Summary

No Critical issue was found under the assumptions above. The highest-impact findings are a claimed-control mismatch in the threat model, a multi-device compaction path that can delete unseen remote operations, and an import-resume path that reuses unverified remote parts and can finalize a corrupt single-part file.

| ID | Severity | Type | Finding |
|---|---|---|---|
| H1 | High | Missing control / doc mismatch | App lock, biometric, auto-lock, secure screen, crash reporting, and phrase confirmation are claimed but not implemented in `lib/`; `VaultSession.lock()` is never called |
| H2 | High | Data loss | Metadata compaction records and deletes remote op ids that were never applied to this device's local database |
| H3 | High | Data loss | Upload resume trusts existing gateway parts without checking upload completion or bytes; single-part imports can finalize a corrupt part and delete the plaintext staging copy |
| M1 | Medium | Defense in depth | Updater accepts a release with no SHA-256 digest, does not validate download URL scheme/host, and has no response size cap or read timeout |
| M2 | Medium | Path traversal | Semver pre-release parsing accepts `/` and `..`, letting a release tag steer the update download path outside `cache/updates` |
| M3 | Medium | At-rest exposure | Plaintext PDFs, bundle temp files, share cache files, and picked cache files can survive crashes and are never swept at startup |
| M4 | Medium | Privacy / session cleanup | "Start over" deletes the vault folder and credentials but leaves the TDLib session, encrypted TDLib database, file cache, and TDLib database key |
| M5 | Medium | Robustness / DoS | TDLib request futures have no timeout; chat history and metadata loading have no page, count, or byte caps |
| M6 | Medium | Robustness / data loss | One unexpected or unknown-version metadata document blocks restore; snapshots are the only carrier of version keys, so a failed snapshot post leaves remote content unrecoverable |
| M7 | Medium | Hardening / claim accuracy | Key zeroization is incomplete: session lock is unused, multiple services hold key copies, and native libsodium workspaces are freed without wiping |
| M8 | Medium | Data loss | Plaintext-to-SQLCipher migration zeroes the original database before the atomic rename; a rename failure or crash between the two loses the database |
| L1 | Low | Robustness | Updater retry loops on install failure when the cached APK was evicted or deleted, with no redownload path |
| L2 | Low | Hardening | Local demo gateway `index.json` stores part metadata in plaintext in app-private storage |
| L3 | Low | Robustness | Loopback stream server leaks on failed `openMediaStream`, `stop()` does not clear registrations, and media keeps a server and key while backgrounded |
| L4 | Low | Privacy / doc accuracy | Automatic startup update check contacts GitHub with IP and user agent, while README says "no telemetry" without qualification |
| L5 | Low | Hardening | `openUrl` exposes an arbitrary-scheme `ACTION_VIEW` intent to Dart |
| L6 | Low | Hardening | APK install uses an implicit `ACTION_VIEW`, so any package-archive handler can receive the FileProvider grant |
| L7 | Low | Hardening | Picker bridge trusts a Dart-supplied destination path, shares a mutable progress map across threads, and does not release abandoned persistable URI grants |
| L8 | Low | Hardening | TDLib FFI reader scans up to 64 MiB without knowing the allocation size; update stream queue is unbounded |
| L9 | Low | Hardening | Metadata AEAD authenticates individual entries but not log completeness, so truncation or rollback of a restore source is not detected |
| L10 | Low | Privacy | Foreground notification shows the plaintext file name; recovery phrase copy uses the shared clipboard |
| L11 | Low | Hardening | Network config has no explicit base cleartext=false; export directory guard is lexical and does not resolve symlinks |
| L12 | Low | Robustness | FloodWait retry covers uploads only; metadata writes fail on FloodWait and a FloodWait sleep is not cancellable |
| L13 | Low | CI / doc accuracy | CI builds debug only and never exercises the release signing guard; README still says release falls back to the debug key |

## Detailed findings

### H1. Claimed app lock, biometric, secure screen, crash reporting, and phrase confirmation are absent

**Severity:** High. **Type:** Missing claimed control and threat-model/doc mismatch.

**Evidence**

- `THREAT_MODEL.md:14` says a stolen unlocked device is mitigated by app lock and platform keystore. `THREAT_MODEL.md:26-30` claims biometric and auto-lock, optional secure screen, opt-in scrubbed crash reporting, and three-word recovery phrase confirmation. `THREAT_MODEL.md:40` says session keys are overwritten on lock.
- No biometric, `local_auth`, `FLAG_SECURE`, auto-lock, or crash reporting implementation exists in `app/lib` or `app/android/app/src/main`, and `app/pubspec.yaml` has no auth or crash dependency. Only one lock glyph is UI chrome (`app/lib/app_shell.dart:409`).
- `VaultSession.lock()` exists at `app/lib/vault/secret_store.dart:314` but no caller in `app/lib` invokes it. `app/android/app/src/main/kotlin/com/sachind6/orbit/MainActivity.kt:52` keeps the cached engine alive after the activity is destroyed, so the Dart isolate, database handles, and session keys remain in memory while the process lives.
- `pickConfirmationWords` and `confirmWords` exist at `app/lib/vault/recovery_phrase.dart:71,92` only in tests; onboarding is one-tap and never asks for confirmation (`app/lib/onboarding/onboarding_screen.dart:106-129`).

**Impact:** Anyone who can open the Android device while it is unlocked can open Orbit and read the vault. Swiping the task away does not lock or dispose the cached engine. Users reading the threat model may rely on protections that do not exist. Because `lock` is unused, its zeroization behavior is also untested in production paths.

**Preconditions:** Physical or remote control of an unlocked Android session, or process memory inspection.

**Fix:** Either implement the claimed controls or remove the claims. For a real lock: add biometric/PIN gate on launch and resume, set `FLAG_SECURE` when enabled, close/stop active streams and PDF temp files, and have lock dispose the vault services and zero every key copy before dropping the session. A plain `VaultSession.lock()` call is not enough while other objects copy keys (see M7). If confirmation is not product behavior, delete that line from `THREAT_MODEL.md`. Crash reporting claim should be removed unless a scrubbed, opt-in reporter is added.

### H2. Metadata compaction can delete remote operations not applied on this device

**Severity:** High. **Type:** Data loss in multi-device use.

**Evidence**

- `VaultService._opCount` loads every op from the gateway and sets `_knownOpIds` to all of them (`app/lib/vault/vault_service.dart:1192-1197`). `_saveSnapshot` writes all of `_knownOpIds` as `appliedOpIds` (`app/lib/vault/vault_service.dart:1163-1175`).
- `VaultService` defaults `metadataCompactionThreshold` to 64 (`app/lib/vault/vault_service.dart:128`). On reaching it, `compact()` deletes every op whose id appears in the latest snapshot's `appliedOpIds`, plus every older snapshot (`app/lib/vault/metadata_sync.dart:177-215`).
- `vaultReadyProvider` restores metadata only when the local database has zero nodes (`app/lib/main.dart:309-320`). Once a device has any local node, it never pulls remote ops into its database.

**Impact:** Device A keeps a local database that lacks Device B's changes. After A performs enough local mutations to hit the compaction threshold, A's next snapshot has the old state but includes B's op ids in `appliedOpIds`. Compaction then deletes B's ops and all older snapshots. B's changes disappear from the durable metadata channel and cannot be recovered from it. Until compaction, a fresh restore still sees B's ops, which is why existing tests and fakes do not catch this.

**Preconditions:** Two devices share a recovery phrase and one device has not applied the other device's ops before compaction runs. Live two-device reconciliation is not wired, but the code path is reachable with the current API and is described as a known limitation in `STATUS.md`.

**Fix:** Only list op ids that were actually applied to this device's database. Do not compact when the loaded log contains op ids not reflected in the snapshot state. More robustly, merge/restore remote ops into the local database before writing a new snapshot, or construct `appliedOpIds` from a persisted local applied-ops table. Add a test with two services sharing one metadata gateway where one writes 64 ops between the other's snapshot and compaction.

### H3. Upload resume reuses unverified remote parts and can finalize a corrupt single-part file

**Severity:** High. **Type:** Data loss and integrity on import resume.

**Evidence**

- `uploadFileStreaming` builds `existingByNumber` from `gateway.listPartRefs(uploadId)` and reuses each existing `PartRef` without downloading or authenticating it (`app/lib/core_transfer/streaming_upload.dart:102-121,237-268`). The non-streaming helper does the same (`app/lib/core_transfer/transfer.dart:101-149`).
- `TdlibGateway.listPartRefs` decodes any message whose caption authenticates with the same vault and upload id and whose document has a remote file id (`app/lib/telegram_gateway/tdlib_gateway.dart:458-499`). It never checks that upload completed, that remote size matches the authenticated header part size, or that a block decrypts.
- `finalizeImport` calls `_generateParity`; `_generateParity` returns immediately when `parts.length < 2` (`app/lib/vault/vault_service.dart:286-333,542-550`). A single-part file is finalized without reading the part back. On completion the queue deletes the plaintext staging copy (`TransferQueue._processJob` completion path, `app/lib/transfers/transfer_queue.dart:1580-1625`).

**Impact:** If the process dies during an upload, TDLib can leave a message with an incomplete or corrupted document. On resume Orbit trusts that part, and a single-part file (at most 256 KiB times 16 blocks, about 4 MiB, or a bundle member) can be finalized and its staging plaintext deleted while the stored ciphertext is unreadable. Multi-part files fail later in parity generation, leave the job failed, and retry forever with the same bad part.

**Preconditions:** Process kill or transport failure during upload that leaves a retrievable message for the upload id, followed by resume. This is the advertised crash-resume path.

**Fix:** Verify every reused part before accepting it: check remote file size and upload completion, download and decrypt at least the first and last block, and fail or resend on mismatch. In finalization, verify every part of every new version, including single-part uploads, or verify a sample block before deleting staging. A verified existing part from a different device must also decrypt under the current wrapped key.

### M1. Updater fails open on missing digest and does not constrain URL or size

**Severity:** Medium. **Type:** Defense in depth and availability hardening.

**Evidence**

- `UpdateRelease.parse` makes the digest nullable (`app/lib/updates/update_service.dart:107,117,159-169`). `UpdateService.download` computes SHA-256 but only compares it when `expected != null` (`app/lib/updates/update_service.dart:371,415-423`). A release without an asset `digest` or the exact `SHA-256 of \`Orbit.apk\`` line installs unverified bytes.
- `downloadUrl` only checks non-empty `Uri.tryParse` (`app/lib/updates/update_service.dart:154-158`). It does not require HTTPS, GitHub hosts, or reject loopback. `network_security_config.xml:4-6` permits cleartext to `127.0.0.1` and `localhost`.
- `IoUpdateHttpClient` sets only `connectionTimeout = 15s` (`app/lib/updates/update_service.dart:225-250`). There is no read timeout. `checkForUpdate` joins the full response with no cap (`app/lib/updates/update_service.dart:345`). `download` streams with no maximum byte count or content-length check (`app/lib/updates/update_service.dart:393-410`).

**Impact:** Android package signature verification still prevents installation of an APK not signed by the Orbit key, so this is not a direct code-execution path. It weakens the stated "verify the published digest" control, allows a stalled server to hang the sheet indefinitely, and allows a malicious or broken release response to fill app cache. A loopback URL could be served by a local app if release metadata were ever influenced.

**Preconditions:** Tampered release metadata or response, brownout network/DoS, or missing digest in a future release. APK signature remains the last barrier.

**Fix:** Require a non-null 64-hex expected SHA-256 in `checkForUpdate` and refuse to download without it. Require `downloadUrl.scheme == 'https'` and an allowlisted host set, and reject redirects off that set or inspect the final response URI. Add an idle/read timeout, cap the release JSON body (for example 1 MiB), cap download bytes (for example 256 MiB or `assetSize` plus small slack), and fail when `assetSize` is known and does not match the streamed count.

### M2. Updater download filename is traversable through semver pre-release text

**Severity:** Medium. **Type:** Path traversal in app sandbox, preconditioned on untrusted release metadata.

**Evidence**

- `OrbitVersion.parse` strips build metadata and takes everything after the first `-` as `preRelease` without character or length validation (`app/lib/updates/update_service.dart:32-52`). `UpdateRelease.parse` calls `_versionFrom(tagName)` first, which accepts a direct parse of the whole tag (`app/lib/updates/update_service.dart:123,175-183`).
- The download target is `p.join(directory.path, 'Orbit-${release.version}.apk')` (`app/lib/updates/update_service.dart:370`). A tag such as `1.2.3-a/../../../files/x` yields path segments with `..` that escape `cache/updates` and reach app support storage.
- `UpdateBridge.installApk` later rejects paths whose canonical form is not under `cache/updates` or does not end in `.apk` (`app/android/app/src/main/kotlin/com/sachind6/orbit/UpdateBridge.kt:95-106`), so this does not let the attacker install the file. It does let the download write files elsewhere in the app sandbox before install is refused.

**Impact:** A compromised or malformed release tag can write arbitrary `.apk` named files within app-private storage, overwrite update/shared cache files, or fill disk. A legitimate tag with unusual chars breaks the updater. FileProvider scope and install path checks contain the damage.

**Preconditions:** Control of GitHub release metadata or a mistaken tag containing `/` and `..`.

**Fix:** Validate pre-release as semver identifiers (`[0-9A-Za-z-]+` dot-separated, bounded length), reject `/`, `\`, and `..`, and use a safe filename such as `Orbit-${major}.${minor}.${patch}-${sha256(version).substring(0,12)}.apk` or a fixed `Orbit.apk`. Also assert the canonical target path is inside `cache/updates` in Dart before opening the file.

### M3. Plaintext temp and cache files survive crashes and are not swept

**Severity:** Medium. **Type:** At-rest exposure and stale plaintext.

**Evidence**

- PDF preview decrypts the whole file to `Directory.systemTemp/<random>.pdf` (`app/lib/vault/vault_service.dart:1034-1045`). `PdfView` deletes it on dispose and error paths (`app/lib/viewer/pdf_view.dart:57-71,115-133,184-215`), but a process kill or crash leaves the plaintext PDF in cache/temp with no startup sweep.
- Bundle import writes packed plaintext to `<vaultRoot>/bundle-<id>.tmp`, deletes in `finally` (`app/lib/vault/vault_service.dart:438-473`), and has no startup sweep for leftover `.tmp` files.
- Android share intake copies plaintext into `cacheDir/shared` (`MainActivity.kt:182-228`); only successful queue intake with `moveSource: true` removes the file. Picker providers without a size copy plaintext into `cacheDir/picked` (`DocumentPickerBridge.kt:102-120`). Neither directory is swept. Pending share lists also live only in process memory, so a share received by an old activity before engine reattach is lost while its cache copy remains.
- Startup cleanup only scans the staging root for `.pending` and `.tmp` (`app/lib/transfers/transfer_queue.dart:514-525`).

**Impact:** Contradicts `THREAT_MODEL.md:16,37` ("Plaintext staging copies exist only while an import is paused or failed" and PDF temp deleted on close). App-private storage plus disabled backup limits exposure to an unlocked device, forensic extraction, or a rooted device, but plaintext then persists indefinitely. Paused/failed import staging is intentional; the unreferenced cache and temp leftovers are not.

**Fix:** Use one dedicated orbit-owned temp directory under cache for decrypted PDFs and bundle plaintext (or dedicated known prefixes under the vault root), sweep its contents at startup, and sweep `cache/shared` and `cache/picked` for files not referenced by an active job. Delete cache/picked copies after successful move or failed enqueue, and delete shared cache files after transfer or on failure. Do not sweep the active staging root beyond existing `.pending`/`.tmp` rules.

### M4. "Start over" leaves TDLib session, database, cache, and database key

**Severity:** Medium. **Type:** Privacy and session cleanup.

**Evidence**

- `_startOver` deletes only the local vault folder, removes the master key, and calls `telegramStore.clear()` (`app/lib/main.dart:881-906`).
- `TelegramCredentialStore.clear()` deletes API credentials, chat id, and backend setting, but intentionally keeps the TDLib database key (`app/lib/vault/secret_store.dart:209-238`).
- TDLib uses one shared directory `<support>/orbit/telegram-tdlib` with file, chat info, and message databases enabled (`app/lib/onboarding/telegram_signin_screen.dart:36-53`). The production environment opens it again with the same stored key and never logs out or deletes the directory (`app/lib/main.dart:619-690`).

**Impact:** A reset or handover leaves the Telegram account session material, encrypted TDLib database, cached documents, and the key that decrypts them on the device. The UI says reset removes vault access and local data. It also keeps old TDLib state across a different vault/account later; reusing the sign-in screen after a reset can find an already authorized session.

**Fix:** On reset, call `logOut` and close TDLib, then delete `orbit/telegram-tdlib` and `telegram-tmp` directories, and delete the TDLib database key. Make reset failure explicit if cleanup cannot complete. Consider scoping TDLib directories by vault id or treating them as a sensitive vault asset in backup policy (already excluded by backup rules).

### M5. TDLib request timeouts and unbounded history/metadata loads

**Severity:** Medium. **Type:** Hang, memory growth, and denial of service.

**Evidence**

- `UpdateRouter.sendRequest` creates a `Completer` in `_pending` with no timeout (`app/lib/telegram_gateway/tdlib_transport.dart:205-219`). Only `waitForFileProgress` has a timeout (`app/lib/telegram_gateway/tdlib_transport.dart:285-301`), and that does not bound the underlying send/get requests.
- Several request calls can await forever: `sendTdlibDocument`'s `sendMessage` (`app/lib/telegram_gateway/tdlib_gateway.dart:528-555`), `getRemoteFile` (`:422-435`), `_queryPrefixSize` inside the download wait (`:715-729`), `_cancelIfActive` (`:771-784`), and metadata `deleteMessages` (`app/lib/telegram_gateway/metadata_gateway_tdlib.dart:80-93`).
- `fetchTdlibChatHistory` pages until a short page with no maximum page count (`app/lib/telegram_gateway/tdlib_gateway.dart:787-812`). Both `listPartRefs` and `TdlibMetadataGateway.loadStoredMessages` call it, and metadata loading downloads every non-part document fully into memory before returning the list (`app/lib/telegram_gateway/metadata_gateway_tdlib.dart:61-78,100-116`).

**Impact:** A lost or stalled TDLib response leaves a pending completer and a hung UI action or worker. `TransferQueue.dispose` waits for workers, so a blocked request can hang vault close/reset. Large channels or many metadata messages can cause multi-page history scans and memory growth. One user can only add content to their own vault channel, but a large real vault reaches these sizes naturally.

**Fix:** Add a default timeout to `sendRequest` (or per-call timeouts) that removes `_pending` and completes with `GatewayFailure`. Bound `fetchTdlibChatHistory` with page and message caps, and allow `listPartRefs` to stop once the requested upload's parts are found. Cap metadata document size and count before downloading; reject oversized metadata documents. Check cancellation between pages and while waiting.

### M6. Metadata restore aborts on any unexpected document and relies on snapshots for version keys

**Severity:** Medium. **Type:** Robustness and potential remote data loss.

**Evidence**

- `MetadataSync._loadAll` tries both keys and throws `MetadataFormatError('message failed authentication')` on any entry that decrypts under neither key (`app/lib/vault/metadata_sync.dart:246-267`). A future format version changes the AAD (`metadata_sync.dart:154-157,277-289`), so one newer message also breaks older readers.
- `TdlibMetadataGateway._isMetadataDocument` classifies every document whose caption does not start with `o1:` as metadata (`app/lib/telegram_gateway/metadata_gateway_tdlib.dart:95-98`). Forwarded files, malformed part captions, or unrelated channel documents therefore become metadata messages and can block restore.
- `restoreInto` writes snapshot versions and then replays ops only into the node reducer (`app/lib/vault/metadata_sync.dart:221-244`). `_versionToJson` stores wrapped file keys and parts only inside snapshots (`metadata_sync.dart:357-372,462-509`). Ops carry only a `versionId` reference (`metadata_sync.dart:328-355`).
- Each mutation appends an op and then posts a full snapshot (`app/lib/vault/vault_service.dart:1163-1175`). If the op post succeeds and the snapshot post fails, another device sees the op but has no version row, key, or parts for that content.

**Impact:** One stray message or one old-app/new-app skew can lock restore and discovery out of a vault. If a snapshot upload fails after an op was posted, the newly imported file cannot be restored on a new device even though its ciphertext parts exist. Full snapshots also scale with vault size and are uploaded on every mutation.

**Fix:** Add an authenticated envelope/type marker outside or inside the AEAD and skip or quarantine unrelated documents with a visible warning instead of aborting the whole restore. Include an explicit format version inside payloads and define forward-compatibility behavior. Add strict caps for metadata message size, count, JSON nesting, and field lengths. Make snapshot persistence required before reporting an op durable, or add version metadata to ops and make restore reconstruct versions from ops. Retry snapshot uploads with backoff.

### M7. Key zeroization and lifetime claims are incomplete

**Severity:** Medium. **Type:** Hardening and claim accuracy.

**Evidence**

- `VaultSession.lock()` zeroes its own five buffers (`app/lib/vault/secret_store.dart:314-325`), but nothing calls it. Derived services copy keys at construction: `MetadataSync` copies metadata/snapshot keys, `VaultService._sync` creates one, `TdlibGateway` copies `metadataKey` into `_metadataKey`, `ThumbnailCache` copies the thumb key, `GatewayBlockSource`/`BundledBlockSource` copy `_fileKey`, and `HealthScanner` copies `_filewrapKey`.
- Native libsodium storage buffers contain key, nonce, input, output, and AAD. `_SodiumArena.release` calls `free` without wiping (`app/lib/core_crypto/sodium_crypto.dart:69-139`). The same instance is reused across calls, so key bytes and plaintext/ciphertext remain in native memory until GC finalizer or process exit. `SodiumCrypto` does not call `sodium_memzero`.
- HMAC buffers in `app/lib/core_crypto/hmac_sha256.dart:53-71,189-194` also free without wiping; the native key copy is freed after init without wiping (`:93-121`).
- The threat model's statement that session keys are "overwritten on lock" (`THREAT_MODEL.md:31,40`) is therefore only true for the session object's own buffers and only when lock is invoked at all.

**Impact:** Key material and decrypted block data linger in Dart heap and native allocations after viewers close, after streaming stops, and after a future lock. This is process-memory exposure, not a remote exploit.

**Fix:** Add a `sodium_memzero` binding for native key/nonce/input/output buffers and call it before freeing or before reuse for key slots; wipe plaintext/HMAC state buffers when sessions close. Decide whether an in-app lock exists; if so, make lock a service-level operation that stops stream servers, disposes vault-scoped providers, closes the database, zeroes all held key copies, and drops the engine state. Otherwise remove the zeroization and lock claims or qualify them.

### M8. Plaintext SQLCipher migration zeroes original before rename

**Severity:** Medium. **Type:** Data-loss edge during migration.

**Evidence**

- `_migratePlaintext` builds an encrypted temp file `.migrating`, checks row counts, then calls `_overwriteWithZeros(file)` before `tempFile.renameSync(file.path)` (`app/lib/db/database.dart:1610-1652`, wipe helper at `:1699`). On any exception the catch deletes the temp file and throws `DatabaseEncryptionError` (same function). A process kill between zeroing and rename leaves the original zeroed and the temp orphaned; the next open sees neither a plaintext header nor a valid encrypted database.
- The migration directory only has a test for the success path (`app/test/database_encryption_test.dart:86-150`). Schema v4 migration itself adds `nodes.ext`, backfills extensions, and recreates v3/v4 indexes; no destructive table change was found. OnUpgrade assumes the source is v3 or earlier v4 layout.

**Impact:** If rename fails or the process dies in the wipe-to-rename window, the local index is lost. Ciphertext and encrypted metadata still exist, so a Telegram-backed vault can be restored, but local-only metadata can be hard to recover without the CLI and the plaintext migration is the only copy of the index on device. Backup is off, so there is no second copy.

**Fix:** Rename the verified encrypted temp file over the original first (atomic replace on the same filesystem), confirm open succeeds, and only then best-effort overwrite or unlink the old file. Do not zero the live path before a successful replace. Keep a recoverable `.migrating` file if verification fails and retry on next open. Add failure-injection tests for rename failure and interruption.

### L1. Updater retry gets stuck when the cached APK is gone

**Severity:** Low. **Type:** Robustness.

`UpdateController._install` error path leaves `apkPath` set (`app/lib/updates/update_controller.dart:240-280`), and `retry()` calls `_install` whenever `apkPath != null` (`:310-320`). If Android clears cache or the file is missing, `UpdateBridge.installApk` returns `bad_path` (`UpdateBridge.kt:95-106`), and Retry keeps calling install on the same missing path. Fix: verify existence and digest before install, clear `apkPath` on install error, and let Retry call `startUpdate` to redownload. Also expose a "download again" action.

### L2. Local demo gateway writes plaintext part metadata index

**Severity:** Low. **Type:** Hardening.

`LocalGateway` stores `gateway/index.json` in plaintext with upload ids, part numbers, remote ids, sizes, and block counts (`app/lib/telegram_gateway/local_gateway.dart:13,175-246`). No file names or keys are in it, and storage is app-private with backup off. It is still metadata not covered by the SQLCipher claim for the local index. Encrypt the index with a derived key or document that the local demo gateway index is plaintext metadata.

### L3. Loopback stream lifecycle leaks and background media

**Severity:** Low. **Type:** Hardening and resource lifecycle.

`VaultService.openMediaStream` starts the HTTP server before resolving bundle/key; if `_bundledSourceFor` or `unwrapFileKey` throws, the server is never stopped (`app/lib/vault/vault_service.dart:849-888`). `LocalStreamServer.stop` closes the socket but does not clear `_versions` (`app/lib/streaming_server/stream_server.dart:53-59`), and each stream creates a new server with its own token. `MediaView` uses `allowBackgroundPlayback: true` (`app/lib/viewer/media_view.dart:73-80`) and pauses the player on background (`:66-71`) but does not stop the server or release the handle; a cached engine keeps the isolate alive. The token is strong (32 random bytes hex, lookup in `stream_server.dart:82-88`) and comparison is constant-time (`:68-76`), so this is lifecycle hygiene, not an auth bypass. Fix: wrap setup in try/catch and stop the server on failure; clear `_versions` on stop; stop/unregister on lifecycle pause or lock and reconsider background playback.

### L4. Automatic update check and "no telemetry" wording

**Severity:** Low. **Type:** Privacy transparency.

`OrbitApp` calls `checkForUpdate(silent: true)` on startup (`app/lib/main.dart:494-496`), which sends a request to `https://api.github.com/repos/SachinD6/orbit/releases/latest` with `User-Agent: Orbit` (`app/lib/updates/update_service.dart:10-11,276-279`). README says "No server we operate" and "no telemetry" (`README.md:43`), which is technically true for Orbit's servers and no analytics SDK exists, but startup contacts GitHub and discloses IP/user agent. Add a setting or disclose the update check in the privacy text and threat model.

### L5. `openUrl` accepts arbitrary URI schemes from Dart

**Severity:** Low. **Type:** Hardening.

`MainActivity` method channel `openUrl` parses any string and calls `ACTION_VIEW` (`MainActivity.kt:98-109`). The only current Dart caller passes the constant `https://my.telegram.org/apps` (`app/lib/onboarding/telegram_signin_screen.dart:108-116,204-208`). Validate `https`/`http` and an allowlist in Kotlin, or pass an explicit allowlisted channel command, so a future caller cannot launch `file:`, `content:`, or custom schemes.

### L6. APK install intent is implicit

**Severity:** Low. **Type:** Hardening.

`UpdateBridge.installApk` creates `ACTION_VIEW` with the FileProvider URI and MIME `application/vnd.android.package-archive` (`UpdateBridge.kt:107-121`). Any app registering as a package-archive viewer can receive the temporary read grant, although the APK is a public release asset and Android still verifies the signer. Prefer the PackageInstaller session API or resolve and verify the system package installer before granting, and keep the canonical path check (which is good).

### L7. Picker bridge trust, progress race, and persistable URI cleanup

**Severity:** Low. **Type:** Hardening.

- `DocumentPickerBridge.stageUri` takes a Dart-supplied `destinationPath` and writes to it with no native containment check (`DocumentPickerBridge.kt:153-231`). Dart only passes a staging `.tmp` path today (`app/lib/transfers/transfer_queue.dart:842-890`), but native code should restrict destinations to app cache/support staging roots.
- The progress `HashMap` is mutated on the copy thread and copied on the main thread (`DocumentPickerBridge.kt:168-203`); concurrent mutation and copy is a data race that can throw or emit torn progress. Use a lock, immutable values, or post primitive args instead.
- `takePersistableUriPermission` is called for every selected URI (`DocumentPickerBridge.kt:79-90`), but abandoned/cancelled staging and failed queue rows do not call `releasePersistableUriPermission` for the URI stored in `sourceUri`; grants can accumulate. Release grants when a staging row is deleted or fails permanently.

### L8. TDLib FFI bounds and update stream queue

**Severity:** Low. **Type:** Hardening.

`TdJsonClient._read` sets both `maxBytes` and `available` to 64 MiB and scans until a NUL (`app/lib/tdlib_spike/tdlib_ffi.dart:53,142-150`). TDLib returns NUL-terminated strings, but if a corrupt or unterminated response arrives, the scan reads past the actual allocation. `_alloc` does not check `malloc` for null (`.asTypedList` on null). Also `tdlibDecodedUpdates` pushes decoded messages into a default stream controller with no backpressure or queue cap (`app/lib/telegram_gateway/tdlib_transport.dart:56-96`), so a fast burst with a slow listener can grow memory. Lower the bound or document the risk, check allocations, and use a bounded queue or drop/coalesce file progress updates.

### L9. Metadata AEAD has no anti-rollback or completeness protection

**Severity:** Low. **Type:** Hardening.

Metadata and snapshot entries are independently authenticated with random nonces and AAD binding `vaultId` and format version (`app/lib/vault/metadata_sync.dart:277-318`). Nothing authenticates the full log or sequence: an attacker who can delete, truncate, or replay previously seen encrypted messages in a restore source (a local exported folder, or Telegram withholding history) can roll back to an earlier snapshot or drop recent ops without detection. AAD vault binding prevents cross-vault mixing, and Telegram cannot forge new messages without keys. Fix: include a monotonic log sequence or chained hash over previous message ids in future metadata format versions, and treat gaps as a warning or error.

### L10. Notification leaks filenames; phrase clipboard and missing confirmation

**Severity:** Low. **Type:** Privacy.

`TransferForegroundService` writes `${view.job.name} · $percent%` into the foreground notification (`app/lib/transfers/foreground_service.dart:170-179,222-242`). File names are sensitive metadata and may appear in the notification shade, lock screen on some devices, or notification listeners. Use a generic label or set notification visibility to secret/private with redacted content. Separately, the recovery phrase copy button puts the phrase on the shared Android clipboard (`app/lib/settings/recovery_phrase_screen.dart:69-76`), which the threat model acknowledges (`THREAT_MODEL.md:38`). Add an explicit clipboard warning or auto-clear best effort, and either implement the three-word confirmation claimed in the threat model or remove that claim (H1).

### L11. Network config and lexical path guards

**Severity:** Low. **Type:** Hardening.

`network_security_config.xml` only declares loopback cleartext domains (`:4-7`); Android defaults to cleartext blocked for target 28+, but an explicit `<base-config cleartextTrafficPermitted="false">` makes the policy indestructible against SDK changes. `VaultService._refuseAppDirectory` compares normalized absolute paths without resolving symlinks (`app/lib/vault/vault_service.dart:1120-1130`); a user-chosen export directory that is a symlink into app storage could bypass the lexical check. Resolve symlinks where possible before comparing. `_safeName` and unique export naming are otherwise sound (`vault_service.dart:1242-1259`, CLI mirrors them).

### L12. FloodWait handling is upload-only and sleep is not cancellable

**Severity:** Low. **Type:** Robustness.

`tdlibExceptionForError` maps code 420 to `FloodWaitException` with seconds clamped to 86400 (`app/lib/telegram_gateway/tdlib_transport.dart:332-353`). Only `sendPart` is wrapped in retry logic with five consecutive waits (`app/lib/transfers/transfer_queue.dart:2029-2068`). Metadata append/snapshot/delete, channel creation, and discovery calls propagate FloodWait errors directly; a snapshot save can fail on FloodWait and hit the M6 durability gap. The sleep in `_FloodWaitGateway` does not observe cancel/pause, and `TransferQueue.dispose` waits for workers, so a long wait can delay cancel cleanup or app reset. Make waits cancellable and apply bounded backoff/retry to metadata writes too.

### L13. Release signing guard is sound but CI and README are not

**Severity:** Low. **Type:** CI and documentation.

`app/android/app/build.gradle:10-39` refuses release tasks without `key.properties`, validates all four fields when present, and never falls back to debug signing; `app/android/key.properties` is mode 600, gitignored, and not tracked. Good. However:

- `README.md:167` still says "Without it, Gradle falls back to the debug key", contradicting 0.19.0 behavior and `docs/RELEASE.md`.
- `.github/workflows/ci.yml` runs `flutter build apk --debug` only; the Android hardening test is string matching, not a real Gradle release-without-key failure test. Add a CI check that `./gradlew assembleRelease` fails without `key.properties` and succeeds in a throwaway signed test if desired. Pin third-party GitHub actions to commit SHAs and keep the existing SQLCipher SHA-512 pin.

## What looks solid

- **Android backup and network policy.** Manifest sets `allowBackup="false"`, `fullBackupContent`, and `dataExtractionRules` (`AndroidManifest.xml:12-15`); both rule files exclude root, file, database, sharedpref, and external domains for legacy and Android 12+ cloud/D2D (`res/xml/backup_rules.xml`, `data_extraction_rules.xml`). Cache is not a backup domain and is not included. Cleartext is limited to `127.0.0.1`/`localhost` (`network_security_config.xml`).
- **FileProvider and install path.** Authority is `${applicationId}.updates`, exported false, path restricted to `cache/updates/` (`AndroidManifest.xml:54-62`, `update_paths.xml:6`). `UpdateBridge` canonicalizes and requires the file is inside `cacheDir/updates` and ends in `.apk` (`UpdateBridge.kt:95-106`). Unknown-sources permission flow uses the package-specific settings screen (`UpdateBridge.kt:71-88`).
- **Core crypto construction.** HKDF-SHA256 with distinct labels (`metadata`, `snapshot`, `filewrap`, `dedup`, `vaultid`, `thumb`, `database`) and no master key reuse (`block_crypto.dart:47-52`, `secret_store.dart:272-285`, `database.dart:1444-1458`). Fresh 32-byte file keys per version and per bundle; XChaCha20-Poly1305 with HMAC-derived per-block nonces, AAD binding format, block index, total blocks, final flag, and length; empty-block rule prevents dropping or extending the final block (`block_crypto.dart:89-181`). File key wrapping uses random nonce (`block_crypto.dart:54-83`). Metadata and snapshot use separate keys, random 24-byte nonces, and AAD binding vault id plus format version (`metadata_sync.dart:154-157,277-318`). Part captions are encrypted envelopes with no names and validated payload lengths/ids (`part_envelope.dart:129-175,820-867`). Keyed HMAC dedup is stored only in encrypted metadata/jobs (`block_crypto.dart:407-409`).
- **SQLCipher local index.** Raw HKDF-derived key, `PRAGMA cipher_version` guard against silent plaintext SQLite fallback, WAL-mode migration tests assert plaintext file is replaced and wrong key fails (`database.dart:1444-1470`, `test/database_encryption_test.dart`). Schema v4 migration is additive plus index replacement and extension backfill; no destructive table drop found. Thumbnail cache is encrypted with per-node AAD and random nonce (`thumbnail_cache.dart:56-82,117-125,198-207`).
- **Streaming server design.** Binds only `InternetAddress.loopbackIPv4` on port 0, 256-bit per-start token, constant-time token compare, only GET/HEAD, path segments exactly `v`, token, version id (`stream_server.dart:46-128`). Range parser rejects multiple ranges with 416, validates suffix/start/end, clamps end to file, rejects zero suffix and out-of-range starts (`range_parser.dart:44-120`). Large responses stream in chunks with `bufferOutput = false` and flush backpressure (`stream_server.dart:191-234`). Plaintext stays in memory, never in a disk cache.
- **Storage path handling.** LocalGateway validates remote file ids against `^[0-9a-f]{32}$` before path use (`local_gateway.dart:275-280`). Share inbox resolves symlinks and enforces containment under cache/shared (`share_inbox.dart:84-124`). Picker and share names strip path separators and control chars and cap length (Kotlin sanitize/displayNameFor). Export sanitizes names and deduplicates (`vault_service.dart:1242-1259`); CLI mirrors the rules and refuses `--out` inside `--data` (`tool/orbit_cli/bin/orbit_recover.dart:115-141,313-316`). Parity shard paths are validated by health repair (`health_scan.dart:337-364`) and generation rejects `/`, `\`, `.`, `..` version ids (`vault_service.dart:327-333,351-357`).
- **Archive preview limits.** Total archive bytes, entry count, per-entry size, extracted character count, sheets/rows/columns/cells, slides, and chapters are capped (`document_preview.dart:8-19,335-384`). `_readEntry` checks declared size before decoding and decoded size after. `archive 4.7.1` caps inflate output at declared uncompressed size, so the 8 MiB entry cap also bounds decompression memory. Zip paths are only matched against archive entries, never written to the filesystem. Text preview caps at 1 MiB. Unsafe SVG is shown as source, not rendered by `document_preview`.
- **TDLib hygiene.** `TdlibParameters.toString`, `TelegramAppCredentials.toString`, and auth state `toString` redact API hash, DB key, and QR login link. TDLib database uses a per-install random 32-byte key from secure storage encoded to base64 (`secret_store.dart:209-223`, `telegram_signin_screen.dart:36-62`); production enables encrypted TDLib databases. Temp files uploaded to TDLib are ciphertext parent parts or encrypted metadata and are deleted in `finally` (`tdlib_gateway.dart:379-391,517-523`; `metadata_gateway_tdlib.dart:118-154`). Caption max is read from TDLib with a conservative 1024 fallback and headers are checked before temp write (`tdlib_gateway.dart:372-377,437-455`). Part headers validate vault id and upload id on channel scans (`tdlib_gateway.dart:472-499`). FloodWait is parsed for both wait variants, clamped, and retried with a cap on uploads. Discovery only tries authenticated metadata and never provisions over a recovery/network failure (`vault_environment.dart:140-174`).
- **Credential and secret handling.** Secure storage uses encrypted shared preferences; master key length validated; generated master key zeroed in onboarding `finally` blocks (`onboarding_screen.dart:106-129`); Telegram credentials saved only after auth reaches ready (`telegram_signin_screen.dart:407-421`). No analytics or crash SDK present. No app logging of names, keys, or session data found (only debug spike prints). Update release notes render as plain text with markdown/code fences stripped and no HTML/remote content (`update_sheet.dart`).

## Roadmap items: security and privacy assessment

These features are not implemented today, so none blocks the current local-vault release by itself. Each needs a threat-model update and tests before shipping.

- **Open folders readable inside Telegram (plaintext upload):** Highest privacy risk of the roadmap. Plaintext files and likely file names, captions, and content types leave end-to-end encryption permanently and become readable by Telegram servers, any channel member or invitee, Telegram bots, and lawful requests. This directly contradicts the current primary promise ("Telegram must learn no names, paths, or plaintext" in `THREAT_MODEL.md`). It also increases account-ban and automated content-scanning exposure. Must be per-folder explicit opt-in with a clear warning, a distinct backend/mode that does not silently downgrade existing encrypted folders, no filenames in captions unless the user opts in, separate metadata marking, and a written terms review. Do not ship this as a default or for existing encrypted data. Block broad public promotion until decided.
- **Resilient mode in a separate channel:** Eavesdropping risk stays low only if shards remain encrypted with the same per-file/block scheme and temp files are ciphertext. The design needs authenticated binding between primary and parity channels, discovery/restore that cannot pick an attacker-created channel, purge/delete that clears both channels, and metadata/parity row persistence across restore (current parity is local only). Avoid public channels and minimize per-channel metadata leakage. Add a channel-binding test and a restore path before enabling. Not a blocker for current build.
- **On-device OCR and tagging:** Keep OCR strictly on-device; sending content to a cloud OCR or model API would break the threat model and require explicit consent. Store tags only in encrypted metadata and SQLCipher, allocate a new metadata format version with size caps, and delete tags/thumbnail-derived data on purge. Treat documents/images as untrusted parser input: run OCR in an isolate with memory/time caps, no network, and bounded output like the existing preview caps. Do not log recognized text or send telemetry. If OCR can be disabled, make it opt-in. This adds attack surface and should ship with fuzz/robustness tests, not as a blocker today.
- **Localization:** No direct security blocker. Keep BIP39 recovery words in the standard English wordlist and never translate word tokens or localize phrase validation; translate security warnings, backup-loss notices, and Telegram terms disclosures carefully so meaning is preserved. Ensure RTL and 200 percent text layouts keep security dialogs readable. Test translated UI does not leak secrets in semantics, and keep error strings free of key material or paths.
- **Phone benchmark gates:** Mostly performance and usability, not a direct confidentiality issue. Current desktop results miss the 50 ms wide-folder and 100 ms broad-search targets at 1M nodes (`docs/BENCHMARKS.md`), and phone behavior is unproven. Shipping large-vault claims without phone gates risks ANRs, memory pressure, and watchdog kills during import/search; these are availability and data-integrity concerns because a killed process during import relies on the unverified resume path in H3. Do not market 1M-node phone performance until physical arm64 gates exist.

## Go-live checklist

Blockers before broad public release or stronger security claims:

- [ ] Fix H1: implement app lock/biometric/secure screen and a real lock path, or remove every unimplemented claim from `THREAT_MODEL.md`, `SECURITY.md`, and related copy. Remove or implement the three-word confirmation and crash-reporting claims. Remove the stale debug-fallback sentence in `README.md:167`.
- [ ] Fix H2 and add a multi-device compaction regression test. Do not advertise two-device sync/restore until live reconciliation applies remote ops or compaction cannot delete unseen ops.
- [ ] Fix H3 and add tests for interrupted single-part and multi-part TDLib resume, verifying reused parts and upload completion before finalization and staging deletion.
- [ ] Fix M1 and M2 updater checks: mandatory SHA-256, HTTPS/GitHub host allowlist, safe version/filename, response/read timeouts, download size cap, and a recovery path when cached APK is missing (L1).
- [ ] Fix M4: start-over logs out and deletes TDLib data and its database key, and the reset copy matches behavior.
- [ ] Fix M3: sweep plaintext temp/cache residue at startup, use dedicated temp directory, and clean cache/picked and cache/shared on failure.
- [ ] Fix M5/M6: timeout TDLib requests, cap history/metadata loads, handle unknown metadata documents without blocking restore, and close the snapshot durability gap.
- [ ] Fix M7 zeroization or revise the threat model to state actual limits; decide whether session keys should be evicted on background/lock.
- [ ] Fix M8 migration ordering and add interruption/failure tests.
- [ ] Complete live proof on physical arm64 hardware: multi-GB upload, process-kill resume, FloodWait, second-device trial discovery/restore, background completion, PDF/video playback, and phone benchmark gates. Resolve `docs/adr/ADR-005-telegram-terms-risk.md` with a written Telegram answer before promoting the Telegram backend broadly.
- [ ] Obtain an independent third-party security audit before calling Orbit a security product or making audit-backed claims. This document is internal and static only.

Before enabling roadmap features:

- [ ] Plaintext "open folders readable inside Telegram" requires an explicit per-folder warning, opt-in, threat-model revision, terms review, and a decision that existing encrypted folders never silently downgrade.
- [ ] Resilient mode requires channel binding, encrypted shard handling, restore/purge coverage, and no public channels.
- [ ] OCR/tagging must be on-device, isolated, bounded, opt-in, and encrypted in metadata; no content leaves the device.
- [ ] Localization must preserve BIP39 English words and security warnings; test RTL and large text.
- [ ] Phone benchmark gates must pass or large-vault performance claims must be removed.

Smaller hardening items to schedule: notification filename redaction (L10), `openUrl` scheme allowlist (L5), explicit base cleartext=false in network config (L11), symlink-aware export guard (L11), native destination containment for picker staging (L7), FileProvider installer resolution (L6), FFI buffer checks (L8), metadata anti-rollback/sequence in the next format version (L9), and CI release-signing failure test plus pinned actions (L13).
