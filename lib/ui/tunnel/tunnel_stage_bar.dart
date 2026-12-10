/// 隧道连接阶段水平 stepper：完成=绿实心点、当前=陶土点+外扩脉冲环、未到=空心。
/// 连通确认瞬间整条转绿、打勾按 40ms 交错弹入；禁动效时全部静态。
///
/// 另含 [TunnelStageProgress]：标题 + 说明 + stepper + 停滞安抚的整块连接中内容，
/// 重连弹窗（`ui/reconnect_dialog.dart`）用它。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/connection/node_manager.dart';
import '../../core/connection/tunnel_stage.dart';
import '../app_theme.dart';

class TunnelStageBar extends StatefulWidget {
  const TunnelStageBar({super.key, required this.completed});

  /// 已完成的阶段数（0~3）；「验证连通」为当前步时传 3。
  final int completed;

  @override
  State<TunnelStageBar> createState() => _TunnelStageBarState();
}

class _TunnelStageBarState extends State<TunnelStageBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _disableAnimations = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _syncAnimation();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disabled = MediaQuery.disableAnimationsOf(context);
    if (disabled == _disableAnimations) return;
    _disableAnimations = disabled;
    _syncAnimation();
  }

  @override
  void didUpdateWidget(TunnelStageBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.completed != widget.completed) _syncAnimation();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _syncAnimation() {
    if (_disableAnimations) {
      if (_ctrl.isAnimating) _ctrl.stop();
    } else if (!_ctrl.isAnimating) {
      // 连接中：当前点外扩脉冲环循环
      _ctrl.repeat();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final pulsing = !_disableAnimations && _ctrl.isAnimating;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 28,
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (_, _) => CustomPaint(
              painter: _StageBarPainter(
                completed: widget.completed,
                ringT: pulsing ? _ctrl.value : null,
                successColor: palette.good,
                accentColor: palette.accent,
                // 没到的步骤是状态，不是装饰：圈也要看得清
                pendingColor: palette.fieldLine,
                onDotColor: palette.surface,
              ),
            ),
          ),
        ),
        const SizedBox(height: 7),
        Row(
          children: [
            for (var i = 0; i < TunnelStage.values.length; i++)
              Expanded(
                child: Center(
                  child: Semantics(
                    // 进度原来只画在点上：读屏器要能听到「这一步完成了 / 进行中」
                    label:
                        '${TunnelStage.values[i].label}，'
                        '${i < widget.completed
                            ? '已完成'
                            : i == widget.completed
                            ? '进行中'
                            : '未开始'}',
                    excludeSemantics: true,
                    child: Text(
                      TunnelStage.values[i].label,
                      // 大字号下允许折成两行，不靠省略号吞掉阶段名
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontWeight: i != widget.completed
                            ? FontWeight.w500
                            : FontWeight.w600,
                        color: i == widget.completed
                            ? palette.ink
                            : palette.muted,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// 连接中的进度内容：标题 + 说明 + 四步 stepper（由节点事件真实驱动）+ 停滞安抚。
///
/// 阶段计时跟着本组件的生命周期走：离开连接态时组件随之卸载，计时自然作废，
/// 下次进入重新从第一步算起。
class TunnelStageProgress extends StatefulWidget {
  const TunnelStageProgress({
    super.key,
    required this.nodeState,
    required this.title,
    required this.subtitle,
  });

  final NodeState nodeState;
  final String title;

  /// 标题下的一行说明。
  final String subtitle;

  @override
  State<TunnelStageProgress> createState() => _TunnelStageProgressState();
}

class _TunnelStageProgressState extends State<TunnelStageProgress> {
  final TunnelStageTracker _tracker = TunnelStageTracker();
  TunnelStageView _stageView = const TunnelStageView(
    completed: 0,
    stalled: false,
  );
  Timer? _stallTimer;
  DateTime? _stallScheduledAt;

  /// 停滞安抚是否已触发：由一次性 Timer 置位（Widget 测试的 fake 时钟与
  /// tracker 的真实 DateTime.now 不同步，以 Timer 为准；生产环境两者同源互为兜底）。
  bool _stalled = false;
  int _lastCompleted = -1;

  @override
  void dispose() {
    _stallTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final node = widget.nodeState;
    final status = node.status;
    _stageView = _tracker.track(
      nodeRunning: node.running,
      signedIn: status.signedIn,
      tunnelEstablished:
          status.listening || status.directConnected || status.relayConnected,
    );
    if (_stageView.completed != _lastCompleted) {
      // 阶段推进：撤下安抚提示并重新安排停滞检查
      _lastCompleted = _stageView.completed;
      _stalled = false;
    }
    final stalled = _stalled || _stageView.stalled;
    _scheduleStallCheck();

    final theme = Theme.of(context);
    final palette = context.palette;
    return Column(
      // 放进有界约束（重连弹窗）时按内容收缩，不撑满可用高度
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.title,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          widget.subtitle,
          style: theme.textTheme.bodySmall?.copyWith(color: palette.muted),
        ),
        const SizedBox(height: 12),
        TunnelStageBar(completed: _stageView.completed),
        if (stalled) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.help_outline, size: 13, color: palette.muted),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  '这一步比平时久，通常与网络环境有关',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: palette.muted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  /// 安排一次性的停滞检查：到阈值后若本组件还在树上就刷新出安抚行。
  void _scheduleStallCheck() {
    final enteredAt = _tracker.enteredAt;
    if (enteredAt == null || identical(enteredAt, _stallScheduledAt)) return;
    _stallScheduledAt = enteredAt;
    _stallTimer?.cancel();
    _stallTimer = Timer(
      TunnelStageTracker.stallWarnAfter + const Duration(milliseconds: 200),
      () {
        if (!mounted) return;
        setState(() => _stalled = true); // 显示安抚行
      },
    );
  }
}

class _StageBarPainter extends CustomPainter {
  const _StageBarPainter({
    required this.completed,
    required this.ringT,
    required this.successColor,
    required this.accentColor,
    required this.pendingColor,
    required this.onDotColor,
  });

  final int completed;

  /// 当前点脉冲环相位；null 表示不画（禁动效）。
  final double? ringT;

  final Color successColor;
  final Color accentColor;
  final Color pendingColor;

  /// 点内符号（打勾等）的颜色：弹窗的底色，落在实心点上是反色。
  final Color onDotColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final centers = [
      for (var i = 0; i < 4; i++) Offset(size.width * (i + 0.5) / 4, cy),
    ];

    // 连线：已走过的段转绿
    final linePaint = Paint()
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      linePaint.color = i < completed ? successColor : pendingColor;
      canvas.drawLine(centers[i], centers[i + 1], linePaint);
    }

    for (var i = 0; i < 4; i++) {
      if (i < completed) {
        canvas.drawCircle(centers[i], 5.5, Paint()..color = successColor);
      } else if (i == completed) {
        // 当前点：陶土实心 + 外扩脉冲环
        canvas.drawCircle(centers[i], 6.5, Paint()..color = accentColor);
        final ring = ringT;
        if (ring != null) {
          canvas.drawCircle(
            centers[i],
            6.5 + 6.5 * ring,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5
              ..color = accentColor.withValues(alpha: 0.5 * (1 - ring)),
          );
        }
      } else {
        canvas.drawCircle(
          centers[i],
          5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = pendingColor,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_StageBarPainter old) =>
      old.completed != completed ||
      old.ringT != ringT ||
      old.successColor != successColor ||
      old.accentColor != accentColor ||
      old.pendingColor != pendingColor ||
      old.onDotColor != onDotColor;
}
