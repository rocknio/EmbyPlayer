package com.songyaning.openp2p_android.node

import java.io.File
import java.io.IOException

/**
 * 一条端口转发规则：本机 `127.0.0.1:[srcPort]` → [peerNode] 的 [dstHost]:[dstPort]。
 */
data class Forward(
    val appName: String,
    val srcPort: Int,
    val peerNode: String,
    val dstHost: String,
    val dstPort: Int,
) {
    init {
        require(appName.isNotBlank()) { "appName 不能为空" }
        require(srcPort in 1..65535) { "srcPort 非法: $srcPort" }
        require(dstPort in 1..65535) { "dstPort 非法: $dstPort" }
        require(peerNode.isNotBlank()) { "peerNode 不能为空" }
        require(dstHost.isNotBlank()) { "dstHost 不能为空" }
    }
}

/**
 * OpenP2P 节点的启动配置。纯 Kotlin，不依赖 Android，便于单元测试。
 *
 * @property token OpenP2P 账号级 node token（十进制数字串，uint64 范围内）
 * @property nodeName 本机节点名，OpenP2P 要求 8–31 个字符
 * @property forwards 转发规则列表：一条一个本地端口（Emby、LunaTV 各一条）
 * @property shareBandwidthMbps 提供给别人中转的带宽，0 表示不共享
 * @property logLevel 0=DEBUG 1=INFO 2=WARN 3=ERROR（写在 config.json 里；runAsModule 的同名参数是无效的）
 */
data class NodeConfig(
    val token: String,
    val nodeName: String,
    val forwards: List<Forward>,
    val shareBandwidthMbps: Int,
    val logLevel: Int,
    val serverHost: String? = null,
    val serverPort: Int? = null,
) {
    init {
        require(isValidOpenP2PToken(token)) { "token 必须是不超过 uint64 的十进制数字串" }
        require(nodeName.length in MIN_NODE_NAME_LENGTH..MAX_NODE_NAME_LENGTH) {
            "节点名长度须在 $MIN_NODE_NAME_LENGTH–$MAX_NODE_NAME_LENGTH 个字符之间"
        }
        require(shareBandwidthMbps in 0..MAX_SHARE_BANDWIDTH) { "共享带宽须在 0–$MAX_SHARE_BANDWIDTH Mbps 之间" }
        require(logLevel in 0..3) { "日志级别须在 0–3 之间" }
        require(forwards.isNotEmpty()) { "至少要有一条转发规则" }
        require(forwards.map { it.appName }.toSet().size == forwards.size) { "转发规则的 appName 要互不相同" }
    }

    companion object {
        const val MIN_NODE_NAME_LENGTH = 8
        const val MAX_NODE_NAME_LENGTH = 31
        const val MAX_SHARE_BANDWIDTH = 1000

        fun fromMap(raw: Map<String, Any?>?): NodeConfig {
            requireNotNull(raw) { "config 不能为空" }
            val forwards = raw["forwards"] as? List<*> ?: throw IllegalArgumentException("config.forwards 不能为空")
            require(forwards.isNotEmpty()) { "config.forwards 至少要有一条" }
            return NodeConfig(
                token = raw["token"].asString("token"),
                nodeName = raw["nodeName"].asString("nodeName"),
                forwards = forwards.mapIndexed { index, entry ->
                    val forward = entry as? Map<*, *> ?: throw IllegalArgumentException("config.forwards[$index] 期望对象")
                    Forward(
                        appName = forward["appName"].asString("forwards[$index].appName"),
                        srcPort = forward["srcPort"].asInt("forwards[$index].srcPort"),
                        peerNode = forward["peerNode"].asString("forwards[$index].peerNode"),
                        dstHost = forward["dstHost"].asString("forwards[$index].dstHost"),
                        dstPort = forward["dstPort"].asInt("forwards[$index].dstPort"),
                    )
                },
                shareBandwidthMbps = raw["shareBandwidthMbps"].asInt("shareBandwidthMbps"),
                logLevel = raw["logLevel"].asInt("logLevel"),
                serverHost = raw["serverHost"] as? String,
                serverPort = (raw["serverPort"] as? Number)?.toInt(),
            )
        }

        /**
         * 解析 MethodChannel `start` 调用的参数。
         *
         * 约定：Dart 侧把配置平铺成 Map **直接作为参数**传来，不再包一层 `"config"` 键。
         * （曾经两端理解不一致——原生侧去读 `arguments["config"]`，真机上一启动就报「config 不能为空」，
         * 而两端各自的单测都发现不了。两端的形状由 [fromMethodCallParsesDartShape] 和 Dart 侧的通道测试共同守住。）
         */
        fun fromMethodCall(arguments: Any?): NodeConfig {
            val raw = arguments as? Map<*, *> ?: throw IllegalArgumentException("config 不能为空")
            return fromMap(raw.entries.associate { (key, value) -> key.toString() to value })
        }
    }
}

