/// 隧道建立「连接阶段」推导：把节点日志状态合成为用户可读的阶段推进与停滞判定。
///
/// 阶段只信真实信号（节点在跑、登录成功、隧道建立），不预估剩余时间；
/// 端到端连通由 LinkPhase.online 收尾，不在这里计数。
library;

import 'package:flutter/foundation.dart' show immutable;

/// 用户可见的四个连接阶段，第 4 步「验证连通」由链路相位判定。
enum TunnelStage { startNode, signIn, tunnel, verify }

extension TunnelStageLabel on TunnelStage {
  String get label => switch (this) {
    TunnelStage.startNode => '启动节点',
    TunnelStage.signIn => '节点登录',
    TunnelStage.tunnel => '建立隧道',
    TunnelStage.verify => '验证连通',
  };
}

/// 阶段展示视图：已完成几步 + 当前这步是否停滞（供连接中内容显示安抚提示）。
@immutable
class TunnelStageView {
  const TunnelStageView({required this.completed, required this.stalled});

  /// 已完成的阶段数（0~3）；等于 3 时「验证连通」为当前步。
  final int completed;

  /// 当前阶段停滞超过 [TunnelStageTracker.stallWarnAfter]。
  final bool stalled;

  /// 当前进行中的阶段（所有前置都已完成的那一步）。
  TunnelStage get current => TunnelStage.values[completed];
}

/// 完成到第几步（0~3）。按最弱信号门控：乱序日志先见隧道、后见登录时，
/// 仍停在「节点登录」，避免把没走到的一步画成完成。
int completedStageCount({
  required bool nodeRunning,
  required bool signedIn,
  required bool tunnelEstablished,
}) {
  if (!nodeRunning) return 0;
  if (!signedIn) return 1;
  if (!tunnelEstablished) return 2;
  return 3;
}

/// 跟踪阶段推进与停滞：阶段数变化时重置进入时刻，停滞超过阈值时标记。
///
/// 时间从 [now] 读（测试可注入时钟）。一轮连接结束（弹窗关闭）后应丢弃
/// 这个 tracker，下次重新连接时从第一步重新计时。
class TunnelStageTracker {
  TunnelStageTracker({DateTime Function()? now}) : now = now ?? DateTime.now;

  /// 当前阶段停滞这么久还没推进，就显示「这一步比平时久」的安抚提示。
  /// 真机节点阻塞最坏 1 分钟、弱网打洞可能更久，30s 是正常打洞上限外的第一提醒点。
  static const Duration stallWarnAfter = Duration(seconds: 30);

  final DateTime Function() now;
  int _completed = -1;
  DateTime? _enteredAt;

  /// 最近一次进入当前阶段的时刻，供安排一次性的停滞提醒。
  DateTime? get enteredAt => _enteredAt;

  /// 推导并记录当前阶段；同一阶段重复调用保持原计时。
  TunnelStageView track({
    required bool nodeRunning,
    required bool signedIn,
    required bool tunnelEstablished,
  }) {
    final completed = completedStageCount(
      nodeRunning: nodeRunning,
      signedIn: signedIn,
      tunnelEstablished: tunnelEstablished,
    );
    final at = now();
    if (completed != _completed) {
      _completed = completed;
      _enteredAt = at;
    }
    final stalled =
        _enteredAt != null && at.difference(_enteredAt!) > stallWarnAfter;
    return TunnelStageView(completed: completed, stalled: stalled);
  }
}
