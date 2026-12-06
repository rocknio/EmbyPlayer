import 'package:embyplayer/core/connection/openp2p_log_parser.dart';
import 'package:flutter_test/flutter_test.dart';

/// 两次 Mac 上演练的真实日志（OpenP2P 3.25.14），只把账号名、节点名、公网地址
/// 换成了占位值，格式逐字保留。
const String _p = '2026/12/05 15:37:30.358484 81315 INFO ';
const String _d = '2026/12/05 15:39:40.476123 2175 DEBUG ';

const _directRun = <String>[
  '2026/12/05 15:37:30.358484 81315 INFO openp2p start. version: 3.25.14',
  '2026/12/05 15:37:30.358500 81315 INFO Contact: QQ group 16947733, Email openp2p.cn@gmail.com',
  '2026/12/05 15:37:30.358507 81315 INFO node=EmbyPlayer-Phone, serverHost=api.openp2p.cn, serverPort=27183',
  '2026/12/05 15:37:30.358565 81315 INFO P2PNetwork init start',
  '2026/12/05 15:37:30.358707 81315 INFO P2PNetwork keepAlive start',
  '2026/12/05 15:37:30.398060 81315 INFO system dns resolved api.openp2p.cn -> [124.221.80.223]',
  '2026/12/05 15:37:30.403988 81315 INFO PublicIP:192.168.1.2',
  '2026/12/05 15:37:35.601948 81315 INFO PublicIP:192.168.1.2',
  '2026/12/05 15:37:41.746031 81315 ERROR refreshIPv6 error:EOF',
  '2026/12/05 15:37:41.746066 81315 INFO hasIPv4:0, UPNP:0, NAT type:1, publicIP:203.0.113.10, IPv6:',
  '2026/12/05 15:37:41.872502 81315 INFO login ok. user=alice, node=EmbyPlayer-Phone',
  '2026/12/05 15:37:41.879899 81315 INFO autorunApp start',
  '2026/12/05 15:37:41.879947 81315 INFO P2PNetwork init end',
  '2026/12/05 15:37:41.926467 81315 INFO sdwan init:{',
  '  "Nodes": null',
  '}',
  '2026/12/05 15:37:41.926480 81315 INFO reset sdwan when network disconnected',
  '2026/12/05 15:37:41.935379 81315 INFO sdwan init ok',
  '2026/12/05 15:37:42.882028 81315 INFO addApp emby to Home.Mini:127.0.0.1:8096 start',
  '2026/12/05 15:37:42.918152 81315 INFO appid:17057380006616357558 checkDirectTunnel detect peer Home.Mini disconnect, reconnecting the 1 times...',
  '2026/12/05 15:37:42.918221 81315 INFO addApp emby to Home.Mini:127.0.0.1:8096 end',
  '2026/12/05 15:37:42.988045 81315 INFO try Intranet',
  '2026/12/05 15:37:46.021896 81315 INFO rtt=0ms',
  '2026/12/05 15:37:46.021917 81315 INFO intranet TCP connection ok',
  '2026/12/05 15:37:46.022366 81315 INFO appid:17057380006616357558 LISTEN ON PORT tcp:18096 START',
  '2026/12/05 15:37:47.024402 81315 INFO appid:17057380006616357558 checkRelayTunnel detect peer Home.Mini relay disconnect, reconnecting the 1 times...',
  '2026/12/05 15:37:47.132997 81315 INFO try UDP4 Punch',
  '2026/12/05 15:37:50.263673 81315 INFO handshakeC2C ok',
  '2026/12/05 15:37:50.351738 81315 INFO rtt=12ms',
  '2026/12/05 15:37:50.351751 81315 INFO quic connection ok',
];

/// 第二次演练（强制中转、DEBUG 级）里建立中转隧道的那一段。
const _relayRun = <String>[
  '2026/12/05 15:39:39.403128 2175 INFO addApp emby to Home.Mini:127.0.0.1:8096 start',
  '2026/12/05 15:39:39.438884 2175 DEBUG Store app 3724159059158557535',
  '2026/12/05 15:39:39.438956 2175 INFO addApp emby to Home.Mini:127.0.0.1:8096 end',
  '2026/12/05 15:39:40.440717 2175 INFO appid:3724159059158557535 checkRelayTunnel detect peer Home.Mini relay disconnect, reconnecting the 1 times...',
  '2026/12/05 15:39:40.476123 2175 DEBUG addRelayTunnel to Home.Mini start',
  '2026/12/05 15:39:40.513956 2175 DEBUG got relay node:Relay-Box.local',
  '2026/12/05 15:39:40.513967 2175 DEBUG addDirectTunnel 0 to Relay-Box.local::0 tid:0 start',
  '2026/12/05 15:39:40.549167 2175 DEBUG config.peerNode=Relay-Box.local,config.peerVersion=3.25.14,config.peerIP=203.0.113.20,config.peerLanIP=192.168.0.130,gConf.Network.publicIP=203.0.113.10,config.peerIPv6=,config.hasIPv4=0,config.hasUPNPorNATPMP=0,gConf.Network.hasIPv4=0,gConf.Networ',
  '2026/12/05 15:39:40.549178 2175 INFO try UDP4 Punch',
  '2026/12/05 15:39:43.684255 2175 INFO handshakeC2C ok',
  '2026/12/05 15:39:43.769078 2175 INFO rtt=15ms',
  '2026/12/05 15:39:43.769085 2175 INFO quic connection ok',
  '2026/12/05 15:39:44.041211 2175 DEBUG appid:3724159059158557535 buildRelayTunnel emby use tunnel 10216061296472790450',
  '2026/12/05 15:39:44.041266 2175 INFO appid:3724159059158557535 LISTEN ON PORT tcp:18096 START',
  '2026/12/05 15:39:44.678262 2175 DEBUG oid:11308771106481335885 overlayConn read error:EOF,close it',
];

