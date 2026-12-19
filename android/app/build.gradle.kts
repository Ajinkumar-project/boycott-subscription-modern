import com.android.build.api.dsl.ApplicationExtension
import java.util.Properties
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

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

extensions.configure<ApplicationExtension> {
    namespace = "com.example.boycott_subscription"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.boycott_subscription"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasCompleteReleaseSigning) {
            create("release") {
                storeFile = file(keystoreProperties.getProperty("storeFile").trim())
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        getByName("release") {
            // Uses validated release keystore from android/key.properties when present;
            // falls back to debug keys for local/CI verification builds without secrets.
            signingConfig =
                if (hasCompleteReleaseSigning) {
                    signingConfigs.getByName("release")
                } else {
                    signingConfigs.getByName("debug")
                }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
