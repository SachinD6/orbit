# TDLib FFI spike

Goal: prove that Orbit can load TDLib's JSON C interface from Flutter through
`dart:ffi` on Android. Live sign-in is out of scope because no `api_id` or
`api_hash` exists. The artifact is a spike, not the gateway the app will ship.

## Pinned source

- Repository: `github.com/tdlib/td`
- Commit: `ba53e6aefe05047ca11c476bfad519c5d580e7d5` (`Fix caching of communityFullInfo.`)
- TDLib version: 1.8.72 (`project(TDLib VERSION 1.8.72 ...)` in `CMakeLists.txt`)
- Source checkout: `app/work/td`, shallow fetch of the exact commit
- Exports confirmed against `td/telegram/td_json_client.h`:
  `td_json_client_create`, `td_json_client_send`, `td_json_client_receive`,
  `td_json_client_execute`, `td_json_client_destroy`.

## Build environment

- Flutter 3.24.5, Dart 3.5.4
- Android SDK at `$ANDROID_HOME`, NDK `27.1.12297006`
- CMake 3.22.1, Ninja, make, perl
- No gperf, no sudo
- 12 cores, 7.3 GB RAM plus zram

## gperf

TDLib requires gperf for its MIME type tables. `tdutils/generate/CMakeLists.txt`
fails configure without it, and turning `TDUTILS_MIME_TYPE` off stops the build
by design (`CMakeLists.txt:218`). gperf 3.1 was built into `work/local`:

```
curl -sSL -o gperf.tar.gz https://ftp.gnu.org/gnu/gperf/gperf-3.1.tar.gz
tar xzf gperf.tar.gz
cd gperf-3.1
./configure --prefix=$PWD/app/work/local
make -j2
make install
```

## OpenSSL

TDLib needs OpenSSL headers and libraries. The release `arm64-v8a` `libtdjson.so`
statically links **OpenSSL 3.5.10 LTS** built with NDK 27.1, API level 21
(tarball SHA-256
`809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03`, verified
before extraction). The local `debug` `x86_64` build should be rebuilt with the
same script when updating emulator binaries.

```
export ANDROID_NDK_ROOT=$ANDROID_HOME/ndk/27.1.12297006
export PATH=$ANDROID_NDK_ROOT/toolchains/llvm/prebuilt/linux-x86_64/bin:$PATH
curl -fsSL -o openssl-3.5.10.tar.gz https://github.com/openssl/openssl/releases/download/openssl-3.5.10/openssl-3.5.10.tar.gz
echo "809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03  openssl-3.5.10.tar.gz" | sha256sum -c -
tar xzf openssl-3.5.10.tar.gz
cd openssl-3.5.10
LDFLAGS="-Wl,-z,max-page-size=16384" ./Configure android-arm64 no-shared no-tests -U__ANDROID_API__ -D__ANDROID_API__=21
make -j8 -s build_libs
mkdir -p ../openssl-3/arm64-v8a/lib
cp libcrypto.a libssl.a ../openssl-3/arm64-v8a/lib/
cp -r include ../openssl-3/arm64-v8a/
make distclean
# repeat with android-x86_64 for work/openssl-3/x86_64
```

## Generated TL sources

The git checkout has no generated `td_api.h`. A native configure run generates
them into the source tree before the Android cross build:

```
export PATH=$PWD/app/work/local/bin:$PATH
cd app/work/td
mkdir -p build-native && cd build-native
cmake -DCMAKE_BUILD_TYPE=Release -DTD_GENERATE_SOURCE_FILES=ON ..
cmake --build . --target prepare_cross_compiling -j3
```

Output includes `td/generate/auto/td/telegram/td_api.h`.

## libtdjson.so

Configure and build, arm64-v8a first:

```
cmake -GNinja \
  -DCMAKE_TOOLCHAIN_FILE=$ANDROID_HOME/ndk/27.1.12297006/build/cmake/android.toolchain.cmake \
  -DANDROID_ABI=arm64-v8a \
  -DANDROID_PLATFORM=android-21 \
  -DANDROID_STL=c++_static \
  -DCMAKE_BUILD_TYPE=Release \
  -DTD_ENABLE_LTO=OFF \
  -DTD_ENABLE_PCH=ON \
  -DOPENSSL_ROOT_DIR=$WORK/openssl/arm64-v8a \
  -DOPENSSL_INCLUDE_DIR=$WORK/openssl/arm64-v8a/include \
  -DOPENSSL_SSL_LIBRARY=$WORK/openssl/arm64-v8a/lib/libssl.a \
  -DOPENSSL_CRYPTO_LIBRARY=$WORK/openssl/arm64-v8a/lib/libcrypto.a \
  $WORK/td
cmake --build . --target tdjson -j4
$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip --strip-debug --strip-unneeded \
  $WORK/build-android-arm64-v8a/libtdjson.so -o $WORK/out/arm64-v8a/libtdjson.so
```

The x86_64 build uses the same flags with `ANDROID_ABI=x86_64` and the
`work/openssl/x86_64` prefix.

Artifacts:

| ABI | Path | Size | SHA-256 |
| --- | --- | --- | --- |
| arm64-v8a | `android/app/src/main/jniLibs/arm64-v8a/libtdjson.so` | 34664712 bytes | `05fed44a1205d5b7d6ed4ced51647ea19347468caef5c8aa300cea2745469126` |
| x86_64 | `android/app/src/main/jniLibs/x86_64/libtdjson.so` | 35932280 bytes | `4709f86cc4367593cc420dd163584a3d25fbe148b7e5e362915b2f988c9205b1` |

The x86_64 library exists only because the local AVD is x86_64. A production
build ships arm64-v8a only.

