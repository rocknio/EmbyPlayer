import 'package:dio/dio.dart';

import '../connection/home_link.dart';
import '../settings/app_settings.dart';
import '../settings/settings_service.dart';
import 'emby_client.dart';
import 'emby_models.dart';

/// 发 Emby 请求的入口：地址跟着链路走，连接类失败会重新选路再试一次。
///
/// 经隧道的请求有两种失败法：隧道没通时连接被拒，隧道刚建好或正在重连时连接能建立
/// 但没人应答（实测出现过一次）。所以不把失败直接抛给界面，先重新选路，
/// 选出一条能用的路再试一次。
class EmbyApi {
  EmbyApi({
    required this.link,
    required this.dio,
    required this.settings,
    required this.onUnauthorized,
  });

  final HomeLink link;
  final Dio dio;
  final AppSettings Function() settings;

  /// 服务器说令牌失效了（401）：清掉登录态，让界面回到登录。
  final Future<void> Function() onUnauthorized;

  /// 还没登录时为 null。
  EmbyClient? get client {
    final current = settings();
    final account = current.account;
    final base = link.state.base;
    if (account == null || base == null) return null;
    return clientFor(base);
  }

  EmbyClient clientFor(Uri base) {
    final current = settings();
    return EmbyClient(
      baseUrl: base,
      dio: dio,
      deviceId: current.deviceId,
      // 服务器后台的设备列表里按它区分各台手机、电视
      deviceName: current.network.nodeName.trim().isEmpty
          ? 'Android'
          : current.network.nodeName.trim(),
      accessToken: current.account?.accessToken,
    );
  }

  /// 用当前地址执行一次请求。
  ///
  /// 连接类失败（超时、被拒、连接被重置）且重新选路后仍然在线，就再试一次；
  /// 服务器明确返回的错误（401 除外）不重试。
  Future<T> run<T>(Future<T> Function(EmbyClient client) action) async {
    final client = this.client;
    if (client == null) throw StateError('还没连上家里服务器，或者还没登录');
    try {
      return await action(client);
    } on EmbyApiException catch (e) {
      if (e.isUnauthorized) {
        await onUnauthorized();
        rethrow;
      }
      if (e.statusCode != 0) rethrow;
      final fresh = await link.refresh();
      if (!fresh.isOnline) rethrow;
      return action(clientFor(fresh.base!));
    }
  }
}

/// Emby 登录态：登录、退出。令牌与用户信息落在设置里，下次启动直接可用。
class EmbySession {
  EmbySession({required this.store, required this.api});

  final SettingsService store;
  final EmbyApi api;

  /// 用用户名密码登录当前链路上的那台服务器。
  Future<EmbyUser> login(String username, String password) async {
    final link = api.link.state;
    final base = link.base;
    if (!link.isOnline || base == null) throw StateError('还没连上家里服务器');
    final result = await api
        .clientFor(base)
        .withAccessToken(null)
        .authenticateByName(username, password);
    await store.saveAccount(
      EmbyAccount(
        userId: result.user.id,
        userName: result.user.name,
        accessToken: result.accessToken,
        serverId: result.serverId,
        serverName: link.server?.serverName ?? '',
      ),
    );
    return result.user;
  }

  Future<void> logout() => store.saveAccount(null);
}
