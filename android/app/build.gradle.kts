import java.util.Properties

plugins {
    id("com.android.application")
}

val appVersionFile = rootProject.file("version.properties")
val appVersion = Properties().apply { appVersionFile.inputStream().use(::load) }
val version = appVersion.getProperty("name")
val buildNumber = appVersion.getProperty("code").toInt()
val previousDebugKey = rootProject.file("../artifacts/android-build/debug.keystore")

android {
    namespace = "com.arvind595.melora"
    compileSdk {
        version = release(37)
    }

    defaultConfig {
        applicationId = "com.arvind595.melora"
        minSdk = 26
        targetSdk = 36
        versionCode = buildNumber
        versionName = version
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    if (previousDebugKey.isFile) {
        signingConfigs.getByName("debug") {
            storeFile = previousDebugKey
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }

}
