# Orbit end-to-end tests

These tests drive the Android debug build with [e2e](https://e2e.com), the
open source testing framework from the TesterArmy team.

## Run

1. Build the debug APK from `app/`: `flutter build apk --debug`.
2. Boot an Android emulator and make sure `sample.mp4` exists in its
   `Download` folder.
3. From `app/e2e/`, install packages and run the suite: `npm install` then
   `npm test`.

Set `ORBIT_E2E_DEVICE` to pick one emulator when several are running. The
suite resets app data for each test, so it does not keep a vault between runs.
