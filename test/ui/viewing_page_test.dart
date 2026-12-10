import 'package:embyplayer/providers.dart';
import 'package:embyplayer/ui/viewing/viewing_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../support/home_harness.dart';

/// 顶着观看模式页的宿主页：点「打开」把 [ViewingPage] 压进来，
/// 这样返回键把观看模式退掉之后还有地方落脚。
class _HostPage extends StatelessWidget {
  const _HostPage(this.base, {this.title = 'Emby'});

  final Uri base;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              fullscreenDialog: true,
              builder: (_) => ViewingPage(base: base, title: title),
            ),
          ),
          child: const Text('打开'),
        ),
      ),
    );
  }
}

class FakeViewingWebView implements ViewingWebView {
  FakeViewingWebView(this.base, this.callbacks);

  final Uri base;
  final ViewingWebViewCallbacks callbacks;

  /// 网页当前地址。
  String url = 'http://192.168.2.29:8096/web/#/home.html';

  /// 网页里还有没有可退的历史。
  bool historyAvailable = false;

  /// 按返回键之后网页会不会真的后退（地址改变）。单页应用退到顶时原地不动。
  bool goBackMoves = true;

  int goBackCalls = 0;
  int reloadCalls = 0;
  int exitFullscreenCalls = 0;
  int disposeCalls = 0;

  @override
  Widget build(BuildContext context) =>
      const ColoredBox(key: Key('fake-webview'), color: Color(0xFF221E1A));

  @override
  Future<bool> canGoBack() async => historyAvailable;

  @override
  Future<String?> currentUrl() async => url;

  @override
  Future<void> goBack() async {
    goBackCalls++;
    if (goBackMoves) url = 'http://192.168.2.29:8096/web/#/home.html?up=1';
  }

  @override
  Future<void> reload() async => reloadCalls++;

  @override
  Future<void> exitFullscreen() async {
    exitFullscreenCalls++;
    callbacks.onExitFullscreen();
  }

  @override
  void dispose() => disposeCalls++;
}

/// 建好假 WebView 的工厂，记录每次创建。
class FakeWebViewSource {
  final created = <FakeViewingWebView>[];

  ViewingWebViewFactory get factory => (base, callbacks) {
    final fake = FakeViewingWebView(base, callbacks);
    created.add(fake);
    return fake;
  };

  FakeViewingWebView get last => created.last;
}

List<Override> useFakeWebView(FakeWebViewSource source) => [
  viewingWebViewFactoryProvider.overrideWithValue(source.factory),
];

Future<void> pumpViewing(WidgetTester tester) async {
  // 宿主页没有可滚动的东西，reveal 不适用
  await tester.tap(find.text('打开'));
  await settle(tester);
}

/// 按一次系统返回键，并等返回键判定里的那一小段延时走完。
Future<void> pressBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await settle(tester);
}

