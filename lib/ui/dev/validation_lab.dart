import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:openp2p_android/openp2p_android.dart';

import '../../core/connection/emby_server_probe.dart';
import '../../core/connection/lan_discovery.dart';
import '../../core/connection/log_tailer.dart';
import '../../core/connection/openp2p_log_parser.dart';
import '../../core/dev_config.dart';
import '../../core/redact.dart';

/// 验证页背后的状态与操作：分步验证局域网发现、内嵌节点、隧道。
///
/// 节点由它自己启停，不走外壳的节点托管（进入验证页时外壳会把自己的节点停掉）。
class ValidationLab extends ChangeNotifier {
  ValidationLab({
    OpenP2PNode? node,
    EmbyLanDiscovery? lanDiscovery,
    EmbyServerProbe? probe,
  }) : _node = node ?? MethodChannelOpenP2PNode(),
       _lan = lanDiscovery ?? EmbyLanDiscovery(),
       _probe = probe ?? EmbyServerProbe();

  final OpenP2PNode _node;
  final EmbyLanDiscovery _lan;
  final EmbyServerProbe _probe;

  bool busy = false;
  String? error;
  final List<String> notes = [];

  // 局域网
  EmbyServerAddress? lanServer;
  EmbyPublicServerInfo? lanInfo;

  // 节点
  OpenP2PNodeHandle? handle;
  bool nodeRunning = false;
  OpenP2PNodeStatus nodeStatus = const OpenP2PNodeStatus();
  final List<String> log = [];
  final List<String> events = [];
  LogTailer? _tailer;
  StreamSubscription<String>? _logSub;
  OpenP2PNodeStatusTracker _tracker = OpenP2PNodeStatusTracker();
  String _token = '';

  // 隧道
  EmbyPublicServerInfo? tunnelInfo;

  bool _disposed = false;

  Uri get tunnelBase =>
      Uri(scheme: 'http', host: '127.0.0.1', port: DevConfig.localPort);

  void clearLog() {
    log.clear();
    notifyListeners();
  }

  /// 执行一个操作：期间置忙、捕获异常并刷新界面。
  Future<void> run(Future<void> Function() action) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await action();
    } catch (e, stack) {
      error = redactApiKeys(e.toString());
      _note('出错：$e');
      debugPrintStack(stackTrace: stack);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  void _note(String message) {
    // 节点日志和报错里都可能带着 token，出口统一脱敏
    final safe = redactApiKeys(message);
    final stamp = DateTime.now().toIso8601String().substring(11, 19);
    notes.add('$stamp $safe');
    if (notes.length > 200) notes.removeRange(0, notes.length - 200);
    debugPrint('[lab] $safe');
    // 日志跟踪器的回调可能在验证页已经关掉之后才到
    if (!_disposed) notifyListeners();
  }

  Future<void> discoverLan() => run(() async {
    final found = await _lan.discover();
    lanServer = found;
    lanInfo = found == null ? null : await _probe.probe(found.base);
    _note(
      found == null
          ? '局域网内没有发现 Emby'
          : '发现 ${found.name} ${found.base}（v${lanInfo?.version}）',
    );
  });

  Future<void> startNode() => run(() async {
    final token = OpenP2PNodeConfig.normalizeToken(DevConfig.openP2pToken);
    if (!OpenP2PNodeConfig.isValidToken(token)) {
      throw StateError('缺少 OPENP2P_TOKEN（需要用 --dart-define 注入）');
    }
    _token = token;
    final nodeName = await _node.suggestNodeName();
    final stopwatch = Stopwatch()..start();
    final started = await _node.start(
      OpenP2PNodeConfig(
        token: token,
        nodeName: nodeName,
        shareBandwidthMbps: DevConfig.shareBandwidthMbps,
        forwards: [
          OpenP2PForward(
            appName: 'emby',
            srcPort: DevConfig.localPort,
            peerNode: DevConfig.peerNode,
            dstPort: DevConfig.peerPort,
          ),
        ],
      ),
    );
    handle = started;
    _tracker = OpenP2PNodeStatusTracker();
    nodeStatus = const OpenP2PNodeStatus();
    tunnelInfo = null;
    await _startTailer(started.logFilePath);
    // 进程刚拉起时 ActivityManager 可能还查不到，稍等它出现再报状态
    for (var attempt = 0; attempt < 10; attempt++) {
      nodeRunning = await _node.isRunning();
      if (nodeRunning) break;
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    _note(
      '节点已启动（${stopwatch.elapsedMilliseconds}ms）：节点名 $nodeName，进程存活=$nodeRunning',
    );
  });

  Future<void> stopNode() => run(() async {
    await _node.stop();
    nodeRunning = false;
    tunnelInfo = null;
    _note('节点已停止');
  });

  Future<void> refreshNodeState() => run(() async {
    nodeRunning = await _node.isRunning();
    _note('节点进程存活=$nodeRunning；${nodeStatus.summary}');
  });

  Future<void> _startTailer(String logFilePath) async {
    await _logSub?.cancel();
    await _tailer?.dispose();
    final tailer = LogTailer(filePath: logFilePath);
    _tailer = tailer;
    _logSub = tailer.lines.listen((rawLine) {
      // 登录地址里可能带 token，显示前一律抹掉
      final line = _token.isEmpty
          ? rawLine
          : rawLine.replaceAll(_token, '<token>');
      log.add(line);
      if (log.length > 400) log.removeRange(0, log.length - 400);
      final event = _tracker.handleLine(rawLine);
      if (event != null) {
        events.add(
          '${DateTime.now().toIso8601String().substring(11, 19)} ${event.summary}',
        );
        nodeStatus = _tracker.status;
      }
      notifyListeners();
    });
    tailer.start();
  }

  Future<void> probeTunnel() => run(() async {
    tunnelInfo = await _probe.probe(tunnelBase);
    _note(
      tunnelInfo == null
          ? '隧道暂不可用（$tunnelBase）；${nodeStatus.summary}'
          : '隧道可用：${tunnelInfo!.serverName} v${tunnelInfo!.version}',
    );
  });

  /// 反复探测直到隧道端到端可用（节点登录 + 到家里节点的隧道 + 端口监听）。
  Future<void> waitTunnel() => run(() async {
    final stopwatch = Stopwatch()..start();
    var attempts = 0;
    final info = await _probe.waitUntilReady(
      tunnelBase,
      attempts: 40,
      interval: const Duration(milliseconds: 1500),
      onAttempt: (n) => attempts = n,
    );
    tunnelInfo = info;
    if (info == null) {
      throw StateError('隧道在限定时间内没有就绪（探测 $attempts 次；${nodeStatus.summary}）');
    }
    _note(
      '隧道就绪：${info.serverName} v${info.version}，探测 $attempts 次，耗时 ${stopwatch.elapsed.inSeconds} 秒',
    );
  });

  @override
  void dispose() {
    _disposed = true;
    _logSub?.cancel();
    _tailer?.dispose();
    super.dispose();
  }
}
