import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/connection/home_link.dart';
import '../../core/settings/app_settings.dart';
import '../../providers.dart';
import '../app_theme.dart';
import '../route_observer.dart';
import '../settings/settings_page.dart';
import 'link_status.dart';
import '../viewing/viewing_page.dart';

/// 连接页：隧道建立进度的展示，也是进入观看模式的唯一入口。
///
/// 链路就绪（局域网或隧道任一条通了）就自动进入观看模式；断线恢复也一样。
/// 链路断开重连时整个 App 被 `TunnelReconnectHost` 的弹窗盖住，弹窗连通关闭后
/// 这里补上自动进入。用户从观看模式退回来时停留在这里，点按钮随时再进。
///
/// 家里同一台机器上跑着两个服务：Emby 和 LunaTV，入口平级摆放。
class ConnectionPage extends ConsumerStatefulWidget {
  const ConnectionPage({super.key});

  @override
  ConsumerState<ConnectionPage> createState() => _ConnectionPageState();
}

/// 观看模式的去处：家里服务器上的两个网页端服务。
enum ViewTarget { emby, luna }

extension on ViewTarget {
  /// 显示名、图标、一句话说明：入口卡片和观看模式的文案都从这里取。
  String get title => switch (this) {
    ViewTarget.emby => 'Emby',
    ViewTarget.luna => 'LunaTV',
  };

  IconData get icon => switch (this) {
    ViewTarget.emby => Icons.live_tv_outlined,
    ViewTarget.luna => Icons.local_movies_outlined,
  };

  String get description => switch (this) {
    ViewTarget.emby => '家庭影库',
    ViewTarget.luna => '聚合观影',
  };
}

