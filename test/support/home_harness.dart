/// 界面测试用的假环境：节点、探测、发现、HTTP 都可控，设置存在内存里。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:embyplayer/core/connection/emby_server_probe.dart';
import 'package:embyplayer/core/connection/lan_discovery.dart';
import 'package:embyplayer/core/connection/log_tailer.dart';
import 'package:embyplayer/core/connection/home_link.dart';
import 'package:embyplayer/core/emby/emby_models.dart';
import 'package:embyplayer/core/settings/settings_service.dart';
import 'package:embyplayer/providers.dart';
import 'package:embyplayer/ui/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:openp2p_android/openp2p_android.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 自动发现在局域网里找到的家里服务器地址。
final lanBase = Uri.parse('http://192.168.2.29:8096');

/// 测试环境里系统登记的版本号：一眼能看出它来自系统，不是代码里写死的。
const testVersionName = '1.2.3';

const homeServer = EmbyPublicServerInfo(
  serverName: 'Mac-mini',
  version: '4.10.0',
  id: 'home-server',
);

/// 已登录状态下的设置存储内容。
const signedInPrefs = <String, Object>{
  'emby.user_id': 'user-1',
  'emby.user_name': 'alice',
  'emby.token': 'access-token',
  'emby.server_id': 'home-server',
  'emby.server_name': 'Mac-mini',
  'device.id': 'device-1',
};

const authResponse = <String, Object>{
  'User': {
    'Id': 'user-1',
    'Name': 'alice',
    'Policy': {'IsAdministrator': true},
  },
  'AccessToken': 'access-token',
  'ServerId': 'home-server',
};

class FakeNode implements OpenP2PNode {
  int starts = 0;
  OpenP2PNodeConfig? lastConfig;
  bool running = false;

  @override
  Future<OpenP2PNodeHandle> start(OpenP2PNodeConfig config) async {
    starts++;
    lastConfig = config;
    running = true;
    return const OpenP2PNodeHandle(
      baseDir: '/x',
      logFilePath: '/nonexistent/openp2p.log',
    );
  }

  @override
  Future<void> stop() async => running = false;

  @override
  Future<bool> isRunning() async => running;

  @override
  Future<bool> renewLease(Duration? lease) async => false;

  @override
  Future<String> suggestNodeName({String seed = ''}) async => 'Model-ABCD';
}

/// 探测一律返回同一份结果；给 null 表示哪都不通。
class FakeProbe extends EmbyServerProbe {
  FakeProbe(this.info);

  EmbyPublicServerInfo? info;

  /// 不为 null 时探测先等它放行：用来停在「正在连接」的状态里。
  Completer<void>? gate;

  @override
  Future<EmbyPublicServerInfo?> probe(Uri base, {Duration? budget}) async {
    await gate?.future;
    return info;
  }
}

/// 自动发现的结果；默认是在局域网里找到了家里那台。
class FakeDiscovery extends EmbyLanDiscovery {
  FakeDiscovery({EmbyServerAddress? found})
    : found =
          found ??
          EmbyServerAddress(
            base: lanBase,
            serverId: 'home-server',
            name: 'Mac-mini',
          );

  EmbyServerAddress? found;

  /// 局域网里没有 Emby（模拟出门在外）。
  FakeDiscovery.none() : found = null;

  @override
  Future<EmbyServerAddress?> discover({
    Duration timeout = const Duration(seconds: 3),
    InternetAddress? broadcast,
  }) async => found;
}

/// 记录请求、按状态码应答的 HTTP 适配器。
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter({this.status = 200, this.onRequest});

  int status;
  Object? Function(RequestOptions options)? onRequest;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode(onRequest?.call(options) ?? const {}),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// 走够几帧、让时间过去一阵：滚动动画和输入框自己那点事（把光标滚进屏幕）都要时间走完。
///
/// 不用 pumpAndSettle：输入框拿到焦点后光标一直闪，它等不到头。
/// 而滚动动画没走完的时候，滚动区是不响应点击的，点上去没反应。
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// 把屏幕外面的目标挪到屏幕中间。
Future<void> reveal(WidgetTester tester, Finder finder) async {
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
  await settle(tester);
}

/// 在输入框里打字，再等输入框自己那点事消停。
Future<void> type(WidgetTester tester, Finder field, String text) async {
  await tester.enterText(field, text);
  await settle(tester);
}

