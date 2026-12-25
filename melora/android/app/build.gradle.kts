plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The key that signed the native Melora APKs. Using it here lets this app install
// over the old one and keep its library. It is not in version control: the release
// workflow gets it from a secret, and other machines use the default debug key.
fun environment(name: String) = System.getenv(name)?.takeIf { it.isNotBlank() }
val meloraKey = environment("MELORA_KEYSTORE")?.let { File(it) }
    ?: rootProject.file("../../artifacts/android-build/debug.keystore")

android {
    namespace = "com.arvind595.melora"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.arvind595.melora"
        minSdk = maxOf(26, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    if (meloraKey.isFile) {
        signingConfigs.getByName("debug") {
            storeFile = meloraKey
            storePassword = environment("MELORA_KEYSTORE_PASSWORD") ?: "android"
            keyAlias = environment("MELORA_KEY_ALIAS") ?: "androiddebugkey"
            keyPassword = environment("MELORA_KEYSTORE_PASSWORD") ?: "android"
        }
    }

    buildTypes {
        release {
            // Signed with the debug key until there is a store release key.
            signingConfig = signingConfigs.getByName("debug")
            // Shrinking saves little here, and would make the code in a release
            // different from the code that was tested.
            isMinifyEnabled = false
            isShrinkResources = false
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
