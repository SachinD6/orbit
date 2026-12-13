# Phase 0 plan

Goal. Prove the risky assumptions before building product screens.

## Work items

1. Toolchain. Flutter stable on the dev machine. Android SDK present. No device required for unit tests. Emulator or physical device for FFI proof.
2. Telegram facts. Verify auth methods, channel creation, file send and download methods, range support, caption limit, size limits, FloodWait shape, and runtime options from core.telegram.org and td_api.tl. Record each with a source URL in TELEGRAM_CONSTRAINTS.md.
3. TDLib FFI spike. Build TDLib for Android arm64 or fetch a maintained prebuilt. Call it from Dart FFI. Set parameters with test credentials. Reach the auth phone number state.
4. Live account spike. Needs an API id and hash plus a throwaway account. Send and download files of increasing size. Test offset and limit download if exposed.
5. Kill and resume test. Kill the process mid upload. Confirm the upload ID detects sent parts and resume skips them.
6. FloodWait test. Trigger or simulate the error shape from docs and confirm the client honors the wait exactly.
7. Crypto binding benchmark. Compare libsodium Dart bindings with the pure Dart cryptography package on block encrypt and decrypt throughput for candidate block sizes of 256 KiB, 1 MiB, and 4 MiB.
8. Part size benchmark. Measure upload throughput and message overhead per part size against a test channel. Pick the default from data and record it in ADR-003.
9. Range streaming proof. Serve a byte range from a two-block file through the loopback server reading one block only.

## Exit criteria

- TELEGRAM_CONSTRAINTS.md fully sourced.
- ADR-003 confirmed or revised with benchmark numbers.
- DATA_FORMAT.md frozen near enough to build Phase 1 against.
- Every blocker that remains needs owner input, most likely API credentials and a test account.

## Hard blockers

- API id and hash. Without them sign-in cannot be proven.
- A device or emulator for the FFI build proof.
