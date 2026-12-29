pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

// Инструментите за сглобяване носят по-стари версии с известни уязвимости.
// Тези са поправените. Нищо от тях не влиза в приложението.
buildscript {
    val fixedTools = file("fixed-tools.txt").readLines().filter { it.isNotBlank() }
    configurations.classpath {
        resolutionStrategy.force(*fixedTools.toTypedArray())
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.3.1" apply false
    id("org.jetbrains.kotlin.android") version "2.4.20" apply false
}

include(":app")

// Чуждото приложение за П33. Не влиза в никоя от нашите компилации.
include(":stranger")

// Помощникът на скрипта за емулатора. И той не влиза в нашите компилации.
include(":driver")
