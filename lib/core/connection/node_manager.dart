import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/services.dart' show PlatformException;
import 'package:openp2p_android/openp2p_android.dart';

import '../settings/app_settings.dart';
import 'log_tailer.dart';
import 'openp2p_log_parser.dart';

typedef LogTailerFactory = LogTailer Function(String filePath);

/// 内嵌节点的运行状态。
@immutable
class NodeState {
  const NodeState({
    this.running = false,
    this.status = const OpenP2PNodeStatus(),
    this.lastError,
    this.errorSeq = 0,
    this.events = const [],
  });

  /// 节点进程是否活着。
  final bool running;

  /// 从节点日志里读出来的登录、隧道状态（只反映日志看得到的部分）。
  final OpenP2PNodeStatus status;

  /// 最近一次启动失败的原因。
  final String? lastError;

  /// 启动失败的序号：每次新报错加一。重连弹窗靠它区分「又失败了一次」
  /// 和「上一次的报错还挂着」——重试后报出一模一样的错也是一次新的失败。
  final int errorSeq;

  /// 最近几条事件摘要，新的在后面。
  final List<String> events;

  static const int maxEvents = 30;

  NodeState copyWith({
    bool? running,
    OpenP2PNodeStatus? status,
    String? lastError,
    bool clearLastError = false,
    int? errorSeq,
    List<String>? events,
  }) => NodeState(
    running: running ?? this.running,
    status: status ?? this.status,
    lastError: clearLastError ? null : (lastError ?? this.lastError),
    errorSeq: errorSeq ?? this.errorSeq,
    events: events ?? this.events,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NodeState &&
          other.running == running &&
          other.status == status &&
          other.lastError == lastError &&
          other.errorSeq == errorSeq &&
          other.events == events;

  @override
  int get hashCode =>
      Object.hash(running, status, lastError, errorSeq, events);
}

/// 托管内嵌 OpenP2P 节点：按设置启动、跟踪日志、在后台空闲时停掉。
///
/// 节点没有状态接口，登录、隧道这些只能从它的日志里读；但日志说不全，隧道到底
/// 能不能用要以端到端探测为准（见 `HomeLink`），这里的状态只用来显示和排查。
class NodeManager {
  NodeManager({
    required this.node,
    LogTailerFactory? tailer,
    DateTime Function()? now,
  }) : tailer = tailer ?? defaultTailer,
       now = now ?? DateTime.now;

  static LogTailer defaultTailer(String filePath) =>
      LogTailer(filePath: filePath);

  /// 退到后台后空闲这么久就停节点（常驻通知随之消失）；回到前台会再启动。
  static const Duration idleStopDelay = Duration(minutes: 5);

  /// 在前台时隔这么久检查一次节点进程还在不在，并顺带给「空闲自停」续一次租。
  static const Duration healthInterval = Duration(seconds: 15);

  /// 前台续租用的租期，比空闲停机多出一个检查周期。
  ///
  /// App 进程退到后台后会被系统冻结（真机实测约 19 秒），[idleStopDelay] 那个定时器到点不一定响，
  /// 所以「到点停节点」由节点进程自己计时（[OpenP2PNode.renewLease]）。退后台那一刻的续租
  /// 不一定送得到（App 刚离开前台，系统不一定放行），送不到的话节点进程就按上一次前台续租的
  /// 期限自停，最多比预期晚一个检查周期。
  static const Duration leaseOnTouch = Duration(minutes: 5, seconds: 25);

  /// 刚启动完这么久之内不核对节点进程还在不在：进程要几百毫秒才会出现，这时候查会误判成「没了」。
  static const Duration startSettle = Duration(seconds: 5);

  final OpenP2PNode node;
  final LogTailerFactory tailer;
  final DateTime Function() now;

  NodeState _state = const NodeState();
  final _states = StreamController<NodeState>.broadcast();
  final _events = StreamController<OpenP2PLogEvent>.broadcast();

