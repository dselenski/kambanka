plugins {
    id("com.android.application")
    // Приставката на Flutter идва след тези за Android и Kotlin.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "io.github.dselenski.kambanka"
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.dselenski.kambanka"
        minSdk = 31
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    // „store“ е изданието, „probe“ е пробната версия с пробните команди.
    flavorDimensions += "channel"
    productFlavors {
        create("store") {
            dimension = "channel"
        }
        create("probe") {
            dimension = "channel"
            applicationIdSuffix = ".probe"
            // От кой запис е файлът; попълва го tool/install_probe.dart.
            manifestPlaceholders["commit"] = providers.gradleProperty("kambanka.commit").getOrElse("")
        }
    }

    buildTypes {
        debug {
            enableUnitTestCoverage = true
            enableAndroidTestCoverage = true
        }
        release {
            // Без ключ файлът остава неподписан. Ключът за разработка се слага
            // само по изрично желание, за пробите в емулатор.
            if (providers.gradleProperty("kambanka.emulatorSigning").orNull == "true") {
                signingConfig = signingConfigs.getByName("debug")
            }
        }
    }

    testCoverage {
        jacocoVersion = "0.8.14"
    }

    // Примерите от contracts/ и общият код за тях се ползват на две места:
    // на компютъра и в емулатора.
    sourceSets {
        getByName("test") {
            kotlin.directories += "src/sharedTest/kotlin"
        }
        getByName("androidTest") {
            kotlin.directories += "src/sharedTest/kotlin"
            assets.directories += "../../contracts"
        }
        // Само за обратната проба на копирането: компилация за разработка, в
        // която то е позволено. tool/check_apk.dart я отказва навсякъде другаде.
        if (providers.gradleProperty("kambanka.openBackup").orNull == "true") {
            maybeCreate("probeDebug").apply {
                manifest.srcFile("src/openBackup/AndroidManifest.xml")
                res.directories += "src/openBackup/res"
            }
        }
    }

    testOptions {
        unitTests.all {
            it.systemProperty(
                "kambanka.contracts",
                rootProject.projectDir.resolve("../contracts").canonicalPath,
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
        allWarningsAsErrors = true
    }
}

dependencies {
    // Само за тестове: не влизат в пробната версия и в изданието.
    testImplementation("junit:junit:4.13.2")
    androidTestImplementation("junit:junit:4.13.2")
    androidTestImplementation("androidx.test:runner:1.7.0")

    // integration_test носи по-стари версии на същите библиотеки в debug, а
    // Android иска тестовете и приложението да са с еднакви.
    constraints {
        debugImplementation("junit:junit:4.13.2")
        debugImplementation("androidx.test:runner:1.7.0")
        // integration_test носи guava 28.1 с известни уязвимости. Поправената е
        // одобрена от архитекта на 28.12.2026, само извън release.
        debugImplementation("com.google.guava:guava:33.7.2-android")
        "profileImplementation"("com.google.guava:guava:33.7.2-android")
    }
}

flutter {
    source = "../.."
}
