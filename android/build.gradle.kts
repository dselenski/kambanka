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
