# Phase 3.13 — Android Device Validation & Release Readiness

**Status:** In progress  
**Scope:** Android only  
**Baseline:** `main` before Phase 3.13, commit `a975a8bf579722ad80ee1cc97cf8730159f8c375`  
**Flutter/Dart:** 3.50.2 / 3.14.2

## Goals

1. Produce a repeatable Android debug APK from GitHub Actions for installation on a physical Android phone.
2. Publish the APK and its SHA-256 checksum as a downloadable Actions artifact; do not commit APK binaries to Git.
3. Complete and record physical-device validation before declaring Android ready.
4. Keep other platforms and Phase 4 out of scope.

## CI APK delivery

The Android CI job builds `build/app/outputs/flutter-apk/app-debug.apk`, computes `app-debug.apk.sha256`, and uploads both as the artifact `boycott-sub-android-debug-apk` with 30-day retention.

### Backend build configuration

The `Build Android debug APK` step builds with the confirmed production backend origin:

```bash
flutter build apk --debug \
  --dart-define=APP_ENV=production \
  --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com
```

- `API_BASE_URL` intentionally omits `/api/` because `ApiConstants.apiPrefix` (`'/api/'`) and all endpoint constants already supply the API prefix and trailing slashes.
- `APP_ENV=production` enforces HTTPS, rejects loopback hosts, and disables HTTP logging by default without weakening SSL validation or Android network security (`android:usesCleartextTraffic="false"` remains in `android/app/src/main/AndroidManifest.xml`).
- Existing Gradle caching (`gradle/actions/setup-gradle@v4`), retry logic (`4` attempts, `30s`/`60s`/`120s` backoff), live logging, SHA-256 checksum generation, and `boycott-sub-android-debug-apk` artifact upload remain intact.

A successful build job is not sufficient by itself: confirm that the artifact upload step succeeded and that the artifact can be downloaded before asking the tester to install it.

## Physical-device validation checklist

Record device model, Android version/API level, app version/build number, test date, result, and relevant sanitized logs for each test.

- [ ] Install APK on a clean device; launch and complete cold start.
- [ ] Upgrade-install over the previous test build; verify app data and login state behavior.
- [ ] Register/login, restore session after app restart, refresh credentials, logout, and test network loss/recovery.
- [ ] Start playback in foreground; background the app and lock the screen; verify audio continues.
- [ ] Verify media notification and lock-screen play, pause, next, previous, and seek controls.
- [ ] Verify audio focus behavior during another app's audio, an incoming call/interruption, and audio-focus regain.
- [ ] Disconnect wired/Bluetooth headphones during playback; verify safe pause behavior.
- [ ] Verify Bluetooth/headset media buttons where supported.
- [ ] Download a track; verify progress, duplicate prevention, cancel/retry, and successful completion.
- [ ] Force-stop/restart the app during or after a download; verify reconciliation and partial-file cleanup.
- [ ] Play a downloaded track in airplane mode; verify local-first playback.
- [ ] Rename/delete a downloaded item; verify storage and UI state remain consistent.
- [ ] Verify lyrics sidecar behavior; missing lyrics must not fail audio playback.
- [ ] Verify notification permission behavior on Android 13+.
- [ ] Verify media playback foreground-service behavior on supported Android versions.
- [ ] Verify app-private storage and MediaStore export behavior without broad storage permissions.
- [ ] Reboot device and verify app startup/session/download state recovery as applicable.

## Release readiness

- [ ] Confirm application ID, version name/code, launcher icon, label, and target/minimum SDK.
- [ ] Confirm release signing secrets/keystore are not committed to the repository.
- [ ] Build release APK and/or app bundle in a controlled CI environment.
- [ ] Verify release artifact signature and install/update behavior.
- [ ] Run a release-build smoke test on a physical device.
- [ ] Record any remaining known limitations before marking Android complete.

## Current evidence and limitations

- The prior GitHub Actions run #19 passed all jobs, including Android debug APK compilation.
- GitHub Actions run #21 (`6f34559`, `https://github.com/Ajinkumar-project/boycott-subscription-modern/actions/runs/50513927666`) passed and uploaded `boycott-sub-android-debug-apk` (`96,394,127` bytes), but that APK was built **before** adding `APP_ENV=production` and `API_BASE_URL=https://boycottsub-api.onrender.com`.
- The Phase 3.12 report records 245/245 tests passing and clean static analysis.
- The Phase 3.12 report also states that physical-device checks were not performed because the build environment lacked a configured local Android SDK/JDK.
- Phase 3.13 adds a dedicated downloadable debug APK artifact to Android CI. A new CI run after pushing the backend `--dart-define` configuration is **required** before downloading and installing the APK for device testing.
- **No physical-device test is marked passed until it is actually performed and its result is recorded.**
- A CI debug APK is for testing, not a Play Store production release. Release signing and release-device validation remain separate gates.

## Tester instructions

1. Open the repository's **Actions** tab.
2. Open the latest successful **Flutter CI** run for the commit that includes the APK artifact upload.
3. Under **Artifacts**, download `boycott-sub-android-debug-apk`.
4. Extract the ZIP; it contains `app-debug.apk` and `app-debug.apk.sha256`.
5. Verify the checksum on a computer if available, then transfer the APK to the Android phone.
6. Open the APK on the phone and allow installation from that source if Android prompts. Install and test; do not uninstall an existing app unless intentionally testing a clean install.

## Phase completion gate

Phase 3.13 is complete only when:
- Android CI builds and uploads the debug APK successfully;
- the artifact is downloaded and installed successfully on a physical Android device;
- the critical authentication, playback/background, notification, download/offline, and restart tests are recorded;
- any blocking defects are fixed and CI is green again; and
- release readiness status and remaining limitations are documented.

Do not begin Phase 4 or other-platform completion work before this gate is met.
