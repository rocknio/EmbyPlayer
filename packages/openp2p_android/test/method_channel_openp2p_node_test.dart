import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openp2p_android/openp2p_android.dart';

/// 守住「通道两端对参数形状的约定」。
///
/// Dart 和 Kotlin 各自的单测都通过、真机上却一启动就报 `config 不能为空`——
/// 因为两端对参数是否包一层 `config` 理解不一致。这类问题只能靠针对通道本身的测试发现。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(MethodChannelOpenP2PNode.channelName);
  final calls = <MethodCall>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  const config = OpenP2PNodeConfig(
    token: '1234567890123456789',
    nodeName: '24090RA29C-7K2Q',
    forwards: [
      OpenP2PForward(
        appName: 'emby',
        srcPort: 18096,
        peerNode: 'Home.Mini',
        dstPort: 8096,
      ),
      OpenP2PForward(
        appName: 'lunatv',
        srcPort: 13000,
        peerNode: 'Home.Mini',
        dstPort: 3000,
      ),
    ],
  );

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'isRunning' => false,
        'start' => {
          'baseDir': '/data/user/0/app/files/openp2p',
          'logFilePath': '/data/user/0/app/files/openp2p/log/openp2p.log',
        },
        _ => null,
      };
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('start 把配置平铺成 Map 直接作为参数传给原生侧（不包 config 键）', () async {
    final handle = await MethodChannelOpenP2PNode().start(config);

    final start = calls.singleWhere((c) => c.method == 'start');
    // 参数经过通道编解码后是 Map<Object?, Object?>，只断言是 Map，内容按值比对
    expect(start.arguments, isA<Map>());
    expect(start.arguments, {
      'token': '1234567890123456789',
      'nodeName': '24090RA29C-7K2Q',
      'shareBandwidthMbps': 10,
      'logLevel': 1,
      'serverHost': null,
      'serverPort': null,
      'forwards': [
        {
          'appName': 'emby',
          'srcPort': 18096,
          'peerNode': 'Home.Mini',
          'dstHost': '127.0.0.1',
          'dstPort': 8096,
        },
        {
          'appName': 'lunatv',
          'srcPort': 13000,
          'peerNode': 'Home.Mini',
          'dstHost': '127.0.0.1',
          'dstPort': 3000,
        },
      ],
    });
    expect(handle.baseDir, '/data/user/0/app/files/openp2p');
    expect(handle.logFilePath, endsWith('log/openp2p.log'));
  });

  test('start 之前会先问一次 isRunning；节点已在运行时先停再启', () async {
    var running = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        // 第一次问在运行，停止之后就退出了
        'isRunning' => running,
        'stop' => running = false,
        'start' => {'baseDir': 'd', 'logFilePath': 'd/log/openp2p.log'},
        _ => null,
      };
    });

    await MethodChannelOpenP2PNode().start(config);

    expect(calls.map((c) => c.method), [
      'isRunning',
      'stop',
      'isRunning',
      'start',
    ]);
  });

  test('原生侧拒绝配置时原样抛出 PlatformException', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'isRunning') return false;
      throw PlatformException(code: 'invalid_config', message: 'config 不能为空');
    });

    expect(
      MethodChannelOpenP2PNode().start(config),
      throwsA(
        isA<PlatformException>()
            .having((e) => e.code, 'code', 'invalid_config')
            .having((e) => e.message, 'message', 'config 不能为空'),
      ),
    );
  });

  test('配置不合法时在 Dart 侧就拦下，不会碰到通道', () async {
    expect(
      MethodChannelOpenP2PNode().start(
        const OpenP2PNodeConfig(
          token: 'abc',
          nodeName: '24090RA29C-7K2Q',
          forwards: [
            OpenP2PForward(
              appName: 'emby',
              srcPort: 1,
              peerNode: 'Home.Mini',
              dstPort: 2,
            ),
          ],
        ),
      ),
      throwsA(isA<ArgumentError>()),
    );
    expect(calls, isEmpty);
  });

  test('suggestNodeName 把种子放在 seed 键里，结果为空时有兜底', () async {
    expect(
      await MethodChannelOpenP2PNode().suggestNodeName(seed: 'X'),
      'EmbyPlayer-0000',
    );
    expect(calls.single.method, 'suggestNodeName');
    expect(calls.single.arguments, {'seed': 'X'});
  });
}
