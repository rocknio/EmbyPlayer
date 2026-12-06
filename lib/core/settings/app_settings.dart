import 'package:flutter/foundation.dart' show immutable;
import 'package:openp2p_android/openp2p_android.dart';

/// 到家里服务器所需的网络配置：OpenP2P 节点这一侧的参数。
///
/// 纯数据，一家人每台设备都一样（除了本机节点名），以后可以从手机推送到电视。
@immutable
class HomeNetworkSettings {
  const HomeNetworkSettings({
    this.homeNode = defaultHomeNode,
    this.openP2pToken = '',
    this.nodeName = '',
    this.embyPort = defaultEmbyPort,
    this.localPort = defaultLocalPort,
    this.shareBandwidthMbps = defaultShareBandwidthMbps,
    this.manualLanBase,
  });

  /// 家里服务器在 OpenP2P 网络里的节点名。
  final String homeNode;

  /// OpenP2P 账号级 node token（一串十进制数字）。留空表示只在家里局域网用。
  final String openP2pToken;

  /// 本机在 OpenP2P 网络里的节点名（设备型号加 4 位随机，可以改）。
  final String nodeName;

  /// 家里服务器上 Emby 的端口，以及节点在本机监听的转发端口。
  final int embyPort;
  final int localPort;

  /// 给别人的节点共享多少带宽。
  final int shareBandwidthMbps;

  /// 手动指定的家里 Emby 局域网地址；留空时靠自动发现。
  final Uri? manualLanBase;

  static const String defaultHomeNode = 'NeoSong.Mini';
  static const int defaultEmbyPort = 8096;
  static const int defaultLocalPort = 18096;
  static const int defaultShareBandwidthMbps = 10;

  bool get hasToken => openP2pToken.isNotEmpty;

  /// 给人看的 token：只露尾号。日志和界面缩略都用它，别把完整的打出来。
  String get tokenPreview {
    if (!hasToken) return '未设置';
    // 太短的要么不合法、要么露尾号就等于全露
    return openP2pToken.length < 8
        ? '已设置'
        : '已设置（尾号 ${openP2pToken.substring(openP2pToken.length - 4)}）';
  }

  /// 节点在本机的转发端口：家里 Emby 的请求经隧道时都发到这里。
  Uri get tunnelBase => Uri(scheme: 'http', host: '127.0.0.1', port: localPort);

  HomeNetworkSettings copyWith({
    String? homeNode,
    String? openP2pToken,
    String? nodeName,
    int? embyPort,
    int? localPort,
    int? shareBandwidthMbps,
    Uri? manualLanBase,
    bool clearManualLanBase = false,
  }) => HomeNetworkSettings(
    homeNode: homeNode ?? this.homeNode,
    openP2pToken: openP2pToken ?? this.openP2pToken,
    nodeName: nodeName ?? this.nodeName,
    embyPort: embyPort ?? this.embyPort,
    localPort: localPort ?? this.localPort,
    shareBandwidthMbps: shareBandwidthMbps ?? this.shareBandwidthMbps,
    manualLanBase: clearManualLanBase
        ? null
        : (manualLanBase ?? this.manualLanBase),
  );

  /// 转成启动节点用的配置；token 或节点名不合法时返回 null。
  OpenP2PNodeConfig? toNodeConfig() {
    // token 是从网页或聊天软件复制来的，可能带着看不见的空白字符
    final token = OpenP2PNodeConfig.normalizeToken(openP2pToken);
    if (!OpenP2PNodeConfig.isValidToken(token)) return null;
    final name = nodeName.trim();
    if (!OpenP2PNodeConfig.isValidNodeName(name)) return null;
    return OpenP2PNodeConfig(
      token: token,
      nodeName: name,
      shareBandwidthMbps: shareBandwidthMbps,
      forward: OpenP2PForward(
        srcPort: localPort,
        peerNode: homeNode.trim(),
        dstPort: embyPort,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HomeNetworkSettings &&
          other.homeNode == homeNode &&
          other.openP2pToken == openP2pToken &&
          other.nodeName == nodeName &&
          other.embyPort == embyPort &&
          other.localPort == localPort &&
          other.shareBandwidthMbps == shareBandwidthMbps &&
          other.manualLanBase == manualLanBase;

  @override
  int get hashCode => Object.hash(
    homeNode,
    openP2pToken,
    nodeName,
    embyPort,
    localPort,
    shareBandwidthMbps,
    manualLanBase,
  );
}

/// 已登录的 Emby 账号。访问令牌等同于长期密码，不要打进日志。
@immutable
class EmbyAccount {
  const EmbyAccount({
    required this.userId,
    required this.userName,
    required this.accessToken,
    required this.serverId,
    this.serverName = '',
  });

  final String userId;
  final String userName;
  final String accessToken;

  /// 登录的那台服务器的 Id。局域网里自动发现的 Emby 要和它一致才认，防止连到别处。
  final String serverId;
  final String serverName;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EmbyAccount &&
          other.userId == userId &&
          other.userName == userName &&
          other.accessToken == accessToken &&
          other.serverId == serverId &&
          other.serverName == serverName;

  @override
  int get hashCode =>
      Object.hash(userId, userName, accessToken, serverId, serverName);
}

/// 应用的全部设置。
@immutable
class AppSettings {
  const AppSettings({
    this.network = const HomeNetworkSettings(),
    this.account,
    this.deviceId = '',
    this.rememberedLanBase,
  });

  final HomeNetworkSettings network;
  final EmbyAccount? account;

  /// 服务器用它区分设备，同一台设备保持不变；首次启动时生成。
  final String deviceId;

  /// 上次在家连通的 Emby 局域网地址。下次打开先试它，不必每次都广播找。
  final Uri? rememberedLanBase;

  /// 登录过 Emby 就算配置完成。
  bool get isSetUp => account != null;

  AppSettings copyWith({
    HomeNetworkSettings? network,
    EmbyAccount? account,
    bool clearAccount = false,
    String? deviceId,
    Uri? rememberedLanBase,
    bool clearRememberedLanBase = false,
  }) => AppSettings(
    network: network ?? this.network,
    account: clearAccount ? null : (account ?? this.account),
    deviceId: deviceId ?? this.deviceId,
    rememberedLanBase: clearRememberedLanBase
        ? null
        : (rememberedLanBase ?? this.rememberedLanBase),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppSettings &&
          other.network == network &&
          other.account == account &&
          other.deviceId == deviceId &&
          other.rememberedLanBase == rememberedLanBase;

  @override
  int get hashCode =>
      Object.hash(network, account, deviceId, rememberedLanBase);
}
