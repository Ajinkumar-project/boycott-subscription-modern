# Android Download UX Improvements — Boycott Sub

**Base commit:** `4ae0ff4` (physical-device retest follow-up)  
**Repository:** `Ajinkumar-project/boycott-subscription-modern` (`main`)  
**Scope:** Configurable Download Song Path (default `Music/Boycott Sub` + Android SAF custom folder), end-to-end auto-save from the Player download flow (with paired `.lrc` when available), and pure-Dart filename cleanup & collision handling. No backend endpoints, auth flows, displayed song titles, or broad storage permissions were changed.

---

## 1. Files Changed / Added

### New Files
- `lib/core/storage/download_filename_sanitizer.dart` — Pure-Dart filename sanitization and collision-free paired naming utility.
- `lib/core/storage/download_destination.dart` — `DownloadDestinationType`, `DownloadDestination`, default constants (`kDefaultDownloadMusicFolder = 'Boycott Sub'`, `kDefaultDownloadRelativePath = 'Music/Boycott Sub'`), and `DownloadDestinationStore` backed by `PreferencesStorage` (Hive `settings` box).
- `test/features/downloads/download_ux_improvements_test.dart` — 9 focused unit, widget, and MethodChannel contract tests covering sanitizer, destination persistence/cancel, auto-save + `.lrc` + audio-only + duplicates/collisions + offline playback, revoked folder access, `PlayerPage`, `SettingsPage`, and `AndroidPublicMediaExporter`.

### Modified Files
- `lib/core/storage/public_media_exporter.dart` — Added `pickDownloadFolder()`, `hasPersistedFolderAccess(String treeUri)`, and `exportTrackToDestination(OfflineTrackRecord, {required DownloadDestination destination})` while preserving existing methods.
- `lib/core/storage/public_media_exporter_stub.dart` — Implemented the 3 new methods for Web/unsupported targets with zero `dart:io` imports.
- `lib/core/storage/public_media_exporter_io.dart` — Implemented `pickDownloadFolder`, `hasPersistedFolderAccess`, and `exportTrackToDestination` over the `boycott_sub/public_media_export` MethodChannel, mapped `DESTINATION_INACCESSIBLE` / `DESTINATION_INVALID`, and reused `DownloadFilenameSanitizer`.
- `android/app/src/main/kotlin/com/example/boycott_subscription/MainActivity.kt` — Added SAF folder picking/validation/configured-folder export (`REQUEST_CODE_SAF_PICK_FOLDER = 41314`, `"pickDownloadFolder"`, `"validateDownloadFolder"`, `"exportTrackToConfiguredFolder"`), persistable URI permissions, writability checks, and collision-safe paired audio + `.lrc` filenames for both SAF and MediaStore exports.
- `lib/features/downloads/cubit/downloads_state.dart` — Added `downloadDestination`, `isPickingDestination`, `lastExportMessage`, `lastExportWarning` (and clear flags) on `DownloadsState`.
- `lib/features/downloads/cubit/downloads_cubit.dart` — Added optional `preferencesStorage`, destination hydration on startup, `validateDownloadDestination()`, `selectDownloadFolder()`, `resetDownloadDestinationToDefault()`, `clearLastExportFeedback()`, and automatic destination export in `_executeTask`.
- `lib/app/di/injection.dart` — Passed `preferencesStorage` into `DownloadsCubit`.
- `lib/Ui/settings_page.dart` — Added **Download Song Path** tile with `Change Folder`, `Use Default` (when custom), and `Enter Path` notice dialog (extracted to `_ManualPathNoticeDialog` `StatefulWidget` to avoid `TextEditingController` disposal races during dialog exit animations), plus revoked-access warning and honest non-Android messaging.
- `lib/Ui/player_page.dart` — Extended the `BlocConsumer<DownloadsCubit, DownloadsState>` listener to surface `lastExportMessage` and `lastExportWarning` SnackBars and call `clearLastExportFeedback()`.
- `test/features/downloads/downloads_widgets_test.dart` — Updated `_FakePublicMediaExporter` to implement the 3 new `PublicMediaExporter` methods (all existing test assertions preserved unchanged).