  /// 正在运行的节点对应的配置（序列化后比对；含 token，只在内存里，不外传）。
  String? _configKey;

  /// 最近一次要求的网络设置；为 null 表示现在不需要节点。
  HomeNetworkSettings? _wanted;
  LogTailer? _log;
  StreamSubscription<String>? _logSub;
  OpenP2PNodeStatusTracker _tracker = OpenP2PNodeStatusTracker();

  Future<void> _tail = Future<void>.value();
  Timer? _idleStopTimer;
  Timer? _healthTimer;

  /// 最近一次启动节点的时刻，见 [startSettle]。
  DateTime? _startedAt;
  final Set<Object> _owners = {};
  bool _active = false;
  bool _disposed = false;

  /// 启动失败序号计数，写进 [NodeState.errorSeq]。
  int _errorSerial = 0;

  NodeState get state => _state;
  Stream<NodeState> get states => _states.stream;
  Stream<OpenP2PLogEvent> get events => _events.stream;

  /// 现在是否需要节点在跑（调用过 [ensureStarted] 且没被停掉）。
  bool get requested => _wanted != null;

  /// 节点进程此刻是不是活着（按最后一次观测）。
  bool get running => _state.running;

  /// 按设置把节点拉起来，已经在跑同样的配置就不动。返回节点现在是否在跑。
  ///
  /// 节点是前台服务，只能在 App 处于前台时启动；失败会记在 `lastError` 里，
  /// 回到前台时再调一次即可。没配置 token（或 token 不合法）时不启动，返回 false。
  Future<bool> ensureStarted(
    HomeNetworkSettings network, {
    Set<int> skipLocalPorts = const {},
  }) {
    _wanted = network;
    return _serialize(() async {
      final config = network.toNodeConfig(skipLocalPorts: skipLocalPorts);
      if (config == null) {
        await _stopLocked();
        return false;
      }
      return _startLocked(config);
    });
  }

  /// 已经在跑同样的配置就不动。调用方要保证启停是串行的。
  Future<bool> _startLocked(OpenP2PNodeConfig config) async {
    final key = jsonEncode(config.toMap());
    if (key == _configKey && _state.running) return true;
    try {
      final started = await node.start(config);
      _configKey = key;
      _startedAt = now();
      _emit(_state.copyWith(running: true, clearLastError: true));
      await _attachLog(started.logFilePath);
      return true;
    } on PlatformException catch (e) {
      // Android 12 起不在前台时不能启动前台服务
      _configKey = null;
      _errorSerial++;
      _emit(
        _state.copyWith(
          running: false,
          lastError: e.code == 'background_start'
              ? 'App 不在前台，节点没能启动；回到前台后会再试'
              : '节点启动失败：${e.message}',
          errorSeq: _errorSerial,
        ),
      );
      return false;
    }
  }

  Future<void> stop() {
    _wanted = null;
    return _serialize(_stopLocked);
  }

  Future<void> _stopLocked() async {
    _idleStopTimer?.cancel();
    _healthTimer?.cancel();
    _healthTimer = null;
    _configKey = null;
    _detachLog();
    final wasRunning = _state.running;
    await node.stop();
    _tracker = OpenP2PNodeStatusTracker();
    _emit(
      _state.copyWith(
        running: false,
        status: const OpenP2PNodeStatus(),
        events: [..._state.events, if (wasRunning) '${_stamp()} 节点已停止'],
      ),
    );
  }

  /// 核对节点进程还在不在：没了（在后台按租约自停、被系统杀掉又没拉回来）或者上次没启动成，
  /// 就再拉起来。
  Future<void> checkHealth() => _serialize(() async {
    final wanted = _wanted;
    if (wanted == null) return;
    if (_state.running) {
      if (_startedAt != null &&
          now().difference(_startedAt!) < startSettle &&
          _configKey != null) {
        return;
      }
      final running = await node.isRunning();
      if (_disposed) return;
      if (running) return;
      _emit(
        _state.copyWith(
          running: false,
          events: [..._state.events, '${_stamp()} 节点进程不在了，重新启动'],
        ),
      );
    }
    // 即使配置没变也重启
    _configKey = null;
    final config = wanted.toNodeConfig();
    if (config == null) return;
    await _startLocked(config);
  });

