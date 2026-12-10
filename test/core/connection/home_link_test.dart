import 'package:embyplayer/core/connection/home_link.dart';
import 'package:embyplayer/core/connection/lan_discovery.dart';
import 'package:embyplayer/core/emby/emby_models.dart';
import 'package:flutter_test/flutter_test.dart';

final _lan = Uri.parse('http://192.168.2.29:8096');
final _lan2 = Uri.parse('http://192.168.2.31:8096');
final _foreignBase = Uri.parse('http://10.0.0.5:8096');
final _tunnel = Uri.parse('http://127.0.0.1:18096');

const _home = EmbyPublicServerInfo(
  serverName: 'Mac-mini',
  version: '4.10.0',
  id: 'home-server',
);
const _foreign = EmbyPublicServerInfo(
  serverName: 'Other',
  version: '4.10.0',
  id: 'other-server',
);

/// 可控的选路环境：哪些地址通、时间、节点日志事件都由测试决定。
class _Env {
  _Env({HomeLinkConfig? config}) {
    link = HomeLink(
      probe: (base, {budget}) async {
        probes.add(base);
        return reach[base];
      },
      discover: (timeout) async {
        discoveries++;
        return discovered;
      },
      now: () => now,
      config: config ?? HomeLinkConfig(tunnelBase: _tunnel),
      onLanFound: found.add,
    );
    link.changes.listen(history.add);
  }

  DateTime now = DateTime(2026, 12, 5, 21);

  /// 地址后面是哪台 Emby；不在表里的地址不通。
  final reach = <Uri, EmbyPublicServerInfo?>{};
  final probes = <Uri>[];
  final found = <Uri>[];
  final history = <LinkState>[];
  EmbyServerAddress? discovered;
  int discoveries = 0;
  late final HomeLink link;

  Future<void> start() async {
    link.start();
    await pumpEventQueue();
  }

  void advance(Duration by) {
    now = now.add(by);
    link.tick();
  }

  LinkState get state => link.state;
}

