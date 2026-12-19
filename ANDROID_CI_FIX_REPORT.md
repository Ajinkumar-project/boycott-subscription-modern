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
