import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openp2p_android/openp2p_android.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/connection/emby_server_probe.dart';
import 'core/connection/home_link.dart';
import 'core/connection/lan_discovery.dart';
import 'core/connection/local_ports.dart';
import 'core/connection/node_manager.dart';
import 'core/connection/openp2p_log_parser.dart';
import 'core/emby/emby_api.dart';
import 'core/emby/transcode_guard.dart';
import 'core/settings/app_settings.dart';
import 'core/settings/settings_service.dart';
import 'core/system/app_info.dart';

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

  /// 首次配置向导走完：根页面换成连接页，链路就绪后由用户点入口进入。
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

/// 系统里登记的版本号；「关于」里显示它，不在代码里写死。
final appVersionNameProvider = FutureProvider<String?>(
  (_) => AppInfo.versionName(),
);

final openP2PNodeProvider = Provider<OpenP2PNode>(
  (_) => MethodChannelOpenP2PNode(),
);

final logTailerFactoryProvider = Provider<LogTailerFactory>(
  (_) => NodeManager.defaultTailer,
);

/// 试连一个本机端口，看有没有人在听。默认真连；测试里换成可控的假实现。
typedef PortProbe = Future<bool> Function(int port);

final localPortProbeProvider = Provider<PortProbe>((_) => isPortListening);

/// 隧道是不是借来的（另一个 App 的节点在跑，我们没起自己的节点）。
final sharedTunnelProvider = NotifierProvider<SharedTunnelNotifier, bool>(
  SharedTunnelNotifier.new,
);

class SharedTunnelNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool shared) {
    if (state != shared) state = shared;
  }
}

class NodeManagerNotifier extends Notifier<NodeState> {
  late final NodeManager manager;

  /// 正在做「探测已有隧道 / 启动自己的节点」这一趟，避免并发进来各起一个。
  Future<bool>? _ensuring;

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
      if (created.requested) unawaited(ensureTunnel());
    });
    ref.onDispose(() {
      unawaited(states.cancel());
      created.dispose();
    });
    return created.state;
  }

  /// 按当前设置把隧道准备好：先看本机端口上是不是已经有隧道（可能是另一个 App
  /// 用同一个 token 建的），有就直接用、不起自己的节点；没有才起。
  ///
  /// 判断「有隧道」的标准是端到端能问到 Emby，而不是端口能不能连——端口也可能是
  /// 别的服务。借用期间节点一直不启动；借用断了（链路探测失败）再走这里自建。
  Future<bool> ensureTunnel() {
    final running = _ensuring;
    if (running != null) return running;
    final future = _ensureTunnel().whenComplete(() => _ensuring = null);
    _ensuring = future;
    return future;
  }

  Future<bool> _ensureTunnel() async {
    final network = ref.read(appSettingsProvider).network;
    final shared = ref.read(sharedTunnelProvider.notifier);
    if (!network.hasToken) {
      shared.set(false);
      return manager.ensureStarted(network);
    }
    // 自己的节点已经在跑：不探测、也不停它（我们自己就是提供方）
    if (manager.running) {
      shared.set(false);
      return manager.ensureStarted(network);
    }
    // 本机没节点，但端口在听、Emby 答得上：是别人建的隧道，借用
    final listening = await ref.read(localPortProbeProvider)(
      network.localPort,
    );
    if (listening) {
      final info = await ref
          .read(embyServerProbeProvider)
          .probe(network.tunnelBase, budget: const Duration(milliseconds: 1500));
      if (info != null) {
        shared.set(true);
        await manager.stop();
        return false;
      }
    }
    shared.set(false);
    // 端口被别人占着（比如 OpenListPlayer 的节点在跑）：这条转发这轮就不建
    final busy = <int>{};
    for (final port in [
      network.localPort,
      network.lunaLocalPort,
      network.openListLocalPort,
    ]) {
      if (await ref.read(localPortProbeProvider)(port)) busy.add(port);
    }
    return manager.ensureStarted(network, skipLocalPorts: busy);
  }

  Future<void> stop() => manager.stop();

  void onAppBackgrounded() => manager.onAppBackgrounded();

  /// 回到前台：节点在后台被停掉或者没了的话重新拉起来；别人建的隧道还活着就继续借。
  Future<void> onAppResumed() async {
    manager.onAppResumed();
    await ensureTunnel();
    // 节点可能刚在后台按租约自己停了，而上一步以为它还在跑；要实际问一下
    await manager.checkHealth();
  }
}

final nodeManagerProvider = NotifierProvider<NodeManagerNotifier, NodeState>(
  NodeManagerNotifier.new,
);

/// 借用别人的隧道断了之后，改由自己建。
///
/// 这条监听不能挂在节点管理器里：节点管理器被链路依赖，反过来订阅链路会成环。
/// 由 App 根组件装配（读一次这个 provider）。
final tunnelFallbackProvider = Provider<void>((ref) {
  ref.listen(homeLinkProvider.select((s) => s.phase), (previous, next) {
    if (next != LinkPhase.offline) return;
    if (ref.read(nodeManagerProvider).running) return;
    unawaited(ref.read(nodeManagerProvider.notifier).ensureTunnel());
  });
});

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
