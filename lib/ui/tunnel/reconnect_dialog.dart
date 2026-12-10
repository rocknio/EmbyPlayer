/// 重连弹窗：链路断开后的统一处理——不管是怎么断的（冷启动没连上、使用中真断开、
/// 退后台久了节点自停后回到前台），只要链路处于断开重连（`LinkState.isReconnecting`）
/// 就盖在整个 App 上层展示四步 stepper 并挡住操作。连通后自动关闭；确定连不上
/// （节点报错 / 对端下线）或等待超时，给出「重试 / 去设置 / 取消」。
///
/// 没配置 OpenP2P（只在家里局域网用）时不弹：出了门连不上是预期行为，
/// 连接页会把原因说清楚。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/connection/home_link.dart';
import '../../core/connection/node_manager.dart';
import '../../providers.dart';
import '../app_theme.dart';
import '../settings/settings_page.dart';
import 'tunnel_stage_bar.dart';

/// 挂在 `MaterialApp.builder` 上（Navigator 外层）：监听链路状态，断开时从根导航器
/// 弹出弹窗，连通（或不再是断开重连）后关闭。
///
/// 用模态路由而不是在 builder 里叠一层：模态路由天然挡住所有页面、底栏和返回键；
/// 弹出时指针随退场动画一起放行——连上的那一刻用户就能操作，弹窗只是淡出。
class TunnelReconnectHost extends ConsumerStatefulWidget {
  const TunnelReconnectHost({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  /// 根导航器的钥匙：builder 的 context 在 Navigator 之上拿不到它，由 `App` 递进来。
  final GlobalKey<NavigatorState> navigatorKey;

  final Widget child;

  @override
  ConsumerState<TunnelReconnectHost> createState() =>
      _TunnelReconnectHostState();
}

class _TunnelReconnectHostState extends ConsumerState<TunnelReconnectHost> {
  /// 弹窗对应的那一轮断开的编号（`LinkState.reconnectRound`）；0 = 没有弹窗。
  int _openFor = 0;

  /// 用户点过「取消」的那一轮：同一次断开不再弹（下次再断开是新的一轮）。
  int _dismissed = 0;

  /// 正在显示的弹窗路由（含退场动画期间）；null = 没有弹窗。
  /// 记下它是为了精确地关掉这一条，而不是「弹掉栈顶」——栈顶不一定是它。
  Route<void>? _route;

  @override
  Widget build(BuildContext context) {
    final link = ref.watch(homeLinkProvider);
    final settings = ref.watch(appSettingsProvider);
    final round = link.reconnectRound;
    // 技术验证页自己管节点，别用弹窗盖它；没配 OpenP2P 也不弹（出门连不上是预期）
    final blocking =
        link.isReconnecting &&
        settings.isSetUp &&
        settings.network.hasToken &&
        !ref.watch(validationModeProvider);
    if (blocking && round != _dismissed) {
      if (_openFor == 0) {
        _openFor = round;
        _postFrame(_open);
      } else {
        // 弹窗开着时又断了一轮（多半是退后台再回来）：换了一轮，弹窗内容自己跟进
        _openFor = round;
      }
    } else if (_openFor != 0 && !link.isReconnecting) {
      _postFrame(_close);
    }
    return widget.child;
  }

  /// 推 / 弹路由不能发生在 build 里，挪到本帧结束后。
  void _postFrame(VoidCallback action) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) action();
    });
  }

  void _open() {
    final context = widget.navigatorKey.currentContext;
    final navigator = widget.navigatorKey.currentState;
    final round = _openFor;
    if (context == null || navigator == null || round == 0 || _route != null) {
      return;
    }
    final route = DialogRoute<void>(
      context: context,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      barrierDismissible: false,
      // 遮罩深到不透出下层：下层这会儿写着「连不上家里服务器」，
      // 透过弹窗看见它，等于同时读到一个失败、一个进行中
      barrierColor: context.palette.scrim,
      builder: (_) => TunnelReconnectDialog(
        round: round,
        onCancel: _cancel,
        onOpenSettings: () => _cancel(openSettings: true),
      ),
    );
    _route = route;
    navigator.push(route).whenComplete(() {
      if (!mounted) return;
      if (identical(_route, route)) _route = null;
      // 只在它还是「当前这轮」时清零，免得误清掉退场动画期间新开的那一轮
      if (_openFor == round) _openFor = 0;
      // 退场动画期间又断了一轮（极少见）：现在把它弹出来
      if (_openFor != 0) _postFrame(_open);
    });
  }

  void _close() {
    if (_openFor == 0) return;
    final route = _route;
    final navigator = widget.navigatorKey.currentState;
    // 先清零再关：退场动画期间再来的关闭请求不会重复落到导航器上
    _openFor = 0;
    if (route == null || navigator == null) return;
    if (route.isCurrent) {
      // 弹窗就是栈顶：带着退场动画弹掉，连上的那一刻下面已经能点了
      navigator.pop();
    } else {
      // 上面还压着别的页面：pop 会弹掉那一页，只能把弹窗本身移除
      navigator.removeRoute(route);
    }
  }

  /// 用户放弃等待：记住这一轮不再弹，关掉弹窗（链路与节点巡检照常在后台自动重试）。
  /// [openSettings]：连不上多半是配置的事，关掉弹窗后直接进设置页。
  void _cancel({bool openSettings = false}) {
    if (_openFor != 0) _dismissed = _openFor;
    _close();
    if (openSettings) _postFrame(_openSettings);
  }

  void _openSettings() {
    widget.navigatorKey.currentState?.push(
      MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
    );
  }
}