class _ConnectionPageState extends ConsumerState<ConnectionPage>
    with RouteAware {
  /// 这一轮在线里已经自动进过观看模式没有。断线时清掉，恢复后才会再自动进。
  bool _autoEntered = false;

  /// 本次会话里上次进的是哪个服务；自动进入时接着上次的进。冷启动默认 Emby。
  ViewTarget _lastTarget = ViewTarget.emby;

  @override
  void initState() {
    super.initState();
    // 挂上来时就已经在线（比如在家直连）：直接进观看模式
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(homeLinkProvider).isOnline) _autoEnter();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) routeObserver.subscribe(this, route);
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    super.dispose();
  }

  /// 盖在上面的路由（重连弹窗、设置页、观看模式）退掉了：要是这轮还没自动进过
  /// 观看模式而且现在在线，补上——重连弹窗连通关闭后走的就是这条路。
  ///
  /// 不能在这里直接 push：didPopNext 是在上一条路由的 pop 过程（导航器历史
  /// 刷新）里同步调进来的，此刻再 push 属于重入，会把正在退场的弹窗路由卡在
  /// 半路——退不干净也挡住后面的路由。挪到本帧结束后再做。
  @override
  void didPopNext() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _autoEnter();
    });
  }

  @override
  Widget build(BuildContext context) {
    // 就绪的边沿：自动进入。这里只能写在 build 里（Riverpod 管订阅）。
    ref.listen(homeLinkProvider.select((s) => s.isOnline), (previous, online) {
      if (online) {
        _autoEnter();
      } else {
        _autoEntered = false;
      }
    });
    final link = ref.watch(homeLinkProvider);
    // 连不上时卡片下面有一个「重试」按钮，状态条里就不再放重试图标
    final offline = !link.isOnline && link.phase == LinkPhase.offline;

    return Scaffold(
      appBar: AppBar(
        title: const Text('EmbyPlayer'),
        actions: [
          IconButton(
            tooltip: '设置',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
            ),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            // 和下面的入口卡片同一条边
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
            // 这页的主角是服务入口：状态收成一行，排查信息去设置页看完整的
            child: LinkStatusCard(compact: true, showRefresh: !offline),
          ),
          // 连接中只留这一条动的线；徽标、按钮都不再各转各的
          if (!link.isOnline && link.phase != LinkPhase.offline) ...[
            const SizedBox(height: 12),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          ],
          // 放得下就竖向居中；矮屏 / 大字号放不下就滚动，不挤出去
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: _ServiceTile(
                                  target: ViewTarget.emby,
                                  enabled: link.isOnline,
                                  onTap: () => _enter(ViewTarget.emby),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _ServiceTile(
                                  target: ViewTarget.luna,
                                  enabled: link.isOnline,
                                  onTap: () => _enter(ViewTarget.luna),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                        _underEntries(link),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 服务卡片下面那一块：就绪时一句说明，连不上时给重试，连接中什么都不放。
  Widget _underEntries(LinkState link) {
    final theme = Theme.of(context);
    if (link.isOnline) {
      return Text(
        '浏览、播放和字幕都在网页端里进行',
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall?.copyWith(
          color: context.palette.muted,
        ),
      );
    }
    if (link.phase != LinkPhase.offline) return const SizedBox.shrink();
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
      icon: const Icon(Icons.refresh, size: 20),
      label: const Text('重试'),
      onPressed: () => ref.read(homeLinkProvider.notifier).refresh(eager: true),
    );
  }

  /// 隧道就绪 → 自动进入观看（唯一路径）。连接页不在台前（比如正开着设置页）
  /// 时不抢导航，用户回来后自己点按钮。
  void _autoEnter() {
    if (_autoEntered) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _autoEntered = true;
    _enter(_lastTarget);
  }

  /// 某个服务的观看地址：跟当前选路同一条路。
  ///
  /// 局域网时两个服务同机不同端口（拿 Emby 的地址换个端口）；
  /// 隧道时各走各的本机转发端口。
  Uri? _baseFor(
    ViewTarget target,
    LinkState link,
    HomeNetworkSettings network,
  ) {
    final base = link.base;
    if (base == null) return null;
    return switch (target) {
      ViewTarget.emby => base,
      // 家里 LunaTV 与 Emby 同一台机器：局域网地址同主机、端口换 LunaTV 的
      ViewTarget.luna =>
        link.path == HomePath.lan
            ? base.replace(port: network.lunaPort)
            : network.lunaTunnelBase,
    };
  }

  void _enter(ViewTarget target) {
    final link = ref.read(homeLinkProvider);
    final base = _baseFor(target, link, ref.read(appSettingsProvider).network);
    if (base == null) return;
    _lastTarget = target;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => ViewingPage(base: base, title: target.title),
      ),
    );
  }
}

/// 服务入口卡片：连接页的两个一级入口。
///
/// 这页的主角：图标、名字、一句说明，底下带一行「进入观看」的指引——
/// 它们是按钮，不是装饰，得让人一眼看出可以点、点了去哪。
///
/// 没就绪时变暗、不响应点击——看起来能点却没反应比变暗更糟。
class _ServiceTile extends StatelessWidget {
  const _ServiceTile({
    required this.target,
    required this.enabled,
    required this.onTap,
  });

  final ViewTarget target;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = context.palette;
    return Semantics(
      button: true,
      enabled: enabled,
      label: '${target.title}，${target.description}',
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: Opacity(
        // 禁用态的既定减弱幅度（0.38–0.5）
        opacity: enabled ? 1 : 0.4,
        child: Material(
          color: palette.surface,
          shape: cardShape(palette),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? onTap : null,
            // 图标在上、名字和指引贴底，中间留白：入口像一扇门，不是一张小卡片。
            // 只给最小高度：大字号下内容更高就跟着长，不裁
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 216),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: palette.accentSoft,
                        borderRadius: BorderRadius.circular(AppRadius.control),
                      ),
                      child: Icon(target.icon, size: 28, color: palette.accent),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          target.title,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          target.description,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: palette.muted,
                          ),
                        ),
                        const SizedBox(height: 16),
                        // 指引：这是去哪的入口，和向导主按钮用同一个箭头
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // 大字号下卡片放不下一行：文字折行，不挤出去
                            Flexible(
                              child: Text(
                                '进入观看',
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: palette.accent,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.chevron_right,
                              size: 18,
                              color: palette.accent,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
