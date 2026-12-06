group = "com.songyaning.openp2p_android"
version = "1.0-SNAPSHOT"

buildscript {
    val kotlinVersion = "2.4.0"
    repositories {
        google()
        mavenCentral()
    }

    dependencies {
        classpath("com.android.tools.build:gradle:9.1.0")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:$kotlinVersion")
    }
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

plugins {
    id("com.android.library")
}

repositories {
    // OpenP2P 官方 AAR 以本地 Maven 仓库的形式引入（android/repo）。
    // 不能写成 implementation(files("libs/openp2p.aar"))：AGP 不允许 Android 库模块直接依赖本地 .aar 文件。
    maven {
        name = "openp2pLocal"
        url = uri(layout.projectDirectory.dir("repo").asFile.toURI())
    }
}

android {
    namespace = "com.songyaning.openp2p_android"

    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
        }
        getByName("test") {
            java.srcDirs("src/test/kotlin")
        }
    }

    defaultConfig {
        minSdk = 24
    }

    testOptions {
        unitTests {
            isIncludeAndroidResources = true
            all {
                it.useJUnitPlatform()

                it.outputs.upToDateWhen { false }

                it.testLogging {
                    events("passed", "skipped", "failed", "standardOut", "standardError")
                    showStandardStreams = true
                }
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // OpenP2P 官方 gomobile 产物 v3.25.11（MIT），sha256 ec220a87…f78e55，
    // 含 arm64-v8a / armeabi-v7a / x86 / x86_64 四种 ABI，自带 consumer proguard 规则。
    implementation("cn.openp2p:openp2p:3.25.11")
    testImplementation("org.jetbrains.kotlin:kotlin-test")
}
