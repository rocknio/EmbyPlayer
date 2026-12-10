import 'package:embyplayer/providers.dart';
import 'package:embyplayer/ui/app_theme.dart';
import 'package:embyplayer/ui/connection/connection_page.dart';
import 'package:embyplayer/ui/route_observer.dart';
import 'package:embyplayer/ui/settings/settings_page.dart';
import 'package:embyplayer/ui/setup/setup_page.dart';
import 'package:embyplayer/ui/tunnel/reconnect_dialog.dart';
import 'package:embyplayer/ui/tunnel/tunnel_stage_bar.dart';
import 'package:embyplayer/ui/viewing/viewing_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../support/home_harness.dart';

/// 最小尺寸的屏幕（360×640）+ 系统最大字号（2 倍）把各页面过一遍。
/// 布局溢出在测试里会直接抛异常，所以用例能走完就说明没被挤爆。
class _FakeWebView implements ViewingWebView {
  _FakeWebView(this.base, this.callbacks);

  final Uri base;
  final ViewingWebViewCallbacks callbacks;

  @override
  Widget build(BuildContext context) =>
      const ColoredBox(key: Key('fake-webview'), color: Color(0xFF221E1A));

  @override
  Future<bool> canGoBack() async => false;

  @override
  Future<String?> currentUrl() async => null;

  @override
  Future<void> goBack() async {}

  @override
  Future<void> reload() async {}

  @override
  Future<void> exitFullscreen() async {}

  @override
  void dispose() {}
}

/// 最近一次建出来的假 WebView：用例靠它回调「加载完 / 打不开」。
late _FakeWebView _lastWebView;

final List<Override> _fakeWebView = [
  viewingWebViewFactoryProvider.overrideWithValue(
    (base, callbacks) => _lastWebView = _FakeWebView(base, callbacks),
  ),
];

const _configured = <String, Object>{
  'setup.done': true,
  'home.token': '1234567890123456789',
};

/// 把字号放大到 2 倍再交给 [child]。
Widget _largeText(Widget child) => Builder(
  builder: (context) => MediaQuery(
    data:
        (MediaQuery.maybeOf(context) ??
                MediaQueryData(size: const Size(360, 640)))
            .copyWith(textScaler: const TextScaler.linear(2)),
    child: child,
  ),
);

Future<void> _smallScreen(WidgetTester tester) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('连接页与观看模式（加载中、打不开）：小屏大字号不溢出', (tester) async {
    await _smallScreen(tester);
    return withHarness(
      tester,
      _largeText(const ConnectionPage()),
      prefs: _configured,
      overrides: _fakeWebView,
      body: (h) async {
        // 连不上：状态条里「连不上家里服务器」被放大一倍，要能折行
        await h.startLink(tester);
        expect(find.text('重试'), findsOneWidget);

        // 连上：自动进观看模式，加载遮罩带着取消按钮
        h.probe.info = homeServer;
        h.container.read(homeLinkProvider.notifier).refresh(eager: true);
        await settle(tester);
        expect(find.textContaining('正在打开'), findsOneWidget);
        expect(find.text('取消'), findsOneWidget);

        // 打不开：原因、错误码、两个按钮
        _lastWebView.callbacks.onLoaded();
        _lastWebView.callbacks.onFailed('net::ERR_CONNECTION_REFUSED');
        await settle(tester);
        expect(find.text('打不开 Emby'), findsOneWidget);
        expect(find.text('返回连接页'), findsOneWidget);
      },
    );
  });

  testWidgets('重连弹窗（连接中、失败态）：小屏大字号不溢出', (tester) async {
    await _smallScreen(tester);
    final key = GlobalKey<NavigatorState>();
    return withHarness(
      tester,
      const Scaffold(body: Center(child: Text('主页'))),
      prefs: _configured,
      app: (home) => _largeText(
        MaterialApp(
          navigatorKey: key,
          navigatorObservers: [routeObserver],
          theme: AppTheme.dark,
          builder: (context, child) => TunnelReconnectHost(
            navigatorKey: key,
            child: child ?? const SizedBox.shrink(),
          ),
          home: home,
        ),
      ),
      body: (h) async {
        await h.startLink(tester);
        // 四个阶段名各占一格，放大一倍后折成两行
        expect(find.byType(TunnelStageBar), findsOneWidget);

        // 失败态：三个出口放不开就换行
        await tester.pump(const Duration(seconds: 41));
        await settle(tester);
        expect(find.text('去设置'), findsOneWidget);
        expect(find.text('取消'), findsOneWidget);
      },
    );
  });

  testWidgets('初始配置向导：小屏大字号不溢出', (tester) async {
    await _smallScreen(tester);
    return withHarness(
      tester,
      _largeText(const SetupPage()),
      body: (h) async {
        await tester.tap(find.text('开始配置'));
        await settle(tester);

        // 空着点保存：报错态
        await tester.tap(find.text('保存并连接'));
        await settle(tester);
        expect(
          find.text('请填写 OpenP2P token', skipOffstage: false),
          findsOneWidget,
        );

        await type(
          tester,
          find.widgetWithText(TextField, 'OpenP2P token'),
          '1234567890123456789',
        );

        // 展开高级设置，滚到底：三组字段都排一遍
        await tap(tester, find.text('高级设置'));
        await tester.drag(
          find.byType(SingleChildScrollView).first,
          const Offset(0, -6000),
        );
        await settle(tester);
        expect(find.text('保存并连接'), findsOneWidget);
        expect(find.text('这台设备的节点名（留空自动生成）'), findsOneWidget);
      },
    );
  });

  testWidgets('设置页：小屏大字号不溢出', (tester) async {
    await _smallScreen(tester);
    return withHarness(
      tester,
      _largeText(const SettingsPage()),
      prefs: _configured,
      body: (h) async {
        await tester.drag(
          find.byType(SingleChildScrollView).first,
          const Offset(0, -6000),
        );
        await settle(tester);
      },
    );
  });
}
