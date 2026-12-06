import 'package:flutter/foundation.dart' show immutable;

/// 到目标节点的隧道类型。
enum OpenP2PPath { unknown, direct, relay }

/// OpenP2P 节点日志行里可识别的状态事件。
///
/// OpenP2P 没有可编程的状态接口，登录、监听、直连失败这些信息只能从日志里读。
/// 各行的格式取自真实日志：Mac 上演练的 OpenP2P 3.25.14（INFO / DEBUG 级别），以及
/// Android 内嵌的 3.25.11 在手机上的日志（只输出 INFO 及以上）。每行的样子是
/// `2026/12/05 15:37:41.872473 81315 INFO login ok. user=alice, node=EmbyPlayer-Phone`
/// （账号、节点名已替换为占位值，格式不变；手机上的时间戳是 UTC）
@immutable
sealed class OpenP2PLogEvent {
  const OpenP2PLogEvent();

  /// 给界面看的一行摘要。
  String get summary;
}

/// 节点进程启动。
final class OpenP2PNodeStarted extends OpenP2PLogEvent {
  const OpenP2PNodeStarted(this.version);

  final String version;

  @override
  String get summary => '节点启动，版本 $version';
}

/// 节点探测到的 NAT 环境。
@immutable
final class OpenP2PNatInfo extends OpenP2PLogEvent {
  const OpenP2PNatInfo({
    required this.hasIpv4,
    required this.upnp,
    required this.natType,
    required this.publicIp,
  });

  /// 是否有公网 IPv4 地址。
  final bool hasIpv4;

  /// 路由器上的 UPnP 映射是否生效。
  final bool upnp;

  /// 1–4，数字越小越容易打洞（1 = 完全锥形）。
  final int natType;
  final String publicIp;

  @override
  String get summary =>
      'NAT 类型 $natType，公网 IPv4 ${hasIpv4 ? '有' : '无'}，'
      'UPnP ${upnp ? '可用' : '不可用'}，出口 $publicIp';
}

/// 已登录信令服务器。
final class OpenP2PSignedIn extends OpenP2PLogEvent {
  const OpenP2PSignedIn({required this.user, required this.node});

  final String user;
  final String node;

  @override
  String get summary => '已登录：user=$user，node=$node';
}

/// 转发规则被节点接受。
final class OpenP2PAppAdded extends OpenP2PLogEvent {
  const OpenP2PAppAdded({
    required this.appName,
    required this.peer,
    required this.dstHost,
    required this.dstPort,
  });

  final String appName;
  final String peer;
  final String dstHost;
  final int dstPort;

  @override
  String get summary => '转发规则已加载：$appName → $peer 的 $dstHost:$dstPort';
}

/// 节点开始尝试建立某条路径的隧道（直连或中转）。
///
/// 这行只在对应隧道没建起来时周期性出现，后面紧跟的就是那条路径的连接尝试。
final class OpenP2PTunnelCheck extends OpenP2PLogEvent {
  const OpenP2PTunnelCheck({required this.peer, required this.relay});

  final String peer;
  final bool relay;

  @override
  String get summary => relay ? '$peer：尝试中转' : '$peer：尝试直连';
}

/// 一次具体的连接尝试，例如 `try Intranet`、`try UDP4 Punch`。
final class OpenP2PConnectionAttempt extends OpenP2PLogEvent {
  const OpenP2PConnectionAttempt(this.method);

  final String method;

  @override
  String get summary => '尝试连接：$method';
}

/// 服务器指派的中转节点（仅 DEBUG 级日志才有）。
final class OpenP2PRelayNode extends OpenP2PLogEvent {
  const OpenP2PRelayNode(this.name);

  final String name;

  @override
  String get summary => '中转节点：$name';
}

/// 到目标节点（或中转节点）的隧道握手成功。
final class OpenP2PTunnelConnected extends OpenP2PLogEvent {
  const OpenP2PTunnelConnected({
    required this.method,
    required this.path,
    this.rttMs,
  });

  /// 底层连接方式，例如 `intranet`、`TCP4`、`quic`、`TCP4 Punch`。
  final String method;

  /// 这条隧道属于直连还是中转，取决于它前面最近的一条隧道检查日志。
  final OpenP2PPath path;

  /// 握手时测得的往返延迟；TCP 打洞成功时没有这个数。
  final int? rttMs;

