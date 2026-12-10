/// 全局主题：深浅两套，同一血统的暖色（和云序一致）。
///
/// 颜色一律走语义色 [AppPalette]，不在界面里写死：同一个「次要文字」在深浅两套里
/// 各有取值，由主题决定用哪一套。
library;

import 'package:flutter/material.dart';

/// 界面里的语义色：深浅各一套，用 `Theme.of(context).appPalette` 取当前主题的那套。
///
/// 每个颜色在两套里都守着对比度：正文、次要文字在自己的底色上不低于 4.5:1，
/// 要靠它认出控件的（输入框描边、单选环）不低于 3:1。
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.bg,
    required this.surface,
    required this.raised,
    required this.line,
    required this.fieldLine,
    required this.fieldFill,
    required this.ink,
    required this.muted,
    required this.accent,
    required this.onAccent,
    required this.good,
    required this.warn,
    required this.bad,
    required this.scrim,
  });

  /// 页面背景
  final Color bg;

  /// 卡片、弹层的底色
  final Color surface;

  /// 比卡片再高一层（深色下更亮、浅色下更深）：选中行、chip、序号角标
  final Color raised;

  /// 分隔线、卡片描边。装饰用，不承担「认出控件」
  final Color line;

  /// 输入框描边、单选环、未到达的步骤圈：要靠它认出控件，和底色不低于 3:1
  final Color fieldLine;

  /// 输入框的底色
  final Color fieldFill;

  /// 主文字
  final Color ink;

  /// 次要文字、次级图标
  final Color muted;

  /// 主色（陶土橙）。浅色下压深一档，当文字用时才够对比度
  final Color accent;

  /// 主色底上的文字
  final Color onAccent;

  /// 一切正常（局域网、直连）
  final Color good;

  /// 能用但不理想（中转、重试中）
  final Color warn;

  /// 出错（连不上）
  final Color bad;

  /// 模态遮罩。深到不透出下层的状态：重连时下层写着「连不上」，不该和弹窗同屏
  final Color scrim;

  /// 深色那套：多半是在暗处看片。
  static const dark = AppPalette(
    bg: Color(0xFF171411),
    surface: Color(0xFF221E1A),
    raised: Color(0xFF2E2823),
    line: Color(0xFF423A33),
    fieldLine: Color(0xFF7A7067),
    fieldFill: Color(0xFF171411),
    ink: Color(0xFFF3EEE7),
    muted: Color(0xFFA39A8E),
    accent: Color(0xFFD97752),
    onAccent: Color(0xFF1C120C),
    good: Color(0xFF7FAE8C),
    warn: Color(0xFFD9A94E),
    bad: Color(0xFFE5836A),
    scrim: Color(0xF7171411),
  );

  /// 浅色那套：同一族暖色换成纸白底。
  static const light = AppPalette(
    bg: Color(0xFFF5F1EB),
    surface: Color(0xFFFDFBF8),
    raised: Color(0xFFEAE4DC),
    line: Color(0xFFD8CEC3),
    fieldLine: Color(0xFF857A6F),
    fieldFill: Color(0xFFF2ECE5),
    ink: Color(0xFF221C17),
    muted: Color(0xFF665C52),
    accent: Color(0xFFA84A24),
    onAccent: Color(0xFFFFFFFF),
    good: Color(0xFF2F6B47),
    warn: Color(0xFF7A5310),
    bad: Color(0xFFA63A20),
    scrim: Color(0xF2221C17),
  );

  /// 主色的淡底：图标底板、选中行。
  Color get accentSoft => accent.withValues(alpha: 0.12);

  @override
  AppPalette copyWith({
    Color? bg,
    Color? surface,
    Color? raised,
    Color? line,
    Color? fieldLine,
    Color? fieldFill,
    Color? ink,
    Color? muted,
    Color? accent,
    Color? onAccent,
    Color? good,
    Color? warn,
    Color? bad,
    Color? scrim,
  }) => AppPalette(
    bg: bg ?? this.bg,
    surface: surface ?? this.surface,
    raised: raised ?? this.raised,
    line: line ?? this.line,
    fieldLine: fieldLine ?? this.fieldLine,
    fieldFill: fieldFill ?? this.fieldFill,
    ink: ink ?? this.ink,
    muted: muted ?? this.muted,
    accent: accent ?? this.accent,
    onAccent: onAccent ?? this.onAccent,
    good: good ?? this.good,
    warn: warn ?? this.warn,
    bad: bad ?? this.bad,
    scrim: scrim ?? this.scrim,
  );

  /// 主题切换动画时在两套之间过渡。
  @override
  AppPalette lerp(AppPalette? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      bg: Color.lerp(bg, other.bg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      raised: Color.lerp(raised, other.raised, t)!,
      line: Color.lerp(line, other.line, t)!,
      fieldLine: Color.lerp(fieldLine, other.fieldLine, t)!,
      fieldFill: Color.lerp(fieldFill, other.fieldFill, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      good: Color.lerp(good, other.good, t)!,
      warn: Color.lerp(warn, other.warn, t)!,
      bad: Color.lerp(bad, other.bad, t)!,
      scrim: Color.lerp(scrim, other.scrim, t)!,
    );
  }
}

