package com.songyaning.openp2p_android.node

import kotlin.random.Random

/**
 * OpenP2P 节点名生成。
 *
 * 客户端侧唯一的硬约束是 8–31 个字符；这里约定用「设备型号-4 位随机」，去掉易混淆的 I/O/0/1。
 */
object NodeNames {
    private val disallowed = Regex("[^A-Za-z0-9._-]")
    private const val SUFFIX_LENGTH = 4
    private const val SUFFIX_CHARS = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    private const val MAX_BASE_LENGTH = 24
    const val FALLBACK_PREFIX = "EmbyPlayer"
    const val MIN_LENGTH = NodeConfig.MIN_NODE_NAME_LENGTH

    /** 只保留字母、数字和 `._-`，去掉首尾的分隔符。 */
    fun sanitize(raw: String): String = raw.replace(disallowed, "").trim('.', '-', '_').take(MAX_BASE_LENGTH)

    fun randomSuffix(random: Random = Random.Default): String =
        String(CharArray(SUFFIX_LENGTH) { SUFFIX_CHARS[random.nextInt(SUFFIX_CHARS.length)] })

    /** 型号太短（例如电视盒子上只报 "TV"）时补上 [FALLBACK_PREFIX]，保证总长不少于 8。 */
    fun suggest(model: String, suffix: String = randomSuffix()): String {
        var base = sanitize(model)
        if (base.length < 3) base = FALLBACK_PREFIX + base
        return "$base-$suffix"
    }
}