/// 手机在异地用移动数据时的真实日志（Android 内嵌的 OpenP2P 3.25.11，只输出 INFO 及以上，
/// 时间戳是 UTC）。只换了名字和地址，格式逐字保留，按经过分成三段。
///
/// 启动到两条隧道都建好。手机在运营商网络上是对称 NAT，直连靠 UDP 打洞；到中转节点的
/// UDP 打洞不通，改用 TCP 打洞成功——成功时只有 `TCP4 Punch ok` 这一行。
/// 隧道刚建好时第一次连接握手超时了一次。
const _offsiteStart = <String>[
  '2026/12/05 12:46:22.111088 10395 INFO openp2p start. version: 3.25.11',
  '2026/12/05 12:46:22.111127 10395 INFO Contact: QQ group 16947733, Email openp2p.cn@gmail.com',
  '2026/12/05 12:46:22.111140 10395 INFO node=EmbyPlayer-Phone, serverHost=api.openp2p.cn, serverPort=27183',
  '2026/12/05 12:46:22.111273 10395 INFO P2PNetwork init start',
  '2026/12/05 12:46:22.111916 10395 INFO P2PNetwork keepAlive start',
  '2026/12/05 12:46:22.166165 10395 INFO system dns resolved api.openp2p.cn -> [198.51.100.1]',
  '2026/12/05 12:46:32.266051 10395 INFO lookup dns udp 127.0.0.1:53',
  '2026/12/05 12:46:32.266806 10395 INFO lookup dns udp 127.0.0.1:53',
  '2026/12/05 12:46:32.524537 10395 INFO refreshIPv6 change: ---> 2001:db8::1',
  '2026/12/05 12:46:32.526271 10395 INFO hasIPv4:0, UPNP:0, NAT type:2, publicIP:203.0.113.30, IPv6:2001:db8::1',
  '2026/12/05 12:46:32.718662 10395 INFO P2PNetwork init end',
  '2026/12/05 12:46:32.721030 10395 INFO login ok. user=alice, node=EmbyPlayer-Phone',
  '2026/12/05 12:46:32.721190 10395 INFO autorunApp start',
  '2026/12/05 12:46:32.721788 10395 INFO lookup dns udp 127.0.0.1:53',
  '2026/12/05 12:46:32.722576 10395 INFO lookup dns udp 127.0.0.1:53',
  '2026/12/05 12:46:32.764053 10395 INFO sdwan init:{',
  '  "Nodes": null',
  '}',
  '2026/12/05 12:46:32.764544 10395 INFO reset sdwan when network disconnected',
  '2026/12/05 12:46:32.765582 10395 INFO sdwan init ok',
  '2026/12/05 12:46:33.721848 10395 INFO addApp emby to Home.Mini:127.0.0.1:8096 start',
  '2026/12/05 12:46:33.767519 10395 INFO appid:11136708231391195894 checkDirectTunnel detect peer Home.Mini disconnect, reconnecting the 1 times...',
  '2026/12/05 12:46:33.771484 10395 INFO addApp emby to Home.Mini:127.0.0.1:8096 end',
  '2026/12/05 12:46:33.864754 10395 INFO try UDP4 Punch',
  '2026/12/05 12:46:37.323357 10395 INFO tid:17359319402427429341 handshakeS2C ok. cost 327ms',
  '2026/12/05 12:46:37.484103 10395 INFO rtt=81ms',
  '2026/12/05 12:46:37.484193 10395 INFO quic connection ok',
  '2026/12/05 12:46:37.485326 10395 INFO appid:11136708231391195894 LISTEN ON PORT tcp:18096 START',
  '2026/12/05 12:46:38.486613 10395 INFO appid:11136708231391195894 checkRelayTunnel detect peer Home.Mini relay disconnect, reconnecting the 1 times...',
  '2026/12/05 12:46:38.645464 10395 INFO try UDP4 Punch',
  '2026/12/05 12:46:40.507235 10395 ERROR appid:11136708231391195894 app.ReadMessage error 4:7 timeout',
  '2026/12/05 12:46:40.507526 10395 WARN appid:11136708231391195894 read MsgOverlayConnectRsp error',
  '2026/12/05 12:46:48.781247 10395 INFO try TCP4 Punch',
  '2026/12/05 12:46:53.349324 10395 INFO TCP4 Punch ok',
];

