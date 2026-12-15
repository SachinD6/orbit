# Orbit 0.7.0

The local index is encrypted, and there is a recovery CLI.

## New

- SQLite at rest is sealed with SQLCipher using a key derived from your recovery phrase master key. A lost device no longer hands over a readable filename tree from the cache.
- Existing installs migrate their database in place on first open. Rows are verified before the encrypted copy replaces the plaintext one.
- A wrong or missing cipher library fails loudly instead of silently storing plaintext.

## Recovery CLI

`tool/orbit_cli` rebuilds a vault offline.

```
orbit-recover --phrase-file words.txt --data <vault folder> --out <export folder>
```

It reads the phrase from a file, rebuilds the index in memory from the encrypted metadata, decrypts every live file, and writes a manifest. It makes no network calls in this version. Telegram recovery arrives with the live gateway.

## Install

1. Download `Orbit.apk`.
2. Open the file.
3. If Android asks, allow installs from this source.
4. Install and open.

Updating from an earlier build keeps your local vault. The database migrates on first open.

Full steps and troubleshooting. [docs/INSTALL.md](https://github.com/SachinD6/orbit/blob/main/docs/INSTALL.md)

## Still true

- Telegram sync is not connected yet. Files stay on this phone and uninstalling deletes them.
- Imports are guarded at 4 GiB.
- This build is self-signed and not from Google Play. Play Protect may ask you to confirm.

## Requirements

Android 8 or newer on a 64-bit phone.

## Verify the download

Size. About 23 MB. Android 8 or newer, 64-bit phone.

SHA-256 of `Orbit.apk`. `a075907878c4a0bbcf2041e3698833282db4aa773b249aa05cdc6667aa6c2e16`
