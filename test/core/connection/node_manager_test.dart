import 'dart:io';

import 'package:embyplayer/core/connection/log_tailer.dart';
import 'package:embyplayer/core/connection/node_manager.dart';
import 'package:embyplayer/core/connection/openp2p_log_parser.dart';
import 'package:embyplayer/core/settings/app_settings.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:openp2p_android/openp2p_android.dart';

const _network = HomeNetworkSettings(
  openP2pToken: '1234567890123456789',
  nodeName: 'Model-ABCD',
  homeNode: 'Home.Mini',
);

class _FakeNode implements OpenP2PNode {
  bool running = false;

  /// 模拟「App 不在前台，系统不让启动前台服务」。
  bool refuseStart = false;
  int starts = 0;
  OpenP2PNodeConfig? lastConfig;
  String logFilePath = '/nonexistent/openp2p.log';

  /// 收到的续租记录：null 表示取消。节点没在跑时平台侧不会收到。
  List<Duration?> leases = [];
  bool leaseDelivered = true;

  @override
  Future<OpenP2PNodeHandle> start(OpenP2PNodeConfig config) async {
    if (refuseStart) {
      throw PlatformException(code: 'background_start');
    }
    starts++;
    lastConfig = config;
    running = true;
    return OpenP2PNodeHandle(baseDir: '/x', logFilePath: logFilePath);
  }

  @override
  Future<void> stop() async => running = false;

  @override
  Future<bool> isRunning() async => running;

  @override
  Future<bool> renewLease(Duration? lease) async {
    if (!running) return false;
    leases.add(lease);
    return leaseDelivered;
  }

  @override
  Future<String> suggestNodeName({String seed = ''}) async => 'Model-ABCD';
}

/// 不读任何文件的日志跟踪器（文件不存在时它只是安静地轮询）。
LogTailer _quietTailer(String path) =>
    LogTailer(filePath: path, pollInterval: const Duration(days: 1));

