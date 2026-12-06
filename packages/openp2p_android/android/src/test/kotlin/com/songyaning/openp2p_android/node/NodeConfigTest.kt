package com.songyaning.openp2p_android.node

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class NodeConfigTest {
    private fun config(
        token: String = "1234567890123456789",
        nodeName: String = "24090RA29C-7K2Q",
        shareBandwidthMbps: Int = 10,
    ) = NodeConfig(
        token = token,
        nodeName = nodeName,
        shareBandwidthMbps = shareBandwidthMbps,
        logLevel = 1,
        srcPort = 18096,
        peerNode = "NeoSong.Mini",
        dstHost = "127.0.0.1",
        dstPort = 8096,
    )

    @Test
    fun tokenMustBeDecimalWithinUint64() {
        assertTrue(isValidOpenP2PToken("1"))
        assertTrue(isValidOpenP2PToken("18446744073709551615"))
        assertFalse(isValidOpenP2PToken(""))
        assertFalse(isValidOpenP2PToken("abc"))
        assertFalse(isValidOpenP2PToken("-1"))
        assertFalse(isValidOpenP2PToken("12 34"))
        assertFalse(isValidOpenP2PToken("18446744073709551616"))
        assertFalse(isValidOpenP2PToken("123456789012345678901"))
    }

    @Test
    fun rejectsInvalidValues() {
        assertFailsWith<IllegalArgumentException> { config(token = "abc") }
        assertFailsWith<IllegalArgumentException> { config(nodeName = "short") }
        assertFailsWith<IllegalArgumentException> { config(shareBandwidthMbps = -1) }
        assertFailsWith<IllegalArgumentException> { config().copy(srcPort = 0) }
        assertFailsWith<IllegalArgumentException> { config().copy(dstPort = 65536) }
        assertFailsWith<IllegalArgumentException> { config().copy(peerNode = " ") }
        assertFailsWith<IllegalArgumentException> { config().copy(logLevel = 4) }
    }

    @Test
    fun zeroBandwidthSharingIsValid() {
        assertEquals(0, config(shareBandwidthMbps = 0).shareBandwidthMbps)
    }

    @Test
    fun fromMapParsesEveryField() {
        val map = mapOf<String, Any?>(
            "token" to "1234567890123456789",
            "nodeName" to "24090RA29C-7K2Q",
            "shareBandwidthMbps" to 10,
            "logLevel" to 1,
            "serverHost" to "api.openp2p.cn",
            "serverPort" to 27183,
            "forward" to mapOf(
                "srcPort" to 18096,
                "peerNode" to "NeoSong.Mini",
                "dstHost" to "127.0.0.1",
                "dstPort" to 8096,
            ),
        )
        assertEquals(
            config().copy(serverHost = "api.openp2p.cn", serverPort = 27183),
            NodeConfig.fromMap(map),
        )
    }

    @Test
    fun fromMapRejectsMissingForward() {
        assertFailsWith<IllegalArgumentException> { NodeConfig.fromMap(mapOf("token" to "1", "nodeName" to "12345678")) }
        assertFailsWith<IllegalArgumentException> { NodeConfig.fromMap(null) }
    }

    @Test
    fun fromMethodCallParsesDartShape() {
        // 与 Dart 侧 OpenP2PNodeConfig.toMap() 的输出逐键对应：配置平铺、不包 "config"。
        // StandardMessageCodec 解出来的 Map 键类型是 Object，所以这里也用非 String 键的 Map 构造。
        val arguments: Map<Any?, Any?> = hashMapOf(
            "token" to "1234567890123456789",
            "nodeName" to "24090RA29C-7K2Q",
            "shareBandwidthMbps" to 10,
            "logLevel" to 1,
            "serverHost" to null,
            "serverPort" to null,
            "forward" to hashMapOf(
                "srcPort" to 18096,
                "peerNode" to "NeoSong.Mini",
                "dstHost" to "127.0.0.1",
                "dstPort" to 8096,
            ),
        )
        assertEquals(config(), NodeConfig.fromMethodCall(arguments))
    }

    @Test
    fun fromMethodCallRejectsNullAndWrappedArguments() {
        // 包了一层 "config" 的写法必须被明确拒绝，而不是悄悄变成空配置
        assertFailsWith<IllegalArgumentException> { NodeConfig.fromMethodCall(null) }
        assertFailsWith<IllegalArgumentException> { NodeConfig.fromMethodCall("config") }
        assertFailsWith<IllegalArgumentException> {
            NodeConfig.fromMethodCall(mapOf("config" to mapOf("token" to "1")))
        }
    }

    @Test
    fun writeEmitsNumericTokenAndEnabledFlag() {
        val json = NodeConfigWriter.write(config())
        // Token 是 Go 的 uint64：必须是数字字面量；apps 规则缺少 Enabled 时会被节点跳过
        assertTrue("\"Token\": 1234567890123456789" in json)
        assertTrue("\"Enabled\": 1" in json)
        assertTrue("\"Whitelist\": \"127.0.0.1\"" in json)
        assertTrue("\"Node\": \"24090RA29C-7K2Q\"" in json)
        assertTrue("\"PeerNode\": \"NeoSong.Mini\"" in json)
        assertTrue("\"DstHost\": \"127.0.0.1\"" in json)
        assertTrue("\"SrcPort\": 18096" in json)
        assertTrue("\"LogLevel\": 1" in json)
        assertFalse("ServerHost" in json)
    }

    @Test
    fun writeIncludesServerOnlyWhenPresent() {
        val json = NodeConfigWriter.write(config().copy(serverHost = "api.openp2p.cn", serverPort = 27183))
        assertTrue("\"ServerHost\": \"api.openp2p.cn\"" in json)
        assertTrue("\"ServerPort\": 27183" in json)
    }

    @Test
    fun writeEscapesQuotesAndBackslashes() {
        val json = NodeConfigWriter.write(config().copy(peerNode = "a\"b\\c"))
        assertTrue("\"PeerNode\": \"a\\\"b\\\\c\"" in json)
    }

    @Test
    fun readTokenFromConfigJson() {
        assertEquals("1234567890123456789", readTokenFromConfigJson("{ \"network\": { \"Token\": 1234567890123456789 } }"))
        assertEquals("42", readTokenFromConfigJson("\"Token\":\"42\""))
        assertNull(readTokenFromConfigJson("{}"))
    }
}

class NodeNamesTest {
    @Test
    fun suggestCombinesModelAndSuffix() {
        assertEquals("24090RA29C-7K2Q", NodeNames.suggest("24090RA29C", "7K2Q"))
    }

    @Test
    fun shortModelGetsFallbackPrefixToReachMinimumLength() {
        assertEquals("EmbyPlayerTV-7K2Q", NodeNames.suggest("TV", "7K2Q"))
        assertEquals("EmbyPlayer-7K2Q", NodeNames.suggest("", "7K2Q"))
        assertTrue(NodeNames.suggest("", "7K2Q").length >= NodeNames.MIN_LENGTH)
    }

    @Test
    fun sanitizeKeepsOnlyAllowedCharacters() {
        assertEquals("SmartTV2023", NodeNames.sanitize(" Smart TV / 2023 "))
        assertEquals("", NodeNames.sanitize("---"))
        assertEquals(24, NodeNames.sanitize("x".repeat(60)).length)
    }

    @Test
    fun randomSuffixHasFourUnambiguousCharacters() {
        repeat(100) {
            val suffix = NodeNames.randomSuffix()
            assertEquals(4, suffix.length)
            assertFalse(suffix.any { it in "IO01" })
        }
    }
}