/// 第一条直连隧道 30 秒后断了（20 秒没收到对端的包），3.8 秒后节点自己重新打洞建好。
const _offsiteReconnect = <String>[
  '2026/12/05 12:47:07.528469 10395 INFO 17359319402427429341 p2ptunnel close Home.Mini ',
  '2026/12/05 12:47:07.638479 10395 INFO appid:11136708231391195894 checkDirectTunnel detect peer Home.Mini disconnect, reconnecting the 2 times...',
  '2026/12/05 12:47:07.790660 10395 INFO try UDP4 Punch',
  '2026/12/05 12:47:11.262226 10395 INFO tid:8179046450392580799 handshakeS2C ok. cost 344ms',
  '2026/12/05 12:47:11.352997 10395 INFO rtt=29ms',
  '2026/12/05 12:47:11.353845 10395 INFO quic connection ok',
];

/// 切回家里 Wi-Fi：信令连接读超时，节点关闭全部隧道、重新初始化并登录；
/// 之后不再打印检查日志，直接重建隧道。
const _backOnWifi = <String>[
  '2026/12/05 12:49:10.281034 10395 ERROR overlay write error:write failed after 0 bytes: write tcp 127.0.0.1:18096->127.0.0.1:50686: write: connection reset by peer',
  '2026/12/05 12:49:41.887111 10395 INFO 8179046450392580799 p2ptunnel close Home.Mini ',
  '2026/12/05 12:49:42.434505 10395 INFO appid:11136708231391195894 checkRelayTunnel detect peer Home.Mini relay disconnect, reconnecting the 2 times...',
  '2026/12/05 12:49:42.790770 10395 ERROR ReadMessage error:read tcp 10.0.0.1:47992->198.51.100.1:27183: i/o timeout',
  '2026/12/05 12:49:42.791415 10395 INFO got restart channel',
  '2026/12/05 12:49:42.955501 10395 INFO autorunApp end',
  '2026/12/05 12:49:42.955862 10395 INFO P2PNetwork init start',
  '2026/12/05 12:49:42.956299 10395 INFO lookup dns udp 127.0.0.1:53',
  '2026/12/05 12:49:42.956838 10395 INFO lookup dns udp 127.0.0.1:53',
  '2026/12/05 12:49:43.154432 10395 INFO system dns resolved api.openp2p.cn -> [198.51.100.1]',
  '2026/12/05 12:49:43.403748 10395 INFO 16760030252527216341 p2ptunnel close Relay-Box.local ',
  '2026/12/05 12:49:52.436110 10395 ERROR read msg error 7:1 timeout',
  '2026/12/05 12:49:52.436404 10395 ERROR requestPeerInfo error',
  '2026/12/05 12:49:52.436577 10395 WARN appid:11136708231391195894 buildRelayTunnel Home.Mini init error:network error',
  '2026/12/05 12:49:58.275176 10395 INFO lookup dns udp 127.0.0.1:53',
  '2026/12/05 12:49:58.275953 10395 INFO lookup dns udp 127.0.0.1:53',
  '2026/12/05 12:49:58.448115 10395 INFO hasIPv4:0, UPNP:0, NAT type:1, publicIP:203.0.113.30, IPv6:2001:db8::1',
  '2026/12/05 12:49:58.676393 10395 INFO P2PNetwork init end',
  '2026/12/05 12:49:58.678033 10395 INFO autorunApp start',
  '2026/12/05 12:49:58.678162 10395 INFO lookup dns udp 127.0.0.1:53',
  '2026/12/05 12:49:58.678562 10395 INFO login ok. user=alice, node=EmbyPlayer-Phone',
  '2026/12/05 12:49:58.678666 10395 INFO lookup dns udp 127.0.0.1:53',
  '2026/12/05 12:49:58.821681 10395 INFO sdwan init:{',
  '  "Nodes": null',
  '}',
  '2026/12/05 12:49:58.822006 10395 INFO reset sdwan when network disconnected',
  '2026/12/05 12:49:58.822215 10395 INFO sdwan init ok',
  '2026/12/05 12:50:01.588302 10395 INFO try Intranet',
  '2026/12/05 12:50:04.653927 10395 INFO rtt=4ms',
  '2026/12/05 12:50:04.654169 10395 INFO intranet TCP connection ok',
  '2026/12/05 12:50:05.825341 10395 INFO try UDP4 Punch',
  '2026/12/05 12:50:09.003453 10395 INFO handshakeC2C ok',
  '2026/12/05 12:50:09.130545 10395 INFO rtt=21ms',
  '2026/12/05 12:50:09.131428 10395 INFO quic connection ok',
];

