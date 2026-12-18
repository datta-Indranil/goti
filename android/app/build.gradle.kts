import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing (docs/RELEASE.md). The upload key comes from
// android/key.properties on a developer machine or from environment variables in
// CI; neither is ever committed. Without a key, release builds are signed with
// the debug key so they can still be installed for testing, unless
// GOTI_REQUIRE_RELEASE_SIGNING=true (store builds), which fails instead.
val keystoreProperties = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) FileInputStream(f).use { load(it) }
}

fun signingValue(property: String, env: String): String? =
    (keystoreProperties.getProperty(property) ?: System.getenv(env))?.takeIf { it.isNotBlank() }

val releaseStoreFile = signingValue("storeFile", "GOTI_KEYSTORE_PATH")
val hasReleaseKey = releaseStoreFile != null
val requireReleaseKey = System.getenv("GOTI_REQUIRE_RELEASE_SIGNING") == "true"

if (requireReleaseKey && !hasReleaseKey) {
    throw GradleException(
        "GOTI_REQUIRE_RELEASE_SIGNING is set but no upload key was found " +
            "(android/key.properties or GOTI_KEYSTORE_PATH). See docs/RELEASE.md."
    )
}

android {
    namespace = "app.goti.goti"
    // permission_handler_android needs compileSdk 37 or later (Flutter's
    // default is 36). This only changes the APIs the build compiles against;
    // targetSdk (runtime behaviour) and minSdk (supported phones) stay Flutter's.
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Store identity: changing it later means a different app on the stores.
        applicationId = "app.goti.goti"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            releaseStoreFile?.let { path ->
                storeFile = file(path)
                storePassword = signingValue("storePassword", "GOTI_KEYSTORE_PASSWORD")
                keyAlias = signingValue("keyAlias", "GOTI_KEY_ALIAS")
                keyPassword = signingValue("keyPassword", "GOTI_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKey) {
                signingConfigs.getByName("release")
            } else {
                logger.warn(
                    "GOTI: no upload key found; this release build is signed with the " +
                        "DEBUG key. Fine for testing, not accepted by Google Play."
                )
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
