# libsodium Android build

Goal: give Orbit a shared `libsodium.so` for Android so XChaCha20-Poly1305 block
crypto can move behind Dart FFI.

## Pinned source

- Repository: `github.com/jedisct1/libsodium`
- Tag: `1.0.22-RELEASE` (latest stable at build time, published 2026-04-09)
- Tarball: `https://github.com/jedisct1/libsodium/releases/download/1.0.22-RELEASE/libsodium-1.0.22.tar.gz`
- Tarball sha256: `adbdd8f16149e81ac6078a03aca6fc03b592b89ef7b5ed83841c086191be3349`
- Source tree: `app/work/sodium-build/libsodium-1.0.22`
- Build script: `app/work/sodium-build/build-libsodium-android.sh`
- Full log: `app/work/sodium-build/build.log`

## CMake is not available in this release

The task asked for CMake commands, but the official 1.0.22 tarball contains no
`CMakeLists.txt` and neither does the tag on GitHub. Upstream removed its CMake
build after 1.0.18; 1.0.22 ships autotools (`configure`) and `build.zig`.
Building with CMake would require an unpinned fork or an old release, so this
build uses the upstream-supported autotools cross-compile path instead. No
patch and no fork.

## Build environment

- NDK `27.1.12297006` at `/home/sxch/Android/Sdk/ndk/27.1.12297006`
- Clang wrappers `aarch64-linux-android21-clang` and `x86_64-linux-android21-clang`
- API level 21, `Release` (`CFLAGS=-Os`), shared library only, full export set
- `-j2` because the machine had about 1 GB free memory

## Exact commands

For each ABI, the source is copied to `src-<abi>` and configured out of tree:

```sh
HOST=aarch64-linux-android; MARCH=armv8-a+crypto   # arm64-v8a
HOST=x86_64-linux-android;  MARCH=westmere         # x86_64
TOOLCHAIN=$NDK/toolchains/llvm/prebuilt/linux-x86_64

CC="$TOOLCHAIN/bin/${HOST}21-clang" \
CFLAGS="-Os -march=$MARCH" \
LDFLAGS="-Wl,-z,max-page-size=16384" \
"$BSRC/configure" \
  --host="$HOST" \
  --disable-soname-versions \
  --disable-pie \
  --enable-shared \
  --disable-static \
  --prefix="$WORK/install-$ABI" \
  --with-sysroot="$TOOLCHAIN/sysroot"

make -j2
make install
"$TOOLCHAIN/bin/llvm-strip" --strip-unneeded "$WORK/install-$ABI/lib/libsodium.so" \
  -o "$WORK/out/$ABI/libsodium.so"
cp "$WORK/out/$ABI/libsodium.so" "$JNI/$ABI/libsodium.so"
```

`$JNI` is `app/android/app/src/main/jniLibs`. `--disable-soname-versions` keeps
the installed name `libsodium.so` instead of `libsodium.so.26`. The
`max-page-size=16384` link flag marks the library for 16 KB Android page sizes;
`llvm-readelf -l` shows both `LOAD` segments aligned at `0x4000`.

## Header facts from the pinned source

From `src/libsodium/include/sodium/crypto_aead_xchacha20poly1305.h`:

- `crypto_aead_xchacha20poly1305_ietf_KEYBYTES` = 32
- `crypto_aead_xchacha20poly1305_ietf_NPUBBYTES` = 24
- `crypto_aead_xchacha20poly1305_ietf_ABYTES` = 16
- `crypto_aead_xchacha20poly1305_ietf_NSECBYTES` = 0
- AAD is accepted: both `encrypt` and `decrypt` take `const unsigned char *ad,
  unsigned long long adlen`. `ad` is not in the `nonnull` attribute list, so a
  NULL `ad` is allowed when `adlen` is 0.
- The `_KEYBYTES`, `_NPUBBYTES`, `_ABYTES` names are compile-time macros. Their
  runtime accessors are lowercase exported functions, checked below.

## Exports verified with llvm-readelf --dyn-syms

Both ABIs export these as `GLOBAL DEFAULT` functions in `.dynsym`:

```
crypto_aead_xchacha20poly1305_ietf_encrypt
crypto_aead_xchacha20poly1305_ietf_decrypt
crypto_aead_xchacha20poly1305_ietf_encrypt_detached
crypto_aead_xchacha20poly1305_ietf_decrypt_detached
crypto_aead_xchacha20poly1305_ietf_keybytes
crypto_aead_xchacha20poly1305_ietf_npubbytes
crypto_aead_xchacha20poly1305_ietf_abytes
crypto_aead_xchacha20poly1305_ietf_messagebytes_max
crypto_generichash
crypto_auth_hmacsha256
randombytes_buf
```

