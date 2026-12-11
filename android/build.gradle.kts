allprojects {
    repositories {
        google()
        mavenCentral()
        // OpenP2P 官方 AAR 放在仓库内插件 packages/openp2p_android 的本地 Maven 仓库里。
        // app 解析插件的传递依赖时只查这里的仓库，所以必须在这一层也声明一次。
        maven {
            name = "openp2pLocal"
            url = uri(File(rootDir, "../packages/openp2p_android/android/repo").canonicalPath)
        }
    }
}

// 部分设备能力插件的 Java 侧仍是 1.8，与 app 的 17 不一致时
// Gradle 9 的 JVM target 校验会直接失败，这里统一抬到 17。
val unifiedJavaVersion = JavaVersion.VERSION_17
subprojects {
    afterEvaluate {
        extensions.findByType(com.android.build.gradle.BaseExtension::class.java)?.apply {
            compileOptions {
                sourceCompatibility = unifiedJavaVersion
                targetCompatibility = unifiedJavaVersion
            }
            // 部分插件默认 compileSdk 偏低，与要求 API 36 的插件冲突，统一抬到 36；
            // 不抬的话 Gradle 会去下载 SDK Platform 35
            setCompileSdkVersion(36)
        }
    }
    plugins.withId("org.jetbrains.kotlin.android") {
        tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
            compilerOptions {
                jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
            }
        }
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
