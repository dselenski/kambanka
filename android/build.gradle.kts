allprojects {
    repositories {
        google()
        mavenCentral()
    }

    // Точните версии на всички библиотеки, и непреките, са в gradle.lockfile.
    dependencyLocking {
        lockAllConfigurations()
        // Версията на Flutter е закачена с .flutter-version, а кои процесори
        // влизат зависи от компилацията.
        ignoredDependencies.add("io.flutter:*")
    }
}

// Същите поправени версии и за инструментите, които Android сваля отделно.
val fixedTools = file("fixed-tools.txt").readLines().filter { it.isNotBlank() }
allprojects {
    configurations
        .matching { it.name == "androidLintTool" || it.name.startsWith("unified-test-platform") }
        .configureEach { resolutionStrategy.force(*fixedTools.toTypedArray()) }
}

// integration_test на Flutter сваля свои копия на същите инструменти.
subprojects {
    buildscript.configurations.matching { it.name == "classpath" }.configureEach {
        resolutionStrategy.force(*fixedTools.toTypedArray())
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
