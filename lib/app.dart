import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/settings/app_settings.dart';
import 'providers.dart';
import 'ui/app_theme.dart';
import 'ui/connection/connection_page.dart';
import 'ui/dev/lab_launch.dart';
import 'ui/dev/validation_page.dart';
import 'ui/route_observer.dart';
import 'ui/setup/setup_page.dart';
import 'ui/tunnel/reconnect_dialog.dart';

/// 应用根组件：按情况选首页，并把前后台切换接到节点托管和链路上。
///
/// - 用 adb 带上了 `lab_` 参数：整个 App 就是技术验证页，节点由它自己管，外壳这套不启动。
/// - 还没走过配置向导：进向导。
/// - 其余：连接页（链路就绪后自动进入观看模式）。
class EmbyPlayerApp extends ConsumerStatefulWidget {
  const EmbyPlayerApp({super.key});

  @override
  ConsumerState<EmbyPlayerApp> createState() => _EmbyPlayerAppState();
}

/// 根导航器的钥匙：重连弹窗要盖在所有页面之上，由 MaterialApp.builder 里的
/// TunnelReconnectHost 拿它推路由（builder 的 context 在 Navigator 之上，拿不到）。
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

class _EmbyPlayerAppState extends ConsumerState<EmbyPlayerApp>
    with WidgetsBindingObserver {
  final LabLaunch _lab = LabLaunch();

  /// 读没读完启动参数。
  bool _ready = false;

  /// 这次启动是不是技术验证（带了 `lab_` 参数）。
  bool _automation = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  Future<void> _bootstrap() async {
    final args = await _lab.read();
    if (!mounted) return;
    setState(() {
      _automation = args.isNotEmpty;
      _ready = true;
    });
    if (_automation) {
      // 验证页自己管节点：外壳的节点托管和生命周期逻辑都要让开
      ref.read(validationModeProvider.notifier).set(true);
      return;
    }
    await ref.read(appSettingsProvider.notifier).ensureDeviceId();
    if (!mounted) return;
    _resume();
    // 上次退出时要是留了转码没停，连上之后补发一次停止
    unawaited(ref.read(transcodeGuardProvider).reconcileWhenOnline());
  }

  /// 回到前台（包括刚启动）：节点拉起来，链路开始保持。
  void _resume() {
    unawaited(ref.read(nodeManagerProvider.notifier).onAppResumed());
    final link = ref.read(homeLinkProvider.notifier);
    link.start();
    link.setActive(true);
  }

  void _pause() {
    ref.read(nodeManagerProvider.notifier).onAppBackgrounded();
    ref.read(homeLinkProvider.notifier).setActive(false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 还没读完启动参数，或者此刻是验证页在管：不碰节点
    if (!_ready || ref.read(validationModeProvider)) return;
    switch (state) {
      case AppLifecycleState.resumed:
        _resume();
      case AppLifecycleState.paused:
        _pause();
      default:
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Widget home;
    if (!_ready) {
      home = const SizedBox.shrink();
    } else if (_automation) {
      home = const ValidationPage();
    } else {
      final setUp = ref.watch(appSettingsProvider.select((s) => s.isSetUp));
      home = setUp ? const ConnectionPage() : const SetupPage();
    }
    // 借用别人的隧道断了：改由自己建（这条监听由根组件装配一次）
    ref.watch(tunnelFallbackProvider);
    // 深浅色：设置里选的优先，选的是跟随系统就听系统的
    final themeMode = ref.watch(appSettingsProvider.select((s) => s.themeMode));
    final dark = switch (themeMode) {
      AppThemeMode.dark => true,
      AppThemeMode.light => false,
      AppThemeMode.system =>
        MediaQuery.platformBrightnessOf(context) == Brightness.dark,
    };
    return MaterialApp(
      title: 'EmbyPlayer',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: switch (themeMode) {
        AppThemeMode.system => ThemeMode.system,
        AppThemeMode.light => ThemeMode.light,
        AppThemeMode.dark => ThemeMode.dark,
      },
      // 系统开了「减少动态效果」时深浅色直接切换，不做过渡
      themeAnimationDuration: AppMotion.of(context, AppMotion.swap),
      navigatorKey: navigatorKey,
      navigatorObservers: [routeObserver],
      // 重连弹窗挂在 Navigator 外层，用模态路由盖住所有页面（含返回键），
      // 链路断开重连时挡住操作，连通后自动关闭。
      // 外面再包一层系统栏图标的明暗：没有顶栏的页面（配置向导）也得让
      // 状态栏图标和底色对得上，不然浅色底上是一排白图标
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(
              systemNavigationBarIconBrightness: dark
                  ? Brightness.light
                  : Brightness.dark,
            ),
        child: TunnelReconnectHost(
          navigatorKey: navigatorKey,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      home: home,
    );
  }
}
