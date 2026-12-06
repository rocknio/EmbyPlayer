import 'package:shared_preferences/shared_preferences.dart';

import 'app_settings.dart';

/// 设置与登录态的落盘（应用私有的 SharedPreferences）。
class SettingsService {
  SettingsService(this._prefs);

  final SharedPreferences _prefs;

  static const _kHomeNode = 'home.node';
  static const _kToken = 'home.token';
  static const _kNodeName = 'home.node_name';
  static const _kEmbyPort = 'home.emby_port';
  static const _kLocalPort = 'home.local_port';
  static const _kShareMbps = 'home.share_mbps';
  static const _kManualLan = 'home.manual_lan_base';

  static const _kUserId = 'emby.user_id';
  static const _kUserName = 'emby.user_name';
  static const _kAccessToken = 'emby.token';
  static const _kServerId = 'emby.server_id';
  static const _kServerName = 'emby.server_name';

  static const _kDeviceId = 'device.id';
  static const _kRememberedLan = 'link.lan_base';
  static const _kTranscodePending = 'transcode.pending';

  AppSettings load() => AppSettings(
    network: HomeNetworkSettings(
      homeNode:
          _prefs.getString(_kHomeNode) ?? HomeNetworkSettings.defaultHomeNode,
      openP2pToken: _prefs.getString(_kToken) ?? '',
      nodeName: _prefs.getString(_kNodeName) ?? '',
      embyPort:
          _prefs.getInt(_kEmbyPort) ?? HomeNetworkSettings.defaultEmbyPort,
      localPort:
          _prefs.getInt(_kLocalPort) ?? HomeNetworkSettings.defaultLocalPort,
      shareBandwidthMbps:
          _prefs.getInt(_kShareMbps) ??
          HomeNetworkSettings.defaultShareBandwidthMbps,
      manualLanBase: _uri(_prefs.getString(_kManualLan)),
    ),
    account: _loadAccount(),
    deviceId: _prefs.getString(_kDeviceId) ?? '',
    rememberedLanBase: _uri(_prefs.getString(_kRememberedLan)),
  );

  EmbyAccount? _loadAccount() {
    final token = _prefs.getString(_kAccessToken);
    final userId = _prefs.getString(_kUserId);
    if (token == null || token.isEmpty || userId == null || userId.isEmpty) {
      return null;
    }
    return EmbyAccount(
      userId: userId,
      userName: _prefs.getString(_kUserName) ?? '',
      accessToken: token,
      serverId: _prefs.getString(_kServerId) ?? '',
      serverName: _prefs.getString(_kServerName) ?? '',
    );
  }

  Future<void> saveNetwork(HomeNetworkSettings network) async {
    await _prefs.setString(_kHomeNode, network.homeNode);
    await _prefs.setString(_kToken, network.openP2pToken);
    await _prefs.setString(_kNodeName, network.nodeName);
    await _prefs.setInt(_kEmbyPort, network.embyPort);
    await _prefs.setInt(_kLocalPort, network.localPort);
    await _prefs.setInt(_kShareMbps, network.shareBandwidthMbps);
    await _setUri(_kManualLan, network.manualLanBase);
  }

  /// 退出登录就传 null，令牌一起清掉。
  Future<void> saveAccount(EmbyAccount? account) async {
    if (account == null) {
      await _prefs.remove(_kUserId);
      await _prefs.remove(_kUserName);
      await _prefs.remove(_kAccessToken);
      await _prefs.remove(_kServerId);
      await _prefs.remove(_kServerName);
      return;
    }
    await _prefs.setString(_kUserId, account.userId);
    await _prefs.setString(_kUserName, account.userName);
    await _prefs.setString(_kAccessToken, account.accessToken);
    await _prefs.setString(_kServerId, account.serverId);
    await _prefs.setString(_kServerName, account.serverName);
  }

  Future<void> saveDeviceId(String id) => _prefs.setString(_kDeviceId, id);

  Future<void> saveRememberedLanBase(Uri? base) =>
      _setUri(_kRememberedLan, base);

  /// 上次退出时服务器上可能还留着本设备的转码任务，下次启动要补发一次停止。
  bool get transcodePending => _prefs.getBool(_kTranscodePending) ?? false;

  Future<void> setTranscodePending(bool value) =>
      _prefs.setBool(_kTranscodePending, value);

  Uri? _uri(String? raw) =>
      raw == null || raw.isEmpty ? null : Uri.tryParse(raw);

  Future<void> _setUri(String key, Uri? value) => value == null
      ? _prefs.remove(key)
      : _prefs.setString(key, value.toString());
}
