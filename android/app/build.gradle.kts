import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 发布签名：keystore 和口令放在仓库之外（仓库是公开的），写在 key.properties 里。
// 先找工程内的 android/key.properties，没有再找 ~/.keystores/embyplayer/key.properties（目录可整体搬到别的机器）。
val keystorePropertiesFile: File =
    File(rootDir, "key.properties").takeIf { it.exists() }
        ?: File(System.getProperty("user.home"), ".keystores/embyplayer/key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) {
        keystorePropertiesFile.inputStream().use { load(it) }
    }
}

// 出 release 包必须有发布签名：宁可构建失败，也不退回调试签名。
// 调试密钥每台机器都不一样，发出去的包覆盖不了已装的版本（INSTALL_FAILED_UPDATE_INCOMPATIBLE）。
if (gradle.startParameter.taskNames.any { it.contains("Release") } && !keystorePropertiesFile.exists()) {
    throw GradleException(
        "缺少发布签名配置 ${keystorePropertiesFile.path}：请把发布密钥目录放到本机（见 README「发布签名」），不要改回调试签名"
    )
}

android {
    namespace = "com.songyaning.embyplayer"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.songyaning.embyplayer"
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        ndk {
            // OpenP2P 的 AAR 四种 ABI 都带；只保留手机和电视盒子会用到的两种 ARM 架构
            abiFilters += listOf("arm64-v8a", "armeabi-v7a")
        }
    }

    // storeFile 写相对 key.properties 的路径，目录搬走也不用改；写绝对路径同样认
    signingConfigs {
        create("release") {
            storeFile = keystoreProperties.getProperty("storeFile")?.let { path ->
                val file = File(path)
                if (file.isAbsolute) file else File(keystorePropertiesFile.parentFile, path)
            }
            storePassword = keystoreProperties.getProperty("storePassword")
            keyAlias = keystoreProperties.getProperty("keyAlias")
            keyPassword = keystoreProperties.getProperty("keyPassword")
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// Flutter 工具构建完只认 outputs/flutter-apk/app-release.apk 这个名字，改了它就找不到包；
// 正式名字在旁边另存一份，分发和发布都拿这份。
val flutterApkDir = layout.buildDirectory.dir("outputs/flutter-apk")
val namedReleaseApk = tasks.register("namedReleaseApk") {
    val built = flutterApkDir.map { it.file("app-release.apk") }
    inputs.file(built).optional()
    outputs.file(flutterApkDir.map { it.file("EmbyPlayer_release.apk") })
    doLast {
        val from = built.get().asFile
        if (from.isFile) {
            from.copyTo(File(from.parentFile, "EmbyPlayer_release.apk"), overwrite = true)
        }
    }
}
tasks.matching { it.name == "assembleRelease" }.configureEach {
    finalizedBy(namedReleaseApk)
}
