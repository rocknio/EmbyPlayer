import 'package:flutter/services.dart';

import 'node_config.dart';
import 'openp2p_node.dart';

/// 通过 MethodChannel 调用 Android 实现的 [OpenP2PNode]。
class MethodChannelOpenP2PNode implements OpenP2PNode {
  MethodChannelOpenP2PNode({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  /// 插件类名：`Openp2pAndroidPlugin`（小写 p），类名沿用 Flutter 模板的生成规则。
  static const String channelName = 'com.songyaning.openp2p/node';

  final MethodChannel _channel;

  @override
  Future<OpenP2PNodeHandle> start(OpenP2PNodeConfig config) async {
    final error = config.validate();
    if (error != null) {
      throw ArgumentError.value(config.toRedactedMap(), 'config', error);
    }
    if (await isRunning()) {
      // 转发规则只能靠重写 config.json 生效，所以重启节点而不是复用旧进程
      await stop();
      await _waitForExit();
    }
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
      'start',
      config.toMap(),
    );
    return OpenP2PNodeHandle.fromMap(raw!);
  }

  @override
  Future<void> stop() => _channel.invokeMethod<void>('stop');

  @override
  Future<bool> isRunning() async =>
      (await _channel.invokeMethod<bool>('isRunning')) ?? false;

  @override
  Future<bool> renewLease(Duration? lease) async =>
      await _channel.invokeMethod<bool>('renewLease', {
        'leaseMs': lease?.inMilliseconds,
      }) ??
      false;

  @override
  Future<String> suggestNodeName({String seed = ''}) async =>
      (await _channel.invokeMethod<String>('suggestNodeName', {
        'seed': seed,
      })) ??
      'EmbyPlayer-0000';

  /// 等待旧节点进程退出，避免新旧两个节点短暂并存（同名登录、端口占用）。
  Future<bool> _waitForExit({
    Duration timeout = const Duration(seconds: 5),
    Duration interval = const Duration(milliseconds: 150),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (!await isRunning()) return true;
      await Future<void>.delayed(interval);
    }
    return false;
  }
}
