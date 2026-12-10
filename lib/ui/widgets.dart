import 'package:flutter/material.dart';

import 'app_theme.dart';

/// 语义色：标签、圆点按它取色。
enum Tone { neutral, good, warn, bad, accent }

Color toneColor(Tone tone, AppPalette palette) => switch (tone) {
  Tone.neutral => palette.muted,
  Tone.good => palette.good,
  Tone.warn => palette.warn,
  Tone.bad => palette.bad,
  Tone.accent => palette.accent,
};

/// 表单里两个字段之间的距离。
///
/// 比常规的 12 大：字段下面挂着说明文字，下一个字段的浮动标签又顶在自己的上沿，
/// 靠得太近的话，标签读起来像上一段的第二行。
const double fieldGap = 22;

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
    final palette = theme.appPalette;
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
                    color: palette.muted,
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
    final color = toneColor(tone, context.palette);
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
          // 状态词是要读的，不靠小：用字阶上的 labelLarge（14），不另起字号。
          // 放不下时折行（大字号下「连不上家里服务器」在窄屏上比一行还长）
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(color: color, height: 1.2),
            ),
          ),
        ],
      ),
    );
  }
}

/// 表单里一小组字段的标题（「Emby」「LunaTV」）。比卡片标题低一级，只做分组。
///
/// 上面留白大、下面留白小：离上一组远一点，带着下面的字段成一组。
/// 卡片里的第一组传 [first]，不再多留。
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.first = false});

  final String text;
  final bool first;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: first ? 0 : fieldGap, bottom: 8),
      child: Text(
        text,
        // 用主文字色而不是次要色：下面的字段标签才是次要的，两者要分得开
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: context.palette.ink,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

/// 单选行（几个选项里挑一个）：图标 + 标题 + 说明 + 单选指示。
///
/// 整行可点；选中与否靠右侧的环和加粗的标题，不只靠颜色（读屏器听成
/// 「已选中」）。
class ChoiceTile extends StatelessWidget {
  const ChoiceTile({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData? icon;
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = context.palette;
    final subtitle = this.subtitle;
    // 读屏器听成一个整体：标题、说明、选中状态和点击都在同一节点上
    return Semantics(
      checked: selected,
      inMutuallyExclusiveGroup: true,
      button: true,
      child: MergeSemantics(
        child: InkWell(
          onTap: onTap,
          // 至少 48 高，够手指点
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              child: Row(
                children: [
                  if (icon case final IconData icon) ...[
                    Icon(
                      icon,
                      size: 22,
                      color: selected ? palette.accent : palette.muted,
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: palette.muted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  // 单选指示：选中=主色环 + 底色内点（与主题 radioTheme 同形）
                  AnimatedContainer(
                    duration: AppMotion.of(context, AppMotion.tap),
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? palette.accent : palette.fieldLine,
                        width: 1.8,
                      ),
                    ),
                    child: selected
                        ? Center(
                            child: Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: palette.accent,
                              ),
                            ),
                          )
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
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
    final palette = context.palette;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 24,
        vertical: compact ? 16 : 48,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.cloud_off, size: compact ? 28 : 40, color: palette.muted),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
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
              style: TextStyle(color: context.palette.muted),
            ),
            TextSpan(text: value),
          ],
        ),
        style: theme.textTheme.bodySmall,
      ),
    );
  }
}