void main() {
  late _Env env;

  setUp(() => env = _Env());
  tearDown(() => env.link.dispose());

  test('在家：记住的局域网地址通，直接走局域网', () async {
    env.reach[_lan] = _home;
    env.link.updateConfig(
      HomeLinkConfig(tunnelBase: _tunnel, rememberedLanBase: _lan),
    );
    await env.start();

    expect(env.state.phase, LinkPhase.online);
    expect(env.state.path, HomePath.lan);
    expect(env.state.base, _lan);
    expect(env.state.server, _home);
    expect(env.state.detail, '');
    // 隧道同时探了，但不用等它的结果
    expect(env.probes, containsAll([_lan, _tunnel]));
  });

  test('出门：局域网不通、隧道通，走隧道', () async {
    env.reach[_tunnel] = _home;
    env.link.updateConfig(
      HomeLinkConfig(tunnelBase: _tunnel, rememberedLanBase: _lan),
    );
    await env.start();

    expect(env.state.phase, LinkPhase.online);
    expect(env.state.path, HomePath.tunnel);
    expect(env.state.base, _tunnel);
    expect(env.found, isEmpty);
  });

  test('节点还在启动：先显示连不上，快重试，隧道通了就上线', () async {
    await env.start();
    expect(env.state.phase, LinkPhase.offline);
    expect(env.state.detail, contains('隧道也还没通'));
    expect(env.probes.where((p) => p == _tunnel).length, 1);

    // 1 秒时还没到下一次重试
    env.advance(const Duration(seconds: 1));
    await pumpEventQueue();
    expect(env.probes.where((p) => p == _tunnel).length, 1);

    env.advance(const Duration(milliseconds: 600));
    await pumpEventQueue();
    expect(env.probes.where((p) => p == _tunnel).length, 2);

    env.reach[_tunnel] = _home;
    env.advance(HomeLink.fastRetry);
    await pumpEventQueue();
    expect(env.state.phase, LinkPhase.online);
    expect(env.state.path, HomePath.tunnel);
    expect(env.history.last.isOnline, isTrue);
  });

  test('断了超过一分钟就放慢重试', () async {
    await env.start();
    var fast = 0;
    var slow = 0;
    var seen = env.probes.length;
    for (var second = 1; second <= 80; second++) {
      env.advance(const Duration(seconds: 1));
      await pumpEventQueue();
      if (env.probes.length == seen) continue;
      seen = env.probes.length;
      second <= 60 ? fast++ : slow++;
    }
    // 前 60 秒大约每 2 秒一次（受 1 秒的节拍限制），之后 8 秒一次
    expect(fast, greaterThan(20));
    expect(slow, inInclusiveRange(1, 3));
  });

  test('切网：局域网断了，重新选路后切到隧道', () async {
    env.reach[_lan] = _home;
    env.link.updateConfig(
      HomeLinkConfig(tunnelBase: _tunnel, rememberedLanBase: _lan),
    );
    await env.start();
    final changedAt = env.state.changedAt;

    // 出门：局域网没了，节点还在重新登录
    env.reach
      ..remove(_lan)
      ..[_tunnel] = _home;
    env.advance(HomeLink.keepaliveEvery);
    await pumpEventQueue();

    expect(env.state.phase, LinkPhase.online);
    expect(env.state.path, HomePath.tunnel);
    expect(env.state.base, _tunnel);
    expect(env.state.changedAt, isNot(changedAt));
  });

  test('切网后两边都不通：显示断了，等隧道恢复', () async {
    env.reach[_lan] = _home;
    env.link.updateConfig(
      HomeLinkConfig(tunnelBase: _tunnel, rememberedLanBase: _lan),
    );
    await env.start();

    env.reach.remove(_lan);
    env.advance(HomeLink.keepaliveEvery);
    await pumpEventQueue();
    expect(env.state.phase, LinkPhase.offline);
    expect(env.state.detail, '连接断了，正在重试');

    env.reach[_tunnel] = _home;
    env.advance(HomeLink.fastRetry);
    await pumpEventQueue();
    expect(env.state.isOnline, isTrue);
    expect(env.state.path, HomePath.tunnel);
  });

  test('走在隧道上回了家：回头试局域网，通了就切回去', () async {
    env.reach[_tunnel] = _home;
    env.link.updateConfig(
      HomeLinkConfig(tunnelBase: _tunnel, rememberedLanBase: _lan),
    );
    await env.start();
    expect(env.state.path, HomePath.tunnel);

    env.reach[_lan] = _home;
    env.advance(HomeLink.lanRecheckEvery);
    await pumpEventQueue(); // 这一拍是保活
    env.advance(const Duration(seconds: 1));
    await pumpEventQueue();

    expect(env.state.path, HomePath.lan);
    expect(env.state.base, _lan);
  });

  test('播放中不主动切回局域网，播完再切', () async {
    env.reach[_tunnel] = _home;
    env.link.updateConfig(
      HomeLinkConfig(tunnelBase: _tunnel, rememberedLanBase: _lan),
    );
    await env.start();
    final playback = Object();
    env.link.pin(playback);

    env.reach[_lan] = _home;
    env.advance(HomeLink.lanRecheckEvery);
    await pumpEventQueue();
    env.advance(const Duration(seconds: 1));
    await pumpEventQueue();
    expect(env.state.path, HomePath.tunnel);

    env.link.unpin(playback);
    env.link.tick();
    await pumpEventQueue();
    expect(env.state.path, HomePath.lan);
  });

  test('局域网断了被迫切隧道，不受固定的影响', () async {
    env.reach[_lan] = _home;
    env.link.updateConfig(
      HomeLinkConfig(tunnelBase: _tunnel, rememberedLanBase: _lan),
    );
    await env.start();
    env.link.pin(Object());

    env.reach
      ..remove(_lan)
      ..[_tunnel] = _home;
    env.advance(HomeLink.keepaliveEvery);
    await pumpEventQueue();
    expect(env.state.path, HomePath.tunnel);
  });

  test('登录过的话，局域网里只认那一台服务器', () async {
    env.discovered = EmbyServerAddress(
      base: _foreignBase,
      serverId: 'other-server',
      name: 'Other',
    );
    env.reach
      ..[_foreignBase] = _foreign
      ..[_tunnel] = _home;
    env.link.updateConfig(
      HomeLinkConfig(tunnelBase: _tunnel, serverId: 'home-server'),
    );
    await env.start();

    expect(env.state.path, HomePath.tunnel);
    expect(env.found, isEmpty);

    env.discovered = EmbyServerAddress(
      base: _lan2,
      serverId: 'home-server',
      name: 'Mac-mini',
    );
    env.reach[_lan2] = _home;
    // 没有地址可试时两次广播至少隔 10 秒
    env.advance(HomeLink.discoveryCooldown);
    env.link.refreshNow();
    await pumpEventQueue();
    expect(env.state.path, HomePath.lan);
    expect(env.state.base, _lan2);
    expect(env.found, [_lan2]);
  });

  test('没配置 OpenP2P：不探隧道', () async {
    final noToken = _Env(
      config: HomeLinkConfig(tunnelBase: _tunnel, tunnelAvailable: false),
    );
    addTearDown(noToken.link.dispose);
    noToken.link.updateConfig(
      HomeLinkConfig(tunnelBase: _tunnel, tunnelAvailable: false),
    );
    await noToken.start();

    expect(noToken.state.phase, LinkPhase.offline);
    expect(noToken.state.detail, contains('没有配置 OpenP2P'));
    expect(noToken.probes, isNot(contains(_tunnel)));
  });

  test('信令断开的提示：1 秒、8 秒、25 秒各补探一次', () async {
    env.reach[_tunnel] = _home;
    await env.start();
    final before = env.probes.length;

    env.link.hintNetworkChanged();
    env.advance(const Duration(milliseconds: 500));
    await pumpEventQueue();
    expect(env.probes.length, before);

    env.advance(const Duration(milliseconds: 600));
    await pumpEventQueue();
    expect(env.probes.length, before + 1);

    env.advance(const Duration(seconds: 7));
    await pumpEventQueue();
    expect(env.probes.length, before + 2);

    env.advance(const Duration(seconds: 17));
    await pumpEventQueue();
    expect(env.probes.length, before + 3);
  });

  test('设置变了立刻重选', () async {
    env.reach[_lan] = _home;
    env.link.updateConfig(
      HomeLinkConfig(tunnelBase: _tunnel, rememberedLanBase: _lan),
    );
    await env.start();
    final before = env.probes.length;

    final other = Uri.parse('http://127.0.0.1:18097');
    env.link.reconfigure(
      HomeLinkConfig(tunnelBase: other, rememberedLanBase: _lan),
    );
    await pumpEventQueue();

    expect(env.link.config.tunnelBase, other);
    expect(env.state.base, _lan);
    expect(env.probes.length, greaterThan(before));
    expect(env.probes, contains(other));
  });

  test('退到后台不再探测，回到前台立刻重选', () async {
    env.reach[_lan] = _home;
    env.link.updateConfig(
      HomeLinkConfig(tunnelBase: _tunnel, rememberedLanBase: _lan),
    );
    await env.start();

    env.link.setActive(false);
    env.probes.clear();
    env.advance(const Duration(minutes: 5));
    await pumpEventQueue();
    expect(env.probes, isEmpty);

    env.link.setActive(true);
    await pumpEventQueue();
    expect(env.probes, isNotEmpty);
    expect(env.state.isOnline, isTrue);
  });

  test('断开轮次：掉到 offline 换一轮，重试失败沿用，连通清零', () async {
    // 冷启动：节点没起来，探测失败
    await env.start();
    expect(env.state.isReconnecting, isTrue);
    final firstRound = env.state.reconnectRound;
    expect(firstRound, greaterThan(0));

    // 重试失败：还是同一次断开
    env.advance(HomeLink.fastRetry);
    await pumpEventQueue();
    expect(env.state.reconnectRound, firstRound);

    // 隧道通了：清零
    env.reach[_tunnel] = _home;
    env.advance(HomeLink.fastRetry);
    await pumpEventQueue();
    expect(env.state.isReconnecting, isFalse);
    expect(env.state.reconnectRound, 0);

    // 在线中断开：新一轮
    env.reach.clear();
    env.advance(HomeLink.keepaliveEvery);
    await pumpEventQueue();
    expect(env.state.isReconnecting, isTrue);
    expect(env.state.reconnectRound, firstRound + 1);
  });

  test('没断开过就不算重连：在线与连接中都轮次为 0', () async {
    env.reach[_lan] = _home;
    env.link.updateConfig(
      HomeLinkConfig(tunnelBase: _tunnel, rememberedLanBase: _lan),
    );
    // 初始 idle 状态：连接中之前
    expect(env.state.isReconnecting, isFalse);
    await env.start();
    expect(env.state.isOnline, isTrue);
    expect(env.state.reconnectRound, 0);
  });

  test('手动重试不等广播冷却：冷却期内也立刻重新找一遍', () async {
    // 没有记住的地址：冷启动先广播找一次，没找到
    env.discovered = null;
    await env.start();
    expect(env.state.phase, LinkPhase.offline);
    expect(env.discoveries, 1);

    // 冷却期内服务器出现在局域网里：普通的重新选路不再广播，还是连不上
    env.discovered = EmbyServerAddress(
      base: _lan,
      serverId: 'home-server',
      name: 'Mac-mini',
    );
    env.reach[_lan] = _home;
    env.link.refreshNow();
    await pumpEventQueue();
    expect(env.state.isOnline, isFalse);
    expect(env.discoveries, 1);

    // 用户点的重试要立刻见效
    env.link.refreshNow(eager: true);
    await pumpEventQueue();
    expect(env.state.isOnline, isTrue);
    expect(env.state.path, HomePath.lan);
    expect(env.discoveries, 2);
  });
}
