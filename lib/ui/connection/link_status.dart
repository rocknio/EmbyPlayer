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
String linkTitle(LinkState link, OpenP2PNodeStatus node) =>
    switch (link.phase) {
      LinkPhase.idle || LinkPhase.connecting => '正在连接',
      LinkPhase.offline => '连不上家里服务器',
      LinkPhase.online => switch (link.path) {
        HomePath.lan => '局域网',
        HomePath.tunnel => [
          '隧道',
          tunnelPathLabel(node),
        ].where((part) => part.isNotEmpty).join(' · '),
        null => '已连接',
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

/// 连接状态卡：现在走哪条路、通不通、节点在干什么。首页、设置页、配置向导共用。
class LinkStatusCard extends ConsumerWidget {
  const LinkStatusCard({super.key, this.showAddress = false});

  /// 在线时顺便显示服务器地址（设置页里排查用）。
  final bool showAddress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final link = ref.watch(homeLinkProvider);
    final node = ref.watch(nodeManagerProvider);
    final network = ref.watch(appSettingsProvider.select((s) => s.network));
    final theme = Theme.of(context);
    final online = link.isOnline;
    final server = link.server;

    return InsetSectionCard(
      title: '家里服务器',
      trailing: IconButton(
        tooltip: '重新连接',
        onPressed: () => ref.read(homeLinkProvider.notifier).refresh(),
        icon: const Icon(Icons.refresh),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ToneBadge(
                label: linkTitle(link, node.status),
                tone: linkTone(link, node.status),
                icon: switch (link.phase) {
                  LinkPhase.idle || LinkPhase.connecting => Icons.sync,
                  LinkPhase.offline => Icons.error_outline,
                  LinkPhase.online => null,
                },
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  online ? (server?.serverName ?? 'Emby') : 'Emby',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (link.latencyMs case final int ms when online)
                Text(
                  '$ms ms',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppPalette.muted,
                  ),
                ),
            ],
          ),
          if (online) ...[
            const SizedBox(height: 8),
            Text(
              [
                if (server?.version case final String version) 'Emby $version',
                if (showAddress) link.base!.authority,
              ].join(' · '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppPalette.muted,
              ),
            ),
          ] else if (link.detail.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              link.detail,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppPalette.muted,
              ),
            ),
          ],
          const SizedBox(height: 10),
          LabeledValue(label: '节点', value: nodeLine(node)),
          if (!network.hasToken) ...[
            const SizedBox(height: 6),
            Text(
              '没有配置 OpenP2P：只能在家里局域网用，出了门连不上。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppPalette.warn,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
