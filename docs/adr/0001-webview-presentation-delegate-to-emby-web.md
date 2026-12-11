# 0001: 播放层委托 Emby 网页端，不自建播放器

**Status**: accepted

App 只自研隧道层（OpenP2P 打通 + 隧道就绪判定）；媒体浏览、播放、转码协商、字幕全部委托给 Emby 4.10 网页端，以应用内全屏 WebView（观看模式）呈现。原规划的 M2 媒体库浏览与 M3 原生播放器（media_kit + 自写 Emby API 客户端）砍掉。

理由：Emby 网页端免费解决了 M3 遗留的全部字幕缺口（PGS 烧录、外挂字幕、切轨、转码下换轨）与 DeviceProfile 的三个坑；自建播放器唯一可能赢的是 HDR 直放观感——WebView 下未验证，列为验收项，观感劣化可接受（完全自用）。项目的存在价值本就是"单 App 一键打通隧道并进入观看"，砍掉播放层后此价值完整保留。

## Considered Options

- **原生播放器（media_kit）**：直放 4K HDR10 已验证可行，但字幕七缺口、转码协商坑全要自己补，维护面巨大。
- **官方 Emby App + 官方 OpenP2P App**：零开发，但丢掉"单 App 一键连"的存在价值。
- **Chrome Custom Tabs / 外部浏览器**：能用，但打断"隧道就绪→自动进入观看"的单一路径。

## Consequences

- 早期原生播放器方案已于 2026-12-11（v0.5.2 之后）删除：`media_kit` 三包、`emby_client`/`device_profile`/`transcode_guard`、播放引擎与播放请求、应用内登录表单、旧的媒体库主页，以及随之失去用途的 `EmbyAccount`、设备 Id 和「补发停止转码」。隧道层探测 Emby 用的 `EmbyPublicServerInfo` 留在 `core/connection/`；技术验证页只留局域网发现、节点、隧道三节。
- `path_provider_android` 2.2.12 锁定随 `path_provider` 依赖一起移除（它只是给播放器落临时文件用的）。
- Impeller 关闭保持不变：当初的原因（media_kit 视频纹理）已不存在，但开回 Impeller 后的表现还没在真机上看过，确认后再删清单里的那一条。
- 明确不做：锁屏/后台音频、登录态自动注入、观看中隧道心跳。会话级隧道（划掉 App 即断）是接受的约束。
