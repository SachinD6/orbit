# Status

## Current phase. Phase 0 spike and decisions

## Done so far

- Scope set to Android only with Flutter. Desktop and iOS deferred by the owner.
- ADR-001, ADR-002, and ADR-003 drafted.
- DATA_FORMAT.md v1 draft written. Block crypto, bundling, envelope, op log, and local tables defined.
- THREAT_MODEL.md draft written.

## In progress

- Flutter SDK install on the dev machine.
- Telegram and TDLib verification landed in docs/TELEGRAM_CONSTRAINTS.md with pinned sources. Key facts are range download support, runtime caption limit reads, part based upload ceilings near 2 GB plain, and remote file id persistence rules. Terms risks around clauses 1.3 and 3.3 stay flagged as unverified legal interpretation.

## Blockers

- Telegram API id and hash are required for any live sign-in test. None provided yet.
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
