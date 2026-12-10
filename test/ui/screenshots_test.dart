/// 把各个界面渲染成 PNG，给设计评审看：真机不在手边时的替身。
///
/// 默认不跑。设了环境变量 `EMBYPLAYER_SHOTS=<输出目录>` 才渲染，一张图一个文件：
/// `EMBYPLAYER_SHOTS=build/shots flutter test test/ui/screenshots_test.dart`
///
/// 用系统里的中文字体和 Material 图标字体渲染，字号、折行和真机上看到的一致。
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:embyplayer/providers.dart';
import 'package:embyplayer/ui/app_theme.dart';
import 'package:embyplayer/ui/connection/connection_page.dart';
import 'package:embyplayer/ui/route_observer.dart';
import 'package:embyplayer/ui/settings/settings_page.dart';
import 'package:embyplayer/ui/setup/setup_page.dart';
import 'package:embyplayer/ui/tunnel/reconnect_dialog.dart';
import 'package:embyplayer/ui/viewing/viewing_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../support/home_harness.dart';

/// 手机屏幕的逻辑尺寸（iPhone 15 Pro 那一档，和常见 Android 机一致）。
const _size = Size(393, 873);
const _dpr = 3.0;

/// 出图倍率：够看清细节，文件又不至于太大。
const _shotScale = 1.5;

final _root = GlobalKey();
final _nav = GlobalKey<NavigatorState>();

/// 最近一次建出来的假 WebView：用例靠它回调「加载完 / 打不开」。
late _FakeWebView _lastWebView;

const _configured = <String, Object>{
  'setup.done': true,
  'home.token': '1234567890123456789',
};

/// 已完成配置、没配 OpenP2P（只在家里局域网用）：没有重连弹窗盖着。
const _lanOnly = <String, Object>{'setup.done': true};

final List<Override> _fakeWebView = [
  viewingWebViewFactoryProvider.overrideWithValue(
    (base, callbacks) => _lastWebView = _FakeWebView(base, callbacks),
  ),
];

class _FakeWebView implements ViewingWebView {
  _FakeWebView(this.base, this.callbacks);

  final Uri base;
  final ViewingWebViewCallbacks callbacks;

  @override
  Widget build(BuildContext context) =>
      const ColoredBox(key: Key('fake-webview'), color: Color(0xFF101418));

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

/// 挂上来之后压一个页面上去：模拟从连接页进设置页（带返回箭头）。
class _PushOnShow extends StatefulWidget {
  const _PushOnShow({required this.child});

  final Widget child;

  @override
  State<_PushOnShow> createState() => _PushOnShowState();
}

class _PushOnShowState extends State<_PushOnShow> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => widget.child));
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// 和正式装配一个结构：主题、路由观察者、重连弹窗宿主。
Widget _app(ThemeData theme, Widget home) => RepaintBoundary(
  key: _root,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    navigatorKey: _nav,
    navigatorObservers: [routeObserver],
    theme: theme,
    builder: (context, child) => TunnelReconnectHost(
      navigatorKey: _nav,
      child: child ?? const SizedBox.shrink(),
    ),
    home: home,
  ),
);

Future<void> _loadFonts() async {
  final cjk = File('C:/Windows/Fonts/msyh.ttc');
  final cjkBold = File('C:/Windows/Fonts/msyhbd.ttc');
  final icons = File(
    'C:/flutter-sdk/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
  );
  if (!cjk.existsSync() || !icons.existsSync()) {
    throw StateError('找不到字体文件：$cjk / $icons');
  }
  // 界面的字阶用的是默认字体名（Roboto），中文字体挂在这个名字下
  final roboto = FontLoader('Roboto')
    ..addFont(Future.value(ByteData.sublistView(cjk.readAsBytesSync())));
  if (cjkBold.existsSync()) {
    roboto.addFont(
      Future.value(ByteData.sublistView(cjkBold.readAsBytesSync())),
    );
  }
  await roboto.load();
  await (FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync()))))
      .load();
}