/// 把目标挪到屏幕中间再点。
Future<void> tap(WidgetTester tester, Finder finder) async {
  await reveal(tester, finder);
  await tester.tap(finder);
  await settle(tester);
}

class HomeHarness {
  HomeHarness._(
    this.container,
    this.node,
    this.probe,
    this.adapter,
    this.preferences,
  );

  final ProviderContainer container;
  final FakeNode node;
  final FakeProbe probe;
  final FakeAdapter adapter;
  final SharedPreferences preferences;

  SettingsService get store => SettingsService(preferences);

  /// 当前选路的结果。
  LinkState get link => container.read(homeLinkProvider);

  /// 建好假环境并显示 [home]。用完要调 [close]。
  ///
  /// [app] 默认给一个 MaterialApp；要测挂在
  /// `MaterialApp.builder` 上的组件（比如重连弹窗）时换自己的装配。
  static Future<HomeHarness> create(
    WidgetTester tester,
    Widget home, {
    Map<String, Object> prefs = const {},
    EmbyPublicServerInfo? probeInfo,
    FakeDiscovery? discovery,
    Object? Function(RequestOptions options)? onRequest,
    PortProbe? portProbe,
    List<Override> overrides = const [],
    Widget Function(Widget home)? app,
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    final preferences = await SharedPreferences.getInstance();
    final node = FakeNode();
    final probe = FakeProbe(probeInfo);
    final adapter = FakeAdapter(onRequest: onRequest);
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        openP2PNodeProvider.overrideWithValue(node),
        logTailerFactoryProvider.overrideWithValue(
          (path) =>
              LogTailer(filePath: path, pollInterval: const Duration(days: 1)),
        ),
        embyServerProbeProvider.overrideWithValue(probe),
        embyLanDiscoveryProvider.overrideWithValue(
          discovery ?? FakeDiscovery(),
        ),
        dioProvider.overrideWithValue(Dio()..httpClientAdapter = adapter),
        // 端口探测默认「没人在听」：测试里不去真连 socket
        localPortProbeProvider.overrideWithValue(
          portProbe ?? (_) async => false,
        ),
        ...overrides,
      ],
    );
    // 申请通知权限、读版本号都走原生通道；测试里通知一律算已授权（没人应答的话，
    // 保存流程会一直等在那一步），版本号给 [testVersionName]
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('embyplayer/system'),
      (call) async => call.method == 'getVersionName' ? testVersionName : true,
    );
    // 读启动参数（LabLaunch）同样走原生通道，测试里给空参数
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('embyplayer/lab'),
      (call) async => const <String, Object?>{},
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('embyplayer/system'),
        null,
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('embyplayer/lab'),
        null,
      );
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: (app ?? _defaultApp)(home),
      ),
    );
    await settle(tester);
    return HomeHarness._(container, node, probe, adapter, preferences);
  }

  static Widget _defaultApp(Widget home) =>
      MaterialApp(theme: AppTheme.dark, home: home);

  /// 让链路开始选路（正式运行里由 app.dart 在启动时做）。
  Future<void> startLink(WidgetTester tester) async {
    container.read(homeLinkProvider.notifier).start();
    await settle(tester);
  }

  /// 收尾：链路的节拍和日志跟踪器的轮询是容器在管，不收掉的话定时器会留到用例外面。
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump();
  }
}

/// 跑一个界面用例：建好假环境，结束后无论如何都收掉。
Future<void> withHarness(
  WidgetTester tester,
  Widget home, {
  Map<String, Object> prefs = const {},
  EmbyPublicServerInfo? probeInfo,
  FakeDiscovery? discovery,
  Object? Function(RequestOptions options)? onRequest,
  PortProbe? portProbe,
  List<Override> overrides = const [],
  Widget Function(Widget home)? app,
  required Future<void> Function(HomeHarness h) body,
}) async {
  final h = await HomeHarness.create(
    tester,
    home,
    prefs: prefs,
    probeInfo: probeInfo,
    discovery: discovery,
    onRequest: onRequest,
    portProbe: portProbe,
    overrides: overrides,
    app: app,
  );
  try {
    await body(h);
  } finally {
    await h.close(tester);
  }
}
