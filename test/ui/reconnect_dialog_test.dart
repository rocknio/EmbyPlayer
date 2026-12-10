import 'package:embyplayer/providers.dart';
import 'package:embyplayer/ui/app_theme.dart';
import 'package:embyplayer/ui/route_observer.dart';
import 'package:embyplayer/ui/settings/settings_page.dart';
import 'package:embyplayer/ui/tunnel/reconnect_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/home_harness.dart';

/// 挂上重连弹窗宿主的测试装配：模拟正式运行里 app.dart 的 MaterialApp 结构。
Widget Function(Widget home) withHost(
  GlobalKey<NavigatorState> key, {
  ThemeData? theme,
}) => (home) => MaterialApp(
      navigatorKey: key,
      navigatorObservers: [routeObserver],
      theme: theme ?? AppTheme.dark,
      builder: (context, child) =>
          TunnelReconnectHost(navigatorKey: key, child: child!),
      home: home,
    );

/// 已完成配置、配了 OpenP2P 的偏好。
const _configured = <String, Object>{
  'setup.done': true,
  'home.token': '1234567890123456789',
};

void main() {
  testWidgets('断开重连：弹窗盖住界面展示四步 stepper，连通后自动关闭', (tester) {
    final key = GlobalKey<NavigatorState>();
    return withHarness(
      tester,
      const Scaffold(body: Center(child: Text('主页'))),
      prefs: _configured,
      // 探测不通：冷启动节点还没起来
      app: withHost(key),
      body: (h) async {
        await h.startLink(tester);

        // 弹窗弹出，stepper 四个阶段都在
        expect(find.text('正在建立隧道…'), findsOneWidget);
        expect(find.text('启动节点'), findsOneWidget);
        expect(find.text('节点登录'), findsOneWidget);
        expect(find.text('建立隧道'), findsOneWidget);
        expect(find.text('验证连通'), findsOneWidget);
        expect(find.byType(TunnelReconnectDialog), findsOneWidget);

        // 连通：弹窗自动关闭，露出底下的页面
        h.probe.info = homeServer;
        h.container.read(homeLinkProvider.notifier).refresh();
        await settle(tester);
        expect(find.byType(TunnelReconnectDialog), findsNothing);
        expect(find.text('主页'), findsOneWidget);
      },
    );
  });

  testWidgets('取消：超时转失败后可取消，同一次断开不再弹，新断开会再弹', (tester) {
    final key = GlobalKey<NavigatorState>();
    return withHarness(
      tester,
      const Scaffold(body: Center(child: Text('主页'))),
      prefs: _configured,
      app: withHost(key),
      body: (h) async {
        await h.startLink(tester);
        // 连接中不给取消（挡操作是本意），等满上限转失败
        expect(find.text('取消'), findsNothing);
        await tester.pump(const Duration(seconds: 41));
        await settle(tester);
        expect(find.text('连不上家里服务器'), findsOneWidget);

        await tester.tap(find.text('取消'));
        await settle(tester);
        expect(find.byType(TunnelReconnectDialog), findsNothing);
        expect(find.text('主页'), findsOneWidget);

        // 还是同一轮断开（重试失败）：不再弹
        h.container.read(homeLinkProvider.notifier).refresh();
        await settle(tester);
        expect(find.byType(TunnelReconnectDialog), findsNothing);

        // 连通又断开：新一轮，再弹
        h.probe.info = homeServer;
        h.container.read(homeLinkProvider.notifier).refresh();
        await settle(tester);
        expect(find.byType(TunnelReconnectDialog), findsNothing);
        h.probe.info = null;
        h.container.read(homeLinkProvider.notifier).refresh();
        await settle(tester);
        expect(find.byType(TunnelReconnectDialog), findsOneWidget);
      },
    );
  });

  testWidgets('等满 40 秒还没连上：给出原因与「重试 / 取消」；重试回到连接中', (tester) {
    final key = GlobalKey<NavigatorState>();
    return withHarness(
      tester,
      const Scaffold(body: Center(child: Text('主页'))),
      prefs: _configured,
      app: withHost(key),
      body: (h) async {
        await h.startLink(tester);

        await tester.pump(const Duration(seconds: 41));
        await settle(tester);
        expect(find.text('连不上家里服务器'), findsOneWidget);
        expect(find.textContaining('仍未连通'), findsOneWidget);
        expect(find.text('重试'), findsOneWidget);
        expect(find.text('取消'), findsOneWidget);

        // 重试：回到连接中重新计时
        await tester.tap(find.text('重试'));
        await settle(tester);
        expect(find.text('正在建立隧道…'), findsOneWidget);
        expect(find.text('连不上家里服务器'), findsNothing);
      },
    );
  });

  testWidgets('失败态点「去设置」：关掉弹窗并打开设置页', (tester) {
    final key = GlobalKey<NavigatorState>();
    return withHarness(
      tester,
      const Scaffold(body: Center(child: Text('主页'))),
      prefs: _configured,
      app: withHost(key),
      body: (h) async {
        await h.startLink(tester);
        await tester.pump(const Duration(seconds: 41));
        await settle(tester);
        expect(find.text('去设置'), findsOneWidget);

        await tester.tap(find.text('去设置'));
        await settle(tester);
        // 弹窗收掉了，设置页压在上面；这一轮断开不再弹
        expect(find.byType(TunnelReconnectDialog), findsNothing);
        expect(find.byType(SettingsPage), findsOneWidget);

        await tester.binding.handlePopRoute();
        await settle(tester);
        expect(find.text('主页'), findsOneWidget);
        expect(find.byType(TunnelReconnectDialog), findsNothing);
      },
    );
  });

  testWidgets('没配置 OpenP2P：出门连不上不弹窗（连接页说明原因）', (tester) {
    final key = GlobalKey<NavigatorState>();
    return withHarness(
      tester,
      const Scaffold(body: Center(child: Text('主页'))),
      prefs: const {'setup.done': true},
      app: withHost(key),
      body: (h) async {
        await h.startLink(tester);
        expect(h.link.isReconnecting, isTrue);
        expect(find.byType(TunnelReconnectDialog), findsNothing);
      },
    );
  });

  testWidgets('没完成首次配置：不弹窗（向导自己管进度）', (tester) {
    final key = GlobalKey<NavigatorState>();
    return withHarness(
      tester,
      const Scaffold(body: Center(child: Text('主页'))),
      app: withHost(key),
      body: (h) async {
        await h.startLink(tester);
        expect(find.byType(TunnelReconnectDialog), findsNothing);
      },
    );
  });

  testWidgets('弹窗开着时状态栏图标切浅色（遮罩底下是暗的），关掉还原', (tester) {
    final key = GlobalKey<NavigatorState>();
    final styles = <Map<Object?, Object?>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setSystemUIOverlayStyle') {
          styles.add(call.arguments as Map<Object?, Object?>);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    return withHarness(
      tester,
      const Scaffold(body: Center(child: Text('主页'))),
      prefs: _configured,
      // 浅色主题：弹窗关掉后要还原成深色图标，才看得出「切过又还回去」
      app: withHost(key, theme: AppTheme.light),
      body: (h) async {
        await h.startLink(tester);
        expect(find.byType(TunnelReconnectDialog), findsOneWidget);
        // 弹窗在的时候：浅色图标（白字压在暗遮罩上），不跟主题走
        expect(styles.last['statusBarIconBrightness'], 'Brightness.light');

        h.probe.info = homeServer;
        h.container.read(homeLinkProvider.notifier).refresh();
        await settle(tester);
        expect(find.byType(TunnelReconnectDialog), findsNothing);
        // 关掉之后：还原成浅色主题该用的深色图标
        expect(styles.last['statusBarIconBrightness'], 'Brightness.dark');
        expect(
          styles.last['systemNavigationBarIconBrightness'],
          'Brightness.dark',
        );
      },
    );
  });
}