/** uint64 上限，按等长十进制字符串比较。 */
private const val MAX_UINT64 = "18446744073709551615"

fun isValidOpenP2PToken(token: String): Boolean {
    if (token.isEmpty() || token.length > MAX_UINT64.length) return false
    if (!token.all { it in '0'..'9' }) return false
    return token.length < MAX_UINT64.length || token <= MAX_UINT64
}

private fun Any?.asString(field: String): String =
    (this as? String) ?: throw IllegalArgumentException("$field 期望字符串，实际为 $this")

private fun Any?.asInt(field: String): Int = when (this) {
    is Number -> toInt()
    is String -> toIntOrNull() ?: throw IllegalArgumentException("$field 期望整数，实际为 $this")
    else -> throw IllegalArgumentException("$field 期望整数，实际为 $this")
}

/**
 * 生成 OpenP2P 的 `config.json`。键名就是 Go 结构体字段名（OpenP2P 没有 json tag）。
 *
 * 几个必须注意的点：
 * - `Token` 是 uint64，必须写成 JSON 数字字面量；
 * - `apps` 里每条规则必须带 `"Enabled": 1`，否则节点直接跳过它（官方文档示例恰好漏了这一项）；
 * - `"Whitelist": "127.0.0.1"` 让转发监听只绑回环地址，否则同一局域网里的任何设备都能用这个端口。
 */
object NodeConfigWriter {
    fun write(config: NodeConfig): String = buildString {
        append("{\n  \"network\": { \"Node\": ")
        append(config.nodeName.toJsonString())
        append(", \"Token\": ").append(config.token)
        append(", \"ShareBandwidth\": ").append(config.shareBandwidthMbps)
        config.serverHost?.let {
            append(", \"ServerHost\": ")
            append(it.toJsonString())
        }
        config.serverPort?.let { append(", \"ServerPort\": ").append(it) }
        append(" },\n  \"apps\": [")
        for ((index, forward) in config.forwards.withIndex()) {
            if (index > 0) append(", ")
            append("{ \"AppName\": ")
            append(forward.appName.toJsonString())
            append(", \"Protocol\": \"tcp\", \"UnderlayProtocol\": \"\", \"PunchPriority\": 0, \"Whitelist\": \"127.0.0.1\", \"SrcPort\": ")
            append(forward.srcPort)
            append(", \"PeerNode\": ")
            append(forward.peerNode.toJsonString())
            append(", \"DstPort\": ").append(forward.dstPort)
            append(", \"DstHost\": ")
            append(forward.dstHost.toJsonString())
            append(", \"PeerUser\": \"\", \"RelayNode\": \"\", \"ForceRelay\": 0, \"Enabled\": 1 }")
        }
        append(" ],\n  \"LogLevel\": ")
        append(config.logLevel)
        append(",\n  \"MaxLogSize\": 1048576,\n  \"TLSInsecureSkipVerify\": false,\n  \"Forcev6\": false\n}\n")
    }

    internal fun String.toJsonString(): String = buildString {
        append('"')
        for (ch in this@toJsonString) {
            when (ch) {
                '"' -> append("\\\"")
                '\\' -> append("\\\\")
                '\n' -> append("\\n")
                '\r' -> append("\\r")
                '\t' -> append("\\t")
                else -> if (ch < ' ') append("\\u%04x".format(ch.code)) else append(ch)
            }
        }
        append('"')
    }
}

/** 从 config.json 文本里取出 `Token` 字段的原始数字串，供服务被系统重建、没有 intent extras 时兜底。 */
fun readTokenFromConfigJson(json: String): String? =
    Regex("\"Token\"\\s*:\\s*\"?(\\d+)").find(json)?.groupValues?.get(1)

/** 节点工作目录（应用私有存储），`config.json` 与 `log/` 都在这里。 */
object NodePaths {
    const val DIR_NAME = "openp2p"
    const val CONFIG_FILE = "config.json"
    const val LOG_FILE = "log/openp2p.log"

    fun baseDir(filesDir: File): File = File(filesDir, DIR_NAME)
    fun configFile(baseDir: File): File = File(baseDir, CONFIG_FILE)
    fun logFile(baseDir: File): File = File(baseDir, LOG_FILE)

    /** 确保工作目录存在且可写；OpenP2P 在目录建不出来时会空指针崩溃，所以这里显式失败。 */
    @Throws(IOException::class)
    fun ensureBaseDir(filesDir: File): File {
        val dir = baseDir(filesDir)
        if (!dir.isDirectory && !dir.mkdirs() && !dir.isDirectory) {
            throw IOException("cannot create node base dir: $dir")
        }
        return dir
    }
}
