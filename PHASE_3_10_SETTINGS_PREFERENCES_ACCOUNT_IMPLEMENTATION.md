# Boycott Sub — Phase 3.10: Settings, Preferences & Account Management Implementation Report

**Repository:** `Ajinkumar-project/boycott-subscription-modern`  
**Branch:** `main`  
**Commit:** `d040e164f919ed4d8930500b84c7164a7d52bb2a`  
**GitHub Actions CI Run:** `49849097818`  
**Flutter SDK:** `3.50.2`  
**Dart SDK:** `3.14.2`  
**Target Platforms:** Android, iOS, Web, Windows, macOS, Linux

---

## 1. Objective & Scope

Phase 3.10 delivered centralized Settings, Preferences Synchronization, Account Management, and Support Reporting on top of the existing Phase 3.1–3.9 modular architecture:

1. Typed backend models and repository operations for user preferences (`GET /api/auth/preferences/`, `PATCH /api/auth/preferences/`, `POST /api/auth/preferences/reset/`), account deletion (`DELETE /api/auth/me/`), and support reporting (`POST /api/auth/support/report/`).
2. `SettingsCubit` and `SettingsState` providing optimistic preference updates with automatic server-error rollback, local Hive persistence (`PreferencesStorage`), theme/accent synchronization with legacy UI cubits (`Apptheam`, `ActiveColor`), and authentication lifecycle isolation.
3. `AuthCubit.deleteAccount` requiring password confirmation, cancelling active mutations cleanly, and clearing local session tokens on success.
4. `SettingsPage`, `AccountPage`, and `SupportReportPage` integrated into the application navigation drawer with platform capability gating via `PlatformCapabilities`.

---

## 2. Backend Integration & Models

- **`lib/features/account/models/user_preferences.dart`:**
  - `PlaybackQuality` (`auto`, `96`, `160`, `320`), `ThemePreference` (`dark`, `light`, `system`), `SupportReportCategory` (`bug`, `playback`, `account`, `feedback`).
  - `UserPreferences`, `SettingsData`, `RecommendationNotes`, and `UpdatePreferencesRequest` preserving extra unknown keys losslessly.
  - `DeleteAccountResponse` (`deleted`) and `SupportReportRequest` / `SupportReportResponse` (`submitted`, `reference_id`).
- **`lib/features/account/repositories/account_repository.dart` (`BackendAccountRepository`):**
  - Integrates `GET/PATCH /api/auth/preferences/`, `POST /api/auth/preferences/reset/`, `DELETE /api/auth/me/`, and `POST /api/auth/support/report/` using the shared `ApiClient`.
- **`lib/features/auth/cubit/auth_cubit.dart` & `lib/features/auth/models/auth_operation.dart`:**
  - Added `AuthOperationType.deleteAccount` and `AuthCubit.deleteAccount(password:)` wired through `AccountRepository.deleteAccount` in `configureDependencies`.

---

## 3. State Management, Appearance Sync & Capability Gating

- **`lib/features/settings/cubit/settings_cubit.dart` & `settings_state.dart`:**
  - Hydrates cached appearance and quality settings from `PreferencesStorage` (`darkMode`, `color1`, `playback_quality`, `download_quality`, `backend_theme`) at startup.
  - Automatically loads backend preferences on `AuthAuthenticated` and resets to local defaults on `AuthUnauthenticated`.
  - Applies optimistic updates via `_mergePreferences(...)` and rolls back both in-memory state and `PreferencesStorage` if `PATCH /api/auth/preferences/` fails.
  - Validates support report subject length (1–120), message length (10–2000), and optional `contact_email` via `AuthInputValidator.isValidEmail` before calling `POST /api/auth/support/report/`.
- **`lib/features/settings/models/accent_color_mapper.dart`:**
  - Bidirectional mapping (`AccentColorMapper`) between backend accent preset names (`pink`, `crimson`, `red`, `indigo`, `purple`, `cyan`, `green`, `teal`, `orange`, `amber`, `blue`) and ARGB integers consumed by `ActiveColor`.