/// 重连弹窗本体：连接中展示 stepper 并挡住返回键；确定失败后给出出路。
class TunnelReconnectDialog extends ConsumerStatefulWidget {
  const TunnelReconnectDialog({
    super.key,
    required this.round,
    required this.onCancel,
    required this.onOpenSettings,
  });

  /// 弹窗打开时的那一轮断开的编号（`LinkState.reconnectRound`）。
  final int round;

  /// 用户放弃等待（点了「取消」，或失败态按返回键）：宿主据此关闭弹窗并记住这一轮不再弹。
  final VoidCallback onCancel;

  /// 用户要去改配置（token、节点名填错是连不上的常见原因）：宿主关闭弹窗后进设置页。
  final VoidCallback onOpenSettings;

  @override
  ConsumerState<TunnelReconnectDialog> createState() =>
      _TunnelReconnectDialogState();
}

enum _DialogPhase { connecting, failed }

class _TunnelReconnectDialogState extends ConsumerState<TunnelReconnectDialog>
    with WidgetsBindingObserver {
  /// 等待上限：节点冷启动实测约 15 秒，弱网打洞更久，40 秒兜底。
  static const Duration reconnectTimeout = Duration(seconds: 40);

  _DialogPhase _phase = _DialogPhase.connecting;
  String _reason = '';
  Timer? _timeoutTimer;

  /// 弹窗关掉后要还原的状态栏样式：弹窗下面那一屏的明暗。
  SystemUiOverlayStyle? _restoreSystemUi;

  /// 正在跟踪的那一轮断开编号：弹窗开着时又断了一轮会换编号。
  late int _round = widget.round;

  /// 上一次看到的节点状态，也是失败判定的基线：只认相对它**新出现**的节点报错 /
  /// 对端下线为「确定失败」。点「重试」时上一次的错误还挂在状态上，得给重启留
  /// 时间——之后错误清掉又出现才算新的失败。
  NodeState _seen = const NodeState();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restartTimeout();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_restoreSystemUi != null) return;
    // 遮罩很深，弹窗开着的时候状态栏底下是暗的：图标一律用浅色。
    // 记下弹窗下面那一屏本该用的样式，关掉时还回去
    final dark = Theme.of(context).brightness == Brightness.dark;
    _restoreSystemUi =
        (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(
              systemNavigationBarIconBrightness: dark
                  ? Brightness.light
                  : Brightness.dark,
            );
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timeoutTimer?.cancel();
    if (_restoreSystemUi case final SystemUiOverlayStyle style) {
      SystemChrome.setSystemUIOverlayStyle(style);
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      // App 随后会被冻结，挂着的定时器回前台那一刻可能立刻到点、把还在重连误报成
      // 超时：先撤掉。同时记下此刻的节点状态，作为回来后新一轮重连的失败判定基线
      _timeoutTimer?.cancel();
      _seen = ref.read(nodeManagerProvider);
    } else if (state == AppLifecycleState.resumed) {
      // 回到前台重新计时（新一轮重连从现在开始）
      _restartTimeout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final link = ref.watch(homeLinkProvider);
    final node = ref.watch(nodeManagerProvider);
    final palette = context.palette;
    _reconcile(link, node);

    final Widget body = switch (_phase) {
      _DialogPhase.connecting => Padding(
        key: const ValueKey('connecting'),
        padding: const EdgeInsets.only(bottom: 16),
        child: TunnelStageProgress(
          nodeState: node,
          title: '正在建立隧道…',
          subtitle: '通常需要 10~25 秒，就绪后自动关闭',
        ),
      ),
      _DialogPhase.failed => _failedBody(context),
    };
    return PopScope(
      // 不让返回键关掉弹窗（挡操作是它的本意）；失败态按返回键等同「取消」
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _phase == _DialogPhase.failed) widget.onCancel();
      },
      child: Dialog(
        backgroundColor: palette.surface,
        // 和 App 里的卡片同一个说法：底色加一圈细描边，不靠阴影
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.sheet),
          side: BorderSide(color: palette.line),
        ),
        // 边距与 App 里其它对话框一致；再限一个最大宽度，宽屏 / 横屏下不至于摊成一条
        insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 340),
        child: Padding(
          // 左、右、上各 20；底部由两种内容各自给，统一留一个值会显得下沉
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          // 高度变化由 AnimatedSize 承担，两种内容之间淡切。卡片本身被 Dialog 居中，
          // 过渡期间让内容也居中，就不会跟着卡片缩放上下滑动
          child: AnimatedSize(
            duration: AppMotion.of(context, AppMotion.swap),
            curve: Curves.easeOutCubic,
            alignment: Alignment.center,
            child: AnimatedSwitcher(
              duration: AppMotion.of(context, AppMotion.swap),
              child: body,
            ),
          ),
        ),
      ),
    );
  }

  Widget _failedBody(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      key: const ValueKey('failed'),
      // 按钮盒子 48 高、可见下沿距盒子下沿还有 4：加起来与连接中内容的 16 留白一致
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        // Dialog 给的是有界的宽松约束：不收缩的话 Column 会撑满可用高度，卡片下方留一大片空白
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.cloud_off, size: 18, color: context.palette.bad),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '连不上家里服务器',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            _reason,
            style: theme.textTheme.bodySmall?.copyWith(
              color: context.palette.muted,
            ),
          ),
          const SizedBox(height: 12),
          // 三个出口按「重试 → 改配置 → 放弃」排；大字号下放不开就换行，不挤压
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 4,
            children: [
              FilledButton(onPressed: _retry, child: const Text('重试')),
              TextButton(
                onPressed: widget.onOpenSettings,
                child: const Text('去设置'),
              ),
              TextButton(onPressed: widget.onCancel, child: const Text('取消')),
            ],
          ),
        ],
      ),
    );
  }

  /// 把链路 / 节点状态折算成弹窗相位。在 build 里调用：只改字段、不 setState。
  void _reconcile(LinkState link, NodeState node) {
    // 连通了：宿主正在关弹窗，别在最后一帧闪出失败态
    if (!link.isReconnecting) return;
    final failure = _definiteFailure(node);
    _seen = node;
    if (link.reconnectRound != _round) {
      // 弹窗开着时又断了一轮：从头计时；停在失败态的话回到连接态（等于自动重试）
      _round = link.reconnectRound;
      _phase = _DialogPhase.connecting;
      _reason = '';
      _restartTimeout();
    }
    if (_phase != _DialogPhase.connecting) return;
    if (failure != null) {
      _timeoutTimer?.cancel();
      _phase = _DialogPhase.failed;
      _reason = failure;
    }
  }

  /// 「确定失败」：节点报错 / 对端下线，且是相对上一次看到的状态**新出现**的——
  /// 之前就挂着的不算（见 [_seen]）。报错比的是序号 [NodeState.errorSeq] 而不是文本：
  /// 重试后节点报出一模一样的错也是一次新的失败，按文本比会把它当成「旧错误还挂着」
  /// 而白等满 40 秒。没带序号的状态（序号为 0，手写构造的）退回比文本。
  String? _definiteFailure(NodeState node) {
    final error = node.lastError;
    if (error != null &&
        (node.errorSeq != _seen.errorSeq ||
            (node.errorSeq == 0 && error != _seen.lastError))) {
      return error;
    }
    if (node.status.peerOffline && !_seen.status.peerOffline) {
      return node.status.summary;
    }
    return null;
  }

  /// 等到上限也没连上：把节点侧已知的线索带出来，没有就提示检查网络。
  String _timeoutReason(NodeState node) =>
      node.lastError ??
      ((node.status.peerOffline || node.status.lastError != null)
          ? node.status.summary
          // 一行放得下的长度：长了折行后末行只剩一个字
          : '等了 ${reconnectTimeout.inSeconds} 秒仍未连通，检查网络或家里节点后重试');

  void _restartTimeout() {
    _timeoutTimer?.cancel();
    _timeoutTimer = Timer(reconnectTimeout, _onTimeout);
  }

  void _onTimeout() {
    if (!mounted || _phase != _DialogPhase.connecting) return;
    setState(() {
      _phase = _DialogPhase.failed;
      _reason = _timeoutReason(ref.read(nodeManagerProvider));
    });
  }

  /// 确保节点在跑（上次没启动成会在这里重新拉起）并立刻重探，随后重新计时。
  void _retry() {
    _seen = ref.read(nodeManagerProvider);
    setState(() {
      _phase = _DialogPhase.connecting;
      _reason = '';
    });
    _restartTimeout();
    unawaited(ref.read(nodeManagerProvider.notifier).onAppResumed());
    ref.read(homeLinkProvider.notifier).refresh(eager: true);
  }
}