### Preserved Unchanged
- `android/app/src/main/AndroidManifest.xml` (verified zero broad storage permissions)
- `.github/workflows/flutter-ci.yml`
- Backend origin (`https://boycottsub-api.onrender.com`), `/api/` endpoints, offline library playback, and standalone `.lrc` export on `DownloadsPage`.

---

## 2. Download Destination Implementation

- **Default destination:** `Music/Boycott Sub` (`DownloadDestination.defaultDestination`, `DownloadDestinationType.mediaStoreDefault`), exported through Android scoped storage (`MediaStore`).
- **Custom destination:** Android Storage Access Framework (`ACTION_OPEN_DOCUMENT_TREE`) returning a `content://` tree URI and readable display path (`DownloadDestinationType.customSaf`).
- **Persistence:** `DownloadDestinationStore` saves non-sensitive destination fields in the existing `PreferencesStorage` (Hive `settings` box) using:
  - `download_destination_type` (`default` | `saf`)
  - `download_destination_uri`
  - `download_destination_label`
- **Settings UX:** Shows the current formatted path (`Music/Boycott Sub (default)` or custom folder label), `Change Folder`, `Use Default` (when a custom folder is active), and an honest `Enter Path` dialog (`_ManualPathNoticeDialog`) explaining that typing a path on Android cannot grant write access without selecting the folder through the system picker. On Web/non-Android platforms, the tile reports clearly that folder selection is Android-only.

---

## 3. SAF Permission Persistence & Revocation Handling

- **Zero broad storage permissions:** `READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, and `MANAGE_EXTERNAL_STORAGE` remain absent from `android/app/src/main/AndroidManifest.xml`.
- **Persistable URI grants:** `MainActivity.kt` calls `contentResolver.takePersistableUriPermission(treeUri, persistFlags)` after `REQUEST_CODE_SAF_PICK_FOLDER` returns, and surfaces a warning if a document provider refuses persistable access.
- **Validation & recovery:**
  - `validateDownloadFolder` calls `isSafTreeWritable(treeUri)` to confirm persisted read/write access.
  - `SettingsPage` validates the configured destination once on Android, and `DownloadsCubit` marks `isAccessValid: false` with a clear status message if access is revoked or the folder is inaccessible.
  - Cancellation of the folder picker leaves the previously configured destination intact.
  - If auto-export to a revoked/inaccessible custom folder fails during download, the app **keeps the private offline copy saved and playable**, marks the destination invalid, and emits `lastExportWarning`.

---

## 4. Player Download Behavior & Automatic Lyrics Saving

- Clicking the Player download button queues the track through the existing `DownloadsCubit` download pipeline (quality dialog preserved so existing widget contracts remain intact).
- Inside `DownloadsCubit._executeTask`, once audio (and optional `.lrc` sidecar) finishes downloading into app-private offline storage, it **automatically exports to the configured `DownloadDestination`** without prompting the folder picker again when a valid destination is already configured.
- **Paired `.lrc` handling:** When synced `.lrc` lyrics exist, the matching `.lrc` file is exported automatically alongside the audio using the exact same sanitized base filename. When lyrics are unavailable, only the audio file is saved — no empty or fake `.lrc` files are created.
- **User feedback & safety:** `PlayerPage` displays auto-save success/warning SnackBars (`lastExportMessage` / `lastExportWarning`). Duplicate downloads do not re-download or re-export already saved tracks. Standalone `.lrc` export remains available as a secondary action on `DownloadsPage`.

---

## 5. Filename Sanitization & Collision Handling

`DownloadFilenameSanitizer` (`lib/core/storage/download_filename_sanitizer.dart`) cleans filenames **only for storage/export** without mutating displayed UI titles or backend metadata:
- Example: `Ala Bolelo (From "Jailer2 ")` → `Ala Bolelo (From Jailer2)`.
- Strips escaped quote sequences (`\"`, `\\"`, `\'`), HTML quote entities (`&quot;`, `&ldquo;`, `&rdquo;`, `&#34;`, `&#x22;`), and smart quotes.
- Replaces filesystem-invalid characters (`\/:*?<>|`) with `_` to keep titles readable (e.g., `Song: One/Demo` → `Song_ One_Demo`).
- Strips control chars, collapses whitespace, removes stray spaces inside `()`/`[]` and empty `()`/`[]`, strips trailing dots/spaces/underscores, appends `_track` to Windows/DOS reserved names (`CON`, `PRN`, `AUX`, `NUL`, `COM1`–`9`, `LPT1`–`9`), enforces a max length of 120 chars, and falls back safely for empty titles.
- **Collision handling:**
  - Pure-Dart `resolveUniqueBaseName` appends ` (2)`, ` (3)`, etc., keeping audio and `.lrc` paired.
  - Android `MainActivity.kt` mirrors this with `resolveSafPairedFilenames` (SAF), `resolveUniqueMediaStoreAudioName` / `findExistingMediaWithSize` (MediaStore), and `derivePairedLyricsFilename` so identical-name/same-size re-exports reuse the existing file (`alreadyExported: true`), while distinct songs sharing a sanitized title receive paired `Title (2).m4a` + `Title (2).lrc` instead of overwriting.