void main() {
  test('加载错误翻译：常见的说清原因和怎么修，其余笼统带过', () {
    final refused = explainLoadFailure('net::ERR_CONNECTION_REFUSED');
    expect(refused.cause, '服务没有响应');
    expect(refused.hint, contains('端口'));

    final offline = explainLoadFailure('net::ERR_INTERNET_DISCONNECTED');
    expect(offline.cause, '手机没有网络');

    final unknown = explainLoadFailure('HTTP 503');
    expect(unknown.cause, '页面没加载出来');
    expect(unknown.hint, contains('连接页'));
  });

  testWidgets('进入观看模式：用当前地址加载并把链路 pin 住；退出来时恢复', (tester) {
    final source = FakeWebViewSource();
    return withHarness(
      tester,
      _HostPage(lanBase),
      probeInfo: homeServer,
      overrides: useFakeWebView(source),
      body: (h) async {
        await h.startLink(tester);
        expect(h.link.isOnline, isTrue);
        expect(
          h.container.read(homeLinkProvider.notifier).link.isPinned,
          isFalse,
        );

        await pumpViewing(tester);

        expect(source.created, hasLength(1));
        expect(source.last.base, lanBase);
        expect(find.text('正在打开 Emby…'), findsOneWidget);
        // 观看期间固定走当前的路
        expect(
          h.container.read(homeLinkProvider.notifier).link.isPinned,
          isTrue,
        );

        // 网页加载完成：遮罩淡出
        source.last.callbacks.onLoaded();
        await settle(tester);
        expect(find.text('正在打开 Emby…'), findsNothing);

        // 网页没历史了，返回键退出观看模式：解除 pin、收掉 WebView
        await pressBack(tester);
        expect(find.byKey(const Key('fake-webview')), findsNothing);
        expect(source.last.disposeCalls, 1);
        expect(
          h.container.read(homeLinkProvider.notifier).link.isPinned,
          isFalse,
        );
        expect(find.text('打开'), findsOneWidget);
      },
    );
  });

  testWidgets('加载文案写的是服务名：LunaTV 不显示成 Emby', (tester) {
    final source = FakeWebViewSource();
    return withHarness(
      tester,
      _HostPage(lanBase, title: 'LunaTV'),
      probeInfo: homeServer,
      overrides: useFakeWebView(source),
      body: (h) async {
        await h.startLink(tester);
        await pumpViewing(tester);
        expect(find.text('正在打开 LunaTV…'), findsOneWidget);
        expect(find.text('正在打开 Emby…'), findsNothing);
      },
    );
  });

  testWidgets('返回键：网页还有历史就先退网页历史，不退出观看模式', (tester) {
    final source = FakeWebViewSource();
    return withHarness(
      tester,
      _HostPage(lanBase),
      probeInfo: homeServer,
      overrides: useFakeWebView(source),
      body: (h) async {
        await h.startLink(tester);
        await pumpViewing(tester);
        source.last.callbacks.onLoaded();
        await settle(tester);
        source.last.historyAvailable = true;

        await pressBack(tester);

        expect(source.last.goBackCalls, 1);
        expect(find.byKey(const Key('fake-webview')), findsOneWidget);
        expect(find.text('打开'), findsNothing);
      },
    );
  });

  testWidgets('返回键：网页退到顶了（按了返回地址不变）就退出观看模式', (tester) {
    // 单页应用启动时的跳转会留下历史，首页上 canGoBack 仍是真、网页却原地不动；
    // 只看能不能后退的话就永远退不出去
    final source = FakeWebViewSource();
    return withHarness(
      tester,
      _HostPage(lanBase),
      probeInfo: homeServer,
      overrides: useFakeWebView(source),
      body: (h) async {
        await h.startLink(tester);
        await pumpViewing(tester);
        source.last.callbacks.onLoaded();
        await settle(tester);
        source.last.historyAvailable = true;
        source.last.goBackMoves = false;

        await pressBack(tester);

        expect(source.last.goBackCalls, 1);
        expect(find.byKey(const Key('fake-webview')), findsNothing);
        expect(find.text('打开'), findsOneWidget);
      },
    );
  });

  testWidgets('加载中按返回键或点取消：直接退出，不必等它加载完', (tester) {
    final source = FakeWebViewSource();
    return withHarness(
      tester,
      _HostPage(lanBase),
      probeInfo: homeServer,
      overrides: useFakeWebView(source),
      body: (h) async {
        await h.startLink(tester);
        await pumpViewing(tester);
        expect(find.text('取消'), findsOneWidget);

        await tester.tap(find.text('取消'));
        await settle(tester);
        expect(find.byKey(const Key('fake-webview')), findsNothing);

        // 再进一次，用返回键取消
        await pumpViewing(tester);
        await pressBack(tester);
        expect(find.byKey(const Key('fake-webview')), findsNothing);
      },
    );
  });

  testWidgets('网页全屏时按返回：先退全屏，不退页面', (tester) {
    final source = FakeWebViewSource();
    return withHarness(
      tester,
      _HostPage(lanBase),
      probeInfo: homeServer,
      overrides: useFakeWebView(source),
      body: (h) async {
        await h.startLink(tester);
        await pumpViewing(tester);

        // 网页端请求视频全屏
        source.last.callbacks.onEnterFullscreen(
          const ColoredBox(key: Key('fake-fullscreen'), color: Colors.red),
        );
        await settle(tester);
        expect(find.byKey(const Key('fake-fullscreen')), findsOneWidget);

        await pressBack(tester);

        expect(source.last.exitFullscreenCalls, 1);
        expect(find.byKey(const Key('fake-fullscreen')), findsNothing);
        expect(find.byKey(const Key('fake-webview')), findsOneWidget);
      },
    );
  });

  testWidgets('打不开：说清原因和怎么修，重试会重载', (tester) {
    final source = FakeWebViewSource();
    return withHarness(
      tester,
      _HostPage(lanBase),
      probeInfo: homeServer,
      overrides: useFakeWebView(source),
      body: (h) async {
        await h.startLink(tester);
        await pumpViewing(tester);

        source.last.callbacks.onFailed('net::ERR_CONNECTION_REFUSED');
        await settle(tester);
        expect(find.text('打不开 Emby'), findsOneWidget);
        // 原因 + 怎么修，原始错误码也留着
        expect(find.textContaining('服务没有响应'), findsOneWidget);
        expect(
          find.textContaining('net::ERR_CONNECTION_REFUSED'),
          findsOneWidget,
        );

        await tester.tap(find.text('重试'));
        await settle(tester);
        expect(source.last.reloadCalls, 1);
        expect(find.text('打不开 Emby'), findsNothing);
        expect(find.text('正在打开 Emby…'), findsOneWidget);
      },
    );
  });

  testWidgets('打不开时按返回键或点「返回连接页」：回到连接页', (tester) {
    final source = FakeWebViewSource();
    return withHarness(
      tester,
      _HostPage(lanBase),
      probeInfo: homeServer,
      overrides: useFakeWebView(source),
      body: (h) async {
        await h.startLink(tester);
        await pumpViewing(tester);

        source.last.callbacks.onFailed('net::ERR_CONNECTION_TIMED_OUT');
        await settle(tester);
        await tester.tap(find.text('返回连接页'));
        await settle(tester);
        expect(find.byKey(const Key('fake-webview')), findsNothing);

        await pumpViewing(tester);
        source.last.callbacks.onFailed('HTTP 500');
        await settle(tester);
        await pressBack(tester);
        expect(find.byKey(const Key('fake-webview')), findsNothing);
      },
    );
  });

  testWidgets('网页自己退出全屏：遮罩收掉', (tester) {
    final source = FakeWebViewSource();
    return withHarness(
      tester,
      _HostPage(lanBase),
      probeInfo: homeServer,
      overrides: useFakeWebView(source),
      body: (h) async {
        await h.startLink(tester);
        await pumpViewing(tester);

        source.last.callbacks.onEnterFullscreen(
          const ColoredBox(key: Key('fake-fullscreen'), color: Colors.red),
        );
        await settle(tester);
        source.last.callbacks.onExitFullscreen();
        await settle(tester);
        expect(find.byKey(const Key('fake-fullscreen')), findsNothing);
      },
    );
  });
}
