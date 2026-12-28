allprojects {
    repositories {
        google()
        mavenCentral()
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

// flutter_native_splash は dev_dependencies に入れていても、ネイティブ
// Android コードを持つ Flutter プラグインなのでアプリのビルドに組み込まれる。
// このプラグイン自身は compileSdk 31 のままで、androidx 系ライブラリが
// 要求する compileSdk 34 以上と衝突するため、アプリ本体と同じ値に上書きする。
subprojects {
    if (project.name == "flutter_native_splash") {
        afterEvaluate {
            extensions.findByType(com.android.build.gradle.LibraryExtension::class.java)
                ?.let { android -> android.compileSdk = 36 }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
