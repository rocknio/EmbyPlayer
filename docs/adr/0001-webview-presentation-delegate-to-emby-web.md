# 0001: 播放层委托 Emby 网页端，不自建播放器

**Status**: accepted

App 只自研隧道层（OpenP2P 打通 + 隧道就绪判定）；媒体浏览、播放、转码协商、字幕全部委托给 Emby 4.10 网页端，以应用内全屏 WebView（观看模式）呈现。原规划的 M2 媒体库浏览与 M3 原生播放器（media_kit + 自写 Emby API 客户端）砍掉。

理由：Emby 网页端免费解决了 M3 遗留的全部字幕缺口（PGS 烧录、外挂字幕、切轨、转码下换轨）与 DeviceProfile 的三个坑；自建播放器唯一可能赢的是 HDR 直放观感——WebView 下未验证，列为验收项，观感劣化可接受（完全自用）。项目的存在价值本就是"单 App 一键打通隧道并进入观看"，砍掉播放层后此价值完整保留。

## Considered Options

- **原生播放器（media_kit）**：直放 4K HDR10 已验证可行，但字幕七缺口、转码协商坑全要自己补，维护面巨大。
- **官方 Emby App + 官方 OpenP2P App**：零开发，但丢掉"单 App 一键连"的存在价值。
- **Chrome Custom Tabs / 外部浏览器**：能用，但打断"隧道就绪→自动进入观看"的单一路径。

## Consequences

- `media_kit` 三包、`emby_client`/`device_profile`/`transcode_guard` 待真机验收通过后删除（验收前保留以便回退）。
- `path_provider_android` 2.2.12 锁定与 Impeller 关闭均为 media_kit 黑屏而设，删码时一并重新评估。
- 明确不做：锁屏/后台音频、登录态自动注入、观看中隧道心跳。会话级隧道（划掉 App 即断）是接受的约束。