The accessors `_keybytes`, `_npubbytes`, `_abytes`, and `_messagebytes_max` are
what the uppercase macros map to. No required symbol is missing. `sodium_init`
is also exported and must be called before `randombytes_buf` or any AEAD call.

Raw output, saved as `app/work/sodium-build/readelf-<abi>.txt`:

```text
arm64-v8a
    75: 000000000002c788     8 FUNC    GLOBAL DEFAULT    13 crypto_aead_xchacha20poly1305_ietf_abytes
   145: 000000000002c790     8 FUNC    GLOBAL DEFAULT    13 crypto_aead_xchacha20poly1305_ietf_messagebytes_max
   220: 000000000002c710    96 FUNC    GLOBAL DEFAULT    13 crypto_aead_xchacha20poly1305_ietf_decrypt
   330: 0000000000049e7c    72 FUNC    GLOBAL DEFAULT    13 randombytes_buf
   370: 000000000004af68   184 FUNC    GLOBAL DEFAULT    13 sodium_init
   470: 000000000002c4e4   104 FUNC    GLOBAL DEFAULT    13 crypto_aead_xchacha20poly1305_ietf_encrypt
   573: 000000000002c9cc   140 FUNC    GLOBAL DEFAULT    13 crypto_auth_hmacsha256
   664: 000000000002c354   400 FUNC    GLOBAL DEFAULT    13 crypto_aead_xchacha20poly1305_ietf_encrypt_detached
   726: 000000000002c770     8 FUNC    GLOBAL DEFAULT    13 crypto_aead_xchacha20poly1305_ietf_keybytes
   755: 000000000002c54c   452 FUNC    GLOBAL DEFAULT    13 crypto_aead_xchacha20poly1305_ietf_decrypt_detached
   757: 000000000003b04c     4 FUNC    GLOBAL DEFAULT    13 crypto_generichash
   797: 000000000002c778     8 FUNC    GLOBAL DEFAULT    13 crypto_aead_xchacha20poly1305_ietf_npubbytes

x86_64
    75: 000000000002e10c     6 FUNC    GLOBAL DEFAULT    13 crypto_aead_xchacha20poly1305_ietf_abytes
   145: 000000000002e112     8 FUNC    GLOBAL DEFAULT    13 crypto_aead_xchacha20poly1305_ietf_messagebytes_max
   220: 000000000002e0a4    89 FUNC    GLOBAL DEFAULT    13 crypto_aead_xchacha20poly1305_ietf_decrypt
   330: 0000000000050fc5    54 FUNC    GLOBAL DEFAULT    13 randombytes_buf
   370: 0000000000051fd4   181 FUNC    GLOBAL DEFAULT    13 sodium_init
   470: 000000000002de70    93 FUNC    GLOBAL DEFAULT    13 crypto_aead_xchacha20poly1305_ietf_encrypt
   573: 000000000002e330   125 FUNC    GLOBAL DEFAULT    13 crypto_auth_hmacsha256
   664: 000000000002dcc4   428 FUNC    GLOBAL DEFAULT    13 crypto_aead_xchacha20poly1305_ietf_encrypt_detached
   726: 000000000002e0fd     6 FUNC    GLOBAL DEFAULT    13 crypto_aead_xchacha20poly1305_ietf_keybytes
   755: 000000000002decd   471 FUNC    GLOBAL DEFAULT    13 crypto_aead_xchacha20poly1305_ietf_decrypt_detached
   757: 0000000000040f66     5 FUNC    GLOBAL DEFAULT    13 crypto_generichash
   797: 000000000002e103     6 FUNC    GLOBAL DEFAULT    13 crypto_aead_xchacha20poly1305_ietf_npubbytes
```

`NEEDED` entries for both files are only `libdl.so` and `libc.so`.

## Artifacts

| ABI | Installed path | Bytes | sha256 |
| --- | --- | --- | --- |
| arm64-v8a | `android/app/src/main/jniLibs/arm64-v8a/libsodium.so` | 345472 | `5ce34d5852a9769d23e7620370aa89480cb9b5cbc244fcbc569c5bf365f0efb9` |
| x86_64 | `android/app/src/main/jniLibs/x86_64/libsodium.so` | 450328 | `7ae4b037f64c9d4325a77e54c15a0262c7868215b0ac90c6c09c9669bf5bcc81` |

`file` reports both as stripped ELF shared objects for Android 21, built by NDK
r27b. `libtdjson.so` in the same directories was not modified.

## Failures

- The first build attempt used CMake and failed with `does not appear to contain
  CMakeLists.txt`. Root cause: upstream dropped CMake from libsodium. Replaced
  by the autotools build above. No other build failure occurred.
- Gradle and Flutter were intentionally not run; the parent session owns those.
