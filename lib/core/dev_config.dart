import 'package:openp2p_android/openp2p_android.dart';

/// 技术验证阶段用的开发参数，通过 `--dart-define` 注入，不落进仓库。
///
/// 正式构建里这些值全部为空；M1 接入设置存储后，节点名、目标节点等会改为用户设置。
class DevConfig {
  const DevConfig._();

  static const String embyUser = String.fromEnvironment('EMBY_USER');
  static const String embyPassword = String.fromEnvironment('EMBY_PASS');

  /// OpenP2P 账号级 node token（十进制数字串）。
  static const String openP2pToken = String.fromEnvironment('OPENP2P_TOKEN');

  /// 家里服务器在 OpenP2P 网络里的节点名，以及它上面 Emby 的端口。
  static const String peerNode = String.fromEnvironment(
    'OPENP2P_PEER_NODE',
    defaultValue: 'NeoSong.Mini',
  );
  static const int peerPort = int.fromEnvironment(
    'OPENP2P_PEER_PORT',
    defaultValue: 8096,
  );

  /// 节点在本机监听的转发端口。
  static const int localPort = int.fromEnvironment(
    'OPENP2P_LOCAL_PORT',
    defaultValue: 18096,
  );

  static const int shareBandwidthMbps = int.fromEnvironment(
    'OPENP2P_SHARE_MBPS',
    defaultValue: OpenP2PNodeConfig.defaultShareBandwidthMbps,
  );

  static bool get hasEmbyCredentials =>
      embyUser.isNotEmpty && embyPassword.isNotEmpty;
  static bool get hasOpenP2pToken => OpenP2PNodeConfig.isValidToken(
    OpenP2PNodeConfig.normalizeToken(openP2pToken),
  );
}
