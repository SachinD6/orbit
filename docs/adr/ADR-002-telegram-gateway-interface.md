# ADR-002 Telegram behind a gateway interface

Status. Accepted.

Context. Telegram is the only remote system. Its limits and APIs change. Tests must run without a real account.

Decision. All Telegram access goes through a `TelegramGateway` interface in Dart. A TDLib implementation sits behind FFI. A fake in-memory implementation serves tests and local development.

Rules.
- No call site outside the gateway may name a TDLib method.
- No Telegram limit may be hardcoded. Limits are read from TDLib options or current official docs at runtime where the API exposes them.
- Every gateway operation is idempotent. Uploads carry an upload ID so a crash can detect parts already sent.
- FloodWait errors surface as a typed error with the mandated wait seconds. Callers never guess retry timing.

Consequences. Unit and chaos tests run against the fake. Real account tests stay behind an environment flag and a throwaway account.