  @override
  String get summary {
    final pathName = switch (path) {
      OpenP2PPath.direct => '直连',
      OpenP2PPath.relay => '中转',
      OpenP2PPath.unknown => '隧道',
    };
    final rtt = rttMs == null ? '' : '，${rttMs}ms';
    return '$pathName建立（$method$rtt）';
  }
}

/// 一条隧道断了（20 秒没收到对端的包）。节点会自己重新打洞，几秒后会有新的连接成功。
final class OpenP2PTunnelClosed extends OpenP2PLogEvent {
  const OpenP2PTunnelClosed(this.peer);

  /// 断掉的隧道通向哪个节点：目标节点，或者中转节点。
  final String peer;

  @override
  String get summary => '隧道断开：$peer';
}

/// 转发端口开始监听，意味着已经有一条到目标节点的隧道可用。
final class OpenP2PListening extends OpenP2PLogEvent {
  const OpenP2PListening({
    required this.protocol,
    required this.port,
    this.started = true,
  });

  final String protocol;
  final int port;

  /// false 表示监听结束（转发被删掉或应用停止）。
  final bool started;

  @override
  String get summary => '转发端口${started ? '开始' : '停止'}监听 $protocol:$port';
}

/// 某条路径的隧道建立失败。
///
/// 手机上直连打洞失败时节点不输出失败原因，只能从「同一条路径又开始检查」推断出来，
/// 这时 [detail] 是一句说明而不是节点原话。
final class OpenP2PTunnelFailed extends OpenP2PLogEvent {
  const OpenP2PTunnelFailed({required this.path, required this.detail});

  final OpenP2PPath path;
  final String detail;

  @override
  String get summary {
    final pathName = switch (path) {
      OpenP2PPath.direct => '直连',
      OpenP2PPath.relay => '中转',
      OpenP2PPath.unknown => '隧道',
    };
    return '$pathName失败：$detail';
  }
}

/// 一条经转发端口的 TCP 连接没等到对端回应（节点只等 3 秒）。
///
/// 隧道刚建好或正在重连时会出现，重试即可。
final class OpenP2PConnectTimeout extends OpenP2PLogEvent {
  const OpenP2PConnectTimeout();

  @override
  String get summary => '一次连接握手超时：3 秒内没等到对端回应';
}

/// 目标节点离线。节点上线后由服务器推送唤醒重连。
final class OpenP2PPeerOffline extends OpenP2PLogEvent {
  const OpenP2PPeerOffline(this.peer);

  final String peer;

  @override
  String get summary => '目标节点离线：$peer';
}

final class OpenP2PLoginError extends OpenP2PLogEvent {
  const OpenP2PLoginError(this.detail);

  final String detail;

  @override
  String get summary => detail.isEmpty ? '登录失败：30 秒内没登录上' : '登录失败：$detail';
}

final class OpenP2PInitError extends OpenP2PLogEvent {
  const OpenP2PInitError(this.detail);

  final String detail;

  @override
  String get summary => '初始化失败：$detail';
}

/// 到信令服务器的连接断了（网络切换、读超时）；节点会关掉全部隧道、重新初始化并登录。
final class OpenP2PSignalingLost extends OpenP2PLogEvent {
  const OpenP2PSignalingLost();

  @override
  String get summary => '信令连接断开，重连中';
}

