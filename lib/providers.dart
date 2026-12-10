import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openp2p_android/openp2p_android.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/connection/emby_server_probe.dart';
import 'core/connection/home_link.dart';
import 'core/connection/lan_discovery.dart';
import 'core/connection/node_manager.dart';
import 'core/connection/openp2p_log_parser.dart';
import 'core/emby/emby_api.dart';
import 'core/emby/transcode_guard.dart';
import 'core/settings/app_settings.dart';
import 'core/settings/settings_service.dart';

// 应用范围内的状态与服务。核心逻辑在 `core/` 里不依赖框架的类中，这里只做转接。

final sharedPreferencesProvider = Provider<SharedPreferences>(
  (_) => throw UnimplementedError('要在 main() 里用实际实例覆盖'),
);

final settingsServiceProvider = Provider<SettingsService>(
  (ref) => SettingsService(ref.watch(sharedPreferencesProvider)),
);

class AppSettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() => _service.load();

  SettingsService get _service => ref.read(settingsServiceProvider);

  Future<void> updateNetwork(HomeNetworkSettings network) async {
    await _service.saveNetwork(network);
    state = _service.load();
  }

  /// 传 null 是退出登录（令牌一起清掉）。
  Future<void> saveAccount(EmbyAccount? account) async {
    await _service.saveAccount(account);
    state = _service.load();
  }

  Future<void> rememberLanBase(Uri base) async {
    if (state.rememberedLanBase == base) return;
    await _service.saveRememberedLanBase(base);
    state = state.copyWith(rememberedLanBase: base);
  }

  /// 首次配置向导走完：根页面换成连接页，链路就绪后自动进入观看模式。
  Future<void> markSetupDone() async {
    await _service.markSetupDone();
    state = state.copyWith(setupDone: true);
  }

  /// 切换深浅色，立刻生效并落盘。
  Future<void> setThemeMode(AppThemeMode mode) async {
    await _service.saveThemeMode(mode);
    state = state.copyWith(themeMode: mode);
  }

  /// 设备 Id 首次启动时生成，之后不再变：服务器用它区分设备，
  /// 「补发停止转码」也靠它认领本设备留下的任务。
  Future<void> ensureDeviceId() async {
    if (state.deviceId.isNotEmpty) return;
    final id = _newDeviceId();
    await _service.saveDeviceId(id);
    state = state.copyWith(deviceId: id);
  }
}

String _newDeviceId() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

final appSettingsProvider = NotifierProvider<AppSettingsNotifier, AppSettings>(
  AppSettingsNotifier.new,
);

final openP2PNodeProvider = Provider<OpenP2PNode>(
  (_) => MethodChannelOpenP2PNode(),
);

final logTailerFactoryProvider = Provider<LogTailerFactory>(
  (_) => NodeManager.defaultTailer,
);

class NodeManagerNotifier extends Notifier<NodeState> {
  late final NodeManager manager;

  @override
  NodeState build() {
    final created = NodeManager(
      node: ref.watch(openP2PNodeProvider),
      tailer: ref.watch(logTailerFactoryProvider),
    );
    manager = created;
    final states = created.states.listen((next) => state = next);
    // 节点在跑的时候改了网络设置：按新设置重启
    ref.listen(appSettingsProvider.select((s) => s.network), (previous, next) {
      if (created.requested) unawaited(created.ensureStarted(next));
    });
    ref.onDispose(() {
      unawaited(states.cancel());
      created.dispose();
    });
    return created.state;
  }

  /// 按当前设置启动节点（已在跑就不动）。
  Future<bool> ensureStarted() =>
      manager.ensureStarted(ref.read(appSettingsProvider).network);

  Future<void> stop() => manager.stop();

  void onAppBackgrounded() => manager.onAppBackgrounded();

  /// 回到前台：节点在后台被停掉或者没了的话重新拉起来。
  Future<void> onAppResumed() async {
    manager.onAppResumed();
    await ensureStarted();
    // 节点可能刚在后台按租约自己停了，而上一步以为它还在跑；要实际问一下
    await manager.checkHealth();
  }
}

final nodeManagerProvider = NotifierProvider<NodeManagerNotifier, NodeState>(
  NodeManagerNotifier.new,
);

final embyServerProbeProvider = Provider<EmbyServerProbe>(
  (_) => EmbyServerProbe(),
);

