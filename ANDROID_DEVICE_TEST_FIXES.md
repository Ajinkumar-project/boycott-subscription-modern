# Android Device-Test Bug Fixes — Boycott Sub

**Target commit:** `e1ae0d5de46ab7412a7b104236acea12fe184a13`  
**Repository:** `Ajinkumar-project/boycott-subscription-modern` (`main`)  
**Scope:** Narrow Android device-test bug fixes (preserving existing backend API contracts, `https://boycottsub-api.onrender.com`, `Music/Boycott Sub/` export behavior, and Web compatibility).

---

## 1. Root Causes & Fixes

### Issue 1 (P1) — Settings Sidebar & Settings Page Dropdown Crash
1. **Home Sidebar Drawer (`lib/Ui/home.dart`) — Active Color `DropdownButton<int>`**
   - **Root cause:** The Drawer hardcoded only **6** accent color items (`pinkAccent`, `redAccent`, `indigoAccent`, `deepPurpleAccent`, `cyanAccent`, `greenAccent.shade400`), while `AccentColorMapper` (used by `SettingsCubit`, `app.dart`, and `SettingsPage`) defines **11** presets—including the backend default `"crimson"` (`0xFFDC143C`), plus `teal`, `orange`, `amber`, and `blue`. Opening the Drawer with `"crimson"` or any legacy/unknown Hive color integer triggered Flutter's `DropdownButton` assertion (zero matching `DropdownMenuItem`). `onChanged` also force-unwrapped `n!`.
   - **Fix:** Added `displayLabel`, deduplicated `uniqueArgbOptions`, and `resolveSafeArgb(int argb)` (falls back to `'pink'`) to `lib/features/settings/models/accent_color_mapper.dart`. Updated `lib/Ui/home.dart` to build items from `AccentColorMapper.uniqueArgbOptions`, guard `value:` with `resolveSafeArgb(activeColor)`, and null-check `if (n != null)` in `onChanged`.
2. **Settings Page (`lib/Ui/settings_page.dart`) — Download Quality `DropdownButton<PlaybackQuality>`**
   - **Root cause:** The backend default for `download_quality` is `"auto"` (`PlaybackQuality.auto`), and the subtitle already handled `auto => 'Standard'`, but the dropdown `items:` omitted `PlaybackQuality.auto`, causing a `DropdownButton` assertion whenever `downloadQuality == PlaybackQuality.auto`.
   - **Fix:** Added `PlaybackQuality.auto` (`'Auto'`) to the Download Quality dropdown and added `_safeDropdownValue<T>(candidate, items, fallback:)` guarding all 5 `DropdownButton` widgets on `SettingsPage` (`ThemePreference`, `Layout Density`, `Streaming Quality`, `Download Quality`, and `Equalizer Preset`).
   - *Note:* `download_quality_dialog.dart` already deduplicates options and guards its selected value.