/// 节点日志行解析器。
///
/// 带一点状态：隧道检查日志（直连 / 中转）决定后面那条「连接成功」算哪条路径，
/// 延迟则取连接成功前最近的那条 `rtt=`；另外记着每条路径的检查有没有等到结果，
/// 用来发现没有失败日志的失败。
class OpenP2PLogParser {
  static final RegExp _started = RegExp(r'openp2p start\. version: (\S+)');
  static final RegExp _natInfo = RegExp(
    r'hasIPv4:(\d), UPNP:(\d), NAT type:(\d), publicIP:([^,]*), IPv6:(.*)$',
  );
  static final RegExp _signedIn = RegExp(
    r'login ok\. user=([^,\s]+), node=(\S+)',
  );
  static final RegExp _appAdded = RegExp(
    r'addApp (\S+) to ([^:]+):([^:]+):(\d+) start',
  );
  static final RegExp _tunnelCheck = RegExp(
    r'check(Direct|Relay)Tunnel detect peer (\S+) (?:relay )?disconnect',
  );
  static final RegExp _relayNode = RegExp(r'got relay node:(\S+)');
  // 连接方式有空格（`try UDP4 Punch`、`try TCP6 Punch`），不能只取一个词
  static final RegExp _attempt = RegExp(
    r'\btry ((?:Intranet|TCP|UDP)\S*(?: Punch)?)',
  );
  static final RegExp _connected = RegExp(r'(\S+) (?:TCP )?connection ok');
  // TCP 打洞成功只有这一行，后面没有延迟也没有「connection ok」
  static final RegExp _punchOk = RegExp(r'\b(TCP[46] Punch) ok');
  static final RegExp _tunnelClosed = RegExp(r'p2ptunnel close (\S+)');
  static final RegExp _listening = RegExp(
    r'LISTEN ON PORT (tcp|udp):(\d+) (START|END)',
  );
  static final RegExp _rtt = RegExp(r'rtt=(\d+)ms');
  static final RegExp _connectTimeout = RegExp(
    r'read MsgOverlayConnectRsp error',
  );
  // 名字叫 direct，实际只在建中转隧道（连中转节点）时打印
  static final RegExp _relayConnectError = RegExp(
    r'direct connect error\s*:?\s*(.*)$',
  );
  static final RegExp _buildError = RegExp(
    r'build(Direct|Relay)Tunnel \S+ (?:init|requestPeerInfo) error\s*:?\s*(.*)$',
  );
  static final RegExp _directTunnelError = RegExp(
    r'addDirectTunnel error\s*:?\s*(.*)$',
  );
  static final RegExp _peerOffline = RegExp(
    r'(\S+) offline, it will auto reconnect',
  );
  static final RegExp _loginError = RegExp(r'login error\b\s*:?\s*(.*)$');
  static final RegExp _initError = RegExp(
    r'P2PNetwork init error\s*:?\s*(.*)$',
  );

  /// 推断出的失败没有节点原话，摘要里用这句。
  static const silentFailure = '上一次尝试没有建成（节点没有输出原因）';

  /// 最近一条隧道检查日志对应的是中转还是直连；连接成功后清空。
  bool? _pendingRelay;

  /// 最近一次握手测得的延迟；归给下一条连接成功的日志。
  int? _lastRtt;

  /// 某条路径检查之后还没等到连接成功；这时又开始检查，说明上一次没建成。
  bool _directCheckOpen = false;
  bool _relayCheckOpen = false;

  /// 上一次检查之后节点自己有没有打印失败原因；打印过就不再推断。
  bool _directFailureLogged = false;
  bool _relayFailureLogged = false;

  OpenP2PPath get _pendingPath => switch (_pendingRelay) {
    null => OpenP2PPath.unknown,
    false => OpenP2PPath.direct,
    true => OpenP2PPath.relay,
  };

  /// 节点重新启动或重新登录：之前的隧道全部作废。
  void _forgetTunnels() {
    _pendingRelay = null;
    _lastRtt = null;
    _directCheckOpen = _relayCheckOpen = false;
    _directFailureLogged = _relayFailureLogged = false;
  }

