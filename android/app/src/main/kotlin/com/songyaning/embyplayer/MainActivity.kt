package com.songyaning.embyplayer

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var labChannel: MethodChannel? = null
    private var systemChannel: MethodChannel? = null

    /** 等着通知权限结果的那次调用。 */
    private var notificationResult: MethodChannel.Result? = null

    /**
     * 系统按清单里的 LaunchTheme 启动，FlutterActivity 在 onCreate 里再切到 NormalTheme。
     * App 里可以自己选深浅色（不看系统），这两次都按存下来的选择换成对应的那一套：
     * 窗口底色、状态栏图标从 Activity 一创建起就和界面一致，冷启动不闪一下反色。
     */
    override fun setTheme(resid: Int) {
        val dark = prefersDarkTheme()
        super.setTheme(
            when (resid) {
                R.style.LaunchTheme -> if (dark) R.style.LaunchThemeDark else R.style.LaunchThemeLight
                R.style.NormalTheme -> if (dark) R.style.NormalThemeDark else R.style.NormalThemeLight
                else -> resid
            }
        )
    }

    /** App 里选的深浅色；没选过就跟着系统。文件名、键名和 Dart 侧的 shared_preferences 一致。 */
    private fun prefersDarkTheme(): Boolean {
        val stored = try {
            getSharedPreferences(PREFERENCES_FILE, MODE_PRIVATE).getString(THEME_MODE_KEY, null)
        } catch (_: Exception) {
            null
        }
        return when (stored) {
            "dark" -> true
            "light" -> false
            else -> (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
                Configuration.UI_MODE_NIGHT_YES
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // 系统层的小事：通知权限、版本号。节点是前台服务，Android 13 起通知要用户授权才看得见
        systemChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SYSTEM_CHANNEL).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestNotifications" -> requestNotifications(result)
                    "getVersionName" -> result.success(appVersionName())
                    else -> result.notImplemented()
                }
            }
        }
        // 技术验证页的自动化入口：把 `adb shell am start` 带上的 `lab_*` 启动参数交给 Dart 侧，
        // 这样切换测试场景不需要重新构建安装。
        labChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LAB_CHANNEL).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getLaunchArgs" -> result.success(labArgs(intent))
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        // launchMode 是 singleTop：App 已在前台时再次 am start 走这里，直接把新参数推给 Dart 侧
        setIntent(intent)
        labChannel?.invokeMethod("launchArgs", labArgs(intent))
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        labChannel?.setMethodCallHandler(null)
        labChannel = null
        systemChannel?.setMethodCallHandler(null)
        systemChannel = null
        notificationResult = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /** 申请通知权限，结果通过 [onRequestPermissionsResult] 回给 Dart 侧：现在是否已授权。 */
    private fun requestNotifications(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        notificationResult = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_NOTIFICATIONS)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_NOTIFICATIONS) return
        val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        notificationResult?.success(granted)
        notificationResult = null
    }

    /** 系统里登记的版本号（「设置 → 应用信息」显示的那个）；「关于」用它，不在代码里写死。 */
    @Suppress("DEPRECATION")
    private fun appVersionName(): String? = try {
        packageManager.getPackageInfo(packageName, 0).versionName
    } catch (_: Exception) {
        null
    }

    /** 只取 `lab_` 前缀、且标准消息编解码器认得的基本类型，免得把系统塞进来的复杂数据带过通道。 */
    private fun labArgs(intent: Intent?): Map<String, Any?> {
        val extras: Bundle = intent?.extras ?: return emptyMap()
        return buildMap {
            for (key in extras.keySet()) {
                if (!key.startsWith("lab_")) continue
                when (val value = extras.get(key)) {
                    null, is String, is Boolean, is Int, is Long, is Double -> put(key, value)
                    else -> Unit
                }
            }
        }
    }

    private companion object {
        const val LAB_CHANNEL = "embyplayer/lab"
        const val SYSTEM_CHANNEL = "embyplayer/system"
        const val REQUEST_NOTIFICATIONS = 7301
        const val PREFERENCES_FILE = "FlutterSharedPreferences"
        const val THEME_MODE_KEY = "flutter.appearance.theme"
    }
}
