import 'package:embyplayer/core/connection/home_link.dart';
import 'package:embyplayer/core/connection/node_manager.dart';
import 'package:embyplayer/core/connection/openp2p_log_parser.dart';
import 'package:embyplayer/ui/connection/link_status.dart';
import 'package:embyplayer/ui/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/home_harness.dart';

final _tunnel = Uri.parse('http://127.0.0.1:18096');

void main() {
  const idle = LinkState();
  const connecting = LinkState(
    phase: LinkPhase.connecting,
    detail: '正在连接家里服务器…',
  );
  const offline = LinkState(
    phase: LinkPhase.offline,
    detail: '连不上家里的 Emby，隧道也还没通',
  );
  final lanOnline = LinkState(
    phase: LinkPhase.online,
    path: HomePath.lan,
    base: lanBase,
    server: homeServer,
    latencyMs: 12,
  );
  final tunnelOnline = LinkState(
    phase: LinkPhase.online,
    path: HomePath.tunnel,
    base: _tunnel,
    server: homeServer,
    latencyMs: 40,
  );
  const noNode = OpenP2PNodeStatus();
  const direct = OpenP2PNodeStatus(
    signedIn: true,
    node: 'Model-ABCD',
    peer: 'NeoSong.Mini',
    listening: true,
    directConnected: true,
    directRttMs: 30,
    listenPort: 18096,
  );
  const relay = OpenP2PNodeStatus(
    listening: true,
    relayConnected: true,
    relayNode: 'Relay-Box.local',
  );
  const unknown = OpenP2PNodeStatus(listening: true);

  test('标题：现在走哪条路', () {
    expect(linkTitle(idle, noNode), '正在连接');
    expect(linkTitle(connecting, noNode), '正在连接');
    expect(linkTitle(lanOnline, noNode), '局域网');
    expect(linkTitle(tunnelOnline, direct), '隧道 · 直连');
    expect(linkTitle(tunnelOnline, relay), '隧道 · 中转');
    // 日志看不出是直连还是中转（中转在 INFO 级日志里常常没有痕迹），就只说隧道
    expect(linkTitle(tunnelOnline, unknown), '隧道');
    expect(linkTitle(tunnelOnline, noNode), '隧道');
    expect(linkTitle(offline, noNode), '连不上家里服务器');
  });

  test('颜色：局域网和直连是绿、中转是黄、连不上是红', () {
    expect(linkTone(idle, noNode), Tone.neutral);
    expect(linkTone(connecting, noNode), Tone.neutral);
    expect(linkTone(lanOnline, noNode), Tone.good);
    expect(linkTone(tunnelOnline, direct), Tone.good);
    expect(linkTone(tunnelOnline, relay), Tone.warn);
    expect(linkTone(tunnelOnline, unknown), Tone.good);
    expect(linkTone(offline, noNode), Tone.bad);
  });

  test('节点这一行', () {
    expect(nodeLine(const NodeState()), '没在运行');
    expect(
      nodeLine(const NodeState(lastError: 'App 不在前台，节点没能启动；回到前台后会再试')),
      '没在运行：App 不在前台，节点没能启动；回到前台后会再试',
    );
    expect(nodeLine(const NodeState(running: true)), '正在启动…');
    expect(
      nodeLine(
        const NodeState(
          running: true,
          status: OpenP2PNodeStatus(version: '3.25.11'),
        ),
      ),
      '启动中，正在探测网络和登录（约需 15 秒）',
    );
    expect(
      nodeLine(
        const NodeState(
          running: true,
          status: OpenP2PNodeStatus(
            version: '3.25.11',
            lastError: '信令连接断开，重连中',
          ),
        ),
      ),
      '信令连接断开，重连中',
    );
    expect(
      nodeLine(const NodeState(running: true, status: direct)),
      contains('直连就绪（到 NeoSong.Mini，延迟 30ms）'),
    );
  });

  testWidgets('状态卡：在线时显示走哪条路、服务器名、延迟', (tester) {
    return withHarness(
      tester,
      const LinkStatusCard(),
      probeInfo: homeServer,
      body: (h) async {
        await h.startLink(tester);
        expect(find.text('局域网'), findsOneWidget);
        expect(find.text('Mac-mini'), findsOneWidget);
        expect(find.text('Emby 4.10.0'), findsOneWidget);
        expect(find.textContaining('节点：没在运行'), findsOneWidget);
        // 没配 token：提醒一句出了门连不上
        expect(find.textContaining('没有配置 OpenP2P'), findsOneWidget);
      },
    );
  });

  testWidgets('状态卡：连不上时把原因写出来', (tester) {
    return withHarness(
      tester,
      const LinkStatusCard(),
      prefs: const {'home.token': '1234567890123456789'},
      body: (h) async {
        await h.startLink(tester);
        expect(find.text('连不上家里服务器'), findsOneWidget);
        expect(find.textContaining('隧道也还没通'), findsOneWidget);
      },
    );
  });
}