  OpenP2PLogEvent? parse(String rawLine) {
    if (rawLine.isEmpty) return null;
    final line = rawLine.substring(rawLine.indexOf(' ') + 1);
    // 网络切换后信令连接读超时（或被中断），节点随即关闭全部隧道并重新初始化
    if (line.contains('got restart channel') ||
        line.contains('keepAlive error')) {
      _forgetTunnels();
      return const OpenP2PSignalingLost();
    }

    Match? m;
    if ((m = _started.firstMatch(line)) != null) {
      _forgetTunnels();
      return OpenP2PNodeStarted(m![1]!);
    }
    if ((m = _natInfo.firstMatch(line)) != null) {
      return OpenP2PNatInfo(
        hasIpv4: m![1] == '1',
        upnp: m[2] == '1',
        natType: int.parse(m[3]!),
        publicIp: m[4]!.trim(),
      );
    }
    if ((m = _signedIn.firstMatch(line)) != null) {
      _forgetTunnels();
      return OpenP2PSignedIn(user: m![1]!, node: m[2]!);
    }
    if ((m = _appAdded.firstMatch(line)) != null) {
      return OpenP2PAppAdded(
        appName: m![1]!,
        peer: m[2]!,
        dstHost: m[3]!,
        dstPort: int.parse(m[4]!),
      );
    }
    if ((m = _tunnelCheck.firstMatch(line)) != null) {
      final relay = m![1] == 'Relay';
      _pendingRelay = relay;
      final checkOpen = relay ? _relayCheckOpen : _directCheckOpen;
      final failureLogged = relay ? _relayFailureLogged : _directFailureLogged;
      if (relay) {
        _relayCheckOpen = true;
        _relayFailureLogged = false;
      } else {
        _directCheckOpen = true;
        _directFailureLogged = false;
      }
      if (checkOpen && !failureLogged) {
        return OpenP2PTunnelFailed(path: _pendingPath, detail: silentFailure);
      }
      return OpenP2PTunnelCheck(peer: m[2]!, relay: relay);
    }
    if ((m = _relayNode.firstMatch(line)) != null) {
      return OpenP2PRelayNode(m![1]!);
    }
    if ((m = _attempt.firstMatch(line)) != null) {
      return OpenP2PConnectionAttempt(m![1]!);
    }
    if ((m = _connected.firstMatch(line)) != null) {
      return _tunnelConnected(m![1]!, _pendingPath);
    }
    if ((m = _punchOk.firstMatch(line)) != null) {
      return _tunnelConnected(m![1]!, _pendingPath);
    }
    if ((m = _tunnelClosed.firstMatch(line)) != null) {
      return OpenP2PTunnelClosed(m![1]!);
    }
    if ((m = _listening.firstMatch(line)) != null) {
      return OpenP2PListening(
        protocol: m![1]!,
        port: int.parse(m[2]!),
        started: m[3] == 'START',
      );
    }
    if ((m = _rtt.firstMatch(line)) != null) {
      _lastRtt = int.parse(m![1]!);
      return null;
    }
    if ((m = _connectTimeout.firstMatch(line)) != null) {
      return const OpenP2PConnectTimeout();
    }
    if ((m = _peerOffline.firstMatch(line)) != null) {
      return OpenP2PPeerOffline(m![1]!);
    }
    if ((m = _relayConnectError.firstMatch(line)) != null) {
      return _failed(OpenP2PPath.relay, m![1]!.trim());
    }
    if ((m = _buildError.firstMatch(line)) != null) {
      return _failed(
        m![1] == 'Relay' ? OpenP2PPath.relay : OpenP2PPath.direct,
        m[2]!.trim(),
      );
    }
    if ((m = _directTunnelError.firstMatch(line)) != null) {
      return _failed(_pendingPath, m![1]!.trim());
    }
    if ((m = _loginError.firstMatch(line)) != null) {
      return OpenP2PLoginError(m![1]!.trim());
    }
    if ((m = _initError.firstMatch(line)) != null) {
      return OpenP2PInitError(m![1]!.trim());
    }
    return null;
  }

  OpenP2PTunnelConnected _tunnelConnected(String method, OpenP2PPath path) {
    // 「intranet」只用来直连目标节点的局域网地址，不必靠前面的检查日志归类：
    // 重新登录后节点直接重建隧道，不再打印检查日志
    if (method == 'intranet') path = OpenP2PPath.direct;
    _pendingRelay = null;
    if (path == OpenP2PPath.direct) _directCheckOpen = false;
    if (path == OpenP2PPath.relay) _relayCheckOpen = false;
    final rtt = _lastRtt;
    _lastRtt = null;
    return OpenP2PTunnelConnected(method: method, path: path, rttMs: rtt);
  }

  OpenP2PTunnelFailed _failed(OpenP2PPath path, String detail) {
    if (path == OpenP2PPath.direct) _directFailureLogged = true;
    if (path == OpenP2PPath.relay) _relayFailureLogged = true;
    return OpenP2PTunnelFailed(path: path, detail: detail);
  }
}

/// 由日志事件归并出的节点状态。
///
/// 只反映日志里看得到的东西，用来显示和排查。INFO 级日志说不全：重新登录后的第一次
/// 中转尝试、手机作为被连一方的隧道，成功时都没有日志行（实测切到移动数据后直连一直
/// 没建成、中转却一直在用，日志里完全看不到中转）。所以「隧道到底能不能用」要以
/// 端到端探测为准，不能只看这里的 [listening]。
@immutable
class OpenP2PNodeStatus {
  const OpenP2PNodeStatus({
    this.version,
    this.natInfo,
    this.signedIn = false,
    this.user,
    this.node,
    this.peer,
    this.listening = false,
    this.listenPort,
    this.directConnected = false,
    this.relayConnected = false,
    this.directRttMs,
    this.relayRttMs,
    this.relayNode,
    this.directFailureCount = 0,
    this.lastDirectFailure,
    this.relayFailureCount = 0,
    this.lastRelayFailure,
    this.connectTimeoutCount = 0,
    this.peerOffline = false,
    this.lastError,
  });

