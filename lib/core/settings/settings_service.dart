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
  static const _kLunaPort = 'home.luna_port';
  static const _kLunaLocalPort = 'home.luna_local_port';
  static const _kOpenListPort = 'home.openlist_port';
  static const _kOpenListLocalPort = 'home.openlist_local_port';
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
  static const _kSetupDone = 'setup.done';
  static const _kThemeMode = 'appearance.theme';
  static const _kDraft = 'setup.draft.';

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
      lunaPort:
          _prefs.getInt(_kLunaPort) ?? HomeNetworkSettings.defaultLunaPort,
      lunaLocalPort:
          _prefs.getInt(_kLunaLocalPort) ??
          HomeNetworkSettings.defaultLunaLocalPort,
      openListPort:
          _prefs.getInt(_kOpenListPort) ??
          HomeNetworkSettings.defaultOpenListPort,
      openListLocalPort:
          _prefs.getInt(_kOpenListLocalPort) ??
          HomeNetworkSettings.defaultOpenListLocalPort,
      shareBandwidthMbps:
          _prefs.getInt(_kShareMbps) ??
          HomeNetworkSettings.defaultShareBandwidthMbps,
      manualLanBase: _uri(_prefs.getString(_kManualLan)),
    ),
    account: _loadAccount(),
    deviceId: _prefs.getString(_kDeviceId) ?? '',
    rememberedLanBase: _uri(_prefs.getString(_kRememberedLan)),
    setupDone: _prefs.getBool(_kSetupDone) ?? false,
    themeMode: AppThemeMode.fromStored(_prefs.getString(_kThemeMode)),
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
    await _prefs.setInt(_kLunaPort, network.lunaPort);
    await _prefs.setInt(_kLunaLocalPort, network.lunaLocalPort);
    await _prefs.setInt(_kOpenListPort, network.openListPort);
    await _prefs.setInt(_kOpenListLocalPort, network.openListLocalPort);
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

  /// 首次配置向导走完。只置位，不回头。
  Future<void> markSetupDone() => _prefs.setBool(_kSetupDone, true);

  /// 深色还是浅色。启动时 Android 侧也读这个键来定窗口底色，键名要和那边对上。
  Future<void> saveThemeMode(AppThemeMode mode) =>
      _prefs.setString(_kThemeMode, mode.stored);

  Future<void> saveRememberedLanBase(Uri? base) =>
      _setUri(_kRememberedLan, base);

  /// 上次退出时服务器上可能还留着本设备的转码任务，下次启动要补发一次停止。
  bool get transcodePending => _prefs.getBool(_kTranscodePending) ?? false;

  Future<void> setTranscodePending(bool value) =>
      _prefs.setBool(_kTranscodePending, value);

  /// 向导填到一半的内容；没填过、或者配置已保存清掉了，就是 null。
  SetupDraft? loadSetupDraft() {
    // 以 token 这一列为哨兵：存草稿时一定会写它
    if (!_prefs.containsKey('${_kDraft}token')) return null;
    return SetupDraft(
      tunnelEnabled: _prefs.getBool('${_kDraft}tunnel') ?? true,
      token: _prefs.getString('${_kDraft}token') ?? '',
      homeNode: _prefs.getString('${_kDraft}home_node') ?? '',
      nodeName: _prefs.getString('${_kDraft}node_name') ?? '',
      embyPort: _prefs.getString('${_kDraft}emby_port') ?? '',
      localPort: _prefs.getString('${_kDraft}local_port') ?? '',
      lunaPort: _prefs.getString('${_kDraft}luna_port') ?? '',
      lunaLocalPort: _prefs.getString('${_kDraft}luna_local_port') ?? '',
      openListPort: _prefs.getString('${_kDraft}openlist_port') ?? '',
      openListLocalPort:
          _prefs.getString('${_kDraft}openlist_local_port') ?? '',
      lanBase: _prefs.getString('${_kDraft}lan_base') ?? '',
      shareBandwidthMbps:
          _prefs.getInt('${_kDraft}share_mbps') ??
          HomeNetworkSettings.defaultShareBandwidthMbps,
    );
  }

  Future<void> saveSetupDraft(SetupDraft draft) async {
    await _prefs.setBool('${_kDraft}tunnel', draft.tunnelEnabled);
    await _prefs.setString('${_kDraft}token', draft.token);
    await _prefs.setString('${_kDraft}home_node', draft.homeNode);
    await _prefs.setString('${_kDraft}node_name', draft.nodeName);
    await _prefs.setString('${_kDraft}emby_port', draft.embyPort);
    await _prefs.setString('${_kDraft}local_port', draft.localPort);
    await _prefs.setString('${_kDraft}luna_port', draft.lunaPort);
    await _prefs.setString('${_kDraft}luna_local_port', draft.lunaLocalPort);
    await _prefs.setString('${_kDraft}openlist_port', draft.openListPort);
    await _prefs.setString(
      '${_kDraft}openlist_local_port',
      draft.openListLocalPort,
    );
    await _prefs.setString('${_kDraft}lan_base', draft.lanBase);
    await _prefs.setInt('${_kDraft}share_mbps', draft.shareBandwidthMbps);
  }

  /// 配置保存成功后调用：草稿用不上了。
  Future<void> clearSetupDraft() async {
    final keys = _prefs
        .getKeys()
        .where((key) => key.startsWith(_kDraft))
        .toList();
    for (final key in keys) {
      await _prefs.remove(key);
    }
  }

  Uri? _uri(String? raw) =>
      raw == null || raw.isEmpty ? null : Uri.tryParse(raw);

  Future<void> _setUri(String key, Uri? value) => value == null
      ? _prefs.remove(key)
      : _prefs.setString(key, value.toString());
}
