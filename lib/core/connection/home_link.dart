import 'dart:async';

import 'package:flutter/foundation.dart' show immutable, visibleForTesting;

import '../emby/emby_models.dart';
import 'lan_discovery.dart';

/// 到家里服务器的两条路。
enum HomePath { lan, tunnel }

enum LinkPhase { idle, connecting, online, offline }

/// 探测某个地址后面是不是家里的 Emby；给 null 表示不通。
typedef LinkProbe = Future<EmbyPublicServerInfo?> Function(
  Uri base, {
  Duration? budget,
});

/// 在当前局域网里广播找 Emby；没找到给 null。
typedef LanDiscovery = Future<EmbyServerAddress?> Function(Duration timeout);

/// 选路的输入，来自设置。设置变了就换一份（[HomeLink.reconfigure]）。
@immutable
class HomeLinkConfig {
  const HomeLinkConfig({
    required this.tunnelBase,
    this.manualLanBase,
    this.rememberedLanBase,
    this.serverId,
    this.tunnelAvailable = true,
  });

  /// 节点在本机的转发端口。
  final Uri tunnelBase;

  /// 手动填的家里 Emby 局域网地址，优先于记住的。
  final Uri? manualLanBase;

  /// 上次在家连通的局域网地址。
  final Uri? rememberedLanBase;

  /// 已登录的那台服务器的 Id；局域网里发现的 Emby 要和它一致才认。
  final String? serverId;

  /// 没配置 OpenP2P token 时为 false：不去探隧道，直接说清楚原因。
  final bool tunnelAvailable;

  Uri? get lanCandidate => manualLanBase ?? rememberedLanBase;

  HomeLinkConfig copyWith({Uri? rememberedLanBase}) => HomeLinkConfig(
    tunnelBase: tunnelBase,
    manualLanBase: manualLanBase,
    rememberedLanBase: rememberedLanBase ?? this.rememberedLanBase,
    serverId: serverId,
    tunnelAvailable: tunnelAvailable,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HomeLinkConfig &&
          other.tunnelBase == tunnelBase &&
          other.manualLanBase == manualLanBase &&
          other.rememberedLanBase == rememberedLanBase &&
          other.serverId == serverId &&
          other.tunnelAvailable == tunnelAvailable;

  @override
  int get hashCode => Object.hash(
    tunnelBase,
    manualLanBase,
    rememberedLanBase,
    serverId,
    tunnelAvailable,
  );
}

/// 某一时刻选路的结果。
@immutable
class LinkState {
  const LinkState({
    this.phase = LinkPhase.idle,
    this.path,
    this.base,
    this.server,
    this.latencyMs,
    this.detail = '',
    this.changedAt,
    this.reconnectRound = 0,
  });

  final LinkPhase phase;

  /// 当前走的是哪条路；还没连上过时为 null。
  final HomePath? path;

  /// 当前可达的服务器地址；不在线时留着上一次的地址。
  final Uri? base;
  final EmbyPublicServerInfo? server;

  /// 最近一次探测的往返耗时。
  final int? latencyMs;

  /// 给人看的一句：在等什么，或者为什么连不上。
  final String detail;

  /// 地址最近一次变化的时间。请求失败重试时用它判断地址是不是换过了。
  final DateTime? changedAt;

  /// 断开轮次编号：每从在线/连接中掉到 offline 加一，在线时为 0。
  /// 重连弹窗按它认「这还是同一次断开」——同一轮里重试失败不再换轮。
  final int reconnectRound;

  bool get isOnline => phase == LinkPhase.online && base != null;

  /// 断开重连中：offline 且带着轮次编号。冷启动没连上、使用中断开、
  /// 回前台首轮探测失败都算，重连弹窗统一按这一种情形处理。
  bool get isReconnecting => phase == LinkPhase.offline && reconnectRound != 0;

