import java.io.FileInputStream
import java.util.Properties
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

data class ReleaseSigningConfig(
    val storeFile: String,
    val storePassword: String,
    val keyAlias: String,
    val keyPassword: String,
)

fun loadReleaseSigningConfig(): ReleaseSigningConfig? {
    val props = Properties()
    val propsFile = rootProject.file("key.properties")
    if (propsFile.exists()) {
        FileInputStream(propsFile).use { props.load(it) }
    }

    fun resolve(propKey: String, envKey: String): String? {
        val fromProp = props.getProperty(propKey)?.trim()
        if (!fromProp.isNullOrEmpty()) return fromProp
        val fromEnv = System.getenv(envKey)?.trim()
        if (!fromEnv.isNullOrEmpty()) return fromEnv
        return null
    }

    val storeFile = resolve("storeFile", "JIUMI_KEYSTORE_PATH") ?: return null
    val storePassword = resolve("storePassword", "JIUMI_KEYSTORE_PASSWORD") ?: return null
    val keyAlias = resolve("keyAlias", "JIUMI_KEY_ALIAS") ?: return null
    val keyPassword = resolve("keyPassword", "JIUMI_KEY_PASSWORD") ?: return null

    return ReleaseSigningConfig(
        storeFile = storeFile,
        storePassword = storePassword,
        keyAlias = keyAlias,
        keyPassword = keyPassword,
    )
}

val releaseSigning = loadReleaseSigningConfig()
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
        if (releaseSigning != null) {
            create("release") {
                val resolvedFile = rootProject.file(releaseSigning.storeFile)
                if (!resolvedFile.exists()) {
                    throw GradleException(
                        "Android release keystore file not found: ${resolvedFile.absolutePath}",
                    )
                }
                storeFile = resolvedFile
                storePassword = releaseSigning.storePassword
                keyAlias = releaseSigning.keyAlias
                keyPassword = releaseSigning.keyPassword
            }
        }
    }

    buildTypes {
        release {
            if (releaseSigning != null) {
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
