import 'package:embyplayer/core/connection/home_link.dart';
import 'package:embyplayer/core/connection/openp2p_log_parser.dart';
import 'package:embyplayer/providers.dart';
import 'package:embyplayer/ui/connection/link_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/home_harness.dart';

/// 已完成配置、配了 OpenP2P 的偏好。
const _configured = <String, Object>{
  'setup.done': true,
  'home.token': '1234567890123456789',
  'home.node_name': 'Model-ABCD',
};

/// 只让指定的几个端口「有人在听」。
PortProbe _listening(Set<int> ports) =>
    (port) async => ports.contains(port);

void main() {
  test('借用时说「隧道 · 共用」，不管日志里能不能看出直连/中转', () {
    final link = LinkState(
      phase: LinkPhase.online,
      path: HomePath.tunnel,
      base: Uri.parse('http://127.0.0.1:18096'),
      server: homeServer,
    );
    expect(
      linkTitle(link, const OpenP2PNodeStatus(), shared: true),
      '隧道 · 共用',
    );
    // 自己的节点在跑：照旧按日志说直连 / 中转 / 隧道
    expect(
      linkTitle(link, const OpenP2PNodeStatus(), shared: false),
      '隧道',
    );
  });

  testWidgets('本机端口上已经有隧道：不起自己的节点，直接用', (tester) async {
    return withHarness(
      tester,
      const LinkStatusCard(compact: true),
      prefs: _configured,
      probeInfo: homeServer,
      // 出门在外：局域网里找不到，只能走隧道
      discovery: FakeDiscovery.none(),
      portProbe: _listening({18096}),
      body: (h) async {
        await h.startLink(tester);
        await h.container.read(nodeManagerProvider.notifier).ensureTunnel();
        await settle(tester);

        expect(h.node.starts, 0);
        expect(h.container.read(sharedTunnelProvider), isTrue);
        expect(find.text('隧道 · 共用'), findsOneWidget);
      },
    );
  });

  testWidgets('借来的隧道断了：改由自己建节点', (tester) async {
    var portOpen = true;
    return withHarness(
      tester,
      const LinkStatusCard(compact: true),
      prefs: _configured,
      probeInfo: homeServer,
      discovery: FakeDiscovery.none(),
      portProbe: (_) async => portOpen,
      body: (h) async {
        await h.startLink(tester);
        await h.container.read(nodeManagerProvider.notifier).ensureTunnel();
        await settle(tester);
        expect(h.node.starts, 0);
        expect(h.container.read(sharedTunnelProvider), isTrue);

        // 对方停了：端口没了、Emby 也探测不到
        portOpen = false;
        h.probe.info = null;
        h.container.read(homeLinkProvider.notifier).refresh();
        await settle(tester);

        // 断线之后重新走一遍「先探测后自建」：这次没得借，自己起
        await h.container.read(nodeManagerProvider.notifier).ensureTunnel();
        await settle(tester);
        expect(h.node.starts, 1);
        expect(h.container.read(sharedTunnelProvider), isFalse);
        expect(
          h.node.lastConfig?.forwards.map((f) => f.appName),
          ['emby', 'lunatv', 'openlist'],
        );
      },
    );
  });

  testWidgets('端口被别人占着：那条转发这轮不建，别的照建', (tester) async {
    return withHarness(
      tester,
      const LinkStatusCard(compact: true),
      prefs: _configured,
      // Emby 探测不通（对方只转了 OpenList），15244 被对方的节点占着
      portProbe: _listening({15244}),
      body: (h) async {
        await h.container.read(nodeManagerProvider.notifier).ensureTunnel();
        await settle(tester);

        expect(h.node.starts, 1);
        expect(
          h.node.lastConfig?.forwards.map((f) => f.appName),
          ['emby', 'lunatv'],
        );
        expect(h.container.read(sharedTunnelProvider), isFalse);
      },
    );
  });
}