void main() {
  group('单行解析', () {
    // 解析器带状态（待归类的连接、待归位的延迟），每个用例用全新的实例
    late OpenP2PLogParser parser;
    setUp(() => parser = OpenP2PLogParser());

    test('节点启动', () {
      expect(
        parser.parse('${_p}openp2p start. version: 3.25.14'),
        isA<OpenP2PNodeStarted>().having(
          (e) => e.version,
          'version',
          '3.25.14',
        ),
      );
    });

    test('NAT 探测结果', () {
      expect(
        parser.parse(
          '${_p}hasIPv4:0, UPNP:0, NAT type:1, publicIP:203.0.113.10, IPv6:',
        ),
        isA<OpenP2PNatInfo>()
            .having((e) => e.hasIpv4, 'hasIpv4', isFalse)
            .having((e) => e.upnp, 'upnp', isFalse)
            .having((e) => e.natType, 'natType', 1)
            .having((e) => e.publicIp, 'publicIp', '203.0.113.10'),
      );
      expect(
        parser.parse(
          '${_p}hasIPv4:1, UPNP:1, NAT type:3, publicIP:203.0.113.11, IPv6:240e::1',
        ),
        isA<OpenP2PNatInfo>()
            .having((e) => e.hasIpv4, 'hasIpv4', isTrue)
            .having((e) => e.upnp, 'upnp', isTrue)
            .having((e) => e.natType, 'natType', 3),
      );
    });

    test('登录成功', () {
      expect(
        parser.parse('${_p}login ok. user=alice, node=EmbyPlayer-Phone'),
        isA<OpenP2PSignedIn>()
            .having((e) => e.user, 'user', 'alice')
            .having((e) => e.node, 'node', 'EmbyPlayer-Phone'),
      );
    });

    test('转发规则加载', () {
      expect(
        parser.parse('${_p}addApp emby to Home.Mini:127.0.0.1:8096 start'),
        isA<OpenP2PAppAdded>()
            .having((e) => e.appName, 'appName', 'emby')
            .having((e) => e.peer, 'peer', 'Home.Mini')
            .having((e) => e.dstHost, 'dstHost', '127.0.0.1')
            .having((e) => e.dstPort, 'dstPort', 8096),
      );
      // 「end」那行不是事件
      expect(
        parser.parse('${_p}addApp emby to Home.Mini:127.0.0.1:8096 end'),
        isNull,
      );
    });

    test('转发端口监听（真实行前面带 appid）', () {
      expect(
        parser.parse(
          '${_p}appid:17057380006616357558 LISTEN ON PORT tcp:18096 START',
        ),
        isA<OpenP2PListening>()
            .having((e) => e.protocol, 'protocol', 'tcp')
            .having((e) => e.port, 'port', 18096),
      );
    });

    test('连接方式：intranet 与 quic 两种写法', () {
      expect(
        parser.parse(
          '${_p}checkDirectTunnel detect peer Home.Mini disconnect, reconnecting the 1 times...',
        ),
        isA<OpenP2PTunnelCheck>()
            .having((e) => e.peer, 'peer', 'Home.Mini')
            .having((e) => e.relay, 'relay', isFalse),
      );
      expect(
        parser.parse('${_p}intranet TCP connection ok'),
        isA<OpenP2PTunnelConnected>()
            .having((e) => e.method, 'method', 'intranet')
            .having((e) => e.path, 'path', OpenP2PPath.direct)
            .having((e) => e.rttMs, 'rttMs', isNull),
      );
      expect(
        parser.parse(
          '${_p}checkRelayTunnel detect peer Home.Mini relay disconnect, reconnecting the 1 times...',
        ),
        isA<OpenP2PTunnelCheck>().having((e) => e.relay, 'relay', isTrue),
      );
      expect(
        parser.parse('${_p}quic connection ok'),
        isA<OpenP2PTunnelConnected>()
            .having((e) => e.method, 'method', 'quic')
            .having((e) => e.path, 'path', OpenP2PPath.relay),
      );
    });

    test('延迟归给紧随其后的连接成功', () {
      expect(
        parser.parse(
          '${_p}checkDirectTunnel detect peer Home.Mini disconnect, reconnecting the 1 times...',
        ),
        isNotNull,
      );
      expect(parser.parse('${_p}rtt=12ms'), isNull);
      expect(
        parser.parse('${_p}TCP4 connection ok'),
        isA<OpenP2PTunnelConnected>()
            .having((e) => e.rttMs, 'rttMs', 12)
            .having((e) => e.summary, 'summary', contains('12ms')),
      );
      // 用掉之后不能再归给下一条
      expect(
        parser.parse('${_p}quic connection ok'),
        isA<OpenP2PTunnelConnected>()
            .having((e) => e.rttMs, 'rttMs', isNull)
            .having((e) => e.path, 'path', OpenP2PPath.unknown),
      );
    });

    test('TCP 打洞成功只有一行，归给前面最近的隧道检查', () {
      expect(
        parser.parse(
          '${_p}checkRelayTunnel detect peer Home.Mini relay disconnect, reconnecting the 1 times...',
        ),
        isNotNull,
      );
      expect(
        parser.parse('${_p}TCP4 Punch ok'),
        isA<OpenP2PTunnelConnected>()
            .having((e) => e.method, 'method', 'TCP4 Punch')
            .having((e) => e.path, 'path', OpenP2PPath.relay)
            .having((e) => e.rttMs, 'rttMs', isNull),
      );
    });

    test('连接尝试', () {
      for (final method in ['Intranet', 'TCP4', 'TCP6 Punch', 'UDP4 Punch']) {
        expect(
          parser.parse('${_p}try $method'),
          isA<OpenP2PConnectionAttempt>().having(
            (e) => e.method,
            'method',
            method,
          ),
        );
      }
    });

    test('中转节点（DEBUG 行）', () {
      expect(
        parser.parse('${_d}got relay node:Relay-Box.local'),
        isA<OpenP2PRelayNode>().having(
          (e) => e.name,
          'name',
          'Relay-Box.local',
        ),
      );
    });

    test('隧道断开 / 连接握手超时 / 监听结束', () {
      expect(
        parser.parse('${_p}17359319402427429341 p2ptunnel close Home.Mini '),
        isA<OpenP2PTunnelClosed>().having((e) => e.peer, 'peer', 'Home.Mini'),
      );
      expect(
        parser.parse(
          '2026/12/05 12:46:40.507526 10395 WARN appid:11136708231391195894 read MsgOverlayConnectRsp error',
        ),
        isA<OpenP2PConnectTimeout>(),
      );
      expect(
        parser.parse('${_p}appid:1 LISTEN ON PORT tcp:18096 END'),
        isA<OpenP2PListening>().having((e) => e.started, 'started', isFalse),
      );
    });

    test('与状态无关的行一律不产生事件', () {
      for (final line in [
        '${_p}Contact: QQ group 16947733, Email openp2p.cn@gmail.com',
        '${_p}node=EmbyPlayer-Phone, serverHost=api.openp2p.cn, serverPort=27183',
        '${_p}PublicIP:192.168.1.2',
        '2026/12/05 15:37:41.746031 81315 ERROR refreshIPv6 error:EOF',
        '${_p}sdwan init:{',
        '  "Nodes": null',
        '${_p}reset sdwan when network disconnected',
        '${_p}handshakeC2C ok',
        // 真机（Android，节点跑在 VPN 之下）上见过的 DNS 查询行
        '${_p}lookup dns udp 127.0.0.1:53',
        // 到中转节点的那条隧道，不代表到目标节点的直连情况
        '${_d}addDirectTunnel 0 to Relay-Box.local::0 tid:0 start',
        '${_d}addDirectTunnel 0 to Relay-Box.local::0 tid:0 end',
        '${_d}appid:3724159059158557535 buildRelayTunnel emby use tunnel 10216061296472790450',
        '${_d}oid:11308771106481335885 overlayConn read error:EOF,close it',
        '${_d}config.peerNode=Relay-Box.local,config.hasIPv4=0,config.hasUPNPorNATPMP=0,',
        // 手机上异地演练里的真实行：握手耗时、信令读超时（下一行才是事件）、
        // 本地 App 自己断开连接、重新初始化过程中的各个步骤
        '${_p}tid:17359319402427429341 handshakeS2C ok. cost 327ms',
        '2026/12/05 12:46:40.507235 10395 ERROR appid:11136708231391195894 app.ReadMessage error 4:7 timeout',
        '2026/12/05 12:49:10.281034 10395 ERROR overlay write error:write failed after 0 bytes: write tcp 127.0.0.1:18096->127.0.0.1:50686: write: connection reset by peer',
        '2026/12/05 12:49:42.790770 10395 ERROR ReadMessage error:read tcp 10.0.0.1:47992->198.51.100.1:27183: i/o timeout',
        '2026/12/05 12:49:42.955501 10395 INFO autorunApp end',
        '2026/12/05 12:49:42.955862 10395 INFO P2PNetwork init start',
        '2026/12/05 12:49:52.436110 10395 ERROR read msg error 7:1 timeout',
        '2026/12/05 12:49:52.436404 10395 ERROR requestPeerInfo error',
        '${_p}refreshIPv6 change: ---> 2001:db8::1',
        '${_p}system dns resolved api.openp2p.cn -> [198.51.100.1]',
        '',
      ]) {
        expect(parser.parse(line), isNull, reason: line);
      }
    });

    test('失败日志按路径归类', () {
      // 名字叫 direct，实际只在连中转节点失败时打印。
      // 这行是手机在局域网里的真实日志（中转节点的地址已替换）
      const relayUnreachable =
          '2026/12/05 11:56:10.672630 1165 WARN direct connect error:TCP dial to 203.0.113.40:3587 error:dial tcp 0.0.0.0:34391->203.0.113.40:3587: connect: connection refused';
      expect(
        parser.parse(relayUnreachable),
        isA<OpenP2PTunnelFailed>().having(
          (e) => e.path,
          'path',
          OpenP2PPath.relay,
        ),
      );
      expect(
        parser.parse(
          '2026/12/05 12:49:52.436577 10395 WARN appid:11136708231391195894 buildRelayTunnel Home.Mini init error:network error',
        ),
        isA<OpenP2PTunnelFailed>()
            .having((e) => e.path, 'path', OpenP2PPath.relay)
            .having((e) => e.detail, 'detail', 'network error'),
      );
      // 下面几种取自源码里的字符串，还没在手机的真实日志里见过：
      // 手机上的 3.25.11 直连失败时不输出任何失败原因
      expect(
        parser.parse(
          '${_p}appid:1 buildDirectTunnel Home.Mini requestPeerInfo error:timeout',
        ),
        isA<OpenP2PTunnelFailed>().having(
          (e) => e.path,
          'path',
          OpenP2PPath.direct,
        ),
      );
      const punchFailed =
          '2026/12/05 15:37:42.918152 81315 WARN addDirectTunnel error:punch failed';
      expect(
        parser.parse(punchFailed),
        isA<OpenP2PTunnelFailed>().having(
          (e) => e.path,
          'path',
          OpenP2PPath.unknown,
        ),
      );
      parser.parse(
        '${_p}checkDirectTunnel detect peer Home.Mini disconnect, reconnecting the 1 times...',
      );
      expect(
        parser.parse(punchFailed),
        isA<OpenP2PTunnelFailed>().having(
          (e) => e.path,
          'path',
          OpenP2PPath.direct,
        ),
      );
    });

    test('目标节点离线 / 信令断开 / 登录失败 / 初始化失败', () {
      expect(
        parser.parse('${_p}Home.Mini offline, it will auto reconnect'),
        isA<OpenP2PPeerOffline>().having((e) => e.peer, 'peer', 'Home.Mini'),
      );
      expect(
        parser.parse(
          '2026/12/05 15:37:42.918152 81315 ERROR keepAlive error:websocket: close 1006',
        ),
        isA<OpenP2PSignalingLost>(),
      );
      // 网络切换后信令连接读超时，节点随即重新初始化（手机上的真实行）
      expect(
        parser.parse(
          '2026/12/05 12:49:42.791415 10395 INFO got restart channel',
        ),
        isA<OpenP2PSignalingLost>(),
      );
      expect(
        parser.parse(
          '2026/12/05 15:37:42.918152 81315 ERROR login error:token invalid',
        ),
        isA<OpenP2PLoginError>().having(
          (e) => e.detail,
          'detail',
          'token invalid',
        ),
      );
      // 等 30 秒没登录上时节点只打印这一句，没有原因
      expect(
        parser.parse('${_p}P2PNetwork login error'),
        isA<OpenP2PLoginError>().having(
          (e) => e.summary,
          'summary',
          '登录失败：30 秒内没登录上',
        ),
      );
      expect(
        parser.parse(
          '2026/12/05 15:37:42.918152 81315 ERROR P2PNetwork init error:dial tcp: i/o timeout',
        ),
        isA<OpenP2PInitError>().having(
          (e) => e.detail,
          'detail',
          'dial tcp: i/o timeout',
        ),
      );
    });
  });

  group('状态归并', () {
    const login = '${_p}login ok. user=alice, node=EmbyPlayer-Phone';
    const addApp = '${_p}addApp emby to Home.Mini:127.0.0.1:8096 start';
    const listen = '${_p}appid:1 LISTEN ON PORT tcp:18096 START';
    const checkDirect =
        '${_p}appid:1 checkDirectTunnel detect peer Home.Mini disconnect, reconnecting the';
    const checkRelay =
        '${_p}appid:1 checkRelayTunnel detect peer Home.Mini relay disconnect, reconnecting the';

    test('直连演练：先直连就绪，随后又建起一条中转', () {
      final tracker = OpenP2PNodeStatusTracker();
      for (final line in _directRun) {
        tracker.handleLine(line);
      }
      final status = tracker.status;
      expect(status.version, '3.25.14');
      expect(status.signedIn, isTrue);
      expect(status.user, 'alice');
      expect(status.node, 'EmbyPlayer-Phone');
      expect(status.peer, 'Home.Mini');
      expect(status.natInfo?.natType, 1);
      expect(status.natInfo?.publicIp, '203.0.113.10');
      expect(status.listening, isTrue);
      expect(status.listenPort, 18096);
      expect(status.directConnected, isTrue);
      expect(status.directRttMs, 0);
      expect(status.relayConnected, isTrue);
      expect(status.relayRttMs, 12);
      expect(status.peerOffline, isFalse);
      expect(status.summary, '已登录，直连与中转均可用（到 Home.Mini，延迟 0ms），转发端口 18096');
    });

    test('中转演练：只有中转', () {
      final tracker = OpenP2PNodeStatusTracker();
      tracker.handleLine(login);
      for (final line in _relayRun) {
        tracker.handleLine(line);
      }
      final status = tracker.status;
      expect(status.listening, isTrue);
      expect(status.directConnected, isFalse);
      expect(status.relayConnected, isTrue);
      expect(status.relayRttMs, 15);
      expect(status.relayNode, 'Relay-Box.local');
      expect(
        status.summary,
        '已登录，中转就绪，经 Relay-Box.local（到 Home.Mini，延迟 15ms），转发端口 18096',
      );
    });

    test('异地演练（移动数据）：UDP 打洞直连，中转靠 TCP 打洞', () {
      final tracker = OpenP2PNodeStatusTracker();
      for (final line in _offsiteStart) {
        tracker.handleLine(line);
      }
      final status = tracker.status;
      expect(status.version, '3.25.11');
      expect(status.natInfo?.natType, 2);
      expect(status.natInfo?.hasIpv4, isFalse);
      expect(status.signedIn, isTrue);
      expect(status.peer, 'Home.Mini');
      expect(status.listening, isTrue);
      expect(status.listenPort, 18096);
      expect(status.directConnected, isTrue);
      expect(status.directRttMs, 81);
      expect(status.relayConnected, isTrue);
      // TCP 打洞没有延迟可报；中转节点的名字只在 DEBUG 日志里
      expect(status.relayRttMs, isNull);
      expect(status.relayNode, isNull);
      // 隧道刚建好时第一次连接握手超时了
      expect(status.connectTimeoutCount, 1);
      expect(status.summary, '已登录，直连与中转均可用（到 Home.Mini，延迟 81ms），转发端口 18096');
    });

    test('异地演练：直连隧道断了先走中转，几秒后直连重建', () {
      final tracker = OpenP2PNodeStatusTracker();
      for (final line in _offsiteStart) {
        tracker.handleLine(line);
      }
      tracker.handleLine(_offsiteReconnect.first);
      var status = tracker.status;
      expect(status.directConnected, isFalse);
      expect(status.relayConnected, isTrue);
      expect(status.listening, isTrue);
      expect(status.summary, '已登录，中转就绪（到 Home.Mini），转发端口 18096');
      for (final line in _offsiteReconnect.skip(1)) {
        tracker.handleLine(line);
      }
      status = tracker.status;
      expect(status.directConnected, isTrue);
      expect(status.directRttMs, 29);
      expect(status.summary, '已登录，直连与中转均可用（到 Home.Mini，延迟 29ms），转发端口 18096');
    });

    test('切回家里 Wi-Fi：重新登录后不靠检查日志也认得出局域网直连', () {
      final tracker = OpenP2PNodeStatusTracker();
      for (final line in [..._offsiteStart, ..._offsiteReconnect]) {
        tracker.handleLine(line);
      }
      OpenP2PNodeStatus? whileReconnecting;
      for (final line in _backOnWifi) {
        tracker.handleLine(line);
        if (line.contains('got restart channel')) {
          whileReconnecting = tracker.status;
        }
      }
      expect(whileReconnecting!.signedIn, isFalse);
      expect(whileReconnecting.summary, '未登录（信令连接断开，重连中）');
      final status = tracker.status;
      expect(status.signedIn, isTrue);
      expect(status.natInfo?.natType, 1);
      // 监听端口不会重开，重新登录后也没有新的监听日志
      expect(status.listening, isTrue);
      expect(status.listenPort, 18096);
      expect(status.directConnected, isTrue);
      expect(status.directRttMs, 4);
      // 最后那条 quic 连接前面没有检查日志，不猜它是直连还是中转
      expect(status.relayConnected, isFalse);
      // 重新登录后清零
      expect(status.connectTimeoutCount, 0);
      expect(status.relayFailureCount, 0);
      expect(status.summary, '已登录，直连就绪（到 Home.Mini，延迟 4ms），转发端口 18096');
    });

    test('唯一的隧道断了：端口还开着也不算就绪', () {
      final tracker = OpenP2PNodeStatusTracker();
      for (final line in _directRun.take(25)) {
        tracker.handleLine(line);
      }
      expect(tracker.status.summary, '已登录，直连就绪（到 Home.Mini，延迟 0ms），转发端口 18096');
      tracker.handleLine('${_p}4764498581679801874 p2ptunnel close Home.Mini ');
      expect(tracker.status.directConnected, isFalse);
      expect(tracker.status.listening, isFalse);
      expect(tracker.status.summary, '已登录，正在建立到 Home.Mini 的隧道');
    });

    test('登录后清掉上一轮的隧道状态', () {
      final tracker = OpenP2PNodeStatusTracker();
      for (final line in _directRun) {
        tracker.handleLine(line);
      }
      tracker.handleLine(
        '2026/12/05 15:40:00.000000 81315 ERROR keepAlive error:websocket: close 1006',
      );
      expect(tracker.status.signedIn, isFalse);
      expect(tracker.status.summary, contains('信令'));
      expect(tracker.handleLine(login), isA<OpenP2PSignedIn>());
      final relogin = tracker.status;
      expect(relogin.signedIn, isTrue);
      expect(relogin.listening, isFalse);
      expect(relogin.listenPort, 18096);
      expect(relogin.directConnected, isFalse);
      expect(relogin.relayConnected, isFalse);
      // 与隧道无关的信息保留
      expect(relogin.peer, 'Home.Mini');
      expect(relogin.version, '3.25.14');
      expect(relogin.summary, '已登录，正在建立到 Home.Mini 的隧道');
    });

    test('直连打洞失败时节点不输出原因：从同一条路径再次检查推断出来', () {
      final tracker = OpenP2PNodeStatusTracker();
      tracker.handleLine(login);
      tracker.handleLine(addApp);
      expect(tracker.status.summary, '已登录，正在建立到 Home.Mini 的隧道');
      expect(
        tracker.handleLine('$checkDirect 1 times...'),
        isA<OpenP2PTunnelCheck>(),
      );
      tracker.handleLine('${_p}try UDP4 Punch');
      expect(tracker.status.summary, '已登录，正在建立到 Home.Mini 的隧道');
      expect(
        tracker.handleLine('$checkDirect 2 times...'),
        isA<OpenP2PTunnelFailed>().having(
          (e) => e.path,
          'path',
          OpenP2PPath.direct,
        ),
      );
      tracker.handleLine('$checkDirect 3 times...');
      expect(tracker.status.directFailureCount, 2);
      expect(tracker.status.summary, '已登录，直连未成功（2 次），正在尝试中转');
      // 中转建起来后以「就绪」为准
      tracker.handleLine('$checkRelay 1 times...');
      tracker.handleLine('${_p}rtt=40ms');
      tracker.handleLine('${_p}quic connection ok');
      tracker.handleLine(listen);
      expect(
        tracker.status.summary,
        '已登录，中转就绪（到 Home.Mini，延迟 40ms），转发端口 18096',
      );
    });

    test('局域网演练：连不上中转节点不算直连失败', () {
      final tracker = OpenP2PNodeStatusTracker();
      tracker.handleLine(login);
      tracker.handleLine(addApp);
      tracker.handleLine('$checkDirect 1 times...');
      tracker.handleLine('${_p}rtt=4ms');
      tracker.handleLine('${_p}intranet TCP connection ok');
      tracker.handleLine(listen);
      for (var attempt = 1; attempt <= 3; attempt++) {
        tracker.handleLine('$checkRelay $attempt times...');
        tracker.handleLine('${_p}try UDP4 Punch');
        tracker.handleLine('${_p}try TCP4 Punch');
        expect(
          tracker.handleLine(
            '2026/12/05 11:56:10.672630 1165 WARN direct connect error:TCP dial to '
            '203.0.113.40:3587 error:dial tcp 0.0.0.0:34391->203.0.113.40:3587: connect: connection refused',
          ),
          isA<OpenP2PTunnelFailed>().having(
            (e) => e.path,
            'path',
            OpenP2PPath.relay,
          ),
        );
      }
      final status = tracker.status;
      expect(status.directFailureCount, 0);
      expect(status.relayFailureCount, 3);
      expect(status.relayConnected, isFalse);
      expect(
        status.summary,
        '已登录，直连就绪（到 Home.Mini，延迟 4ms），转发端口 18096；中转备份未建立（3 次没连上）',
      );
    });

    test('目标节点离线', () {
      final tracker = OpenP2PNodeStatusTracker();
      tracker.handleLine(login);
      tracker.handleLine(addApp);
      tracker.handleLine('${_p}Home.Mini offline, it will auto reconnect');
      expect(tracker.status.peerOffline, isTrue);
      expect(tracker.status.summary, '已登录，Home.Mini 离线');
    });

    test('节点进程重启后保留转发目标和端口，其余清零', () {
      final tracker = OpenP2PNodeStatusTracker();
      for (final line in _directRun) {
        tracker.handleLine(line);
      }
      tracker.handleLine('${_p}openp2p start. version: 3.25.14');
      final status = tracker.status;
      expect(status.signedIn, isFalse);
      expect(status.listening, isFalse);
      expect(status.directConnected, isFalse);
      expect(status.peer, 'Home.Mini');
      expect(status.listenPort, 18096);
      tracker.handleLine(login);
      expect(tracker.status.summary, '已登录，正在建立到 Home.Mini 的隧道');
    });

    test('登录失败与初始状态', () {
      final tracker = OpenP2PNodeStatusTracker();
      expect(tracker.status.summary, '未登录');
      tracker.handleLine(
        '2026/12/05 15:37:42.918152 81315 ERROR login error:token invalid',
      );
      expect(tracker.status.signedIn, isFalse);
      expect(tracker.status.summary, '未登录（登录失败：token invalid）');
    });

    test('只看到监听、没看到连接成功时不猜路径', () {
      final tracker = OpenP2PNodeStatusTracker();
      tracker.handleLine(login);
      tracker.handleLine(listen);
      expect(tracker.status.listening, isTrue);
      expect(tracker.status.summary, '已登录，隧道就绪（到 目标节点），转发端口 18096');
    });
  });
}
