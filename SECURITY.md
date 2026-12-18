# Security policy

Orbit is a security product. Please do not disclose a vulnerability in a public issue.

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

- Attacks that require a rooted device with the app unlocked.
- Telegram account takeover outside the app.
- Denial of service against your own local storage.
- The build being self-signed. It is not distributed through Google Play.

## What to expect

I aim to acknowledge a report within 7 days. Fixes ship in the next release. Credit is offered unless you prefer to stay anonymous.

## Current limitations

Read THREAT_MODEL.md before reporting. Local vaults store encrypted files on the device. Telegram-backed vaults store encrypted parts in the user's own channel; live proof covers single-part upload and read-back on an emulator, while multi-GB uploads, process-kill resume, FloodWait, and second-device restore are not live-proven yet.
