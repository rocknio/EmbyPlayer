import 'package:embyplayer/app.dart';
import 'package:embyplayer/providers.dart';
import 'package:embyplayer/ui/tunnel/reconnect_dialog.dart';
import 'package:embyplayer/ui/viewing/viewing_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/home_harness.dart';

/// 仿正式运行的假 WebView，记录创建。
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

/// 已完成配置、配了 OpenP2P 的偏好。
const _configured = <String, Object>{
  'setup.done': true,
  'home.token': '1234567890123456789',
};

void main() {
  testWidgets('整体（冷启动没连上）：向导不弹、弹窗 stepper 盖住；连通后停在连接页', (tester) {
    final created = <_FakeWebView>[];
    return withHarness(
      tester,
      const EmbyPlayerApp(),
      prefs: _configured,
      // 冷启动：哪都不通，隧道要慢慢建
      // EmbyPlayerApp 自带 MaterialApp，不能再包一层
      app: (home) => home,
      overrides: [
        viewingWebViewFactoryProvider.overrideWithValue((base, callbacks) {
          final fake = _FakeWebView(base, callbacks);
          created.add(fake);
          return fake;
        }),
      ],
      body: (h) async {
        // bootstrap：读启动参数 → 就绪 → 拉节点、链路开跑 → offline → 弹窗
        expect(find.byType(TunnelReconnectDialog), findsOneWidget);
        expect(find.text('正在建立隧道…'), findsOneWidget);
        expect(find.text('启动节点'), findsOneWidget);
        // 弹窗盖着，连接页在底下
        expect(find.text('重试'), findsOneWidget);

        // 隧道建好了
        h.probe.info = homeServer;
        h.container.read(homeLinkProvider.notifier).refresh();
        await settle(tester);

        // 弹窗自动关闭；就绪只是让入口可点，不替用户跳页。
        // 首轮选路已把一次局域网发现用掉（10 秒冷却内），恢复走的是隧道
        expect(find.byType(TunnelReconnectDialog), findsNothing);
        expect(created, isEmpty);
        expect(find.byKey(const Key('fake-webview')), findsNothing);
        expect(find.text('Emby'), findsOneWidget);
        expect(find.text('LunaTV'), findsOneWidget);

        // 点入口才进，地址是隧道那条
        await tester.tap(find.text('Emby'));
        await settle(tester);
        expect(created, hasLength(1));
        expect(created.single.base, Uri.parse('http://127.0.0.1:18096'));
      },
    );
  });

  testWidgets('整体（在家直连）：不弹窗，就绪后停在连接页，入口可点', (tester) {
    final created = <_FakeWebView>[];
    return withHarness(
      tester,
      const EmbyPlayerApp(),
      prefs: _configured,
      probeInfo: homeServer,
      app: (home) => home,
      overrides: [
        viewingWebViewFactoryProvider.overrideWithValue((base, callbacks) {
          final fake = _FakeWebView(base, callbacks);
          created.add(fake);
          return fake;
        }),
      ],
      body: (h) async {
        await settle(tester);
        expect(find.byType(TunnelReconnectDialog), findsNothing);
        expect(created, isEmpty);
        expect(find.text('局域网'), findsOneWidget);

        await tester.tap(find.text('Emby'));
        await settle(tester);
        expect(created, hasLength(1));
        expect(created.single.base, lanBase);
        expect(find.byKey(const Key('fake-webview')), findsOneWidget);
      },
    );
  });

  testWidgets('整体（观看中断开）：弹窗盖到观看模式上面；恢复后收掉弹窗', (tester) {
    final created = <_FakeWebView>[];
    return withHarness(
      tester,
      const EmbyPlayerApp(),
      prefs: _configured,
      probeInfo: homeServer,
      app: (home) => home,
      overrides: [
        viewingWebViewFactoryProvider.overrideWithValue((base, callbacks) {
          final fake = _FakeWebView(base, callbacks);
          created.add(fake);
          return fake;
        }),
      ],
      body: (h) async {
        await settle(tester);
        await tester.tap(find.text('Emby'));
        await settle(tester);
        expect(find.byKey(const Key('fake-webview')), findsOneWidget);

        // 链路断了（保活探测失败）：弹窗盖到观看模式上面
        h.probe.info = null;
        h.container.read(homeLinkProvider.notifier).refresh();
        await settle(tester);
        expect(find.byType(TunnelReconnectDialog), findsOneWidget);
        expect(find.byKey(const Key('fake-webview')), findsOneWidget);

        // 恢复：弹窗收掉，还在观看模式里
        h.probe.info = homeServer;
        h.container.read(homeLinkProvider.notifier).refresh();
        await settle(tester);
        expect(find.byType(TunnelReconnectDialog), findsNothing);
        expect(find.byKey(const Key('fake-webview')), findsOneWidget);
      },
    );
  });
}
