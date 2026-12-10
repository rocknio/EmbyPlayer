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

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.1.1" apply false
    id("org.jetbrains.kotlin.android") version "2.4.0" apply false
}

dependencyResolutionManagement {
    repositories {
        // OpenP2P 官方 AAR 的本地 Maven 仓库（openp2p_android 插件自带的 android/repo）。
        // 插件自己的 build.gradle.kts 里也声明了它，但有的机器全局 init 脚本会把仓库模式
        // 设成 PREFER_SETTINGS、忽略项目里声明的仓库；在 settings 层再声明一次，两种模式都覆盖。
        maven {
            url = uri("../packages/openp2p_android/android/repo")
            content { includeGroup("cn.openp2p") }
        }
    }
}

include(":app")
