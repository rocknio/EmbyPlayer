import 'package:flutter/foundation.dart' show immutable;

/// 节点日志级别，对应 OpenP2P `config.json` 的 `LogLevel`。
enum OpenP2PLogLevel {
  debug(0),
  info(1),
  warn(2),
  error(3);

  const OpenP2PLogLevel(this.value);

  final int value;

  static OpenP2PLogLevel fromValue(int value) => values.firstWhere(
    (e) => e.value == value,
    orElse: () => OpenP2PLogLevel.info,
  );
}

/// 一条端口转发规则：本机 `127.0.0.1:[srcPort]` → [peerNode] 的 [dstHost]:[dstPort]。
@immutable
class OpenP2PForward {
  const OpenP2PForward({
    required this.appName,
    required this.srcPort,
    required this.peerNode,
    this.dstHost = '127.0.0.1',
    required this.dstPort,
  });

  /// 转发规则的名字，写进 config.json `apps[].AppName`。
  /// 一份配置里的多条规则要互不相同，节点按它区分规则。
  final String appName;

  /// 节点在本机监听的端口（只绑回环地址）。
  final int srcPort;

  /// 目标节点名，例如家里服务器在 OpenP2P 网络里的名字。
  final String peerNode;

  /// 目标地址，在目标节点那一侧解析。
  final String dstHost;

  final int dstPort;

  Map<String, Object?> toMap() => {
    'appName': appName,
    'srcPort': srcPort,
    'peerNode': peerNode,
    'dstHost': dstHost,
    'dstPort': dstPort,
  };
}

extension OpenP2PForwardValidation on OpenP2PForward {
  /// 单条规则的校验；null 表示合法。
  String? validate() {
    if (appName.trim().isEmpty) return '名字不能为空';
    if (srcPort < 1 || srcPort > 65535) return '本机监听端口非法';
    if (dstPort < 1 || dstPort > 65535) return '目标端口非法';
    if (peerNode.trim().isEmpty) return '目标节点名不能为空';
    if (dstHost.trim().isEmpty) return '目标地址不能为空';
    return null;
  }
}

/// 启动一个 OpenP2P 节点所需的全部参数。
@immutable
class OpenP2PNodeConfig {
  const OpenP2PNodeConfig({
    required this.token,
    required this.nodeName,
    required this.forwards,
    this.shareBandwidthMbps = defaultShareBandwidthMbps,
    this.logLevel = OpenP2PLogLevel.info,
    this.serverHost,
    this.serverPort,
  });

  /// OpenP2P 的带宽共享默认值（Mbps）。0 表示不共享，同时也就用不了公共中转。
  static const int defaultShareBandwidthMbps = 10;

  static final RegExp _tokenDigits = RegExp(r'^\d{1,20}$');

  /// uint64 的上限，按等长十进制字符串比较。
  static const String _maxUint64 = '18446744073709551615';

  static const int minNodeNameLength = 8;
  static const int maxNodeNameLength = 31;

  /// 账号级 node token（十进制数字串）。
  final String token;

  /// 本机节点名，OpenP2P 要求 8–31 个字符且全网唯一。
  final String nodeName;

  /// 转发规则列表：一条一个本地端口，例如 Emby 和 LunaTV 各一条。
  final List<OpenP2PForward> forwards;

  /// 提供给别人中转用的带宽（Mbps），0 表示不共享。
  final int shareBandwidthMbps;

  final OpenP2PLogLevel logLevel;

  /// 信令服务器；留空用 OpenP2P 内置默认值。
  final String? serverHost;

  final int? serverPort;

  /// 把粘贴来的 token 规整为纯数字串。
  static String normalizeToken(String raw) =>
      raw.replaceAll(RegExp(r'\s+'), '');

  static bool isValidToken(String token) {
    if (!_tokenDigits.hasMatch(token)) return false;
    return token.length < _maxUint64.length || token.compareTo(_maxUint64) <= 0;
  }

  static bool isValidNodeName(String name) =>
      name.length >= minNodeNameLength && name.length <= maxNodeNameLength;

  /// 校验配置，返回第一条错误信息；合法时返回 null。
  String? validate() {
    if (!isValidToken(token)) return 'token 必须是不超过 uint64 的十进制数字串';
    if (!isValidNodeName(nodeName)) return '节点名长度须在 8–31 个字符之间';
    if (shareBandwidthMbps < 0) return '共享带宽不能为负数';
    if (forwards.isEmpty) return '至少要有一条转发规则';
    final names = <String>{};
    for (final forward in forwards) {
      final error = forward.validate();
      if (error != null) return '转发「${forward.appName}」$error';
      if (!names.add(forward.appName)) {
        return '转发规则的名字要互不相同：「${forward.appName}」重复了';
      }
    }
    return null;
  }

  Map<String, Object?> toMap() => {
    'token': token,
    'nodeName': nodeName,
    'shareBandwidthMbps': shareBandwidthMbps,
    'logLevel': logLevel.value,
    'serverHost': serverHost,
    'serverPort': serverPort,
    'forwards': [for (final forward in forwards) forward.toMap()],
  };

  /// 便于写日志和报错的摘要，不含 token 本身。
  Map<String, Object?> toRedactedMap() => {
    ...toMap(),
    'token': token.isEmpty ? '<empty>' : '<${token.length} digits>',
  };

  OpenP2PNodeConfig copyWith({
    String? token,
    String? nodeName,
    List<OpenP2PForward>? forwards,
    int? shareBandwidthMbps,
    OpenP2PLogLevel? logLevel,
    String? serverHost,
    int? serverPort,
  }) => OpenP2PNodeConfig(
    token: token ?? this.token,
    nodeName: nodeName ?? this.nodeName,
    forwards: forwards ?? this.forwards,
    shareBandwidthMbps: shareBandwidthMbps ?? this.shareBandwidthMbps,
    logLevel: logLevel ?? this.logLevel,
    serverHost: serverHost ?? this.serverHost,
    serverPort: serverPort ?? this.serverPort,
  );
}