  LinkState copyWith({int? latencyMs}) => LinkState(
    phase: phase,
    path: path,
    base: base,
    server: server,
    latencyMs: latencyMs ?? this.latencyMs,
    detail: detail,
    changedAt: changedAt,
    reconnectRound: reconnectRound,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LinkState &&
          other.phase == phase &&
          other.path == path &&
          other.base == base &&
          other.server == server &&
          other.latencyMs == latencyMs &&
          other.detail == detail &&
          other.changedAt == changedAt &&
          other.reconnectRound == reconnectRound;

  @override
  int get hashCode => Object.hash(
    phase,
    path,
    base,
    server,
    latencyMs,
    detail,
    changedAt,
    reconnectRound,
  );
}

/// 到家里服务器的访问地址：选路、保持、切换。
///
/// 只有两条路——家里的局域网地址，和 OpenP2P 节点在本机的转发端口。哪条能用只看
/// 端到端探测（请求一次 Emby 的公开信息），不看节点日志：日志说不全，实测出现过
/// 「日志说直连没建成、视频却一直在放」的情况。
///
/// 局域网优先：快，而且不占隧道。局域网不通再走隧道；走在隧道上时定时回头试
/// 局域网，回了家自动切回去（播放中不切，见 [pin]）。
///
/// 时间都从 [now] 读，节拍靠 [tick] 驱动，测试里可以手动推进。
class HomeLink {
  HomeLink({
    required this.probe,
    required this.discover,
    required this.now,
    required HomeLinkConfig config,
    this.onLanFound,
  }) {
    _config = config;
  }

  /// 局域网里的服务器几十毫秒就会回应，等太久没有意义。
  static const Duration lanBudget = Duration(milliseconds: 700);

  /// 隧道刚建好时第一条连接可能卡住约 3 秒（对端握手超时一次），给到 3.5 秒。
  static const Duration tunnelBudget = Duration(milliseconds: 3500);
  static const Duration discoveryBudget = Duration(milliseconds: 1200);

  static const Duration fastRetry = Duration(milliseconds: 1500);
  static const Duration slowRetry = Duration(seconds: 8);

  /// 断了以后先快重试这一段，之后放慢。
  static const Duration fastWindow = Duration(seconds: 60);
  static const Duration keepaliveEvery = Duration(seconds: 20);
  static const Duration lanRecheckEvery = Duration(seconds: 100);

  /// 有记住的地址却连不上时，多久才重新广播找一次（家里路由器换了地址的情况）。
  static const Duration rediscoverEvery = Duration(minutes: 5);

  /// 完全没有地址可试时，两次广播之间的最小间隔。
  static const Duration discoveryCooldown = Duration(seconds: 10);

  /// 网络切换后节点要十几秒才能重新登录，这几个时间点各补探一次。
  static const List<Duration> networkHintDelays = [
    Duration(seconds: 1),
    Duration(seconds: 8),
    Duration(seconds: 25),
  ];

  final LinkProbe probe;
  final LanDiscovery discover;
  final DateTime Function() now;

  /// 在局域网里连通了一个地址时回调（用来记住它）。
  final void Function(Uri base)? onLanFound;

  late HomeLinkConfig _config;
  LinkState _state = const LinkState();
  final _changes = StreamController<LinkState>.broadcast();

  Timer? _ticker;
  bool _active = false;

  /// 非在线时下一次选路的时刻；在线时为 null。
  DateTime? _nextAttemptAt;
  DateTime? _downSince;
  DateTime _nextKeepaliveAt = _never;
  DateTime _nextLanCheckAt = _never;
  DateTime _lastDiscoveryAt = _never;
  final List<DateTime> _hintRefreshes = [];

  Future<LinkState>? _inFlight;
  bool _refreshQueued = false;
  int _generation = 0;
  bool _probing = false;
  final Set<Object> _pins = {};

  /// 断开轮次计数：每轮一个新编号，写进 [LinkState.reconnectRound]。
  int _reconnectSerial = 0;

  static final DateTime _never = DateTime.fromMillisecondsSinceEpoch(
    0,
    isUtc: true,
  );

  LinkState get state => _state;
  HomeLinkConfig get config => _config;
  Stream<LinkState> get changes => _changes.stream;

  /// 开始保持连接：先立刻选一次路，之后按节拍探测。
  void start() {
    if (_active) return;
    _active = true;
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => tick());
    refreshNow();
  }

  /// 退到后台后不再探测（省电，进程随后也会被冻结）；回到前台再恢复。
  void setActive(bool active) {
    if (active == _active) return;
    _active = active;
    if (!active) {
      _ticker?.cancel();
      _ticker = null;
    } else {
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => tick());
      refreshNow();
    }
  }

  /// 设置变了（地址、端口、token）：作废正在进行的选路，立刻重选。
  void reconfigure(HomeLinkConfig config) {
    if (config == _config) return;
    _config = config;
    // 正在进行的选路用的是旧配置，作废
    _generation++;
    refreshNow();
  }

  /// 只记下新的配置，不重选。用在变化不影响当前选择的时候，
  /// 比如选路自己刚记下了一个局域网地址。
  void updateConfig(HomeLinkConfig config) => _config = config;

