// Помощник на tool/emulator_tests.dart: чете екрана, пише на кирилица и пуска
// пробен звук. Стои само в емулатора и не влиза в никоя от нашите компилации.
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "io.github.dselenski.driver"
    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.dselenski.driver"
        minSdk = 31
        targetSdk = 36
        versionCode = 1
        versionName = "1"
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
        allWarningsAsErrors = true
    }
}
