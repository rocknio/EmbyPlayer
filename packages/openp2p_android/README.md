# openp2p_android

内嵌 OpenP2P 节点的 Flutter 插件（仅 Android），让 App 不依赖官方 OpenP2P App 就能建立
「本机端口 → 家里节点」的隧道。

## 组成

- `android/repo/`：本地 Maven 仓库，里面只有 OpenP2P 官方 gomobile 产物 **v3.25.11**（MIT），
  取自 <https://github.com/openp2p-cn/OpenP2P/releases>，
  sha256 `ec220a87256e1cdd28982d4235e93bbee9875b36bbcda8cff546143224f78e55`。
  同目录的 `.pom` 是手写的最小 POM（该产物不传递任何依赖）。
- `OpenP2PNodeService`：在独立进程 `:openp2p` 里调用 `Openp2p.runAsModule()` 托管节点，是前台服务。
- `OpenP2PNodeController`：主进程侧写 `config.json` 并启停上面的 Service。
- Dart 侧入口：`OpenP2PNode` / `OpenP2PNodeConfig` / `MethodChannelOpenP2PNode`。

## 接入时注意

Android 库模块不能直接依赖本地 `.aar` 文件（AGP 报
`Direct local .aar file dependencies are not supported when building an AAR`），
所以 AAR 以本地 Maven 仓库的形式引入。**使用本插件的 App 必须在自己的根 `build.gradle.kts`
里也声明这个仓库**，否则解析插件的传递依赖时找不到 `cn.openp2p:openp2p`：

```kotlin
allprojects {
    repositories {
        google()
        mavenCentral()
        maven {
            name = "openp2pLocal"
            url = uri(File(rootDir, "../packages/openp2p_android/android/repo").canonicalPath)
        }
    }
}
```

## 使用

```dart
final node = MethodChannelOpenP2PNode();
final handle = await node.start(OpenP2PNodeConfig(
  token: token,                    // 账号级 node token
  nodeName: 'RedmiNote14Pro-7K2Q', // 8–31 字符，全网唯一
  forward: OpenP2PForward(srcPort: 18096, peerNode: 'NeoSong.Mini', dstPort: 8096),
  shareBandwidthMbps: 10,          // 0 = 不共享带宽
));
// 之后：读 handle.logFilePath 解析连接状态；探测 http://127.0.0.1:18096 是否真的可用
await node.stop();
```

## 节点日志

OpenP2P 没有可编程的状态接口，登录、直连 / 中转、监听端口这些信息只能从
`handle.logFilePath` 里读。日志每行的样子（OpenP2P 3.25.x，已在 macOS 上用同一份配置实跑确认）：

```
2026/12/05 15:37:41.872473 81315 INFO login ok. user=<账号>, node=<本机节点名>
2026/12/05 15:37:42.882028 81315 INFO addApp emby to <目标节点>:127.0.0.1:8096 start
2026/12/05 15:37:42.918152 81315 INFO appid:<id> checkDirectTunnel detect peer <目标节点> disconnect, reconnecting the 1 times...
2026/12/05 15:37:42.988045 81315 INFO try Intranet
2026/12/05 15:37:46.021917 81315 INFO intranet TCP connection ok
2026/12/05 15:37:46.022366 81315 INFO appid:<id> LISTEN ON PORT tcp:18096 START
```

- 看到 `LISTEN ON PORT tcp:<端口> START` 才说明转发端口真的在监听（隧道没建好时端口不存在）。
- 直连和中转的区别只在前面那行是 `checkDirectTunnel` 还是 `checkRelayTunnel`；
  连接成功那行可能是 `intranet TCP connection ok`、`quic connection ok` 等。
- 实测从启动到端口就绪约 16–17 秒，其中约 11 秒耗在节点自己的公网 / IPv6 探测超时上，
  App 应尽早启动节点，不要让用户等。
- 日志里不出现 token（DEBUG 级别也确认过），但 token 会明文写在 `<baseDir>/config.json` 里。

解析这些日志的实现放在 App 侧（`lib/core/connection/openp2p_log_parser.dart`），并带真实日志的单测。

## 必须知道的限制（来自对 OpenP2P 源码的核对）

- **只能在应用处于前台时调用 `start`**：节点是前台服务，Android 12 起系统拒绝从后台启动它（抛 `background_start`）。
- **节点必须是前台服务**：普通的后台服务在 App 退到后台约 1 分钟后就被系统以「app idle」停掉，隧道随之消失
  （HyperOS / Android 16 真机实测）。插件的清单里已声明 `foregroundServiceType="specialUse"`、
  `FOREGROUND_SERVICE_SPECIAL_USE` 和 `POST_NOTIFICATIONS` 权限，运行时会挂一条常驻通知。
  `POST_NOTIFICATIONS` 没授权时通知不显示，但服务照常进入前台。被系统杀掉后靠 `START_STICKY` 拉回。
- **转发规则没有运行时接口**：`config.json` 必须在节点启动前写好，改规则等于重启节点。
  每条规则都要带 `"Enabled": 1`，否则节点会跳过它。
- **`Openp2p.stop()` 就是 `os.Exit(0)`**，另有几条路径也会直接结束进程，所以节点必须独占一个进程。
- **状态拿不到**：只有 `P2PNetwork.connect(ms)` 能判断信令心跳；「是否直连 / 是否中转」只能解析日志。
- **转发端口「可连」不等于可用**：隧道没建好时本地端口根本没在监听；隧道中途不可用时已接入的连接会挂起。
  经隧道的请求必须自带超时和重试，也不要用高频连接去轮询状态。
- `runAsModule` 的 `logLevel` 参数无效，日志级别取 `config.json` 的 `LogLevel`（0 = DEBUG … 3 = ERROR）。
- 官方 AAR 的 `libgojni.so` 是 4KB 页对齐，不兼容 16KB 页设备；现有手机和电视不受影响。

## 测试

```sh
flutter test   # 本目录下：Dart 侧配置校验 + 通道两端参数形状的约定
# Kotlin 侧 config.json 生成、节点名、通道参数解析。
# 插件自己没有 gradlew，要从使用它的 App 的 android 目录运行：
cd <app>/android && ./gradlew :openp2p_android:testDebugUnitTest
```

通道两端的参数形状各有测试守着（Dart 的 `method_channel_openp2p_node_test.dart`、Kotlin 的
`fromMethodCallParsesDartShape`）：`start` 的参数就是平铺的配置 Map，不包一层 `config`。
这个约定曾经两端不一致，各自的单测都发现不了，直到真机上一点「启动节点」就报 `config 不能为空`。