  /// 立刻重新选路。正在选的话排在其后。
  ///
  /// [eager]：用户手动点的重试。不等「广播找服务器」的冷却，马上重新找一遍——
  /// 冷却期内点重试要是什么都不发生，这个按钮就成了摆设。
  void refreshNow({bool eager = false}) {
    if (!_active) return;
    if (eager) _lastDiscoveryAt = _never;
    _nextAttemptAt = now();
    unawaited(refresh());
  }

  Future<LinkState> refresh() {
    final running = _inFlight;
    if (running != null) {
      _refreshQueued = true;
      return running;
    }
    if (_state.phase == LinkPhase.idle) {
      _setState(LinkState(phase: LinkPhase.connecting, detail: '正在连接家里服务器…'));
    }
    final future = _evaluate().whenComplete(() {
      _inFlight = null;
      if (_refreshQueued) {
        // 下一个节拍（最多一秒后）再选一次
        _refreshQueued = false;
        _nextAttemptAt = now();
      }
    });
    _inFlight = future;
    return future;
  }

  /// 节点日志显示网络变了（信令断开）：之后几个时间点各补探一次。
  void hintNetworkChanged() {
    final base = now();
    _hintRefreshes
      ..clear()
      ..addAll([for (final delay in networkHintDelays) base.add(delay)]);
  }

  /// 节点日志显示隧道有进展（端口开始监听、隧道建好）：稍后补探一次。
  void hintTunnelProgress() =>
      _hintRefreshes.add(now().add(const Duration(milliseconds: 600)));

  /// 播放期间固定走当前的路：走在隧道上时不主动切回局域网，免得重开播放。
  /// 局域网断了被迫切隧道不受影响。
  void pin(Object owner) => _pins.add(owner);

  /// 现在有没有被 pin 住（观看模式的页面在时会 pin 住，防止播放被换路打断）。
  @visibleForTesting
  bool get isPinned => _pins.isNotEmpty;

  void unpin(Object owner) {
    if (_pins.remove(owner) && _pins.isEmpty) _nextLanCheckAt = now();
  }

  /// 走一次节拍：到点的补探、保活、回头试局域网。
  @visibleForTesting
  void tick() {
    if (!_active) return;
    final current = now();
    if (_hintRefreshes.any((at) => !at.isAfter(current))) {
      _hintRefreshes.removeWhere((at) => !at.isAfter(current));
      unawaited(refresh());
      return;
    }
    final state = _state;
    if (state.isOnline) {
      if (_probing) return;
      if (!current.isBefore(_nextKeepaliveAt)) {
        unawaited(_keepalive());
      } else if (state.path == HomePath.tunnel &&
          _pins.isEmpty &&
          !current.isBefore(_nextLanCheckAt)) {
        unawaited(_tryLanUpgrade());
      }
    } else if (_nextAttemptAt != null && !current.isBefore(_nextAttemptAt!)) {
      unawaited(refresh());
    }
  }

  Future<LinkState> _evaluate() async {
    final generation = ++_generation;
    final config = _config;
    final lanCandidate = config.lanCandidate;

    // 两条路同时探：局域网先出结果就先定，不等隧道
    final tunnel = config.tunnelAvailable
        ? _timed(config.tunnelBase, tunnelBudget)
        : Future.value(_ProbeResult.none);

    if (lanCandidate != null) {
      final lan = await _timed(lanCandidate, lanBudget);
      if (generation != _generation) return _state;
      if (_accepts(lan.info)) {
        return _goOnline(HomePath.lan, lanCandidate, lan);
      }
    }

    // 记住的地址不通（或还没有地址）：广播找一次，隧道那边继续等
    if (_shouldDiscover(hadCandidate: lanCandidate != null)) {
      _lastDiscoveryAt = now();
      final found = await discover(discoveryBudget);
      if (generation != _generation) return _state;
      if (found != null) {
        final lan = await _timed(found.base, lanBudget);
        if (generation != _generation) return _state;
        if (_accepts(lan.info)) {
          return _goOnline(HomePath.lan, found.base, lan);
        }
      }
    }

    final viaTunnel = await tunnel;
    if (generation != _generation) return _state;
    if (viaTunnel.info != null) {
      return _goOnline(HomePath.tunnel, config.tunnelBase, viaTunnel);
    }
    return _goOffline(config, hadLanCandidate: lanCandidate != null);
  }

  bool _shouldDiscover({required bool hadCandidate}) {
    final elapsed = now().difference(_lastDiscoveryAt);
    return hadCandidate
        ? elapsed >= rediscoverEvery
        : elapsed >= discoveryCooldown;
  }

