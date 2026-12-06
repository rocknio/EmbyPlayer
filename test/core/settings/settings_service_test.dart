import 'package:embyplayer/core/settings/app_settings.dart';
import 'package:embyplayer/core/settings/settings_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SettingsService service;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    service = SettingsService(await SharedPreferences.getInstance());
  });

  test('初始为默认值，没有登录态', () {
    final settings = service.load();

    expect(settings.network.homeNode, HomeNetworkSettings.defaultHomeNode);
    expect(settings.network.embyPort, 8096);
    expect(settings.network.localPort, 18096);
    expect(settings.network.shareBandwidthMbps, 10);
    expect(settings.network.hasToken, isFalse);
    expect(settings.network.nodeName, '');
    expect(settings.network.manualLanBase, isNull);
    expect(settings.network.tunnelBase.toString(), 'http://127.0.0.1:18096');
    expect(settings.account, isNull);
    expect(settings.deviceId, '');
    expect(settings.rememberedLanBase, isNull);
    expect(settings.isSetUp, isFalse);
    expect(service.transcodePending, isFalse);
  });

  test('网络设置、登录态、设备 Id、局域网地址、转码标记都能存能读', () async {
    final network = HomeNetworkSettings(
      homeNode: 'Home.Mini',
      openP2pToken: '1234567890123456789',
      nodeName: '24090RA29C-45QU',
      embyPort: 8097,
      localPort: 18097,
      shareBandwidthMbps: 20,
      manualLanBase: Uri.parse('http://192.168.2.29:8096'),
    );
    const account = EmbyAccount(
      userId: 'user-1',
      userName: 'alice',
      accessToken: 'access-token',
      serverId: 'server-1',
      serverName: 'Mac-mini',
    );
    final uri = Uri.parse('http://192.168.2.31:8096');

    await service.saveNetwork(network);
    await service.saveAccount(account);
    await service.saveDeviceId('device-1');
    await service.saveRememberedLanBase(uri);
    await service.setTranscodePending(true);

    // 重新读一遍，确认是真的落了盘
    final reloaded = SettingsService(await SharedPreferences.getInstance())
        .load();
    expect(reloaded.network, network);
    expect(reloaded.account, account);
    expect(reloaded.deviceId, 'device-1');
    expect(reloaded.rememberedLanBase, uri);
    expect(reloaded.isSetUp, isTrue);
    expect(reloaded.network.tunnelBase.toString(), 'http://127.0.0.1:18097');
    expect(reloaded.network.tokenPreview, '已设置（尾号 6789）');
    expect(service.transcodePending, isTrue);

    await service.saveAccount(null);
    await service.saveRememberedLanBase(null);
    await service.setTranscodePending(false);
    await service.saveNetwork(network.copyWith(clearManualLanBase: true));
    final cleared = service.load();
    expect(cleared.account, isNull);
    expect(cleared.rememberedLanBase, isNull);
    expect(cleared.network.manualLanBase, isNull);
    expect(service.transcodePending, isFalse);
  });

  test('登录态缺了关键字段就当作没登录', () async {
    SharedPreferences.setMockInitialValues({'emby.token': 'orphan-token'});
    expect(service.load().account, isNull);
  });

  test('网络设置转成节点配置：去掉 token 里的空白，不合法时给 null', () {
    const base = HomeNetworkSettings(
      nodeName: 'Model-ABCD',
      homeNode: ' Home.Mini ',
    );
    final config = base
        .copyWith(openP2pToken: ' 1234567890123456789\n')
        .toNodeConfig();
    expect(config?.token, '1234567890123456789');
    expect(config?.nodeName, 'Model-ABCD');
    expect(config?.forward.peerNode, 'Home.Mini');
    expect(config?.forward.srcPort, 18096);
    expect(config?.forward.dstPort, 8096);
    expect(config?.shareBandwidthMbps, 10);

    expect(base.toNodeConfig(), isNull);
    expect(base.copyWith(openP2pToken: 'abc').toNodeConfig(), isNull);
    expect(
      base
          .copyWith(openP2pToken: '12345678901', nodeName: 'short')
          .toNodeConfig(),
      isNull,
    );
  });

  test('token 缩略不露全貌', () {
    expect(const HomeNetworkSettings().tokenPreview, '未设置');
    expect(
      const HomeNetworkSettings(openP2pToken: '12345678').tokenPreview,
      '已设置（尾号 5678）',
    );
    expect(const HomeNetworkSettings(openP2pToken: '1234').tokenPreview, '已设置');
  });
}
