<p align="center">
  <img src="assets/icon/icon.png" alt="云幕" width="104" />
</p>

# 云幕（EmbyPlayer）

自用 Android 应用：一键打通 OpenP2P 隧道，以全屏内嵌浏览器呈现家里 Emby 服务器的网页端。App 自己不实现媒体浏览与播放——那些全部交给 Emby 网页端。

## 怎么工作

打开 App 只有一条路径：**隧道就绪 → 连接页 → 观看模式**。

1. **隧道层**：App 内嵌一个 OpenP2P 节点，把家里服务器的端口转发到手机的本机端口（本地转发端口）。连接分四步——启动节点、节点登录、建立隧道、验证连通——只看节点日志里的真实信号，不预估时间。
2. **验证连通**：本地转发端口能端到端响应 Emby 请求，才算隧道就绪。
3. **观看模式**：在连接页点「Emby」或「LunaTV」，进入全屏内嵌浏览器里运行的网页端。浏览、播放、字幕都在网页里进行。

在家里 Wi-Fi 下不必绕隧道：局域网优先，App 会自动发现家里的 Emby 直接连；出了门再走隧道，回了家自动切回局域网。

## 功能

- **一键打通隧道**：内嵌 OpenP2P 节点，填一次 token 就行。节点由 App 托管，退到后台空闲 5 分钟自停，回到前台再拉起。
- **两条路回家**：在家走局域网，出门走隧道。不填 token 也能用，只是出了门连不上。
- **观看模式**：全屏内嵌浏览器运行 Emby 网页端，免点击自动播放、支持网页全屏。返回键逐级退网页，退到顶再按返回才回到连接页。
- **Emby 与 LunaTV**：家里同一台机器上的两个服务，入口平级摆放。
- **共用隧道**：和云序（[OpenListPlayer](https://github.com/rocknio/OpenListPlayer)）用同一个 token 时，谁先启动谁建隧道，另一个直接借用，不再各起一个节点。
- **初始配置向导**：只有一步要填。端口、局域网地址、节点名收在「高级设置」里，都有默认值；填到一半切走会存草稿，回来接着填。
- **重连弹窗**：链路断开重连时盖住整个界面、显示连接阶段，连通后自动关闭。
- **深色与浅色**：跟随系统，或固定一种。
- **排查信息**：设置页里有链路状态、当前地址，以及从节点日志里读出的最近事件。

## 准备

- 家里跑着 Emby，用的是它的网页端。LunaTV 可选，和 Emby 装在同一台机器上。
- 想出门也能看：一个 OpenP2P 账号的 node token（在 [openp2p.cn](https://openp2p.cn) 的节点页复制），并且家里那台机器上也跑着 OpenP2P 节点。

只在家里 Wi-Fi 用的话，第二样不用准备。

## 安装

到 [Releases](https://github.com/rocknio/EmbyPlayer/releases) 下载安装包：新的版本叫 `EmbyPlayer_release.apk`，v0.5.1 及更早的版本叫 `app-release.apk`。Android 8.0（API 26）及以上，arm64-v8a / armeabi-v7a。

从 v0.5.1 起安装包用正式发布密钥签名，之后各版本可以直接覆盖安装。v0.5.0 及更早版本是调试密钥签名的，升级到 v0.5.1 要先卸载再装。

## 使用

1. 第一次启动进初始配置向导：选「OpenP2P 内网穿透」或「只在家里局域网使用」，填 token 和家里服务器的节点名，点「保存并连接」。Emby 的登录在网页端里做，App 不要求登录。
2. 连通后停在连接页，点「Emby」或「LunaTV」进入观看模式。
3. 连不上时，连接页会写明原因并留一个「重试」；细节在设置页。

## 共用隧道

云幕和云序约定同一份转发清单，默认值如下，都可以在设置里改：

| 服务 | 家里端口 | 本机转发端口 |
| --- | --- | --- |
| Emby | 8096 | 18096 |
| LunaTV | 3000 | 13000 |
| OpenList | 5244 | 15244 |

同一个 token 下，谁先启动谁把隧道一次建好；后启动的先探测本机端口，上面已经有隧道并且服务答得上，就直接借用、不起自己的节点，状态条显示「隧道 · 共用」。借用断了会自动改由自己建；端口已被对方占着的转发本轮跳过，不争抢。

两个 App 的本机节点名要不同（OpenP2P 要求节点名唯一）。向导会按设备型号自动生成，一般不用改。

## 已知边界

- 隧道是会话级的：App 被划掉，隧道就断。
- OpenP2P 是互助网络，你的节点也会替别人中转流量；共享多少带宽可以在设置里调。
- 不做锁屏与后台音频、登录态自动注入、观看中的隧道心跳。取舍记录见 [ADR 0001](docs/adr/0001-webview-presentation-delegate-to-emby-web.md)。

## 从源码构建

需要 Flutter（项目在 3.50.1 上开发）、JDK 17 和 Android SDK。OpenP2P 节点引擎的 AAR 在仓库里（`packages/openp2p_android/android/repo`），不用另外下载。

```sh
flutter pub get
flutter run                   # 调试构建
flutter test                  # 测试
flutter build apk --release   # 正式包，需要发布签名，见下一节
```

正式包是 `build/app/outputs/flutter-apk/EmbyPlayer_release.apk`。同目录的 `app-release.apk` 内容相同，是 Flutter 工具要求保留的原名，构建命令打印的也是它。

## 发布签名

release 安装包用一把长期保管的发布密钥签名，不用 Android 调试密钥——调试密钥每台机器各不相同，换一台机器出的包就覆盖不了已装的版本。

密钥不在仓库里（仓库是公开的），放在仓库之外，两处任选其一：

- `~/.keystores/embyplayer/`：目录可在机器之间整体搬动，内有 `embyplayer-release.jks` 和 `key.properties`
- `android/key.properties`：`storeFile` 写相对它自己的路径

找不到 `key.properties` 时 release 构建会直接报错，不会退回调试签名。密钥丢了就再也不能给已装的版本发更新，务必另存备份；口令在 `key.properties` 里。

## 代码结构

```
lib/core/connection/       隧道层：节点托管、节点日志解析、连接阶段、选路（局域网 / 隧道）、共用隧道探测
lib/core/settings/         设置的落盘
lib/ui/                    连接页、观看模式、初始配置向导、重连弹窗、设置
packages/openp2p_android/  内嵌 OpenP2P 节点的 Flutter 插件（含 AAR）
docs/adr/                  方案取舍记录
tool/make_app_icon.py      生成 App 图标
CONTEXT.md                 术语表，界面文案和代码命名都以它为准
```

仓库里还留着早期原生播放器方案（media_kit，以及 `lib/core/emby`、`lib/player` 等）的代码，等真机验收通过后清理，见 [ADR 0001](docs/adr/0001-webview-presentation-delegate-to-emby-web.md)。