### Issue 2 (P2) — Android Download Export Destination (SAF Folder Picker)
- **Root cause:** Users could only trigger the default `Music/Boycott Sub/` export (`exportTrack`), with no user-chosen destination picker to save tracks directly to an easily accessible folder on the device.
- **Fix:**
  - **Preserved** the existing `exportTrack` (`Music/Boycott Sub/`) behavior unchanged.
  - Added `supportsCustomDestinationPicker`, `exportTrackToUserFolder`, and `exportLyricsToUserFolder` (plus `cancelled = false` on `PublicMediaExportResult`) to the platform-agnostic exporter interface (`lib/core/storage/public_media_exporter.dart`).
  - Implemented `exportTrackToUserFolder` and `exportLyricsToUserFolder` in `lib/core/storage/public_media_exporter_io.dart` with audio format validation (`UNSUPPORTED_FORMAT`), existing-file verification, temporary `.lrc` cleanup, and `PlatformException` mapping for `LYRICS_NOT_FOUND`, `UNSUPPORTED_FORMAT`, and `EXPORT_BUSY`.
  - Updated `lib/core/storage/public_media_exporter_stub.dart` so Web/non-IO targets cleanly report `supportsCustomDestinationPicker => false` with zero `dart:io` imports.
  - Implemented Android Storage Access Framework (`Intent.ACTION_OPEN_DOCUMENT_TREE` + `DocumentsContract`) handling in `android/app/src/main/kotlin/com/example/boycott_subscription/MainActivity.kt` (`exportTrackToPickedFolder`, `exportLyricsToPickedFolder`, duplicate detection via `findExistingSafChildUri`, delete-on-failure cleanup, safe persistable URI grant in `try/catch`, cancellation handling, `EXPORT_BUSY`, `data == null` check, and `onDestroy()` cleanup).
  - Uses zero new Gradle dependencies and **zero broad storage permissions** (`READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, and `MANAGE_EXTERNAL_STORAGE` remain absent from `android/app/src/main/AndroidManifest.xml`).
  - Wired `supportsCustomExportPicker`, `exportOfflineTrackToUserFolder`, and `exportOfflineLyricsToUserFolder` in `DownloadsState` and `DownloadsCubit`.

### Issue 3 (P2) — Lyrics (`.lrc`) Export Visibility
- **Root cause:** `.lrc` sidecar exportability was not clearly surfaced on downloaded track rows or exposed as a standalone action.
- **Fix:**
  - Updated `lib/Ui/downloads_page.dart` to show `'Lyrics (.lrc)'` in track metadata when `.lrc` lyrics exist, and surfaced clear per-item menu actions:
    - `'Export to Music/Boycott Sub (+ .lrc)'` / `'Export to Music/Boycott Sub'` / `'Verify Music/Boycott Sub Export'`
    - `'Save to Folder (+ .lrc)'` / `'Save to Folder (Choose Location)'`
    - `'Export Lyrics (.lrc)'` (or disabled `'No .lrc Lyrics Available'` when missing — never generates fake or empty `.lrc` files).
  - Added `..clearSnackBars()` before showing export feedback SnackBars so sequential export actions (e.g., cancel followed by save) never stay hidden behind a queued SnackBar.
  - Used MIME type `"application/octet-stream"` for `.lrc` files in Android SAF export to prevent document providers from appending `.txt`.
  - Preserved the AppBar `'Export All to Music/Boycott Sub'` tooltip/action.

---

## 2. Files Changed

### Dart / Flutter
- `lib/features/settings/models/accent_color_mapper.dart`
- `lib/Ui/home.dart`
- `lib/Ui/settings_page.dart`
- `lib/core/storage/public_media_exporter.dart`
- `lib/core/storage/public_media_exporter_stub.dart`
- `lib/core/storage/public_media_exporter_io.dart`
- `lib/features/downloads/cubit/downloads_state.dart`
- `lib/features/downloads/cubit/downloads_cubit.dart`
- `lib/Ui/downloads_page.dart`

### Android / Kotlin
- `android/app/src/main/kotlin/com/example/boycott_subscription/MainActivity.kt`

### Tests
- `test/features/settings/settings_widgets_test.dart`
- `test/widget_test.dart`
- `test/features/playback/phase_3_13_fixes_test.dart`
- `test/features/downloads/downloads_widgets_test.dart`

### Preserved Unchanged
- `android/app/src/main/AndroidManifest.xml` (verified zero broad storage permissions)
- `.github/workflows/flutter-ci.yml`
- Backend URL/API endpoints and previous Phase 3.13 / Stage 1 verification docs

---

## 3. Verification Results

| Check | Command | Result |
| --- | --- | --- |
| Formatting | `dart format --output=none --set-exit-if-changed lib test` | Passed — 205 files checked, 0 changed |
| Static analysis | `flutter analyze --no-pub` | Passed — `No issues found!` |
| Permission & Kotlin nullability sanity check | `grep` on `AndroidManifest.xml` & `MainActivity.kt` | Passed — `NO_BROAD_STORAGE_PERMS`, `NO_UNSAFE_IFEMPTY` |
| Focused Settings test | `flutter test --no-pub --concurrency=1 --timeout=20s test/features/settings/settings_widgets_test.dart` | Passed — **6/6** (includes `PlaybackQuality.auto`, unknown `eqPreset`/`layoutDensity`, and `AccentColorMapper.uniqueArgbOptions`) |
| Focused Drawer / Playback / Downloads tests | `test/widget_test.dart` (4/4), `test/features/playback/phase_3_13_fixes_test.dart` (10/10), `test/features/downloads/downloads_widgets_test.dart` (5/5) | Passed — **19/19** (includes crimson/teal/unknown Drawer color tests, SAF audio+`.lrc` export/cancel/duplicate/error tests, Web stub check, and `DownloadsPage` export/lyrics menu & SnackBar feedback tests) |
| Full Flutter test suite | `flutter test --no-pub --concurrency=1 --timeout=30s -r compact` | Passed — **283/283** (exit 0) |

---

## 4. Build, Git & Remaining Limitations

- **Android Debug APK Build: BLOCKED locally.** This container has no JDK (`java`/`javac`), Gradle, `kotlinc`, or Android SDK installed, so the new Kotlin SAF code in `MainActivity.kt` could **not** be compiled or packaged locally. Once pushed, run in GitHub Actions CI with:
  ```bash
  flutter build apk --debug \
    --dart-define=APP_ENV=production \
    --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com
  ```
- **Git Status: Not committed or pushed.** No `.git` directory or GitHub credentials are present in this workspace.
- **Physical-Device Validation: NOT performed.** Do not treat these fixes as device-verified until the rebuilt APK is installed and retested on a physical Android device for:
  1. Opening the Home sidebar Drawer and Settings screen with backend default `"crimson"` accent and `"auto"` download quality (and legacy saved preferences).
  2. Exporting a downloaded song via **Save to Folder** (`ACTION_OPEN_DOCUMENT_TREE`), confirming both audio and `.lrc` (when available) appear in the chosen folder and handling cancel/duplicate cases.
  3. Exporting via **Export to Music/Boycott Sub** and standalone **Export Lyrics (.lrc)** (and confirming disabled `'No .lrc Lyrics Available'` when lyrics are absent).