/// 卡片的轮廓：[AppRadius.card] 圆角加一圈细描边。
///
/// 卡片的底色只比页面深 / 浅一点，浅色下几乎分不出来，描边负责把边交代清楚。
/// 弹层、入口卡片这些不走 Card 组件的也用它，轮廓才是同一套。
ShapeBorder cardShape(AppPalette palette) => RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(AppRadius.card),
  side: BorderSide(color: palette.line),
);

extension AppPaletteThemeX on ThemeData {
  /// 这套主题的语义色。主题里没带的话按明暗取对应的那套。
  AppPalette get appPalette =>
      extension<AppPalette>() ??
      (brightness == Brightness.dark ? AppPalette.dark : AppPalette.light);
}

extension AppPaletteContextX on BuildContext {
  /// 当前主题的语义色。
  AppPalette get palette => Theme.of(this).appPalette;
}

/// 圆角刻度：全 App 只用这四档，外加胶囊。
class AppRadius {
  const AppRadius._();

  /// 小块：序号角标。
  static const double small = 8;

  /// 控件：输入框、图标底板、轻提示。
  static const double control = 12;

  /// 容器：卡片、入口卡片、菜单。
  static const double card = 16;

  /// 大面：对话框、品牌图标底板。
  static const double sheet = 24;

  /// 胶囊、圆点。
  static const double full = 999;
}

/// 动效时长：按「动了多少」分三档。时长是意图，不是随手写的数字。
class AppMotion {
  const AppMotion._();

  /// 按压反馈、单选切换：手指一松就到位。
  static const Duration tap = Duration(milliseconds: 120);

  /// 同一处内容的切换：展开收起、步骤换页、状态更替。
  static const Duration swap = Duration(milliseconds: 200);

  /// 覆盖层进出：加载遮罩淡出、弹窗。
  static const Duration overlay = Duration(milliseconds: 300);

  /// 系统开了「减少动态效果」就把动效关掉，否则用 [duration]。
  static Duration of(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
}

class AppTheme {
  const AppTheme._();

  static final ThemeData dark = _build(Brightness.dark, AppPalette.dark);
  static final ThemeData light = _build(Brightness.light, AppPalette.light);