final embyLanDiscoveryProvider = Provider<EmbyLanDiscovery>(
  (_) => EmbyLanDiscovery(),
);

/// 给接口请求用的 HTTP 客户端。连接超时给得比隧道里的一次握手（3 秒）长。
final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      sendTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );
  ref.onDispose(() => dio.close(force: true));
  return dio;
});

HomeLinkConfig linkConfigFor(AppSettings settings) => HomeLinkConfig(
  tunnelBase: settings.network.tunnelBase,
  manualLanBase: settings.network.manualLanBase,
  rememberedLanBase: settings.rememberedLanBase,
  serverId: settings.account?.serverId,
  tunnelAvailable: settings.network.hasToken,
);

class HomeLinkNotifier extends Notifier<LinkState> {
  late final HomeLink link;

  @override
  LinkState build() {
    final probe = ref.watch(embyServerProbeProvider);
    final lan = ref.watch(embyLanDiscoveryProvider);
    final created = HomeLink(
      probe: probe.probe,
      discover: (timeout) => lan.discover(timeout: timeout),
      now: DateTime.now,
      config: linkConfigFor(ref.read(appSettingsProvider)),
      onLanFound: (base) => unawaited(
        ref.read(appSettingsProvider.notifier).rememberLanBase(base),
      ),
    );
    link = created;
    final changes = created.changes.listen((next) => state = next);
    ref.listen(appSettingsProvider, (previous, next) {
      final config = linkConfigFor(next);
      final current = created.config;
      if (config == current) return;
      // 只是选路自己记下了一个局域网地址：不影响当前选择，不必重选
      final onlyRememberedChanged =
          config.copyWith(rememberedLanBase: current.rememberedLanBase) ==
          current;
      onlyRememberedChanged
          ? created.updateConfig(config)
          : created.reconfigure(config);
    });
    // 节点日志是网络变化的最早信号：信令断开就重新选路，隧道有进展时补探一次
    final nodeEvents = ref
        .read(nodeManagerProvider.notifier)
        .manager
        .events
        .listen((event) {
          switch (event) {
            case OpenP2PSignalingLost():
              created.hintNetworkChanged();
            case OpenP2PListening() || OpenP2PTunnelConnected():
              created.hintTunnelProgress();
            default:
              break;
          }
        });
    ref.onDispose(() {
      unawaited(changes.cancel());
      unawaited(nodeEvents.cancel());
      created.dispose();
    });
    return created.state;
  }

  void start() => link.start();

  /// 退到后台就停掉节拍探测，回来再恢复。
  void setActive(bool active) => link.setActive(active);

  /// [eager]：用户手动点的重试，不等自动发现的冷却。
  void refresh({bool eager = false}) => link.refreshNow(eager: eager);

  /// 播放期间固定走当前的路（见 [HomeLink.pin]）。
  void pin(Object owner) => link.pin(owner);

  void unpin(Object owner) => link.unpin(owner);
}

final homeLinkProvider = NotifierProvider<HomeLinkNotifier, LinkState>(
  HomeLinkNotifier.new,
);

final embyApiProvider = Provider<EmbyApi>(
  (ref) => EmbyApi(
    link: ref.watch(homeLinkProvider.notifier).link,
    dio: ref.watch(dioProvider),
    settings: () => ref.read(appSettingsProvider),
    onUnauthorized: () =>
        ref.read(appSettingsProvider.notifier).saveAccount(null),
  ),
);

final embySessionProvider = Provider<EmbySession>(
  (ref) => EmbySession(
    store: ref.watch(settingsServiceProvider),
    api: ref.watch(embyApiProvider),
  ),
);

/// 此刻是不是「技术验证页」在管这个 App：验证页自己启停节点，
/// 外壳的节点托管和生命周期逻辑这时都要让开（否则一回前台就会把验证用的节点重启掉）。
class ValidationModeNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool active) => state = active;
}

final validationModeProvider = NotifierProvider<ValidationModeNotifier, bool>(
  ValidationModeNotifier.new,
);

final transcodeGuardProvider = Provider<TranscodeGuard>(
  (ref) => TranscodeGuard(
    store: ref.watch(settingsServiceProvider),
    api: ref.watch(embyApiProvider),
  ),
);
