import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/connection/home_link.dart';
import '../../core/connection/node_manager.dart';
import '../../core/connection/openp2p_log_parser.dart';
import '../../providers.dart';
import '../app_theme.dart';
import '../widgets.dart';

/// 隧道那一头是直连还是中转；日志里看不出来时给空串。
///
/// 能确定的只有「直连」：打洞成功有明确的日志行。中转在 INFO 级日志里经常没有痕迹
/// （实测出现过一直走着中转、日志里却没有一行提到它），所以这里说「直连」才算直连。
String tunnelPathLabel(OpenP2PNodeStatus node) => node.directConnected
    ? '直连'
    : node.relayConnected
    ? '中转'
    : '';

/// 状态卡的标题：现在走哪条路。
String linkTitle(
  LinkState link,
  OpenP2PNodeStatus node, {
  bool shared = false,
}) => switch (link.phase) {
  LinkPhase.idle || LinkPhase.connecting => '正在连接',
  LinkPhase.offline => '连不上家里服务器',
  LinkPhase.online => switch (link.path) {
    HomePath.lan => '局域网',
    // 借用别的 App 的隧道时说「共用」：日志里读不到对方是直连还是中转
    HomePath.tunnel => [
      '隧道',
      shared ? '共用' : tunnelPathLabel(node),
    ].where((part) => part.isNotEmpty).join(' · '),
    null => '已就绪',
  },
};

Tone linkTone(LinkState link, OpenP2PNodeStatus node) {
  if (!link.isOnline) {
    return link.phase == LinkPhase.offline ? Tone.bad : Tone.neutral;
  }
  // 中转能看，但绕了一圈：提示一下不是最理想的路
  if (link.path == HomePath.tunnel && tunnelPathLabel(node) == '中转') {
    return Tone.warn;
  }
  return Tone.good;
}

/// 节点这一行怎么说。日志说不全，这只是给人参考的。
String nodeLine(NodeState node) {
  if (!node.running) {
    final error = node.lastError;
    return error == null ? '没在运行' : '没在运行：$error';
  }
  final status = node.status;
  if (status.signedIn) return status.summary;
  if (status.version == null) return '正在启动…';
  final error = status.lastError;
  return error ?? '启动中，正在探测网络和登录（约需 15 秒）';
}

/// 连接状态卡：现在走哪条路、通不通、节点在干什么。连接页、设置页共用。
///
/// [compact]：只留「走哪条路、哪台服务器、延迟」。节点行、版本、地址是排查用的，
/// 归设置页的完整卡片；连接页的主角是服务入口，状态条一行说清就够。
///
/// [showRefresh]：紧凑形态下右端的重试图标。连接页连不上时下面另有一个「重试」
/// 按钮，那时关掉它：同一屏不留两个做同一件事的入口。
class LinkStatusCard extends ConsumerWidget {
  const LinkStatusCard({
    super.key,
    this.showAddress = false,
    this.compact = false,
    this.showRefresh = true,
  });

  /// 在线时顺便显示服务器地址（设置页里排查用）。
  final bool showAddress;

  /// 紧凑形态：去掉标题行和诊断信息，连不上时仍把原因写出来。
  ///
  /// 已就绪时不套卡片，只是一行：一切正常时它不该比下面的入口更抢眼。
  final bool compact;

  final bool showRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final link = ref.watch(homeLinkProvider);
    final node = ref.watch(nodeManagerProvider);
    final shared = ref.watch(sharedTunnelProvider);
    final network = ref.watch(appSettingsProvider.select((s) => s.network));
    final theme = Theme.of(context);
    final palette = context.palette;
    final online = link.isOnline;
    final server = link.server;
    final diagnostics = !compact;
    final connecting = !online && link.phase != LinkPhase.offline;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 徽标、服务器名、延迟用 Wrap 排：平时在一行，大字号下自动折行，
        // 不会把哪个挤没
        Wrap(
          spacing: 12,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ToneBadge(
              label: linkTitle(link, node.status, shared: shared),
              tone: linkTone(link, node.status),
              icon: switch (link.phase) {
                LinkPhase.idle || LinkPhase.connecting => Icons.sync,
                LinkPhase.offline => Icons.error_outline,
                LinkPhase.online => null,
              },
            ),
            // 连不上时不认识服务器是哪台，就不写名字：徽标旁边跟个「Emby」
            // 读起来像「连不上家里服务器 Emby」
            if (online)
              Text(
                server?.serverName ?? 'Emby',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            if (link.latencyMs case final int ms when online)
              Text(
                '$ms ms',
                // 数字每次探测都会变，等宽数字免得宽度跳动
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.muted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
          ],
        ),
        if (online && diagnostics) ...[
          const SizedBox(height: 8),
          Text(
            [
              if (server?.version case final String version) 'Emby $version',
              if (showAddress) link.base!.authority,
            ].join(' · '),
            style: theme.textTheme.bodySmall?.copyWith(color: palette.muted),
          ),
        ] else if (!online &&
            link.detail.isNotEmpty &&
            // 连接中徽标已经写了「正在连接」，下面那条进度线也在动，
            // 不再把「正在连接家里服务器…」重复一遍
            !connecting) ...[
          const SizedBox(height: 8),
          Text(
            link.detail,
            style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
          ),
        ],
        if (diagnostics) ...[
          const SizedBox(height: 10),
          LabeledValue(label: '节点', value: nodeLine(node)),
          if (!network.hasToken) ...[
            const SizedBox(height: 6),
            Text(
              '没有配置 OpenP2P：只能在家里局域网用，出了门连不上。',
              style: theme.textTheme.bodySmall?.copyWith(color: palette.warn),
            ),
          ],
        ],
      ],
    );

    final refresh = !showRefresh
        ? null
        : IconButton(
            tooltip: '重试',
            onPressed: () =>
                ref.read(homeLinkProvider.notifier).refresh(eager: true),
            icon: const Icon(Icons.refresh),
          );

    if (compact) {
      // 已就绪：不套卡片，一行带过。连接中 / 连不上才用卡片把徽标和原因圈起来
      if (online) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 0, 0),
          child: Row(
            children: [
              Expanded(child: content),
              if (refresh case final Widget refresh?) refresh,
            ],
          ),
        );
      }
      return Material(
        color: palette.surface,
        shape: cardShape(palette),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: content),
              if (refresh case final Widget refresh?) refresh,
            ],
          ),
        ),
      );
    }

    return InsetSectionCard(
      title: '家里服务器',
      trailing: IconButton(
        tooltip: '重试',
        onPressed: () =>
            ref.read(homeLinkProvider.notifier).refresh(eager: true),
        icon: const Icon(Icons.refresh),
      ),
      child: content,
    );
  }
}
