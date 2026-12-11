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
    final node = ref.watch(nodeManagerProvider);
    final themeMode = ref.watch(appSettingsProvider.select((s) => s.themeMode));
    final versionName = ref.watch(appVersionNameProvider).value;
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
              title: '家里网络',
              // 重连失败后点「去设置」就落在这张表单上：先告诉他最该查什么
              subtitle: '连不上时先核对 token 和两边的节点名。保存后节点会按新设置重启。',
              child: NetworkSettingsForm(
                onSaved: (network) => _saveNetwork(context, ref, network),
              ),
            ),
            const SizedBox(height: 16),
            // 深浅色。放在网络表单后面、诊断信息前面：改网络设置的人第一眼还是看到表单
            InsetSectionCard(
              title: '外观',
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final mode in AppThemeMode.values) ...[
                    if (mode != AppThemeMode.values.first)
                      const Divider(indent: 16),
                    ChoiceTile(
                      icon: switch (mode) {
                        AppThemeMode.system => Icons.brightness_auto_outlined,
                        AppThemeMode.light => Icons.light_mode_outlined,
                        AppThemeMode.dark => Icons.dark_mode_outlined,
                      },
                      title: mode.label,
                      subtitle: switch (mode) {
                        AppThemeMode.system => '系统切到深色模式时跟着变',
                        AppThemeMode.light => '一直是浅色',
                        AppThemeMode.dark => '一直是深色，适合夜里看片',
                      },
                      selected: themeMode == mode,
                      onTap: () => ref
                          .read(appSettingsProvider.notifier)
                          .setThemeMode(mode),
                    ),
                  ],
                ],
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
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('版本'),
                    trailing: Text('${versionName ?? '未知'} · 观看模式'),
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
