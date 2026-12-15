# orbit-recover

Offline recovery CLI for Orbit. It takes a recovery phrase file and a vault
data folder in the local gateway layout Orbit writes today, rebuilds the
vault index in memory, and exports every live file decrypted.

This version makes no Telegram network calls. It reads only files under the
data folder you pass. It never reads the phrase from argv, so run it with
`--phrase-file` pointing at a file you created with restricted permissions.

## Expected data layout

Pass the vault root exactly as `VaultEnvironment` produces it, for example
`support/orbit/<vaultId>/` under the app support directory. The folder must
contain the local gateway layout:

```text
<data>/
  gateway/
    index.json
    parts/<remoteFileId>.part
  metadata/
    <sequence>.bin
```

`LocalGateway.open(root)` reads `root/gateway`, and
`LocalMetadataGateway(root)` reads `root/metadata`.

## Build and run

You need the Dart SDK from a Flutter installation, because this package
depends on the app package at `../../app` and the app depends on Flutter.

```sh
cd tool/orbit_cli
dart pub get
dart run bin/orbit_recover.dart \
  --phrase-file /path/to/phrase.txt \
  --data /path/to/support/orbit/<vaultId> \
  --out /path/to/export
```

Compile a standalone binary with:

```sh
dart compile exe bin/orbit_recover.dart -o orbit-recover
./orbit-recover --help
```

The compiled binary still needs the platform libraries the app code loads on
desktop, such as `libsqlite3` for the in-memory Drift database. On Linux the
block cipher falls back to pure Dart when `libsodium` is missing.

## Behavior

- The phrase file is trimmed and decoded with `decodePhrase`. A wrong word
  count or checksum exits `2` before any output is created.
- Keys and the vault id are derived from the master key with the same labels
  `secret_store.dart` uses. That file cannot be imported here because it
  imports `flutter_secure_storage`, which reaches `dart:ui` and fails on the
  Dart VM, so the CLI copies the derivation through `deriveOrbitKey`.
- The app database imports `sqlcipher_flutter_libs`, and the real package
  also reaches `dart:ui`. This package overrides that one dependency with
  `stubs/sqlcipher_flutter_libs`, a tiny pure Dart stub. The override lives
  in this pubspec only, so app builds keep the real package. The stub
  function runs only on Android in app code. This CLI runs on desktop and
  uses a throwaway in-memory database, so it never needs SQLCipher.
- Metadata is restored into an in-memory database with
  `MetadataSync.restoreInto`. An authentication failure there exits `3` and
  writes no export.
- Live folders and files are walked in database order. Names use the same
  sanitization as `VaultService` export. Slashes, backslashes, and NUL become
  `_`, empty or dot names become `untitled`, and duplicates gain a ` (2)`
  suffix. A root file named `manifest.txt` is renamed so it cannot clash
  with the manifest this CLI writes.
- Each file's current version is unwrapped with the filewrap key and
  reassembled with `reassemble()` from `core_transfer`. Plaintext is written
  under `--out`.
- `--out` must be outside `--data`. Existing files are refused unless
  `--overwrite` is passed, and refused files are listed as failed.
- Deleted nodes and live files hidden under a deleted ancestor are listed as
  skipped in `manifest.txt` at the export root, along with exported and
  failed paths.
- The summary prints nodes restored, files exported, skipped, failed, and
  total exported bytes. It never prints the phrase, keys, or file contents.

Exit codes:

| Code | Meaning |
| --- | --- |
| `0` | Success. Some files may be listed as failed in `manifest.txt`. |
| `2` | Bad phrase or arguments, including an output path inside `--data`. |
| `3` | Restore authentication failure. No partial export is written. |
| `4` | IO failure, such as a missing gateway or metadata layout, or a failed manifest write. |

## Limits

- Local gateway layout only. There is no Telegram network mode in this
  version.
- Files are reassembled whole in memory through the app transfer code.
  A very large file needs memory for its full plaintext, and a failure there
  is listed as failed for that path.
- Only the current version of each live file is exported.

## Tests

```sh
dart analyze
dart test
```

The tests build a fixture vault with the app code, run this CLI as a
subprocess, and check exported bytes, manifest contents, exit codes, the
output location guard, and `--overwrite` handling.
