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

  test('初始为默认值', () {
    final settings = service.load();

    expect(settings.network.homeNode, HomeNetworkSettings.defaultHomeNode);
    expect(settings.network.embyPort, 8096);
    expect(settings.network.localPort, 18096);
    expect(settings.network.shareBandwidthMbps, 10);
    expect(settings.network.hasToken, isFalse);
    expect(settings.network.nodeName, '');
    expect(settings.network.manualLanBase, isNull);
    expect(settings.network.tunnelBase.toString(), 'http://127.0.0.1:18096');
    expect(settings.rememberedLanBase, isNull);
    expect(settings.isSetUp, isFalse);
  });

  test('网络设置、局域网地址都能存能读', () async {
    final network = HomeNetworkSettings(
      homeNode: 'Home.Mini',
      openP2pToken: '1234567890123456789',
      nodeName: '24090RA29C-45QU',
      embyPort: 8097,
      localPort: 18097,
      shareBandwidthMbps: 20,
      manualLanBase: Uri.parse('http://192.168.2.29:8096'),
    );
    final uri = Uri.parse('http://192.168.2.31:8096');

    await service.saveNetwork(network);
    await service.saveRememberedLanBase(uri);

    // 重新读一遍，确认是真的落了盘
    final reloaded = SettingsService(
      await SharedPreferences.getInstance(),
    ).load();
    expect(reloaded.network, network);
    expect(reloaded.rememberedLanBase, uri);
    expect(reloaded.network.tunnelBase.toString(), 'http://127.0.0.1:18097');
    expect(reloaded.network.tokenPreview, '已设置（尾号 6789）');

    await service.saveRememberedLanBase(null);
    await service.saveNetwork(network.copyWith(clearManualLanBase: true));
    final cleared = service.load();
    expect(cleared.rememberedLanBase, isNull);
    expect(cleared.network.manualLanBase, isNull);
  });

  test('向导走完才算配置完成；只置位，不回头', () async {
    expect(service.load().isSetUp, isFalse);

    await service.markSetupDone();

    final reloaded = SettingsService(
      await SharedPreferences.getInstance(),
    ).load();
    expect(reloaded.isSetUp, isTrue);
  });

  test('网络设置转成节点配置：去掉 token 里的空白，不合法时给 null', () {
    const base = HomeNetworkSettings(
      nodeName: 'Model-ABCD',
      homeNode: ' Home.Mini ',
    );
    final network = base.copyWith(openP2pToken: ' 1234567890123456789\n');
    final config = network.toNodeConfig();
    expect(config?.token, '1234567890123456789');
    expect(config?.nodeName, 'Model-ABCD');
    // Emby 和 LunaTV 两条转发都指向同一台家里节点
    expect(config?.forwards.map((f) => f.peerNode), everyElement('Home.Mini'));
    expect(config?.forwards.first.srcPort, 18096);
    expect(config?.forwards.first.dstPort, 8096);
    // 清单和 OpenListPlayer 约定一致：谁先起谁建全量，另一个借
    expect(config?.forwards, hasLength(3));
    expect(config?.forwards[1].srcPort, 13000);
    expect(config?.forwards[1].dstPort, 3000);
    expect(config?.forwards.last.appName, 'openlist');
    expect(config?.forwards.last.srcPort, 15244);
    expect(config?.forwards.last.dstPort, 5244);
    // 端口被别人占着的转发这轮不建
    final pruned = network.toNodeConfig(skipLocalPorts: {15244});
    expect(pruned?.forwards.map((f) => f.appName), ['emby', 'lunatv']);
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
  test('深浅色：存什么读什么；认不出的值当跟随系统', () async {
    expect(service.load().themeMode, AppThemeMode.system);

    for (final mode in AppThemeMode.values) {
      await service.saveThemeMode(mode);
      expect(service.load().themeMode, mode);
    }

    // 键名和存下去的值，Android 侧启动时也要照着读（MainActivity 定窗口底色用）
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('appearance.theme'), 'dark');
    expect(AppThemeMode.fromStored('light'), AppThemeMode.light);
    expect(AppThemeMode.fromStored('不认识的值'), AppThemeMode.system);
    expect(AppThemeMode.fromStored(null), AppThemeMode.system);
  });
}