Future<void> _snap(WidgetTester tester, String dir, String name) async {
  Directory('$dir/').createSync(recursive: true);
  await tester.runAsync(() async {
    final boundary =
        _root.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: _shotScale);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _phone(WidgetTester tester) async {
  tester.view.physicalSize = _size * _dpr;
  tester.view.devicePixelRatio = _dpr;
  // 状态栏占的高度：页面顶部的留白和真机一致
  tester.view.padding = FakeViewPadding(top: 30 * _dpr);
  tester.view.viewPadding = FakeViewPadding(top: 30 * _dpr);
  addTearDown(tester.view.reset);
}

/// 连接页的三种链路状态，加上就绪后进观看模式的加载中、打不开两种遮罩。
Future<void> _connectionScreens(WidgetTester tester, String dir) async {
  await withHarness(
    tester,
    const ConnectionPage(),
    prefs: _lanOnly,
    overrides: _fakeWebView,
    app: (home) => _app(currentTheme, home),
    body: (h) async {
      // 连接中：探测卡住
      h.probe.gate = Completer<void>();
      h.container.read(homeLinkProvider.notifier).start();
      await settle(tester);
      await _snap(tester, dir, 'connection-connecting');

      // 连不上
      h.probe.gate!.complete();
      await settle(tester);
      await _snap(tester, dir, 'connection-offline');

      // 就绪（局域网）：自动进观看模式 → 加载遮罩 → 打不开 → 退回连接页
      h.probe.info = homeServer;
      h.container.read(homeLinkProvider.notifier).refresh(eager: true);
      await settle(tester);
      await _snap(tester, dir, 'viewing-loading');
      _lastWebView.callbacks.onLoaded();
      _lastWebView.callbacks.onFailed('net::ERR_CONNECTION_REFUSED');
      await settle(tester);
      await _snap(tester, dir, 'viewing-error');
      await tester.binding.handlePopRoute();
      await settle(tester);
      await _snap(tester, dir, 'connection-online');
    },
  );
}

/// 重连弹窗的连接中、失败两态（底下是连接页）。
Future<void> _reconnectScreens(WidgetTester tester, String dir) async {
  await withHarness(
    tester,
    const ConnectionPage(),
    prefs: _configured,
    overrides: _fakeWebView,
    app: (home) => _app(currentTheme, home),
    body: (h) async {
      await h.startLink(tester);
      await _snap(tester, dir, 'reconnect-connecting');
      await tester.pump(const Duration(seconds: 41));
      await settle(tester);
      await _snap(tester, dir, 'reconnect-failed');
    },
  );
}

/// 初始配置向导：欢迎、填写、报错态、展开高级设置。
Future<void> _wizardScreens(WidgetTester tester, String dir) async {
  await withHarness(
    tester,
    const SetupPage(),
    app: (home) => _app(currentTheme, home),
    body: (h) async {
      await _snap(tester, dir, 'wizard-welcome');
      await tester.tap(find.text('开始配置'));
      await settle(tester);
      await _snap(tester, dir, 'wizard-connect');

      await tester.tap(find.text('保存并连接'));
      await settle(tester);
      await _snap(tester, dir, 'wizard-connect-error');

      await type(
        tester,
        find.widgetWithText(TextField, 'OpenP2P token'),
        '1234567890123456789',
      );
      await tap(tester, find.text('高级设置'));
      await _snap(tester, dir, 'wizard-advanced');
      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, -6000),
      );
      await settle(tester);
      await _snap(tester, dir, 'wizard-advanced-bottom');
    },
  );
}

Future<void> _settingsScreens(WidgetTester tester, String dir) async {
  await withHarness(
    tester,
    _PushOnShow(child: SettingsPage()),
    // 已就绪（局域网）下的设置页：不被重连弹窗盖住
    prefs: _lanOnly,
    probeInfo: homeServer,
    overrides: _fakeWebView,
    app: (home) => _app(currentTheme, home),
    body: (h) async {
      await h.startLink(tester);
      await _snap(tester, dir, 'settings-top');
      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, -6000),
      );
      await settle(tester);
      await _snap(tester, dir, 'settings-bottom');
    },
  );
}

/// 当前在渲染的主题：每个主题把全部界面过一遍。
late ThemeData currentTheme;

void main() {
  final dir = Platform.environment['EMBYPLAYER_SHOTS'];
  if (dir == null || dir.isEmpty) {
    test('界面截图：设了 EMBYPLAYER_SHOTS=<目录> 才渲染', () {}, skip: true);
    return;
  }
  Directory(dir).createSync(recursive: true);

  setUpAll(_loadFonts);

  final themes = {'dark': AppTheme.dark, 'light': AppTheme.light};
  for (final entry in themes.entries) {
    group(entry.key, () {
      setUp(() => currentTheme = entry.value);

      testWidgets('连接页与观看模式', (tester) async {
        await _phone(tester);
        await _connectionScreens(tester, '$dir/${entry.key}');
      });

      testWidgets('重连弹窗', (tester) async {
        await _phone(tester);
        await _reconnectScreens(tester, '$dir/${entry.key}');
      });

      testWidgets('初始配置向导', (tester) async {
        await _phone(tester);
        await _wizardScreens(tester, '$dir/${entry.key}');
      });

      testWidgets('设置页', (tester) async {
        await _phone(tester);
        await _settingsScreens(tester, '$dir/${entry.key}');
      });
    });
  }
}