  /// 局域网里可能有别的 Emby（别人家、酒店），登录过的话只认那一台。
  bool _accepts(EmbyPublicServerInfo? info) {
    if (info == null) return false;
    final expected = _config.serverId;
    return expected == null || expected.isEmpty || expected == info.id;
  }

  LinkState _goOnline(HomePath path, Uri base, _ProbeResult result) {
    final current = now();
    _downSince = null;
    _nextAttemptAt = null;
    _nextKeepaliveAt = current.add(keepaliveEvery);
    if (path == HomePath.tunnel) {
      _nextLanCheckAt = current.add(lanRecheckEvery);
    } else {
      onLanFound?.call(base);
    }
    return _setState(
      LinkState(
        phase: LinkPhase.online,
        path: path,
        base: base,
        server: result.info,
        latencyMs: result.ms,
        changedAt: _state.base == base ? _state.changedAt : current,
        // 连通了：清掉断开轮次，弹窗据此自动关闭
        reconnectRound: 0,
      ),
    );
  }

  LinkState _goOffline(HomeLinkConfig config, {required bool hadLanCandidate}) {
    final current = now();
    _downSince ??= current;
    final downFor = current.difference(_downSince!);
    _nextAttemptAt = current.add(downFor < fastWindow ? fastRetry : slowRetry);
    // 新的一轮断开：刚从在线 / 连接中掉线才算；之后的重试失败沿用当前轮次
    if (_state.phase != LinkPhase.offline) _reconnectSerial++;
    final String detail;
    if (!config.tunnelAvailable) {
      detail = hadLanCandidate
          ? '现在的网络里连不上家里的 Emby。没有配置 OpenP2P，出了门就连不上'
          : '这个网络里没有找到家里的 Emby。没有配置 OpenP2P，出了门就连不上';
    } else if (!_state.isOnline) {
      detail = hadLanCandidate
          ? '连不上家里的 Emby，隧道也还没通'
          : '这个网络里没有找到家里的 Emby，隧道也还没通';
    } else {
      detail = '连接断了，正在重试';
    }
    return _setState(
      LinkState(
        phase: LinkPhase.offline,
        path: _state.path,
        base: _state.base,
        server: _state.server,
        changedAt: _state.changedAt,
        detail: detail,
        reconnectRound: _reconnectSerial,
      ),
    );
  }

  LinkState _setState(LinkState next) {
    if (next == _state) return _state;
    _state = next;
    _changes.add(next);
    return next;
  }

  Future<_ProbeResult> _timed(Uri base, Duration budget) async {
    final stopwatch = Stopwatch()..start();
    final info = await probe(base, budget: budget);
    return _ProbeResult(info, stopwatch.elapsedMilliseconds);
  }

  /// 在线时定期探一下当前地址，断了就重新选路。
  Future<void> _keepalive() async {
    final base = _state.base;
    final path = _state.path;
    if (base == null) return;
    _nextKeepaliveAt = now().add(keepaliveEvery);
    _probing = true;
    try {
      final lan = await _timed(
        base,
        path == HomePath.lan ? lanBudget : tunnelBudget,
      );
      // 探测期间地址已经变了就不动
      if (_state.base != base) return;
      if (lan.info != null) {
        _setState(_state.copyWith(latencyMs: lan.ms));
      } else {
        unawaited(refresh());
      }
    } finally {
      _probing = false;
    }
  }

  /// 走在隧道上时回头试试局域网，通了就切回去。
  Future<void> _tryLanUpgrade() async {
    final generation = _generation;
    final base = _state.base;
    _nextLanCheckAt = now().add(lanRecheckEvery);
    _probing = true;
    try {
      var candidate = _config.lanCandidate;
      if (candidate == null) {
        if (!_shouldDiscover(hadCandidate: false)) return;
        _lastDiscoveryAt = now();
        final found = await discover(discoveryBudget);
        if (found == null) return;
        candidate = found.base;
      }
      final lan = await _timed(candidate, lanBudget);
      // 期间重新选过路，这次的结果就不作数了
      if (generation != _generation || _state.base != base) return;
      if (_accepts(lan.info)) _goOnline(HomePath.lan, candidate, lan);
    } finally {
      _probing = false;
    }
  }

  void dispose() {
    _ticker?.cancel();
    _ticker = null;
    _hintRefreshes.clear();
    unawaited(_changes.close());
  }
}

class _ProbeResult {
  const _ProbeResult(this.info, this.ms);

  static const none = _ProbeResult(null, null);

  final EmbyPublicServerInfo? info;
  final int? ms;
}
