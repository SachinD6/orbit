# Security policy

Orbit is a private, local-first file vault. Please do not disclose a vulnerability in a public issue.

## Report a vulnerability

Use the private report button on the repository Security tab.

https://github.com/SachinD6/orbit/security/advisories/new

Include the affected version, a reproduction, and the impact. If you need to share a proof of concept, keep it in the private advisory.

## Scope

In scope.

- Cryptographic construction and key derivation.
- Plaintext leaks into Telegram messages, captions, logs, or exported files.
- Path traversal in import, export, or the local gateway.
- Authentication bypass in the loopback streaming server.
- Vault isolation between different recovery phrases on one install.
- Dependency vulnerabilities that affect the shipped APK.

Out of scope.

- Attacks that require a rooted device.
- Attacks that require control of an unlocked device while Orbit is open after the optional app lock has been unlocked, or while app lock is disabled.
- Telegram account takeover outside the app.
- Denial of service against your own local storage.
- The build being self-signed. It is not distributed through Google Play.

## What to expect

I aim to acknowledge a report within 7 days. Fixes ship in the next release. Credit is offered unless you prefer to stay anonymous.

## Current limitations

Read THREAT_MODEL.md before reporting.

- App lock is optional and off by default. When enabled it gates the UI behind the Android device credential or biometric prompt with a configurable timeout and optional screenshot protection. When disabled, anyone who can unlock the phone can open Orbit. The cached Flutter engine keeps the vault session and database handle alive while the process or foreground service lives; the lock does not dispose session keys.
- Outbound Share and Open with temporarily decrypt the chosen file into app-private `orbit-tmp` after a warning; the folder is cleared on the next share and at startup. PDF viewing also uses a private temp file deleted on close and swept at startup.
- Orbit operates no servers and includes no analytics or crash reporting SDK. A startup update check contacts `api.github.com` and sends the IP address and `User-Agent: Orbit`. There is no setting to disable the check yet.
- Android backup and device transfer are disabled for all app data domains. Reinstalling or moving to a new device needs the recovery phrase.
- `docs/SECURITY_AUDIT.md` is an internal static review by a project worker, not an independent third-party audit. Orbit has not had an independent security audit.
- Local vaults store encrypted files on the device. Telegram-backed vaults store encrypted parts in the user's own channel; live proof covers single-part upload and read-back on an emulator, while multi-GB uploads, process-kill resume, FloodWait, second-device restore, and background completion are not live-proven yet.
