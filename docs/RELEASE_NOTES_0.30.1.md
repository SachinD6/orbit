# Orbit 0.30.1

Orbit 0.30.1 fixes Telegram sign-in for users outside the original short list
of countries.

## What changed

- The phone country code picker now includes every country and territory,
  including Peru (+51), Honduras (+504), and more than 200 others.
- Search by country name or dial code still works, and the common countries
  stay at the top of the list.

## Verification

- Release APK: 56,019,799 bytes (56.0 MB), versionCode 39, versionName 0.30.1,
  signed with the Orbit release key (`CN=Orbit`, certificate SHA-256
  `16c7f9a8ea21653625cf56ebc8fd95e7b4ce0cb9a63b574cfb44f83164bece23`),
  arm64-v8a and x86_64, `libtdjson.so` arm64 only, minSdk 26.
- SHA-256 of `Orbit.apk`: c2040a573ba9001e73644fc9d1d4ba4ef342be61a9ef51fc0d3341e4668320ae
- Built-in credential check: both `ORBIT_TELEGRAM_API_ID` and
  `ORBIT_TELEGRAM_API_HASH` are present in `lib/arm64-v8a/libapp.so`.
- Full app suite: 863 tests passed, 2 skipped by design
  (`tdlib_ffi_spike_test.dart` and `benchmark_gate_test.dart`; host SQLCipher
  ran and passed). `flutter analyze` and `dart format` gate clean.
- Not verified live: completing phone/code sign-in on a physical phone.

## Notes

- Existing vaults, files, and settings stay intact. No database schema change
  and no new dependencies.
- Same Orbit release signing key as 0.30.0, so updates install in place.
- Android 8.0 or newer and a 64-bit phone are required, as in 0.30.0.
