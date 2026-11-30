import java.util.Properties

// Release signing comes from android/key.properties (git-ignored), e.g.
//   storeFile=C:/secure/citadel-upload.jks
//   storePassword=...
//   keyAlias=upload
//   keyPassword=...
// Without it a release build fails instead of silently using the debug key.
val keystoreProperties = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "app.citadel.vault"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "app.citadel.vault"
        // API 26+: Keystore AES-GCM keys, BiometricPrompt + CryptoObject.
        // Firebase and flutter_secure_storage both require >= 23.
        minSdk = maxOf(26, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // The release-time lint pass crashes inside a plugin (lint/JDK bug, not
    // app code). Lint still runs on demand via ./gradlew lint.
    lint {
        checkReleaseBuilds = false
    }

    signingConfigs {
        if (keystoreProperties.isNotEmpty()) {
            create("release") {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
            // R8: shrink, optimise and obfuscate the Java/Kotlin layer and
            // drop unused resources. Dart code is AOT-compiled separately
            // (use --obfuscate --split-debug-info for Dart symbol stripping).
            isMinifyEnabled = true
            isShrinkResources = true
            isDebuggable = false
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // BiometricPrompt with CryptoObject: binds vault unlock to a Keystore key
    // that the OS only releases after strong biometric / device credential auth.
    implementation("androidx.biometric:biometric:1.1.0")
    implementation("androidx.fragment:fragment-ktx:1.8.9")
}

flutter {
    source = "../.."
}
