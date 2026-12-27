# Boycott Sub — Stage 4C Implementation Report

**Stage:** Stage 4C — Targeted Accessibility & Responsive Polish  
**Status:** Complete (ready for review; **not committed or pushed**; Stage 4D not started)  
**SDK Verified:** Flutter `3.50.2` (revision `7ba05ddf9b`) / Dart `3.14.2`  
**Production Backend:** `https://boycottsub-api.onrender.com`  
**Git Metadata Note:** The current workspace root (`/app/applet`) does not contain a `.git` directory (`git status` reports `not a git repository`). No commits or pushes were attempted.

---

## 1. Environment & SDK Recovery

- Restored Flutter `3.50.2` using a shallow `git clone --depth 1 --branch 3.50.2 https://github.com/flutter/flutter.git /opt/flutter`, followed by `flutter precache --web` and `flutter pub get`.
- This completely avoided the earlier 1.5 GB `.tar.xz` extraction hang that had stalled the container filesystem.
- Updated `.aistudio/build.mjs` to locate the Flutter binary from `/opt/flutter/bin/flutter`, `/tmp/flutter/bin/flutter`, or `PATH` (previously hardcoded to `/tmp/flutter/bin/flutter`).

---

## 2. Narrow-Viewport Overflow Fixes Completed & Preserved

### Preserved from Earlier Stage 4C Work
1. **`lib/Ui/smart_queue_sheet.dart`**
   - Split the Smart Queue header into a full-width `Wrap` holding the compact `Smart Queue` label + `Switch` `Row` and the `Fill Queue` button so they wrap cleanly at `320×640` (`1.3×` text scale) with zero overflow.
   - Retains `tooltip: 'Close'` on both sheet close buttons, `Semantics(label: 'Smart Queue')` on the switch, `Semantics(label: 'Discovery balance')` + percentage `semanticFormatterCallback` on the slider, and contextual move/remove queue tooltips.
2. **`lib/Ui/home.dart`**
   - Raised the `Favorite` shelf height from `260` to `290` to match the other shelves and prevent the 46 px bottom overflow at `1.3×` text scale.
   - Added `maxLines: 1`/`2` and `TextOverflow.ellipsis` on `"Favorite"` and `"Song Count- X"`, plus `textAlign: TextAlign.center`.
   - Retains `padding: const EdgeInsets.only(bottom: 96)` for `Miniplayer` clearance, constrained signed-out CTA card (`maxWidth: 720`), ellipsized AppBar title, and card/menu accessibility labels.

### Fixed in This Continuation
3. **`lib/Ui/settings_page.dart`**
   - **Root Cause:** At `320px` width with `1.3×` text scaling, unconstrained `DropdownButton` trailing widgets inside `ListTile` (most notably `Layout Density` / `Comfortable` and `Theme Mode` / `System`) exceeded the available `ListTile` width (`Trailing widget consumes the entire tile width (including ListTile.contentPadding).`). In addition, `Accent Color`, `Discovery Balance`, and `Default Volume` header `Row`s overflowed horizontally at `320px` / `1.3×`.
   - **Fix:**
     - Added `_buildResponsiveDropdownTile<T>` (preserving `_safeDropdownValue`, colors, underline suppression, and persistence callbacks) and migrated all five dropdown rows: `Theme Mode`, `Layout Density`, `Streaming Quality`, `Download Quality`, and `Equalizer Preset`.
     - Below `360px` available width (or below `420px` when `textScale >= 1.2`), dropdown rows stack cleanly into a padded `Column` (title, optional capability badge `Wrap`, subtitle, and full-width `isExpanded: true`, `isDense: true` `DropdownButton`).
     - At standard widths (`>= 360px` at normal scale, tablet, and desktop), the original `ListTile` layout is preserved with a trailing `ConstrainedBox(maxWidth: (constraints.maxWidth * 0.42).clamp(110.0, 240.0))` and `isExpanded: true` plus `TextOverflow.ellipsis` on every `DropdownMenuItem` label.
     - Wrapped the left title `Text` in `Expanded` (with `maxLines: 1`, `overflow: TextOverflow.ellipsis`, and `SizedBox(width: 8)`) inside the `Accent Color`, `Discovery Balance`, and `Default Volume` header `Row`s.
   - All Stage 4B accessibility features (`Back` tooltip, `Discovery balance`, `Default volume`, and `Crossfade duration` sliders) and the desktop `760px` content constraint were preserved intact.

---

## 3. Additional Stage 4C Screen Coverage (Retained)