  /// 退到后台：没人保活的话，空闲一阵就停节点。
  void onAppBackgrounded() {
    _active = false;
    _healthTimer?.cancel();
    _healthTimer = null;
    _armIdleStop();
  }

  /// 回到前台：取消后台计时，开始盯着节点进程。
  void onAppResumed() {
    _active = true;
    _idleStopTimer?.cancel();
    // 前台用不着空闲自停。节点要是刚才在后台按租约自己停了，随后的健康检查会重新拉起
    unawaited(_renewLease(null));
    _healthTimer ??= Timer.periodic(healthInterval, (_) {
      unawaited(checkHealth());
      _touchLease();
    });
  }

  /// 有一件事没做完（正在播放），后台也别停节点。
  ///
  /// 要在前台时调用：退到后台后续租可能送不到节点进程，那样它会在租约到期时自停。
  void keepAlive(Object owner) {
    _owners.add(owner);
    _idleStopTimer?.cancel();
    unawaited(_renewLease(null));
  }

  void release(Object owner) {
    if (_owners.remove(owner) && _owners.isEmpty && !_active) _armIdleStop();
  }

  void _armIdleStop() {
    if (_owners.isNotEmpty || _wanted == null) return;
    _idleStopTimer?.cancel();
    _idleStopTimer = Timer(idleStopDelay, () => unawaited(stop()));
    // App 进程可能很快被冻结，上面这个定时器到点不一定响；节点进程自己记着这个期限
    unawaited(_renewLease(idleStopDelay));
  }

  /// 在前台时每次健康检查顺手续一次租，见 [leaseOnTouch]。
  void _touchLease() {
    if (_owners.isNotEmpty || !_state.running) return;
    unawaited(_renewLease(leaseOnTouch));
  }

  /// 续租送不到不算错：节点进程会按上一次的期限来。
  Future<void> _renewLease(Duration? lease) async {
    try {
      await node.renewLease(lease);
    } catch (_) {}
  }

  /// 启停串行执行，免得启动到一半又被停掉。
  Future<T> _serialize<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> _attachLog(String logFilePath) async {
    _detachLog();
    _tracker = OpenP2PNodeStatusTracker();
    final log = tailer(logFilePath);
    _log = log;
    _logSub = log.lines.listen(_onLogLine, onError: (Object _) {});
    log.start();
  }

  /// 释放旧的日志跟踪器。不等它们真正结束：节点要尽快启停，旧跟踪器多读几行也无妨
  /// （取消订阅后它的事件不会再送到这里）。
  void _detachLog() {
    unawaited(_logSub?.cancel() ?? Future<void>.value());
    _logSub = null;
    unawaited(_log?.dispose() ?? Future<void>.value());
    _log = null;
  }

  void _onLogLine(String line) {
    final event = _tracker.handleLine(line);
    if (event == null) return;
    final events = [..._state.events, '${_stamp()} ${event.summary}'];
    if (events.length > NodeState.maxEvents) {
      events.removeRange(0, events.length - NodeState.maxEvents);
    }
    _emit(_state.copyWith(status: _tracker.status, events: events));
    if (!_disposed) _events.add(event);
  }

  String _stamp() {
    final t = now();
    return '${t.hour.toString().padLeft(2, '0')}:'
        '${t.minute.toString().padLeft(2, '0')}:'
        '${t.second.toString().padLeft(2, '0')}';
  }

  void _emit(NodeState next) {
    if (_disposed || next == _state) return;
    _state = next;
    _states.add(next);
  }

  void dispose() {
    _disposed = true;
    _idleStopTimer?.cancel();
    _healthTimer?.cancel();
    _detachLog();
    unawaited(_states.close());
    unawaited(_events.close());
  }
}
