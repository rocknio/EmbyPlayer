import 'package:flutter_test/flutter_test.dart';
import 'package:openp2p_android/openp2p_android.dart';

void main() {
  const forward = OpenP2PForward(
    appName: 'emby',
    srcPort: 18096,
    peerNode: 'NeoSong.Mini',
    dstPort: 8096,
  );

  const lunaForward = OpenP2PForward(
    appName: 'lunatv',
    srcPort: 13000,
    peerNode: 'NeoSong.Mini',
    dstPort: 3000,
  );

  OpenP2PNodeConfig config({
    String token = '1234567890123456789',
    String nodeName = '24090RA29C-7K2Q',
    int shareBandwidthMbps = 10,
    List<OpenP2PForward> forwards = const [forward],
  }) => OpenP2PNodeConfig(
    token: token,
    nodeName: nodeName,
    forwards: forwards,
    shareBandwidthMbps: shareBandwidthMbps,
  );

  group('token', () {
    test('规整时去掉所有空白', () {
      expect(OpenP2PNodeConfig.normalizeToken(' 123 456\n789 \t'), '123456789');
    });

    test('接受不超过 uint64 的十进制数字串', () {
      expect(OpenP2PNodeConfig.isValidToken('1'), isTrue);
      expect(OpenP2PNodeConfig.isValidToken('1234567890123456789'), isTrue);
      expect(OpenP2PNodeConfig.isValidToken('18446744073709551615'), isTrue);
    });

    test('拒绝空串、非数字、超出 uint64 的输入', () {
      expect(OpenP2PNodeConfig.isValidToken(''), isFalse);
      expect(OpenP2PNodeConfig.isValidToken('abc'), isFalse);
      expect(OpenP2PNodeConfig.isValidToken('12 34'), isFalse);
      expect(OpenP2PNodeConfig.isValidToken('-1'), isFalse);
      expect(OpenP2PNodeConfig.isValidToken('18446744073709551616'), isFalse);
      expect(OpenP2PNodeConfig.isValidToken('123456789012345678901'), isFalse);
    });
  });

  group('节点名', () {
    test('长度须在 8–31 之间', () {
      expect(OpenP2PNodeConfig.isValidNodeName('24090RA29C-7K2Q'), isTrue);
      expect(OpenP2PNodeConfig.isValidNodeName('12345678'), isTrue);
      expect(OpenP2PNodeConfig.isValidNodeName('1234567'), isFalse);
      expect(OpenP2PNodeConfig.isValidNodeName('x' * 32), isFalse);
    });
  });

  group('validate', () {
    test('合法配置返回 null', () {
      expect(config().validate(), isNull);
      expect(config(shareBandwidthMbps: 0).validate(), isNull);
    });

    test('逐项给出第一条错误', () {
      expect(config(token: 'abc').validate(), contains('token'));
      expect(config(nodeName: 'short').validate(), contains('节点名'));
      expect(config(shareBandwidthMbps: -1).validate(), contains('共享带宽'));
      expect(
        config()
            .copyWith(
              forwards: [
                const OpenP2PForward(
                  appName: 'emby',
                  srcPort: 0,
                  peerNode: 'a',
                  dstPort: 1,
                ),
              ],
            )
            .validate(),
        contains('监听端口'),
      );
      expect(
        config()
            .copyWith(
              forwards: [
                const OpenP2PForward(
                  appName: 'emby',
                  srcPort: 1,
                  peerNode: ' ',
                  dstPort: 1,
                ),
              ],
            )
            .validate(),
        contains('目标节点名'),
      );
      // 空列表与重名的规则名都不行
      expect(
        config(forwards: const []).validate(),
        contains('至少要有一条'),
      );
      expect(
        config(forwards: const [forward, forward]).validate(),
        contains('互不相同'),
      );
    });
  });

  group('序列化', () {
    test('toMap 携带转发规则与日志级别', () {
      final map = config()
          .copyWith(serverHost: 'api.openp2p.cn', serverPort: 27183)
          .toMap();
      expect(map['token'], '1234567890123456789');
      expect(map['nodeName'], '24090RA29C-7K2Q');
      expect(map['shareBandwidthMbps'], 10);
      expect(map['logLevel'], OpenP2PLogLevel.info.value);
      expect(map['serverHost'], 'api.openp2p.cn');
      expect(map['serverPort'], 27183);
      expect(map['forwards'], [
        {
          'appName': 'emby',
          'srcPort': 18096,
          'peerNode': 'NeoSong.Mini',
          'dstHost': '127.0.0.1',
          'dstPort': 8096,
        },
      ]);
    });

    test('toMap 携带多条转发（Emby 与 LunaTV 各一条）', () {
      final map = config(forwards: const [forward, lunaForward]).toMap();
      expect(map['forwards'], [
        {
          'appName': 'emby',
          'srcPort': 18096,
          'peerNode': 'NeoSong.Mini',
          'dstHost': '127.0.0.1',
          'dstPort': 8096,
        },
        {
          'appName': 'lunatv',
          'srcPort': 13000,
          'peerNode': 'NeoSong.Mini',
          'dstHost': '127.0.0.1',
          'dstPort': 3000,
        },
      ]);
    });

    test('脱敏摘要不包含 token', () {
      final redacted = config().toRedactedMap().toString();
      expect(redacted.contains('1234567890123456789'), isFalse);
      expect(redacted, contains('<19 digits>'));
    });
  });

  group('OpenP2PLogLevel', () {
    test('数值与枚举互转', () {
      for (final level in OpenP2PLogLevel.values) {
        expect(OpenP2PLogLevel.fromValue(level.value), level);
      }
      expect(OpenP2PLogLevel.fromValue(99), OpenP2PLogLevel.info);
    });
  });
}
