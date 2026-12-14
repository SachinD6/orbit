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
- The local SQLite cache being unencrypted. This is a documented limitation, tracked in ADR-004.
- Telegram account takeover outside the app.
- Denial of service against your own local storage.
- The demo build being self-signed. It is not distributed through Google Play.

## What to expect

I aim to acknowledge a report within 7 days. Fixes ship in the next release. Credit is offered unless you prefer to stay anonymous.

## Current limitations

Read THREAT_MODEL.md before reporting. The app currently stores encrypted files only on the device. Telegram sync is designed and tested against fakes but not connected to a live account.
