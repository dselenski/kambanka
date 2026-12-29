// Малко наше приложение, което се прави на чуждо (П33, NFR7.4): без разрешения,
// с друг номер и друг ключ. Сглобява го само tool/emulator_tests.dart.
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "io.github.dselenski.stranger"
    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.dselenski.stranger"
        minSdk = 31
        targetSdk = 36
        versionCode = 1
        versionName = "1"
    }

    // Ключът се прави от скрипта за всяко пускане и стои в build/.
    val keyFile = providers.gradleProperty("kambanka.strangerKeyFile").orNull
    if (keyFile != null) {
        signingConfigs {
            create("stranger") {
                storeFile = file(keyFile)
                storePassword = providers.gradleProperty("kambanka.strangerKeyPassword").get()
                keyAlias = "stranger"
                keyPassword = storePassword
            }
        }
        buildTypes {
            debug {
                signingConfig = signingConfigs.getByName("stranger")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
        allWarningsAsErrors = true
    }
}
