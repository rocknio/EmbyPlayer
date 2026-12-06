import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../providers.dart';
import '../app_theme.dart';
import '../connection/link_status.dart';
import '../settings/network_form.dart';
import '../widgets.dart';
import 'emby_login_form.dart';

/// 首次启动的配置向导：① 连接家里服务器（OpenP2P）→ ② 登录 Emby。
///
/// 登录过就算配置完成，之后直接进主界面（要改设置去设置页）。
class SetupPage extends ConsumerStatefulWidget {
  const SetupPage({super.key});

  @override
  ConsumerState<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends ConsumerState<SetupPage> {
  Future<void> _save(HomeNetworkSettings network) async {
    await saveNetwork(ref, network);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已保存。节点第一次启动大约要 15 秒，状态见下方')));
  }

  @override
  Widget build(BuildContext context) {
    final link = ref.watch(homeLinkProvider);
    final online = link.isOnline;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('首次配置')),
      // 内容只有几张卡片，一次全建出来；惰性列表对这种高度悬殊的内容估不准可滚动范围
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '两步就能用：先让这台设备连上家里的服务器，再登录 Emby。',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppPalette.muted,
              ),
            ),
            const SizedBox(height: 16),
            InsetSectionCard(
              title: '1. 连接家里服务器',
              subtitle:
                  'OpenP2P 的信息登录 openp2p.cn 在「节点」页能看到。'
                  '只在家里 Wi-Fi 里用的话，token 可以留空。',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  NetworkSettingsForm(saveLabel: '保存并连接', onSaved: _save),
                  const SizedBox(height: 20),
                  // 状态是实时的：保存之后能看着节点从「正在启动」走到「隧道 · 直连」
                  const LinkStatusCard(),
                ],
              ),
            ),
            const SizedBox(height: 16),
            InsetSectionCard(
              title: '2. 登录 Emby',
              subtitle: online
                  ? '已连上「${link.server?.serverName ?? '家里服务器'}」，用你的 Emby 账号登录。'
                  : '连上家里服务器之后才能登录。节点第一次启动大约要 15 秒。',
              child: online
                  ? const EmbyLoginForm()
                  : Text(
                      link.detail.isEmpty ? '正在连接…' : link.detail,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: AppPalette.muted,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
