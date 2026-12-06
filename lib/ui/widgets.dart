import 'package:flutter/material.dart';

import 'app_theme.dart';

/// 语义色：标签、圆点按它取色。
enum Tone { neutral, good, warn, bad, accent }

Color toneColor(Tone tone) => switch (tone) {
  Tone.neutral => AppPalette.muted,
  Tone.good => AppPalette.good,
  Tone.warn => AppPalette.warn,
  Tone.bad => AppPalette.bad,
  Tone.accent => AppPalette.accent,
};

/// 带标题的卡片。设置页的每一节、状态卡都是它。
class InsetSectionCard extends StatelessWidget {
  const InsetSectionCard({
    super.key,
    this.title,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 16),
    required this.child,
  });

  final String? title;

  /// 标题下面的一句说明。
  final String? subtitle;

  /// 标题行右边的按钮（比如刷新）。
  final Widget? trailing;

  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = this.title;
    return Card(
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  ?trailing,
                ],
              ),
              if (subtitle case final String subtitle?) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppPalette.muted,
                  ),
                ),
              ],
              const SizedBox(height: 12),
            ],
            child,
          ],
        ),
      ),
    );
  }
}

/// 一个小圆点加一句短话的标签：在线、中转、断开。
class ToneBadge extends StatelessWidget {
  const ToneBadge({
    super.key,
    required this.label,
    this.tone = Tone.neutral,
    this.icon,
  });

  final String label;
  final Tone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final color = toneColor(tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: ShapeDecoration(
        color: color.withValues(alpha: 0.14),
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon ?? Icons.circle, size: icon == null ? 8 : 15, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(color: color, fontSize: 13, height: 1.2),
          ),
        ],
      ),
    );
  }
}

/// 一行「说明 + 重试」的占位，用在请求失败的地方。
class ErrorRetryView extends StatelessWidget {
  const ErrorRetryView({
    super.key,
    required this.message,
    this.onRetry,
    this.compact = false,
  });

  final String message;

  /// 为 null 时不显示重试按钮。
  final VoidCallback? onRetry;

  /// 列表里嵌着用的时候少占些高度。
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 24,
        vertical: compact ? 16 : 48,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.cloud_off,
            size: compact ? 28 : 40,
            color: AppPalette.muted,
          ),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppPalette.muted,
            ),
          ),
          if (onRetry case final VoidCallback onRetry?) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('重试'),
            ),
          ],
        ],
      ),
    );
  }
}

/// 一行「标签：值」，值太长时换行。
class LabeledValue extends StatelessWidget {
  const LabeledValue({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label：',
              style: TextStyle(color: AppPalette.muted),
            ),
            TextSpan(text: value),
          ],
        ),
        style: theme.textTheme.bodySmall,
      ),
    );
  }
}