  static ThemeData _build(Brightness brightness, AppPalette palette) {
    final dark = brightness == Brightness.dark;
    // 从主色派生一整套 Material 色阶，再把看得见的几处换成语义色
    final scheme =
        ColorScheme.fromSeed(
          seedColor: palette.accent,
          brightness: brightness,
        ).copyWith(
          primary: palette.accent,
          onPrimary: palette.onAccent,
          primaryContainer: dark
              ? const Color(0xFF5A2E1C)
              : const Color(0xFFFFDBCC),
          onPrimaryContainer: dark
              ? const Color(0xFFFFDBCC)
              : const Color(0xFF3A1505),
          surface: palette.surface,
          onSurface: palette.ink,
          onSurfaceVariant: palette.muted,
          surfaceContainerLowest: palette.bg,
          surfaceContainerLow: palette.bg,
          surfaceContainer: palette.surface,
          surfaceContainerHigh: palette.raised,
          surfaceContainerHighest: palette.raised,
          outline: palette.fieldLine,
          outlineVariant: palette.line,
          error: palette.bad,
          surfaceTint: Colors.transparent,
        );
    final base = ThemeData(
      colorScheme: scheme,
      brightness: brightness,
      useMaterial3: true,
      extensions: [palette],
    );
    final textTheme = base.textTheme.apply(
      bodyColor: palette.ink,
      displayColor: palette.ink,
    );

    OutlineInputBorder inputBorder(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          borderSide: BorderSide(color: color, width: width),
        );

    return base.copyWith(
      scaffoldBackgroundColor: palette.bg,
      canvasColor: palette.bg,
      dividerColor: palette.line,
      hintColor: palette.muted,
      textTheme: textTheme,
      iconTheme: IconThemeData(color: palette.muted, size: 24),
      appBarTheme: AppBarTheme(
        backgroundColor: palette.bg,
        foregroundColor: palette.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      cardTheme: CardThemeData(
        color: palette.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: cardShape(palette),
      ),
      dividerTheme: DividerThemeData(color: palette.line, thickness: 1),
      listTileTheme: ListTileThemeData(
        iconColor: palette.muted,
        titleTextStyle: textTheme.bodyLarge,
        subtitleTextStyle: textTheme.bodyMedium?.copyWith(color: palette.muted),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: palette.accent,
          foregroundColor: palette.onAccent,
          disabledBackgroundColor: palette.raised,
          disabledForegroundColor: palette.muted,
          surfaceTintColor: Colors.transparent,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.accent,
          side: BorderSide(color: palette.fieldLine),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: palette.accent),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: palette.raised,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? palette.accent
                : palette.muted,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 12,
            color: states.contains(WidgetState.selected)
                ? palette.accent
                : palette.muted,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w400,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        fillColor: palette.fieldFill,
        filled: true,
        labelStyle: TextStyle(color: palette.muted),
        hintStyle: TextStyle(color: palette.muted),
        // 浮动标签平时是次要文字色，聚焦才用主色：一屏字段里一眼看得出焦点在哪；
        // 出错时跟着错。写死成主色的话，满屏标签都在喊
        floatingLabelStyle: WidgetStateTextStyle.resolveWith((states) {
          if (states.contains(WidgetState.error)) {
            return TextStyle(color: palette.bad);
          }
          if (states.contains(WidgetState.focused)) {
            return TextStyle(color: palette.accent);
          }
          return TextStyle(color: palette.muted);
        }),
        helperStyle: TextStyle(color: palette.muted),
        prefixIconColor: palette.muted,
        suffixIconColor: palette.muted,
        border: inputBorder(palette.fieldLine),
        enabledBorder: inputBorder(palette.fieldLine),
        focusedBorder: inputBorder(palette.accent, 1.6),
        errorBorder: inputBorder(palette.bad),
        focusedErrorBorder: inputBorder(palette.bad, 1.6),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: palette.muted),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.sheet),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        // 浅色下提示条用反色（深底浅字），不然和页面一样浅、淹在里面
        backgroundColor: dark ? palette.raised : palette.ink,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: dark ? palette.ink : palette.bg,
        ),
        actionTextColor: dark ? palette.accent : AppPalette.dark.accent,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: palette.accent,
        linearTrackColor: palette.line,
        circularTrackColor: palette.line,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: palette.raised,
        selectedColor: palette.accent,
        labelStyle: TextStyle(color: palette.ink, fontSize: 13),
        secondaryLabelStyle: TextStyle(color: palette.onAccent, fontSize: 13),
        side: BorderSide(color: palette.line),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? palette.onAccent
              : palette.muted,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? palette.accent
              : palette.fieldLine,
        ),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? palette.accent
              : palette.muted,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: palette.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
      ),
      // 光标、选区跟着主色：系统默认的那套蓝不属于这里
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: palette.accent,
        selectionColor: palette.accent.withValues(alpha: 0.28),
        selectionHandleColor: palette.accent,
      ),
    );
  }
}