## Gradle packaging

Gradle's default Android source set packages `android/app/src/main/jniLibs/`
without a build.gradle change, so no plugin, package name, or Gradle version was
touched. The debug APK also targets armeabi-v7a and x86; those slices have no
`libtdjson.so`, so the spike would fail to load on those ABIs.

## Dart binding

`lib/tdlib_spike/tdlib_ffi.dart` binds the five exports with
`DynamicLibrary.open('libtdjson.so')` and binds `malloc`/`free` from
`DynamicLibrary.process()`, the same pair `package:ffi` uses on POSIX. It adds
`sendTdlibParameters`, which sends the flat `setTdlibParameters` object with
`api_id: 0` and an empty `api_hash`, then returns the first raw update from a
receive loop capped at 8 reads. Returned strings are capped at 8192 bytes.

`lib/tdlib_spike/spike_entry.dart` is a separate Dart entrypoint. It is not
imported by `lib/main.dart` and adds no route. The proof line is gated by
`const bool kTdlibSpikeLogs = bool.fromEnvironment('TDLIB_SPIKE_LOGS')`.

## Verification

Host unit test (would run if a host library existed):

```
ORBIT_TDLIB_SPIKE=1 ORBIT_TDLIB_SPIKE_LIB=$PWD/work/out/host/libtdjson.so \
  flutter test test/tdlib_ffi_spike_test.dart
```

No host build was made and `ORBIT_TDLIB_SPIKE_LIB` was unset, so the test
skipped. The command actually run was:

```
ORBIT_TDLIB_SPIKE=1 flutter test test/tdlib_ffi_spike_test.dart
```

Result: `Skip: host libtdjson.so not found at ORBIT_TDLIB_SPIKE_LIB`. The test
loads a library, calls `getOption version`, asserts `1.8.72`, then destroys the
client when the env var and a real host library are present. It does not fake a
pass.

Emulator proof. AVD `pixel`: x86_64, API 34 (`google_apis/x86_64`), 1536 MB RAM.
The host has KVM. Boot command:

```
$ANDROID_HOME/emulator/emulator -avd pixel -no-window -no-audio \
  -gpu swiftshader_indirect -no-snapshot
```

`adb shell getprop sys.boot_completed` returned `1`. Build, install, launch:

```
flutter build apk --debug --target lib/tdlib_spike/spike_entry.dart \
  --dart-define=TDLIB_SPIKE_LOGS=true
adb install -r build/app/outputs/flutter-apk/app-debug.apk
adb logcat -c
adb shell am start -n com.sachind6.orbit/.MainActivity
adb logcat -d | grep ORBIT_TDLIB_SPIKE
```

Actual logcat lines:

```
12-14 11:35:31.352  3036  3180 I flutter : __ORBIT_TDLIB_SPIKE__ create=non-null
12-14 11:35:31.502  3036  3180 I flutter : __ORBIT_TDLIB_SPIKE__ update={"@type":"updateOption","name":"version","value":{"@type":"optionValueString","value":"1.8.72"}}
```

The APK (`build/app/outputs/flutter-apk/app-debug.apk`, 118237622 bytes) contains
`lib/arm64-v8a/libtdjson.so` and `lib/x86_64/libtdjson.so`. The run above loaded
the x86_64 library because the AVD is x86_64. The `TdJsonClient` constructor
resolves all five exports before `create` runs, so the create line also proves
every symbol lookup succeeded. `td_json_client_create` returned non-null,
`td_json_client_send` ran with the placeholder `setTdlibParameters` request, and
`td_json_client_receive` then returned the version update. TDLib reported 1.8.72.
The arm64 library was built, packaged, and inspected (ELF64 AArch64, all five
exports defined) but no arm64 device or emulator exists here to load it.

The log lines were captured while the spike APK was installed (first install
11:35:25). Another debug APK was installed later on the same AVD, so the lines
do not repeat until the spike target is rebuilt and installed again with the
commands above.

TDLib compilation took about 26 minutes wall clock for both ABIs, inside the
60 minute box.

## Failures and fixes

- gperf was missing. Built 3.1 locally; TDLib cannot be built without it.
- First CMake configure reported `Can't find OpenSSL` even with
  `OPENSSL_ROOT_DIR` set, because the NDK toolchain reroots library searches
  into the sysroot. The build then stopped with
  `ninja: error: unknown target 'tdjson'`. Passing `OPENSSL_INCLUDE_DIR`,
  `OPENSSL_SSL_LIBRARY`, and `OPENSSL_CRYPTO_LIBRARY` explicitly fixed it.
- The AVD is x86_64 while the required artifact is arm64-v8a, so an x86_64
  build was added for the on-device proof only.
- Memory pressure: the emulator held 1.4 GB during the first build attempt at
  `-j3`. It was stopped and the build resumed at `-j4`.
- The emulator was OOM-killed (exit 137) while the x86_64 TDLib build ran. It
  was restarted after the build finished and booted in about a minute.
- No host libtdjson.so was built, so the env-gated unit test skips with its
  stated reason. The Android run above covers the load path instead.
- Gradle installed Android SDK Platform 35 automatically because
  `flutter.compileSdkVersion` is 35. Not a failure.

## Remaining for live authorization

- Obtain `api_id` and `api_hash` from my.telegram.org.
- Android release builds need the `INTERNET` permission. Flutter's debug
  manifest already adds it.
- Use an app-writable database directory (`Directory.systemTemp` here is a
  spike default).
- Run `td_json_client_receive` on a dedicated thread and forward updates to
  Dart. The C interface forbids simultaneous receives from two threads.
- Handle the full authorization state machine: encryption key, phone number,
  code, password.
- Add logout and client destruction on app shutdown.
