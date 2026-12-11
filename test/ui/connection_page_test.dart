import 'dart:async';

import 'package:embyplayer/core/connection/home_link.dart';
import 'package:embyplayer/providers.dart';
import 'package:embyplayer/ui/connection/connection_page.dart';
import 'package:embyplayer/ui/settings/settings_page.dart';
import 'package:embyplayer/ui/viewing/viewing_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../support/home_harness.dart';

/// 假 WebView：只记创建，页面行为在 viewing_page_test 里测。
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

List<Override> _useFakeWebView(List<_FakeWebView> created) => [
  viewingWebViewFactoryProvider.overrideWithValue((base, callbacks) {
    final fake = _FakeWebView(base, callbacks);
    created.add(fake);
    return fake;
  }),
];

/// 已完成配置、没配 OpenP2P（只在家里局域网用）：这时没有重连弹窗盖着，
/// 连接页自己的状态展示才看得见。
const _lanOnly = <String, Object>{'setup.done': true};

void main() {
  testWidgets('没连上：不自动进观看模式，入口变暗不可点，给出重试', (tester) {
    final created = <_FakeWebView>[];
    return withHarness(
      tester,
      const ConnectionPage(),
      prefs: _lanOnly,
      overrides: _useFakeWebView(created),
      body: (h) async {
        await h.startLink(tester);

        expect(created, isEmpty);
        expect(find.text('连不上家里服务器'), findsOneWidget);
        // 连不上的原因写在状态条上
        expect(find.textContaining('没有配置 OpenP2P'), findsOneWidget);
        expect(find.text('重试'), findsOneWidget);

        // 入口还在，但没就绪时不响应点击
        expect(find.text('家庭影库'), findsOneWidget);
        expect(find.text('聚合观影'), findsOneWidget);
        await tester.tap(find.text('家庭影库'));
        await settle(tester);
        expect(created, isEmpty);
      },
    );
  });

  testWidgets('连接中：只留一条进度线，没有各转各的转圈和置灰按钮', (tester) {
    final created = <_FakeWebView>[];
    return withHarness(
      tester,
      const ConnectionPage(),
      prefs: _lanOnly,
      overrides: _useFakeWebView(created),
      body: (h) async {
        // 让探测卡住，停在「正在连接」
        h.probe.gate = Completer<void>();
        h.container.read(homeLinkProvider.notifier).start();
        await settle(tester);
        expect(h.link.phase, LinkPhase.connecting);

        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('重试'), findsNothing);
        expect(find.text('正在连接…'), findsNothing);
        expect(created, isEmpty);
      },
    );
  });

  testWidgets('链路就绪：停在连接页，不自动跳进观看模式', (tester) {
    final created = <_FakeWebView>[];
    return withHarness(
      tester,
      const ConnectionPage(),
      probeInfo: homeServer,
      overrides: _useFakeWebView(created),
      body: (h) async {
        await h.startLink(tester);

        // 就绪只是让入口变成可点：不替用户跳页
        expect(created, isEmpty);
        expect(find.byKey(const Key('fake-webview')), findsNothing);
        expect(find.text('局域网'), findsOneWidget);
        expect(find.text('Emby'), findsOneWidget);
        expect(find.text('LunaTV'), findsOneWidget);
        // 状态条收成一行：排查用的节点行不在这页
        expect(find.textContaining('节点：'), findsNothing);

        // 点入口才进，地址走当前选路
        await tester.tap(find.text('Emby'));
        await settle(tester);
        expect(created, hasLength(1));
        expect(created.single.base, lanBase);
        expect(find.byKey(const Key('fake-webview')), findsOneWidget);
      },
    );
  });

  testWidgets('从观看模式退回来：停在本页，点入口可以再进', (tester) {
    final created = <_FakeWebView>[];
    return withHarness(
      tester,
      const ConnectionPage(),
      probeInfo: homeServer,
      overrides: _useFakeWebView(created),
      body: (h) async {
        await h.startLink(tester);
        await tester.tap(find.text('Emby'));
        await settle(tester);
        expect(created, hasLength(1));

        await tester.binding.handlePopRoute();
        await settle(tester);

        // 回到连接页，停在这里
        expect(find.byKey(const Key('fake-webview')), findsNothing);
        expect(find.text('Emby'), findsOneWidget);
        expect(find.text('LunaTV'), findsOneWidget);
        expect(find.text('重试'), findsNothing);

        await tester.tap(find.text('Emby'));
        await settle(tester);
        expect(created, hasLength(2));
        expect(find.byKey(const Key('fake-webview')), findsOneWidget);
      },
    );
  });

  testWidgets('断线再恢复：恢复后仍在连接页，入口重新可点', (tester) {
    final created = <_FakeWebView>[];
    return withHarness(
      tester,
      const ConnectionPage(),
      probeInfo: homeServer,
      overrides: _useFakeWebView(created),
      body: (h) async {
        await h.startLink(tester);
        expect(created, isEmpty);

        // 断线
        h.probe.info = null;
        h.container.read(homeLinkProvider.notifier).refresh();
        await settle(tester);
        expect(h.link.isOnline, isFalse);
        expect(find.text('重试'), findsOneWidget);

        // 恢复：不跳页，入口恢复可点
        h.probe.info = homeServer;
        h.container.read(homeLinkProvider.notifier).refresh();
        await settle(tester);

        expect(created, isEmpty);
        expect(find.text('局域网'), findsOneWidget);
        await tester.tap(find.text('Emby'));
        await settle(tester);
        expect(created, hasLength(1));
      },
    );
  });

  testWidgets('连不上时点重试：立刻重新探测', (tester) {
    return withHarness(
      tester,
      const ConnectionPage(),
      prefs: _lanOnly,
      overrides: _useFakeWebView(<_FakeWebView>[]),
      body: (h) async {
        await h.startLink(tester);
        expect(h.link.isOnline, isFalse);
        // 冷却期内服务器出现了：手动点的重试要立刻重新找，不等冷却
        h.probe.info = homeServer;

        await tester.tap(find.text('重试'));
        await settle(tester);

        expect(h.link.isOnline, isTrue);
      },
    );
  });

  testWidgets('点 LunaTV：走局域网时进的是同机 3000 端口', (tester) {
    final created = <_FakeWebView>[];
    return withHarness(
      tester,
      const ConnectionPage(),
      probeInfo: homeServer,
      overrides: _useFakeWebView(created),
      body: (h) async {
        await h.startLink(tester);
        expect(created, isEmpty);

        await tester.tap(find.text('LunaTV'));
        await settle(tester);

        expect(created, hasLength(1));
        // 局域网路径：Emby 是 http://192.168.2.29:8096，LunaTV 同主机换端口
        expect(created.single.base, Uri.parse('http://192.168.2.29:3000'));
      },
    );
  });

  testWidgets('从连接页能进设置', (tester) {
    return withHarness(
      tester,
      const ConnectionPage(),
      probeInfo: homeServer,
      overrides: _useFakeWebView(<_FakeWebView>[]),
      body: (h) async {
        await h.startLink(tester);

        // 自动进了观看模式：先退回来
        await tester.binding.handlePopRoute();
        await settle(tester);

        await tester.tap(find.byTooltip('设置'));
        await settle(tester);
        expect(find.byType(SettingsPage), findsOneWidget);
        expect(find.text('家里网络'), findsOneWidget);
      },
    );
  });
}
