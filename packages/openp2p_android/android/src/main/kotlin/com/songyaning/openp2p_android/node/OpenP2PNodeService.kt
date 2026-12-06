package com.songyaning.openp2p_android.node

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.pm.ServiceInfo
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
import kotlin.system.exitProcess
import openp2p.Openp2p

/**
 * 在独立进程 `:openp2p` 里托管 OpenP2P 节点的前台 Service。
 *
 * 行为要点（来自对 OpenP2P v3.25.11 源码的核对）：
 * - `Openp2p.runAsModule()` 阻塞到登录成功或超时（最坏超过 1 分钟），必须放在后台线程；
 *   超时返回 null 时节点仍会在后台继续重试登录。
 * - 它会 `os.Chdir(baseDir)` 并把 token 明文写进 `<baseDir>/config.json`，所以 baseDir 用应用私有目录。
 * - `Openp2p.stop()` 就是 `os.Exit(0)`：只会结束本进程，这正是把节点放进独立进程的原因。
 * - 每个进程只能调用一次 `runAsModule`（重复调用会泄漏日志句柄）。
 *
 * 必须是前台服务：普通的后台服务在 App 退到后台约 1 分钟后就会被系统以「app idle」停掉
 * （Redmi Note 14 Pro / HyperOS 实测），隧道随之消失。被系统杀掉后靠 START_STICKY 拉起。
 *
 * 「后台空闲多久就停」也在这里计时（[ACTION_RENEW_LEASE]）：App 进程退到后台约 19 秒就被冻结，
 * 它自己的定时器到点不会响；前台服务进程不会被冻结，所以由它到期自己停。
 */
class OpenP2PNodeService : Service() {
    private var worker: Thread? = null

    /** 这个服务实例里节点线程启动过没有。 */
    private var running = false

    private val mainHandler = Handler(Looper.getMainLooper())

    /** 空闲租约到期：一直没人续租，说明 App 在后台（多半已被冻结），自己停掉。 */
    private val idleStop = Runnable {
        Log.i(TAG, "idle lease expired, stopping node")
        stopSelf()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_RENEW_LEASE) {
            // 只调整计时的启动不跑节点。节点没在跑的实例（比如竞态下被这个 intent 拉起来的新实例）
            // 顺手退出，别留一个空的前台服务
            scheduleIdleStop(intent.getLongExtra(EXTRA_LEASE_MS, -1))
            if (!running) stopSelf(startId)
            return START_STICKY
        }
        // startForegroundService() 之后必须在 5 秒内进入前台，停止分支也不例外；
        // START_STICKY 被系统拉起时 intent 为 null，也要重新进入前台才不会又被当成空闲后台服务停掉
        val foreground = startInForeground()
        if (intent?.action == ACTION_STOP) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        if (!foreground) {
            // 进不了前台（例如系统不允许）就别以普通后台服务硬撑：一分钟左右又会被停掉
            stopSelf(startId)
            return START_NOT_STICKY
        }
        if (worker?.isAlive == true) {
            Log.i(TAG, "node already running, ignoring start")
            return START_STICKY
        }
        running = true
        val baseDir = NodePaths.baseDir(filesDir).absolutePath
        val token = intent?.getStringExtra(EXTRA_TOKEN)?.takeIf { it.isNotBlank() }
            ?: readTokenFromConfig()
        val shareBandwidth = intent?.getIntExtra(EXTRA_SHARE_BANDWIDTH, -1)?.takeIf { it >= 0 } ?: DEFAULT_SHARE
        Log.i(TAG, "starting node, baseDir=$baseDir shareBandwidth=$shareBandwidth")
        worker = Thread({
            try {
                // 第 4 个参数 logLevel 在 OpenP2P 里被注释掉了、不生效，级别取 config.json 的 LogLevel
                val network = Openp2p.runAsModule(baseDir, token, shareBandwidth.toLong(), 1)
                Log.i(TAG, "runAsModule returned, logged-in=${network != null}")
            } catch (t: Throwable) {
                Log.e(TAG, "runAsModule failed", t)
            }
        }, "openp2p-node").also { it.start() }
        return START_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        Log.i(TAG, "task removed, stopping node")
        stopSelf()
    }

    /** 重新开始空闲计时；[leaseMs] 不大于 0 表示取消，一直运行到被显式停止。 */
    private fun scheduleIdleStop(leaseMs: Long) {
        mainHandler.removeCallbacks(idleStop)
        if (leaseMs > 0) mainHandler.postDelayed(idleStop, leaseMs)
    }

    override fun onDestroy() {
        Log.i(TAG, "service destroyed, stopping node process")
        mainHandler.removeCallbacks(idleStop)
        running = false
        try {
            Openp2p.stop()
        } catch (t: Throwable) {
            Log.e(TAG, "Openp2p.stop() failed, exiting anyway", t)
            exitProcess(0)
        }
        super.onDestroy()
    }

    /** 进入前台；系统不允许时返回 false（不抛异常）。 */
    private fun startInForeground(): Boolean {
        val notification = buildNotification()
        try {
            // Android 14 起前台服务必须带类型，且类型要在清单里声明；更早的系统只认清单里的声明
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            return true
        } catch (e: RuntimeException) {
            Log.w(TAG, "startForeground failed: ${e.javaClass.simpleName}: ${e.message}")
            return false
        }
    }

    private fun buildNotification(): Notification {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, CHANNEL_NAME, NotificationManager.IMPORTANCE_LOW).apply {
                    description = "连接家里服务器期间保持运行"
                    setShowBadge(false)
                },
            )
        }
        val launch = packageManager.getLaunchIntentForPackage(packageName)
        val openApp = launch?.let {
            PendingIntent.getActivity(
                this,
                0,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        val label = applicationInfo.loadLabel(packageManager).toString()
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this)
        }
        return builder
            .setContentTitle(label)
            .setContentText("正在保持到家里服务器的连接")
            .setSmallIcon(Icon.createWithBitmap(appIcon()))
            .setContentIntent(openApp)
            .setOngoing(true)
            .build()
    }

    /** 用 App 自己的图标当前台服务通知的小图标（库里拿不到宿主的资源名，只能画成位图）。 */
    private fun appIcon(): Bitmap {
        val size = (24 * resources.displayMetrics.density).toInt().coerceAtLeast(1)
        val drawable = applicationInfo.loadIcon(packageManager)
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        drawable.setBounds(0, 0, size, size)
        drawable.draw(canvas)
        return bitmap
    }

    private fun readTokenFromConfig(): String {
        val config = NodePaths.configFile(NodePaths.baseDir(filesDir))
        val json = if (config.isFile) config.readText() else ""
        return readTokenFromConfigJson(json).orEmpty()
    }

    companion object {
        private const val TAG = "OpenP2PNode"
        private const val CHANNEL_ID = "openp2p_node"
        private const val CHANNEL_NAME = "OpenP2P 节点"
        private const val NOTIFICATION_ID = 1001
        const val ACTION_STOP = "com.songyaning.openp2p_android.node.STOP"
        const val ACTION_RENEW_LEASE = "com.songyaning.openp2p_android.node.RENEW_LEASE"
        const val EXTRA_LEASE_MS = "lease_ms"
        const val EXTRA_TOKEN = "token"
        const val EXTRA_SHARE_BANDWIDTH = "share_bandwidth"
        private const val DEFAULT_SHARE = 10
    }
}
