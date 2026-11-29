allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

// The BLE dependency also declares an Android plugin on its own build classpath.
project(":universal_ble").buildscript.configurations.configureEach {
    resolutionStrategy.force(
        "com.android.tools.build:gradle:9.2.1",
        "org.jetbrains.kotlin:kotlin-stdlib:2.3.20",
        "org.jetbrains.kotlin:kotlin-reflect:2.3.20",
    )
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
