package com.songyaning.openp2p_android

import android.content.Context
import android.os.Build
import com.songyaning.openp2p_android.node.NodeConfig
import com.songyaning.openp2p_android.node.NodeNames
import com.songyaning.openp2p_android.node.OpenP2PNodeController
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result

/**
 * MethodChannel `com.songyaning.openp2p/node` 的 Android 实现。
 *
 * 这个类运行在宿主 App 的主进程里，只负责写配置、启停独立进程里的 [com.songyaning.openp2p_android.node.OpenP2PNodeService]。
 */
class Openp2pAndroidPlugin : FlutterPlugin, MethodCallHandler {
    private lateinit var applicationContext: Context
    private lateinit var channel: MethodChannel

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        applicationContext = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "com.songyaning.openp2p/node")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        // 隧道是会话级的：Flutter 引擎销毁时一并结束节点进程
        OpenP2PNodeController.stop(applicationContext)
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        when (call.method) {
            "start" -> start(call.arguments, result)
            "stop" -> {
                OpenP2PNodeController.stop(applicationContext)
                result.success(null)
            }
            "isRunning" -> result.success(OpenP2PNodeController.isRunning(applicationContext))
            "renewLease" -> {
                val leaseMs = call.argument<Number>("leaseMs")?.toLong()
                result.success(OpenP2PNodeController.renewLease(applicationContext, leaseMs))
            }
            "suggestNodeName" -> {
                val seed = call.argument<String>("seed").orEmpty().ifBlank { Build.MODEL }
                result.success(NodeNames.suggest(seed))
            }
            else -> result.notImplemented()
        }
    }

    private fun start(arguments: Any?, result: Result) {
        // Dart 侧把配置平铺成 Map 直接作为参数传来（不包一层 "config"），形状见 NodeConfig.fromMethodCall
        val config = try {
            NodeConfig.fromMethodCall(arguments)
        } catch (e: IllegalArgumentException) {
            result.error("invalid_config", e.message, null)
            return
        }
        try {
            result.success(OpenP2PNodeController.start(applicationContext, config).toMap())
        } catch (e: IllegalStateException) {
            // Android 8+：应用不在前台时 startService 会抛 BackgroundExecutionNotAllowedException
            result.error("background_start", "startService failed: ${e.javaClass.simpleName}: ${e.message}", null)
        }
    }
}
