# Boycott Sub — Android CI Fix Report

**Repository:** `Ajinkumar-project/boycott-subscription-modern`  
**Branch:** `main`  
**Commit:** `4b183c43dd80b74b5953abe78e65f0a912cc598b`  
**Failing Workflow:** GitHub Actions Run #16 (`Build Android Debug APK`)  
**Pinned Toolchain:** Flutter `3.50.2` / Dart `3.14.2`  
**Android Toolchain Config:** AGP `9.3.1`, Gradle `9.5.0`, Kotlin Gradle Plugin `2.4.20` (`android.newDsl=false`, `android.builtInKotlin=false` retained in `android/gradle.properties`)  
**Scope:** `android/app/build.gradle.kts` only (plus this report). No commits or pushes performed.

---

## 1. Root Cause

The Gradle Kotlin DSL script compilation failed in `android/app/build.gradle.kts`:

1. **Legacy `android {}` DSL block under AGP 9.3.1:** `android {}` resolved through the deprecated `Project.android(Action<BaseAppModuleExtension>)` accessor.
2. **Unresolved `java.util.Properties` reference:** Inline `java.util.Properties().apply { keystorePropertiesFile.inputStream().use { load(it) } }` inside `signingConfigs.create("release")` failed resolution under Kotlin DSL / AGP 9, cascading into unresolved `load`, `getProperty`, and type-inference errors in the release-signing block.
3. **Unvalidated partial signing configuration:** Previously, `signingConfigs.create("release")` ran whenever `android/key.properties` existed without checking whether all four required keys (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`) were present and non-blank or whether `storeFile` existed on disk.

---

## 2. Exact Code Changes (`android/app/build.gradle.kts`)

Only `android/app/build.gradle.kts` was modified:

- Added explicit top-level imports:
  ```kotlin
  import com.android.build.api.dsl.ApplicationExtension
  import java.util.Properties
  import org.gradle.api.GradleException
  ```
- Moved `android/key.properties` loading and validation to script top level (outside the Android extension receiver):
  ```kotlin
  val keystorePropertiesFile = rootProject.file("key.properties")
  val hasKeystorePropertiesFile = keystorePropertiesFile.exists()
  val keystoreProperties = Properties()
  if (hasKeystorePropertiesFile) {
      keystorePropertiesFile.inputStream().use { inputStream ->
          keystoreProperties.load(inputStream)
      }
  }

  val requiredSigningKeys = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
  val hasCompleteReleaseSigning =
      if (hasKeystorePropertiesFile) {
          val missingKeys =
              requiredSigningKeys.filter { key ->
                  keystoreProperties.getProperty(key).isNullOrBlank()
              }
          if (missingKeys.isNotEmpty()) {
              throw GradleException(
                  "Incomplete android/key.properties configuration; missing or blank keys: ${missingKeys.joinToString(", ")}",
              )
          }
          val configuredStoreFile = file(keystoreProperties.getProperty("storeFile").trim())
          if (!configuredStoreFile.exists()) {
              throw GradleException(
                  "Release keystore referenced by storeFile in android/key.properties does not exist.",
              )
          }
          true
      } else {
          false
      }
  ```
- Replaced the legacy `android { ... }` block with:
  ```kotlin
  extensions.configure<ApplicationExtension> { ... }
  ```
  - Preserved `namespace`, `applicationId`, `compileOptions` (`JavaVersion.VERSION_17`), `flutter.compileSdkVersion`, `flutter.ndkVersion`, `flutter.minSdkVersion`, `flutter.targetSdkVersion`, `flutter.versionCode`, and `flutter.versionName`.
  - Updated `buildTypes` to use explicit Kotlin DSL `getByName("release") { ... }`.
  - Created `signingConfigs.create("release")` only when `hasCompleteReleaseSigning` is `true`, assigning `signingConfigs.getByName("release")` or falling back to `signingConfigs.getByName("debug")` otherwise.
- Preserved `plugins { ... }`, `kotlin { compilerOptions { jvmTarget = JvmTarget.JVM_17 } }`, and `flutter { source = "../.." }` unchanged.

### Unchanged Areas (Strict Scope)
- No changes to `applicationId` or package names.
- No changes to `AndroidManifest.xml` files or permissions.
- No changes to `android/build.gradle.kts`, `android/settings.gradle.kts`, `android/gradle.properties`, or `gradle-wrapper.properties`.
- No AGP, Gradle, Kotlin, or Flutter downgrades.
- No changes to playback, audio services, downloads, offline storage, backend code, or UI.
- No Phase 4 or non-Android work.

---

## 3. Signing-Security Behavior

- **`android/.gitignore` verified:** Excludes `key.properties`, `**/*.keystore`, and `**/*.jks` (lines 12–14).
- **No secrets present:** Confirmed `android/key.properties` does not exist in the workspace.
- **CI / Debug APK builds (no secrets):** When `android/key.properties` is absent, `hasCompleteReleaseSigning` evaluates to `false`, no empty `release` signing config is created, and `buildTypes.getByName("release").signingConfig` safely falls back to `signingConfigs.getByName("debug")`. Debug APK builds require zero signing secrets.
- **Complete release credentials:** When `android/key.properties` exists with non-blank `storeFile`, `storePassword`, `keyAlias`, and `keyPassword` pointing to an existing keystore file, `signingConfigs.create("release")` is created and applied to `release`.
- **Incomplete release credentials (fail-fast):** If `android/key.properties` exists but any required key is missing/blank or `storeFile` does not exist, Gradle fails fast with a `GradleException`.
- **No credential leakage:** Error messages report only missing **key names** or missing-file status—never passwords, aliases, keystore contents, or resolved secret paths.

---

## 4. Verification Commands & Actual Results

Environment: Flutter `3.50.2` / Dart `3.14.2` at `/tmp/flutter` (Linux container, 4.0 GiB RAM, no swap, no Android SDK / Java 17 installed).

| # | Command | Exit Code | Actual Result |
| :---: | :--- | :---: | :--- |
| 1 | `flutter pub get --enforce-lockfile --no-example` | `0` | `Got dependencies!` (`pubspec.lock` preserved; 50 packages have newer incompatible versions) |
| 2 | `dart format --output=none --set-exit-if-changed lib test` | `0` | `Formatted 196 files (0 changed) in 2.34 seconds.` |
| 3 | `flutter analyze --no-pub` | `0` | `No issues found! (ran in 12.2s)` |
| 4 | `flutter test --no-pub --concurrency=1` | `0` | `01:39 +239: All tests passed!` |
| 5 | `flutter build apk --debug --no-pub` | `1` | **Blocked locally:** `[!] No Android SDK found. Try setting the ANDROID_HOME environment variable.` |

Note: `android/key.properties` absence and `android/.gitignore` exclusions were also checked via `ls` and `grep`.

---

## 5. Remaining Limitations & Next Step

1. **Android Gradle compilation / APK build not executed in this container:** Neither the Android SDK (`ANDROID_HOME`) nor Java 17 is installed here, and `android/gradle.properties` sets `org.gradle.jvmargs=-Xmx8G` (exceeding this container's 4.0 GiB RAM limit with no swap).
2. **Git unavailable locally:** `.git` is not present in `/app/applet`, so no branch diff, commit, or push was executed.
3. **Action required:** Apply/push `android/app/build.gradle.kts` (and `ANDROID_CI_FIX_REPORT.md` if desired) from your Git-tracked checkout once approved to verify `Build Android Debug APK` in GitHub Actions with AGP `9.3.1` / Gradle `9.5.0` / Java `17` / Android SDK 35 & 36.

---

## 6. Follow-Up: Workflow Run #18 — Maven Central HTTP 429 Dependency-Resolution Failure

**Failing Workflow:** GitHub Actions Run #18 (`https://github.com/Ajinkumar-project/boycott-subscription-modern/actions/runs/50511499246`)  
**Status:** Local workflow patch prepared and syntax/logic validated; **not yet confirmed fixed until a real GitHub Actions Android build succeeds and generates the debug APK.**  
**Scope:** `.github/workflows/flutter-ci.yml` (`build_android` job only) and this report. No application code, permissions, playback behavior, UI, `pubspec.*`, or toolchain/plugin versions were modified. No commits or pushes performed.

### 6.1 Confirmed Root Cause

1. Maven Central returned **HTTP 429 Too Many Requests** during Gradle plugin/dependency resolution.
2. `org.jetbrains.kotlin:kotlin-gradle-plugins-bom:2.2.20` could not be downloaded, causing `org.jetbrains.kotlin:kotlin-stdlib:2.3.20` resolution to fail while resolving `dev.flutter.flutter-plugin-loader:1.0.0`, **before Android compilation started**.
3. **Repository configuration audit (unchanged):**
   - `android/settings.gradle.kts` declares standard `google()`, `mavenCentral()`, and `gradlePluginPortal()` with `dev.flutter.flutter-plugin-loader:1.0.0`, `com.android.application:9.3.1`, and `org.jetbrains.kotlin.android:2.4.20` — no configuration defect found.
   - `android/build.gradle.kts` declares `google()` and `mavenCentral()` under `allprojects` — unchanged.
   - `android/gradle/wrapper/gradle-wrapper.properties` remains pinned to Gradle `9.5.0` — unchanged.
   - `.github/workflows/flutter-ci.yml` had no Gradle dependency cache (`~/.gradle`), forcing every runner to re-download Gradle artifacts and plugins from Maven Central on each run, and no retry handling for transient HTTP 429 rate-limit failures.

### 6.2 Exact Workflow Changes (`.github/workflows/flutter-ci.yml`)

Modified only the `build_android` job; all other 6 jobs (`quality_checks`, `build_web`, `build_windows`, `build_linux`, `build_macos`, `build_ios`) and all pinned versions (Flutter `3.50.2`, Java `17`, Android SDK `35`/`36`, build-tools `35.0.0`/`36.0.0`) remain untouched:

1. Added `gradle/actions/setup-gradle@v4` immediately after `Set up Java 17` and before Flutter SDK setup, `flutter pub get`, Android SDK installation, and `Build Android debug APK`:
   ```yaml
      - name: Set up Gradle cache
        uses: gradle/actions/setup-gradle@v4
        with:
          cache-read-only: ${{ github.ref != 'refs/heads/main' }}
          cache-cleanup: on-success
   ```
2. Replaced the single-shot `run: flutter build apk --debug` step with a `shell: bash` controlled retry loop (`MAX_ATTEMPTS=4`, `RETRY_DELAYS=(30 60 120)`):
   - Streams live build output via `tee "$LOG_FILE"` and preserves `flutter`'s real exit code via `PIPESTATUS[0]`.
   - Cleans up the temporary log via `trap 'rm -f "$LOG_FILE"' EXIT`.
   - Checks `NON_TRANSIENT_PATTERN` (`Script compilation error`, `Unresolved reference:`, `Compilation failed`, `error: cannot find symbol`, `lib/*.dart:<line>:<col>: Error:`) and exits immediately with the original exit code without retrying on real compilation/configuration errors.
   - Retries only when the exit code is non-zero, attempt `< 4`, no non-transient error matched, and `TRANSIENT_PATTERN` matched (`status code 429`, `HTTP 429`, `Too Many Requests`, `status code 502/503/504`, `Bad Gateway`, `Service Unavailable`, `Gateway Timeout`, `Could not GET/HEAD 'https://(repo.maven.apache.org|dl.google.com|plugins.gradle.org)...'`, `Read timed out`, `Connect timed out`, `Connection reset`, `SocketTimeoutException`, `UnknownHostException`).

### 6.3 Cache & Retry Strategy

- **Cache:** `gradle/actions/setup-gradle@v4` restores `~/.gradle` (cached dependencies, plugin JARs, and Gradle wrapper distribution) before the build runs. Writing/updating the cache is restricted to `refs/heads/main` (`cache-read-only: ${{ github.ref != 'refs/heads/main' }}`), while feature branches and pull requests safely read from the shared cache. `cache-cleanup: on-success` prevents failed or partial runs from purging still-needed artifacts.
- **Retry:** Up to 4 total attempts (initial attempt + 3 retries) with increasing delays of `30s`, `60s`, and `120s` (at most 3.5 minutes of backoff), giving Maven Central rate-limit windows time to reset without masking genuine compilation, Kotlin DSL, Dart, or configuration errors.

### 6.4 Verification Results & Limitations

**Tested locally:**
- Basic YAML hygiene check (Python 3): `269` lines, `0` tab characters, all 7 jobs preserved (`quality_checks`, `build_android`, `build_web`, `build_windows`, `build_linux`, `build_macos`, `build_ios`), pinned versions intact, and exact `build_android` step ordering confirmed (`Java -> Gradle cache -> Flutter -> pub get -> Android SDK -> Build APK`).
- `bash -n` on the exact extracted `Build Android debug APK` script block: **exit `0` (`OK`)**.
- Mocked retry-script harness (stubbed `flutter` and `sleep`, 7 cases): **all passed**:
  - `success_first_try`: exit `0`, `1` call, `[]` sleeps.
  - `http_429_then_success` (Kotlin BOM 429 message): exit `0`, `2` calls, `['30']` sleep.
  - `maven_central_get_without_429_text`: exit `0`, `2` calls, `['30']` sleep.
  - `persistent_http_429`: exit `1`, `4` calls, `['30', '60', '120']` sleeps.
  - `kotlin_dsl_error_no_retry`: exit `2`, `1` call, `[]` sleeps.
  - `mixed_429_and_compile_error_no_retry`: exit `3`, `1` call, `[]` sleeps.
  - `unknown_non_transient_failure_no_retry`: exit `7`, `1` call, `[]` sleeps.

**Could NOT be tested locally:**
- Full YAML schema / GitHub Actions linter validation (`PyYAML`, `yamllint`, and `actionlint` are not installed in this container).
- Real `gradle/actions/setup-gradle@v4` cache restore/save behavior on GitHub Actions.
- Real `flutter build apk --debug` Gradle resolution and APK compilation (no Android SDK / Java 17 installed locally, and no `.git` metadata in `/app/applet`).
- End-to-end verification against GitHub Actions Run #19+ — **this fix is not confirmed until a real GitHub Actions Android build succeeds and generates the debug APK.**

