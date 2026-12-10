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
    this.lunaPort = defaultLunaPort,
    this.lunaLocalPort = defaultLunaLocalPort,
    this.openListPort = defaultOpenListPort,
    this.openListLocalPort = defaultOpenListLocalPort,
    this.shareBandwidthMbps = defaultShareBandwidthMbps,
    this.manualLanBase,
  });

  /// 家里服务器在 OpenP2P 网络里的节点名。
  final String homeNode;

  /// OpenP2P 账号级 node token（一串十进制数字）。留空表示只在家里局域网用。
  final String openP2pToken;

  /// 本机在 OpenP2P 网络里的节点名（设备型号加 4 位随机，可以改）。
  final String nodeName;

  /// 家里 Emby 的端口和节点在本机的转发端口。
  final int embyPort;
  final int localPort;

  /// 家里 LunaTV 的端口和节点在本机的转发端口（与 Emby 同一台机器）。
  final int lunaPort;
  final int lunaLocalPort;

  /// 家里 OpenList 的端口和本机转发端口。
  ///
  /// 和 OpenListPlayer 约定好的默认值：两个 App 同 token、同一种转发清单，
  /// 谁先起来谁建隧道，另一个直接用，不必各起一个节点。
  final int openListPort;
  final int openListLocalPort;

  /// 给别人的节点共享多少带宽。
  final int shareBandwidthMbps;

  /// 手动指定的家里 Emby 局域网地址；留空时靠自动发现。
  final Uri? manualLanBase;

  static const String defaultHomeNode = 'NeoSong.Mini';
  static const int defaultEmbyPort = 8096;
  static const int defaultLocalPort = 18096;
  static const int defaultLunaPort = 3000;
  static const int defaultLunaLocalPort = 13000;
  static const int defaultOpenListPort = 5244;
  static const int defaultOpenListLocalPort = 15244;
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

  /// LunaTV 的隧道入口：同样是本机转发端口，映射到家里的 3000。
  Uri get lunaTunnelBase =>
      Uri(scheme: 'http', host: '127.0.0.1', port: lunaLocalPort);

  HomeNetworkSettings copyWith({
    String? homeNode,
    String? openP2pToken,
    String? nodeName,
    int? embyPort,
    int? localPort,
    int? lunaPort,
    int? lunaLocalPort,
    int? openListPort,
    int? openListLocalPort,
    int? shareBandwidthMbps,
    Uri? manualLanBase,
    bool clearManualLanBase = false,
  }) => HomeNetworkSettings(
    homeNode: homeNode ?? this.homeNode,
    openP2pToken: openP2pToken ?? this.openP2pToken,
    nodeName: nodeName ?? this.nodeName,
    embyPort: embyPort ?? this.embyPort,
    localPort: localPort ?? this.localPort,
    lunaPort: lunaPort ?? this.lunaPort,
    lunaLocalPort: lunaLocalPort ?? this.lunaLocalPort,
    openListPort: openListPort ?? this.openListPort,
    openListLocalPort: openListLocalPort ?? this.openListLocalPort,
    shareBandwidthMbps: shareBandwidthMbps ?? this.shareBandwidthMbps,
    manualLanBase: clearManualLanBase
        ? null
        : (manualLanBase ?? this.manualLanBase),
  );

  /// 转成启动节点用的配置；token 或节点名不合法时返回 null。
  ///
  /// [skipLocalPorts]：本机已经被别人占着的端口（另一个 App 的节点已经在转发）。
  /// 这些转发这一轮就不建了——端口绑不上会让节点启动失败或刷错误日志。
  OpenP2PNodeConfig? toNodeConfig({Set<int> skipLocalPorts = const {}}) {
    // token 是从网页或聊天软件复制来的，可能带着看不见的空白字符
    final token = OpenP2PNodeConfig.normalizeToken(openP2pToken);
    if (!OpenP2PNodeConfig.isValidToken(token)) return null;
    final name = nodeName.trim();
    if (!OpenP2PNodeConfig.isValidNodeName(name)) return null;
    final peer = homeNode.trim();
    return OpenP2PNodeConfig(
      token: token,
      nodeName: name,
      shareBandwidthMbps: shareBandwidthMbps,
      // 家里同一台机器上的几个服务各占一条转发。这份清单和 OpenListPlayer 约定的一致：
      // 两个 App 谁先起来谁建全量的隧道，另一个探测到端口能用就直接借
      forwards: [
        if (!skipLocalPorts.contains(localPort))
          OpenP2PForward(
            appName: 'emby',
            srcPort: localPort,
            peerNode: peer,
            dstPort: embyPort,
          ),
        if (!skipLocalPorts.contains(lunaLocalPort))
          OpenP2PForward(
            appName: 'lunatv',
            srcPort: lunaLocalPort,
            peerNode: peer,
            dstPort: lunaPort,
          ),
        if (!skipLocalPorts.contains(openListLocalPort))
          OpenP2PForward(
            appName: 'openlist',
            srcPort: openListLocalPort,
            peerNode: peer,
            dstPort: openListPort,
          ),
      ],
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
          other.lunaPort == lunaPort &&
          other.lunaLocalPort == lunaLocalPort &&
          other.openListPort == openListPort &&
          other.openListLocalPort == openListLocalPort &&
          other.shareBandwidthMbps == shareBandwidthMbps &&
          other.manualLanBase == manualLanBase;

  @override
  int get hashCode => Object.hash(
    homeNode,
    openP2pToken,
    nodeName,
    embyPort,
    localPort,
    lunaPort,
    lunaLocalPort,
    openListPort,
    openListLocalPort,
    shareBandwidthMbps,
    manualLanBase,
  );
}

/// 初始配置向导填到一半的内容。
///
/// 还没点「保存并连接」就离开了（比如切去复制 token 时被系统回收），下次进来
/// 接着填；配置保存成功后清掉。文本字段原样存，填了一半、还不合法的也照样还原。
@immutable
class SetupDraft {
  const SetupDraft({
    required this.tunnelEnabled,
    required this.token,
    required this.homeNode,
    required this.nodeName,
    required this.embyPort,
    required this.localPort,
    required this.lunaPort,
    required this.lunaLocalPort,
    required this.openListPort,
    required this.openListLocalPort,
    required this.lanBase,
    required this.shareBandwidthMbps,
  });

  /// 走 OpenP2P（出门也能连）还是只在家里局域网用。
  final bool tunnelEnabled;

  final String token;
  final String homeNode;

  /// 这台设备在 OpenP2P 里的节点名。
  final String nodeName;
  final String embyPort;
  final String localPort;
  final String lunaPort;
  final String lunaLocalPort;
  final String openListPort;
  final String openListLocalPort;

  /// 家里 Emby 的局域网地址。
  final String lanBase;
  final int shareBandwidthMbps;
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

/// 界面用深色还是浅色。
enum AppThemeMode {
  /// 跟着系统的深色模式走。
  system('system', '跟随系统'),

  /// 一直是浅色。
  light('light', '浅色'),

  /// 一直是深色。
  dark('dark', '深色');

  const AppThemeMode(this.stored, this.label);

  /// 落盘用的名字。
  final String stored;

  /// 设置里显示的名字。
  final String label;

  /// 从落盘的值读回来；认不得的一律当跟随系统。
  static AppThemeMode fromStored(String? value) =>
      values.firstWhere((mode) => mode.stored == value, orElse: () => system);
}

/// 应用的全部设置。
@immutable
class AppSettings {
  const AppSettings({
    this.network = const HomeNetworkSettings(),
    this.account,
    this.deviceId = '',
    this.rememberedLanBase,
    this.setupDone = false,
    this.themeMode = AppThemeMode.system,
  });

  final HomeNetworkSettings network;
  final EmbyAccount? account;

  /// 服务器用它区分设备，同一台设备保持不变；首次启动时生成。
  final String deviceId;

  /// 上次在家连通的 Emby 局域网地址。下次打开先试它，不必每次都广播找。
  final Uri? rememberedLanBase;

  /// 完成过首次配置向导。登录 Emby 在网页里做，App 不再要求登录；
  /// 早期版本登录过的（有账号）也算完成，升级后不再弹向导。
  final bool setupDone;

  /// 深色还是浅色；默认跟着系统走。
  final AppThemeMode themeMode;

  bool get isSetUp => setupDone || account != null;

  AppSettings copyWith({
    HomeNetworkSettings? network,
    EmbyAccount? account,
    bool clearAccount = false,
    String? deviceId,
    Uri? rememberedLanBase,
    bool clearRememberedLanBase = false,
    bool setupDone = false,
    AppThemeMode? themeMode,
  }) => AppSettings(
    network: network ?? this.network,
    account: clearAccount ? null : (account ?? this.account),
    deviceId: deviceId ?? this.deviceId,
    rememberedLanBase: clearRememberedLanBase
        ? null
        : (rememberedLanBase ?? this.rememberedLanBase),
    setupDone: setupDone || this.setupDone,
    themeMode: themeMode ?? this.themeMode,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppSettings &&
          other.network == network &&
          other.account == account &&
          other.deviceId == deviceId &&
          other.rememberedLanBase == rememberedLanBase &&
          other.setupDone == setupDone &&
          other.themeMode == themeMode;

  @override
  int get hashCode => Object.hash(
    network,
    account,
    deviceId,
    rememberedLanBase,
    setupDone,
    themeMode,
  );
}
