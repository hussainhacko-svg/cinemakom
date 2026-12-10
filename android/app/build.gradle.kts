import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "io.github.sharon_xa.cinemakom"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "io.github.sharon_xa.cinemakom"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["appLabel"] = "Cinemakom"
    }

    // Release builds are signed with the permanent release key, so every
    // version installs over the last one and users keep their data. The key
    // stays out of git: android/key.properties (gitignored) points to it;
    // the release workflow writes that file from the repo's secrets. Without
    // it, a local build falls back to the debug key, but CI refuses to.
    val keyProperties = Properties().apply {
        val file = rootProject.file("key.properties")
        if (file.exists()) file.inputStream().use { load(it) }
    }
    val hasReleaseKey = keyProperties.getProperty("storeFile") != null
    if (!hasReleaseKey && System.getenv("CI") != null) {
        throw GradleException("android/key.properties is missing: CI must sign with the release key")
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        // `flutter run` (a debug build) installs "Cinemakom Dev" beside the
        // release app: a debug build is signed with the debug key, and over
        // the release app's package name it would uninstall it, wiping the
        // library, history and downloads.
        debug {
            applicationIdSuffix = ".dev"
            manifestPlaceholders["appLabel"] = "Cinemakom Dev"
        }
        // Profile builds too (the frame-time and memory tests): signed
        // with the debug key, they would uninstall the release app as well.
        getByName("profile") {
            applicationIdSuffix = ".dev"
            manifestPlaceholders["appLabel"] = "Cinemakom Dev"
        }
        release {
            signingConfig = signingConfigs.getByName(if (hasReleaseKey) "release" else "debug")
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
