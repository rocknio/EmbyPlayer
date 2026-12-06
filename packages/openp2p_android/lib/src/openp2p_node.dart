import 'package:flutter/foundation.dart' show immutable;

import 'node_config.dart';

/// 内嵌 OpenP2P 节点。
///
/// 节点的生命周期是会话级的：[start] 在独立进程里拉起节点，[stop] 结束那个进程。
/// 节点的连接状态没有编程接口可查，调用方需要解析 [OpenP2PNodeHandle.logFilePath] 的日志，
/// 并自己探测转发端口是否真的可用。
abstract class OpenP2PNode {
  /// 启动节点（幂等：已在运行时先停再启，保证新配置生效）。
  ///
  /// 只能在应用处于前台时调用，否则平台会抛出 `background_start`。
  Future<OpenP2PNodeHandle> start(OpenP2PNodeConfig config);

  /// 停止节点。
  Future<void> stop();

  /// 节点进程是否还活着。
  Future<bool> isRunning();

  /// 续租「空闲自停」：节点进程在 [lease] 之内没再收到续租就自己停掉；传 null 取消，
  /// 一直运行到被 [stop] 停止。返回这次续租有没有送到（节点没在跑、或 App 不在前台时送不到）。
  ///
  /// 计时在节点进程里做：App 退到后台后会被系统冻结，自己定的定时器到点不会响，
  /// 而「后台空闲多久停节点」需要在没被冻结的那一侧执行。
  Future<bool> renewLease(Duration? lease);

  /// 基于「设备型号-4 位随机」生成一个合法的节点名。
  Future<String> suggestNodeName({String seed = ''});
}

/// [OpenP2PNode.start] 的返回值。
@immutable
class OpenP2PNodeHandle {
  const OpenP2PNodeHandle({required this.baseDir, required this.logFilePath});

  factory OpenP2PNodeHandle.fromMap(Map<Object?, Object?> map) =>
      OpenP2PNodeHandle(
        baseDir: map['baseDir']! as String,
        logFilePath: map['logFilePath']! as String,
      );

  /// 节点工作目录，里面有 `config.json`（含 token 明文，仅应用私有目录可读）和 `log/`。
  final String baseDir;

  /// 节点日志文件，INFO 级别起会记录登录、监听、直连失败等关键行。
  final String logFilePath;

  @override
  bool operator ==(Object other) =>
      other is OpenP2PNodeHandle &&
      other.baseDir == baseDir &&
      other.logFilePath == logFilePath;

  @override
  int get hashCode => Object.hash(baseDir, logFilePath);

  @override
  String toString() =>
      'OpenP2PNodeHandle(baseDir: $baseDir, logFilePath: $logFilePath)';
}
