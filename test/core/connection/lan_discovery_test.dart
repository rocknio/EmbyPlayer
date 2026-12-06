import 'package:embyplayer/core/connection/lan_discovery.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final discovery = EmbyLanDiscovery();

  group('EmbyLanDiscovery.parseResponse', () {
    test('解析 Emby 的真实应答', () {
      final found = discovery.parseResponse(
        '{"Address":"http://192.168.2.29:8096","Id":"53b2d982a72845ee80fad287f2be90bf","Name":"Mac-mini"}',
      );
      expect(found, isNotNull);
      expect(found!.base.toString(), 'http://192.168.2.29:8096');
      expect(found.serverId, '53b2d982a72845ee80fad287f2be90bf');
      expect(found.name, 'Mac-mini');
    });

    test('拒绝不是 JSON、缺地址、地址不可解析的应答', () {
      expect(discovery.parseResponse('not json'), isNull);
      expect(discovery.parseResponse('{"Id":"1","Name":"x"}'), isNull);
      expect(discovery.parseResponse('{"Address":""}'), isNull);
      expect(
        discovery.parseResponse('{"Address":"192.168.2.29"}'),
        isNull,
        reason: '缺少协议头',
      );
      expect(discovery.parseResponse('[1,2]'), isNull);
    });
  });

  group('EmbyLanDiscovery 常量', () {
    test('探测端口与报文和 Emby 实现一致', () {
      expect(EmbyLanDiscovery.defaultPort, 7359);
      expect(EmbyLanDiscovery.probeMessage, 'Who is EmbyServer?');
    });
  });
}