---

## 6. Verification Results

| Check | Command | Result |
| --- | --- | --- |
| Formatting | `dart format --output=none --set-exit-if-changed lib test` | Passed — 208 files checked, 0 changed |
| Static analysis | `flutter analyze --no-pub` | Passed — `No issues found!` |
| Focused Download UX tests | `flutter test --no-pub --concurrency=1 --timeout=25s test/features/downloads/download_ux_improvements_test.dart` | Passed — **9/9** |
| Full Flutter test suite | `flutter test --no-pub --concurrency=1 --timeout=30s -r compact` | Passed — **292/292** (`EXIT=0`, 2m27s) |
| Static permission & Kotlin null-safety check | `grep` on `AndroidManifest.xml` & `MainActivity.kt` | Passed — `NO_BROAD_STORAGE_PERMS`, `NO_UNSAFE_IFEMPTY` |
| Flutter Web release build | `DART_VM_OPTIONS='--old_gen_heap_size=1536' flutter build web --release --no-pub --no-wasm-dry-run --no-source-maps -O1 --dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com --dart-define=WEB_SAME_ORIGIN_PROXY=true` | Passed — `WEB_EXIT=0` (65.5s); built `build/web/index.html` (3.1K) and `build/web/main.dart.js` (4.2M) |
| Android debug APK build | Not runnable in this container | **BLOCKED locally** — no JDK (`java`/`javac`), Gradle, `kotlinc`, or Android SDK installed (`NO_ANDROID_TOOLCHAIN`) |

---

## 7. Remaining Limitations & Next Steps

1. **Android Kotlin/APK verification required in CI:** `MainActivity.kt` was checked statically (`NO_UNSAFE_IFEMPTY`, zero broad storage permissions) and its MethodChannel contract is tested in Dart, but Kotlin compilation and APK packaging must be verified in GitHub Actions CI with:
   ```bash
   flutter build apk --debug \
     --dart-define=APP_ENV=production \
     --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com
   ```
2. **Physical-device validation pending:** After CI builds the APK, retest on a physical Android device:
   - Default `Music/Boycott Sub` auto-save from Player (audio + matching `.lrc`, clean filenames like `Ala Bolelo (From Jailer2).m4a`).
   - Selecting a custom folder via **Settings → Download Song Path → Change Folder**, restarting the app, and verifying persistence and auto-save without reopening the picker.
   - Revoking folder permission externally and verifying graceful warning while the private offline copy remains playable.
   - Downloading two distinct tracks with colliding sanitized titles and confirming paired `(2)` suffixes without overwriting.
   - Confirming audio-only tracks do not create empty/fake `.lrc` files and that standalone `.lrc` export still works from `DownloadsPage`.
3. **Not committed or pushed:** No `.git` directory or GitHub credentials exist in this workspace, so changes remain uncommitted for your review.