void main() {
  test('按设置启动；同样的设置不重复启动；设置变了重启', () async {
    final node = _FakeNode();
    final manager = NodeManager(node: node, tailer: _quietTailer);
    addTearDown(manager.dispose);

    expect(await manager.ensureStarted(_network), isTrue);
    expect(node.starts, 1);
    expect(node.lastConfig?.token, _network.openP2pToken);
    expect(node.lastConfig?.forwards.map((f) => f.peerNode), everyElement('Home.Mini'));
    expect(manager.state.running, isTrue);

    expect(await manager.ensureStarted(_network), isTrue);
    expect(node.starts, 1);

    await manager.ensureStarted(_network.copyWith(homeNode: 'Other.Node'));
    expect(node.starts, 2);
    expect(node.lastConfig?.forwards.map((f) => f.peerNode), everyElement('Other.Node'));
  });

  test('没配置 token 就不启动', () async {
    final node = _FakeNode();
    final manager = NodeManager(node: node, tailer: _quietTailer);
    addTearDown(manager.dispose);

    expect(
      await manager.ensureStarted(_network.copyWith(openP2pToken: '')),
      isFalse,
    );
    expect(
      await manager.ensureStarted(_network.copyWith(openP2pToken: 'abc')),
      isFalse,
    );
    expect(node.starts, 0);
    expect(manager.state.running, isFalse);
  });

  test('App 不在前台时启动失败：记下原因，之后补起', () async {
    final node = _FakeNode()..refuseStart = true;
    final manager = NodeManager(node: node, tailer: _quietTailer);
    addTearDown(manager.dispose);

    expect(await manager.ensureStarted(_network), isFalse);
    expect(manager.state.running, isFalse);
    expect(manager.state.lastError, contains('不在前台'));

    node.refuseStart = false;
    await manager.checkHealth();
    expect(manager.state.running, isTrue);
    expect(manager.state.lastError, isNull);
    expect(node.starts, 1);
  });

  test('停止之后再启动要重新拉起', () async {
    final node = _FakeNode();
    final manager = NodeManager(node: node, tailer: _quietTailer);
    addTearDown(manager.dispose);

    await manager.ensureStarted(_network);
    await manager.stop();
    expect(node.running, isFalse);
    expect(manager.requested, isFalse);
    expect(manager.state.events.last, contains('节点已停止'));

    await manager.ensureStarted(_network);
    expect(node.starts, 2);
  });

  test('读节点日志：状态和事件跟得上', () async {
    final dir = await Directory.systemTemp.createTemp('embyplayer-node-');
    addTearDown(() => dir.delete(recursive: true));
    final log = File('${dir.path}/openp2p.log');
    await log.writeAsString('');
    final node = _FakeNode()..logFilePath = log.path;
    final manager = NodeManager(
      node: node,
      tailer: (path) => LogTailer(
        filePath: path,
        pollInterval: const Duration(milliseconds: 10),
      ),
      now: () => DateTime(2026, 12, 5, 21),
    );
    addTearDown(manager.dispose);
    final events = <OpenP2PLogEvent>[];
    manager.events.listen(events.add);

    await manager.ensureStarted(_network);
    await log.writeAsString(
      '2026/12/05 12:46:22.111088 10395 INFO openp2p start. version: 3.25.11\n'
      '2026/12/05 12:46:32.526271 10395 INFO hasIPv4:0, UPNP:0, NAT type:2, publicIP:203.0.113.30, IPv6:\n'
      '2026/12/05 12:46:32.721030 10395 INFO login ok. user=alice, node=EmbyPlayer-Phone\n'
      '2026/12/05 12:46:33.721848 10395 INFO addApp emby to Home.Mini:127.0.0.1:8096 start\n',
      flush: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(manager.state.status.signedIn, isTrue);
    expect(manager.state.status.peer, 'Home.Mini');
    expect(
      manager.state.events.last,
      '21:00:00 转发规则已加载：emby → Home.Mini 的 127.0.0.1:8096',
    );

    await log.writeAsString(
      '2026/12/05 12:49:42.790770 10395 ERROR ReadMessage error:read tcp 10.0.0.1:1->203.0.113.1:27183: i/o timeout\n'
      '2026/12/05 12:49:42.791415 10395 INFO got restart channel\n',
      mode: FileMode.append,
      flush: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(manager.state.status.signedIn, isFalse);
    expect(manager.state.events.last, '21:00:00 信令连接断开，重连中');
    expect(events.whereType<OpenP2PSignalingLost>().length, 1);
  });

  test('退后台空闲 5 分钟停节点；有保活就不停；回前台再拉起', () {
    fakeAsync((async) {
      final node = _FakeNode();
      final manager = NodeManager(node: node, tailer: _quietTailer);
      manager.onAppResumed();
      manager.ensureStarted(_network);
      async.flushMicrotasks();
      expect(node.running, isTrue);

      manager.onAppBackgrounded();
      async.elapse(const Duration(minutes: 4));
      expect(node.running, isTrue);
      async.elapse(const Duration(minutes: 1, seconds: 1));
      async.flushMicrotasks();
      expect(node.running, isFalse);
      expect(manager.requested, isFalse);

      manager.onAppResumed();
      manager.ensureStarted(_network);
      async.flushMicrotasks();
      expect(node.running, isTrue);
      expect(node.starts, 2);

      // 正在播放时退后台：不停
      final playback = Object();
      manager.keepAlive(playback);
      manager.onAppBackgrounded();
      async.elapse(const Duration(minutes: 30));
      expect(node.running, isTrue);

      // 播放结束后重新计时
      manager.release(playback);
      async.elapse(const Duration(minutes: 4));
      expect(node.running, isTrue);
      async.elapse(const Duration(minutes: 1, seconds: 1));
      async.flushMicrotasks();
      expect(node.running, isFalse);
      manager.dispose();
    });
  });

  test('在前台时节点进程没了：重新拉起', () async {
    final node = _FakeNode();
    var clock = DateTime(2026, 12, 5, 21);
    final manager = NodeManager(
      node: node,
      tailer: _quietTailer,
      now: () => clock,
    );
    addTearDown(manager.dispose);

    await manager.ensureStarted(_network);
    // 刚启动时进程还没出现，这时候不去核对，免得误判成「没了」
    node.running = false;
    clock = clock.add(const Duration(seconds: 2));
    await manager.checkHealth();
    expect(node.starts, 1);

    clock = clock.add(NodeManager.startSettle);
    await manager.checkHealth();
    expect(node.starts, 2);
    expect(manager.state.running, isTrue);
    expect(manager.state.events.last, contains('节点进程不在了'));
  });

  test('空闲自停的租约：前台续租，退后台按 5 分钟到期，回前台取消', () {
    fakeAsync((async) {
      final node = _FakeNode();
      final manager = NodeManager(node: node, tailer: _quietTailer);
      manager.ensureStarted(_network);
      async.flushMicrotasks();

      manager.onAppResumed();
      async.flushMicrotasks();
      // 续租跟着健康检查走，每次一个周期
      async.elapse(const Duration(seconds: 14));
      async.flushMicrotasks();
      expect(node.leases, [null]);
      async.elapse(const Duration(seconds: 1));
      async.flushMicrotasks();
      expect(node.leases, [null, NodeManager.leaseOnTouch]);

      manager.onAppBackgrounded();
      async.flushMicrotasks();
      expect(node.leases.last, NodeManager.idleStopDelay);

      manager.onAppResumed();
      async.flushMicrotasks();
      expect(node.leases.last, isNull);

      // 播放期间不续租，也不许到期自停
      final playback = Object();
      manager.keepAlive(playback);
      async.flushMicrotasks();
      expect(node.leases.last, isNull);
      final before = node.leases.length;
      async.elapse(NodeManager.healthInterval);
      async.flushMicrotasks();
      expect(node.leases.length, before);
      manager.dispose();
    });
  });
}
