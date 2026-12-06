import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dev_config.dart';
import '../../core/settings/app_settings.dart';
import '../../providers.dart';
import '../connection/link_status.dart';
import '../dev/validation_page.dart';
import '../widgets.dart';
import 'network_form.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('退出登录？'),
        content: const Text('退出后要重新输入 Emby 的用户名和密码。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await ref.read(appSettingsProvider.notifier).saveAccount(null);
  }

  Future<void> _saveNetwork(
    BuildContext context,
    WidgetRef ref,
    HomeNetworkSettings network,
  ) async {
    await saveNetwork(ref, network);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已保存，正在按新设置连接')));
  }

  /// 打开技术验证页。它自己管节点，所以进去之前把外壳的节点停掉，回来再拉起。
  Future<void> _openValidation(BuildContext context, WidgetRef ref) async {
    final nodes = ref.read(nodeManagerProvider.notifier);
    final mode = ref.read(validationModeProvider.notifier);
    mode.set(true);
    await nodes.stop();
    if (!context.mounted) {
      mode.set(false);
      return;
    }
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const ValidationPage()));
    mode.set(false);
    await nodes.onAppResumed();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider);
    final node = ref.watch(nodeManagerProvider);
    final account = settings.account;
    // 新的在前
    final events = node.events.reversed.toList(growable: false);
    final muted = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      // 内容只有几张卡片，一次全建出来；惰性列表对这种高度悬殊的内容估不准可滚动范围
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InsetSectionCard(
              title: '账号',
              child: Column(
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(
                      child: Icon(Icons.person_outline, size: 20),
                    ),
                    title: Text(account?.userName ?? '未登录'),
                    subtitle: Text(
                      account == null || account.serverName.isEmpty
                          ? 'Emby'
                          : '${account.serverName} · Emby',
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: account == null
                        ? null
                        : TextButton.icon(
                            onPressed: () => _logout(context, ref),
                            icon: const Icon(Icons.logout, size: 18),
                            label: const Text('退出登录'),
                          ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            InsetSectionCard(
              title: '家里网络',
              subtitle: 'OpenP2P 节点这一侧的参数。保存后节点会按新设置重启。',
              child: NetworkSettingsForm(
                onSaved: (network) => _saveNetwork(context, ref, network),
              ),
            ),
            const SizedBox(height: 16),
            const LinkStatusCard(showAddress: true),
            const SizedBox(height: 16),
            InsetSectionCard(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: ExpansionTile(
                title: const Text('最近事件'),
                subtitle: Text(events.isEmpty ? '还没有事件' : '节点日志里读出来的，最新的在前'),
                children: [
                  if (events.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Text('节点启动之后这里会有记录。', style: muted),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final event in events.take(15))
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: SelectableText(event, style: muted),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            InsetSectionCard(
              title: '关于',
              child: Column(
                children: [
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('版本'),
                    trailing: Text('0.1.0 · M1 连接层'),
                  ),
                  if (DevConfig.hasOpenP2pToken)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.science_outlined),
                      title: const Text('技术验证'),
                      subtitle: const Text('脚本化回归用的验证页。进入时节点会先停掉，回来再启动'),
                      onTap: () => _openValidation(context, ref),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
