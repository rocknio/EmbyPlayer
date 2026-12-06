package com.songyaning.openp2p_android.node

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import java.io.IOException

/**
 * 主进程侧的节点控制器：写 `config.json`、启停独立进程里的 [OpenP2PNodeService]。
 */
object OpenP2PNodeController {
    private const val TAG = "OpenP2PNode"
    private const val PROCESS_SUFFIX = ":openp2p"

    data class StartInfo(val baseDir: String, val logFilePath: String) {
        fun toMap(): Map<String, String> = mapOf("baseDir" to baseDir, "logFilePath" to logFilePath)
    }

    /**
     * 写好配置并启动节点。转发规则没有运行时接口，只能靠预写配置文件，
     * 所以每次启动都整体重写 `config.json`。
     *
     * 必须在应用处于前台时调用：节点是前台服务，Android 12 起不允许从后台启动前台服务
     * （抛 [IllegalStateException] 的子类）。
     */
    @Throws(IOException::class)
    fun start(context: Context, config: NodeConfig): StartInfo {
        val appContext = context.applicationContext
        val baseDir = NodePaths.ensureBaseDir(appContext.filesDir)
        NodePaths.configFile(baseDir).writeText(NodeConfigWriter.write(config))
        val intent = Intent(appContext, OpenP2PNodeService::class.java)
            .putExtra(OpenP2PNodeService.EXTRA_TOKEN, config.token)
            .putExtra(OpenP2PNodeService.EXTRA_SHARE_BANDWIDTH, config.shareBandwidthMbps)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            appContext.startForegroundService(intent)
        } else {
            appContext.startService(intent)
        }
        return StartInfo(baseDir.absolutePath, NodePaths.logFile(baseDir).absolutePath)
    }

    /** 停止节点。服务销毁时会调用 OpenP2P 的 `stop()`（即 `os.Exit(0)`）结束整个节点进程。 */
    fun stop(context: Context) {
        context.applicationContext.stopService(Intent(context.applicationContext, OpenP2PNodeService::class.java))
    }

    /**
     * 续租「空闲自停」的计时：节点进程在 [leaseMs] 毫秒内没再收到续租就自己停掉；
     * 传 null 取消计时，一直运行到被显式停止。
     *
     * 计时放在节点进程里，是因为 App 进程退到后台后会被系统冻结，它自己的定时器到点不会响。
     * 节点没在跑时什么也不做（不把它拉起来）。App 不在前台时系统可能不放行 startService，
     * 这时不抛异常，节点进程按上一次续租的期限自停。
     *
     * @return 这次续租有没有送到节点进程
     */
    fun renewLease(context: Context, leaseMs: Long?): Boolean {
        val appContext = context.applicationContext
        if (!isRunning(appContext)) return false
        try {
            appContext.startService(
                Intent(appContext, OpenP2PNodeService::class.java)
                    .setAction(OpenP2PNodeService.ACTION_RENEW_LEASE)
                    .putExtra(OpenP2PNodeService.EXTRA_LEASE_MS, leaseMs ?: -1L),
            )
            return true
        } catch (e: IllegalStateException) {
            Log.w(TAG, "renewLease not delivered: ${e.javaClass.simpleName}: ${e.message}")
            return false
        }
    }

    /** 节点进程是否还活着。只查询本应用自己的进程，不需要额外权限。 */
    @Suppress("DEPRECATION")
    fun isRunning(context: Context): Boolean {
        val am = context.applicationContext.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
            ?: return false
        val expected = context.packageName + PROCESS_SUFFIX
        return am.runningAppProcesses?.any { it.processName == expected } == true
    }
}