All previously completed Stage 4C edits under `lib/` remain in place and passed formatting, static analysis, and tests:
- `lib/Ui/catalog_detail_pages.dart`
- `lib/Ui/song_list.dart`
- `lib/Ui/recommendations_page.dart`
- `lib/Ui/analytics_page.dart`
- `lib/Ui/support_report_page.dart`
- `lib/Ui/account_page.dart`
- `lib/Ui/download_quality_dialog.dart`
- `lib/Ui/playlist_picker_dialog.dart`
- `lib/Ui/library_page.dart`
- `lib/Ui/playlists_page.dart`
- `lib/Ui/user_playlist_detail_page.dart`
- `lib/Ui/history_page.dart`
- `lib/Ui/login_page.dart`
- `lib/Ui/register_page.dart`
- `lib/Ui/auth_form_helpers.dart`
- `lib/Ui/lyric_page.dart`
- `lib/Lyrics/full_lyrics.dart`

---

## 4. Stage 4C Widget Test Fixes (`test/app/stage_4c_responsive_and_accessibility_test.dart`)

The 12 Stage 4C widget tests were updated and stabilized:
1. Replaced unawaited `Hive.box.put()` calls inside `ActiveColor`/`Apptheam` test providers with zero-I/O `_TestActiveColor` and `_TestApptheam` fakes so Hive's write lock cannot deadlock `tearDownAll` under `FakeAsync`.
2. Switched `tearDownAll` to close opened Hive boxes explicitly and delete the temp directory asynchronously.
3. Disposed `SemanticsHandle` instances inside `try { ... } finally { semanticsHandle.dispose(); }` before Flutter's end-of-test verification runs (fixing `A SemanticsHandle was active at the end of the test`).
4. Added `await tester.pump(const Duration(milliseconds: 10))` inside the `Home` test loop so `Future(loadFavoriteSongs)` resolves before test teardown.
5. Updated the `Home` Favorite card finder to `find.bySemanticsLabel(RegExp('Open Favorite Songs'))` to match the intentionally merged semantics node.

---

## 5. Verification Results (Actual Run Output)

### Static Checks
| Check | Command | Result |
| --- | --- | --- |
| Formatting | `dart format --output=none --set-exit-if-changed lib test` | **PASS** (`Formatted 214 files (0 changed) in 3.54 seconds.`, exit `0`) |
| Static Analysis | `flutter analyze --no-pub` | **PASS** (`No issues found! (ran in 8.1s)`, exit `0`) |

### Automated Tests (`325 / 325` Passed — 0 Failures)
| Target | Passed | Exit |
| --- | --- | --- |
| `test/app` (includes `stage_4c`, `stage_4b`, `web_completion_and_responsive_test`, DI) | 44 | `0` |
| `test/core` | 49 | `0` |
| `test/downloads` | 2 | `0` |
| `test/widget_test.dart` | 4 | `0` |
| `test/features/account` | 3 | `0` |
| `test/features/analytics` | 4 | `0` |
| `test/features/auth` | 26 | `0` |
| `test/features/catalog` | 6 | `0` |
| `test/features/discovery_catalog_widgets_test.dart` | 2 | `0` |
| `test/features/downloads` | 32 | `0` |
| `test/features/history` | 4 | `0` |
| `test/features/home` | 8 | `0` |
| `test/features/library` | 6 | `0` |
| `test/features/library_playlists_history_widgets_test.dart` | 4 | `0` |
| `test/features/lyrics` | 6 | `0` |
| `test/features/models` | 9 | `0` |
| `test/features/playback` | 61 | `0` |
| `test/features/playlists` | 6 | `0` |
| `test/features/recommendations` | 8 | `0` |
| `test/features/recommendations_smart_queue_analytics_widgets_test.dart` | 4 | `0` |
| `test/features/repositories` | 7 | `0` |
| `test/features/search` | 5 | `0` |
| `test/features/settings` | 22 | `0` |
| `test/features/support` | 3 | `0` |
| **Total** | **325** | **0** |

*Note:* During the full run, `test/features/discovery_catalog_widgets_test.dart` and `test/features/library_playlists_history_widgets_test.dart` logged expected HTTP 400 responses from `TestWidgetsFlutterBinding`'s mock HTTP client; all assertions passed.

### Production Web Build & Preview Server
- Build command: `npm run build` (`flutter build web --release --no-wasm-dry-run --no-source-maps -O1 --dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com --dart-define=WEB_SAME_ORIGIN_PROXY=true` with `DART_VM_OPTIONS=--old_gen_heap_size=1536`)
- Build result: **PASS** (`✓ Built build/web` in `77.8s`, exit `0`; `build/web/index.html` `3.1K`, `build/web/main.dart.js` `4.2M`)
- Local preview server (`http://127.0.0.1:3000`):
  - `/` → `HTTP 200`
  - `/main.dart.js` → `HTTP 200`
  - `/flutter_bootstrap.js` → `HTTP 200`
  - `/manifest.json` → `HTTP 200`

---

## 6. Outstanding Failures & Constraints

- **Test / Build / Analysis failures:** None.
- **Git status:** This workspace environment has no `.git` repository, so no Git diff/commit/push was executed. Sync these files into the Git clone when ready for review and approval.
- **Stage 4D:** Not started.
