import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';
import 'ui/app_theme.dart';
import 'ui/dev/lab_launch.dart';
import 'ui/dev/validation_page.dart';
import 'ui/setup/setup_page.dart';
import 'ui/shell/app_shell.dart';

/// 应用根组件：按情况选首页，并把前后台切换接到节点托管和链路上。
///
/// - 用 adb 带上了 `lab_` 参数：整个 App 就是技术验证页，节点由它自己管，外壳这套不启动。
/// - 还没登录过 Emby：进配置向导。
/// - 其余：主界面。
class EmbyPlayerApp extends ConsumerStatefulWidget {
  const EmbyPlayerApp({super.key});

  @override
  ConsumerState<EmbyPlayerApp> createState() => _EmbyPlayerAppState();
}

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
      home = setUp ? const AppShell() : const SetupPage();
    }
    return MaterialApp(
      title: 'EmbyPlayer',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      home: home,
    );
  }
}