- **`lib/app/di/injection.dart` & `lib/app/app.dart`:**
  - Registered `SettingsCubit` in `ServiceLocator` (`sl`) and provided `SettingsCubit` through `BoycottAppScope`.
  - `MyApp` synchronizes `Apptheam` and `ActiveColor` whenever `SettingsState` finishes loading or saving.
- **Platform Capability Gating (`PlatformCapabilities`):**
  - Native DSP controls in `SettingsPage` (Crossfade, Skip Silence, Equalizer Preset) display capability badges (`Unavailable on Web` / `Native DSP unavailable on Web` / `Mobile only` / `Android hardware EQ only`) and disable unsupported controls where appropriate.

---

## 4. UI Implementation

- **`lib/Ui/settings_page.dart` (`SettingsPage`):**
  - Account summary header card linking to `AccountPage`.
  - Appearance & Theme (`Theme Mode`, `Accent Color`, `Layout Density`).
  - Audio & Playback (`Streaming Quality`, `Download Quality`, `Smart Queue`, `Autoplay Similar Tracks`, `Discovery Balance`, plus capability-gated DSP options).
  - Privacy & History (`Private Listening Mode`, `Record Listening History`, `Personalize Recommendations`, `Clear Listening History` confirmation dialog invoking `HistoryCubit.clearHistory()`).
  - Display Options (`Synchronized Lyrics`, `Audio Visualizers`), Help & Support (`SupportReportPage`), and `Reset Preferences to Defaults`.
- **`lib/Ui/account_page.dart` (`AccountPage`):**
  - Displays profile header, Edit Profile dialog (`AuthCubit.updateProfile`), Change Password dialog (`AuthCubit.changePassword`), Log Out confirmation (`AuthCubit.logout`), and Danger Zone account deletion flow (`AuthCubit.deleteAccount`).
- **`lib/Ui/support_report_page.dart` (`SupportReportPage`):**
  - Category dropdown, subject, message, optional contact email, validation feedback, and submission confirmation banner showing server `referenceId`.
- **`lib/Ui/home.dart`:**
  - Added Navigation Drawer links to `SettingsPage` and `AccountPage`.

---

## 5. Verification Status (Commit `d040e164f919ed4d8930500b84c7164a7d52bb2a`)

Verification was captured from the Phase 3.10 GitHub Actions CI run **`49849097818`**:

| CI Job | Status | Details |
| :--- | :--- | :--- |
| Quality Checks | **Passed** | Formatting, `flutter analyze`, and full test suite passed (including `settings_cubit_test.dart` [14 tests] and `settings_widgets_test.dart` [3 tests]). |
| Build Web | **Passed** | Web release compilation succeeded. |
| Build Linux | **Passed** | Linux desktop build succeeded. |
| Build Android Debug APK | **Passed** | Android debug APK build succeeded. |
| Build Windows | **Passed** | Windows desktop build succeeded. |
| Build macOS | **Passed** | macOS desktop build succeeded. |
| Build iOS No-Codesign | **Cancelled** | Cancelled before build execution; iOS compilation still requires CI verification. |

**CI Summary:** **6 of 7** GitHub Actions jobs passed on run `49849097818`, and `Build iOS No-Codesign` was cancelled prior to build execution. Do not treat this run as a 7/7 CI pass.

---

## 6. Known Deferred Items (Addressed in Phase 3.11)

- Dedicated signed-out Login and Registration UI screens (`LoginPage` / `RegisterPage`) and drawer/Home signed-out CTAs.
- Runtime dispatch of preference changes from `SettingsCubit` into playback, telemetry, history privacy filtering, explicit search filtering, Home language syncing, and Player lyrics/visualizer display gating.
- Addition of `Default Volume`, `Preload Next Track`, `Discovery & Content` (`Preferred Languages`, `Explicit Content`), and non-blocking `Backend Connection Status` (`HealthRepository`) UI controls in `SettingsPage`.
- Formal closure of legacy direct JioSaavn/Paxsenix/DES fallback code and unused pubspec dependencies.