  final String? version;
  final OpenP2PNatInfo? natInfo;
  final bool signedIn;
  final String? user;
  final String? node;
  final String? peer;

  /// 转发端口能用了（至少有一条到目标节点的隧道）。
  /// 隧道全断了以后端口其实还开着，但新连接只会挂住，所以不算。
  final bool listening;
  final int? listenPort;
  final bool directConnected;
  final bool relayConnected;
  final int? directRttMs;
  final int? relayRttMs;

  /// 服务器指派的中转节点名（只有 DEBUG 级日志才会出现）。
  final String? relayNode;
  final int directFailureCount;
  final String? lastDirectFailure;
  final int relayFailureCount;
  final String? lastRelayFailure;
  final int connectTimeoutCount;
  final bool peerOffline;
  final String? lastError;

  /// 重新登录意味着之前的隧道全部作废，只保留与隧道无关的信息
  /// （转发目标来自写死的规则，不会因为重新登录而变；监听端口也不会重开，
  /// 重新登录后不会再打印监听日志）。
  OpenP2PNodeStatus _relogin(OpenP2PSignedIn event) => OpenP2PNodeStatus(
    version: version,
    natInfo: natInfo,
    signedIn: true,
    user: event.user,
    node: event.node,
    peer: peer,
    listenPort: listenPort,
  );

  /// 一条隧道断了。到目标节点的那条是直连，到别的节点（中转节点）的那条是中转。
  OpenP2PNodeStatus _tunnelClosed({required bool direct}) {
    final stillDirect = direct ? false : directConnected;
    final stillRelay = direct ? relayConnected : false;
    return _copyWith(
      directConnected: stillDirect,
      relayConnected: stillRelay,
      listening: listening && (stillDirect || stillRelay),
    );
  }

  OpenP2PNodeStatus apply(OpenP2PLogEvent event) => switch (event) {
    // 节点进程重启后一切重来，只有写死的转发目标和端口还在
    OpenP2PNodeStarted() => OpenP2PNodeStatus(
      version: event.version,
      peer: peer,
      listenPort: listenPort,
    ),
    OpenP2PNatInfo() => _copyWith(natInfo: event),
    OpenP2PSignedIn() => _relogin(event),
    OpenP2PAppAdded() => _copyWith(peer: event.peer),
    OpenP2PRelayNode() => _copyWith(relayNode: event.name),
    OpenP2PTunnelConnected(path: OpenP2PPath.direct, rttMs: final rtt) =>
      _copyWith(
        listening: true,
        directConnected: true,
        directRttMs: rtt ?? directRttMs,
        peerOffline: false,
      ),
    OpenP2PTunnelConnected(path: OpenP2PPath.relay, rttMs: final rtt) =>
      _copyWith(
        listening: true,
        relayConnected: true,
        relayRttMs: rtt ?? relayRttMs,
        peerOffline: false,
      ),
    // 归不了类的隧道也算能用，只是不声称是直连还是中转
    OpenP2PTunnelConnected(path: OpenP2PPath.unknown) => _copyWith(
      listening: true,
      peerOffline: false,
    ),
    OpenP2PTunnelClosed() => _tunnelClosed(
      direct: peer == null || event.peer == peer,
    ),
    OpenP2PListening(started: true) => _copyWith(
      listening: true,
      listenPort: event.port,
      peerOffline: false,
    ),
    OpenP2PListening(started: false) => _copyWith(listening: false),
    OpenP2PTunnelFailed(path: OpenP2PPath.direct) => _copyWith(
      directFailureCount: directFailureCount + 1,
      lastDirectFailure: event.detail,
    ),
    OpenP2PTunnelFailed(path: OpenP2PPath.relay) => _copyWith(
      relayFailureCount: relayFailureCount + 1,
      lastRelayFailure: event.detail,
    ),
    OpenP2PTunnelFailed(path: OpenP2PPath.unknown) => this,
    OpenP2PConnectTimeout() => _copyWith(
      connectTimeoutCount: connectTimeoutCount + 1,
    ),
    OpenP2PPeerOffline() => _copyWith(peerOffline: true),
    OpenP2PSignalingLost() => _copyWith(
      signedIn: false,
      listening: false,
      directConnected: false,
      relayConnected: false,
      lastError: '信令连接断开，重连中',
    ),
    OpenP2PLoginError() => _copyWith(lastError: '登录失败：${event.detail}'),
    OpenP2PInitError() => _copyWith(lastError: '初始化失败：${event.detail}'),
    OpenP2PTunnelCheck() || OpenP2PConnectionAttempt() => this,
  };

