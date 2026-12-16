import java.io.FileInputStream
import java.util.Properties
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

fun resolveSigningValue(propKey: String, envKey: String): String? {
    val fromProp = keystoreProperties.getProperty(propKey)?.trim()
    if (!fromProp.isNullOrEmpty()) return fromProp
    val fromEnv = System.getenv(envKey)?.trim()
    if (!fromEnv.isNullOrEmpty()) return fromEnv
    return null
}

val releaseStoreFile = resolveSigningValue("storeFile", "JIUMI_KEYSTORE_PATH")
val releaseStorePassword = resolveSigningValue("storePassword", "JIUMI_KEYSTORE_PASSWORD")
val releaseKeyAlias = resolveSigningValue("keyAlias", "JIUMI_KEY_ALIAS")
val releaseKeyPassword = resolveSigningValue("keyPassword", "JIUMI_KEY_PASSWORD")

val hasReleaseSigningConfig = listOf(
    releaseStoreFile,
    releaseStorePassword,
    releaseKeyAlias,
    releaseKeyPassword,
).all { !it.isNullOrEmpty() }

val allowDebugSigning = (project.findProperty("allowDebugSigning") as? String)?.toBoolean() == true

android {
    namespace = "com.jiumi.inventory"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Locked per ADR 0003. Never change once installed on store devices.
        applicationId = "com.jiumi.inventory"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Derived from pubspec.yaml `version: <semver>+<build>`.
        // Strictly increment `+<build>` on every release (ADR 0003).
        // With `--split-per-abi`, Flutter adds `1000 * ABI_VERSION` automatically.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigningConfig) {
            create("release") {
                val resolvedFile = rootProject.file(releaseStoreFile!!)
                if (!resolvedFile.exists()) {
                    throw GradleException(
                        "Android release keystore file not found: ${resolvedFile.absolutePath}",
                    )
                }
                storeFile = resolvedFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            if (hasReleaseSigningConfig) {
                signingConfig = signingConfigs.getByName("release")
            } else if (allowDebugSigning) {
                logger.warn(
                    "WARNING: Building release APK with debug signing (-PallowDebugSigning=true). " +
                        "Do NOT distribute this APK to store devices.",
                )
                signingConfig = signingConfigs.getByName("debug")
            } else {
                val isReleaseTask = gradle.startParameter.taskNames.any {
                    it.contains("Release", ignoreCase = true)
                }
                if (isReleaseTask) {
                    throw GradleException(
                        "Missing Android release signing credentials. " +
                            "Create android/key.properties (see android/key.properties.example) " +
                            "or set JIUMI_KEYSTORE_PATH, JIUMI_KEYSTORE_PASSWORD, " +
                            "JIUMI_KEY_ALIAS, and JIUMI_KEY_PASSWORD. " +
                            "For local unsigned dry-runs only, pass -PallowDebugSigning=true.",
                    )
                }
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