  OpenP2PNodeStatus _copyWith({
    String? version,
    OpenP2PNatInfo? natInfo,
    bool? signedIn,
    String? user,
    String? node,
    String? peer,
    bool? listening,
    int? listenPort,
    bool? directConnected,
    bool? relayConnected,
    int? directRttMs,
    int? relayRttMs,
    String? relayNode,
    int? directFailureCount,
    String? lastDirectFailure,
    int? relayFailureCount,
    String? lastRelayFailure,
    int? connectTimeoutCount,
    bool? peerOffline,
    String? lastError,
  }) => OpenP2PNodeStatus(
    version: version ?? this.version,
    natInfo: natInfo ?? this.natInfo,
    signedIn: signedIn ?? this.signedIn,
    user: user ?? this.user,
    node: node ?? this.node,
    peer: peer ?? this.peer,
    listening: listening ?? this.listening,
    listenPort: listenPort ?? this.listenPort,
    directConnected: directConnected ?? this.directConnected,
    relayConnected: relayConnected ?? this.relayConnected,
    directRttMs: directRttMs ?? this.directRttMs,
    relayRttMs: relayRttMs ?? this.relayRttMs,
    relayNode: relayNode ?? this.relayNode,
    directFailureCount: directFailureCount ?? this.directFailureCount,
    lastDirectFailure: lastDirectFailure ?? this.lastDirectFailure,
    relayFailureCount: relayFailureCount ?? this.relayFailureCount,
    lastRelayFailure: lastRelayFailure ?? this.lastRelayFailure,
    connectTimeoutCount: connectTimeoutCount ?? this.connectTimeoutCount,
    peerOffline: peerOffline ?? this.peerOffline,
    lastError: lastError ?? this.lastError,
  );

  /// 一行可读状态。
  String get summary {
    if (!signedIn) {
      return lastError == null ? '未登录' : '未登录（$lastError）';
    }
    final target = peer ?? '目标节点';
    if (peerOffline) return '已登录，$target 离线';
    if (listening) {
      final String pathName;
      if (directConnected && relayConnected) {
        pathName = '直连与中转均可用';
      } else if (directConnected) {
        pathName = '直连就绪';
      } else if (relayConnected) {
        final via = relayNode == null ? '' : '，经 $relayNode';
        pathName = '中转就绪$via';
      } else {
        pathName = '隧道就绪';
      }
      final rtt = _currentRtt;
      final rttText = rtt == null ? '' : '，延迟 ${rtt}ms';
      // 直连能用但中转一直没建成时提醒一句：这种情况下直连一断就没有备用路径
      final backup = directConnected && !relayConnected && relayFailureCount > 0
          ? '；中转备份未建立（$relayFailureCount 次没连上）'
          : '';
      // 连接成功比监听日志早约 1 毫秒，这时端口还没出现在日志里
      final portText = listenPort == null ? '' : '，转发端口 $listenPort';
      return '已登录，$pathName（到 $target$rttText）$portText$backup';
    }
    if (directFailureCount > 0 && relayFailureCount > 0) {
      return '已登录，直连未成功（$directFailureCount 次），'
          '中转也没连上（$relayFailureCount 次），仍在重试';
    }
    if (directFailureCount > 0) {
      return '已登录，直连未成功（$directFailureCount 次），正在尝试中转';
    }
    if (relayFailureCount > 0) {
      return '已登录，中转未成功（$relayFailureCount 次），仍在重试';
    }
    return '已登录，正在建立到 $target 的隧道';
  }

  /// 当前走的那条路径的延迟；归不了类的隧道没有延迟可报。
  int? get _currentRtt {
    if (directConnected) return directRttMs ?? relayRttMs;
    if (relayConnected) return relayRttMs;
    return null;
  }
}

/// 逐行喂日志、维护 [OpenP2PNodeStatus]。
class OpenP2PNodeStatusTracker {
  OpenP2PNodeStatusTracker({OpenP2PLogParser? parser})
    : _parser = parser ?? OpenP2PLogParser();

  final OpenP2PLogParser _parser;
  OpenP2PNodeStatus _status = const OpenP2PNodeStatus();

  OpenP2PNodeStatus get status => _status;

  /// 返回这一行里识别出的事件（没有则为 null）。
  OpenP2PLogEvent? handleLine(String line) {
    final event = _parser.parse(line);
    if (event != null) _status = _status.apply(event);
    return event;
  }
}
