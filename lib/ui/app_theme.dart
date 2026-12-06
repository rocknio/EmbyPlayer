/// 全局主题。只做暗色：这个 App 多半是在暗处看片，浅色先不做。
library;

import 'package:flutter/material.dart';

/// 界面里的几种固定颜色（暖色系，和云序一致）。
class AppPalette {
  const AppPalette._();

  /// 页面背景
  static const bg = Color(0xFF171411);

  /// 卡片、输入框、弹层的底色
  static const surface = Color(0xFF221E1A);

  /// 比卡片再亮一层：选中行、chip、导航栏的指示器
  static const raised = Color(0xFF2E2823);

  /// 分隔线、输入框描边
  static const line = Color(0xFF423A33);

  /// 主文字
  static const ink = Color(0xFFF3EEE7);

  /// 次要文字、次级图标
  static const muted = Color(0xFFA39A8E);

  /// 主色（陶土橙）
  static const accent = Color(0xFFD97752);

  /// 一切正常（局域网、直连）
  static const good = Color(0xFF7FAE8C);

  /// 能用但不理想（中转、重试中）
  static const warn = Color(0xFFD9A94E);

  /// 出错（连不上）
  static const bad = Color(0xFFE0775C);
}

class AppTheme {
  const AppTheme._();

  static final ThemeData dark = _build();

  static ThemeData _build() {
    // 从主色派生一整套 Material 色阶，再把看得见的几处换成固定色
    final scheme =
        ColorScheme.fromSeed(
          seedColor: AppPalette.accent,
          brightness: Brightness.dark,
        ).copyWith(
          primary: AppPalette.accent,
          onPrimary: const Color(0xFF1C120C),
          primaryContainer: const Color(0xFF5A2E1C),
          onPrimaryContainer: const Color(0xFFFFDBCC),
          surface: AppPalette.surface,
          onSurface: AppPalette.ink,
          onSurfaceVariant: AppPalette.muted,
          surfaceContainerLowest: AppPalette.bg,
          surfaceContainerLow: AppPalette.bg,
          surfaceContainer: AppPalette.surface,
          surfaceContainerHigh: AppPalette.raised,
          surfaceContainerHighest: AppPalette.raised,
          outline: AppPalette.line,
          outlineVariant: AppPalette.line,
          error: AppPalette.bad,
          surfaceTint: Colors.transparent,
        );
    final base = ThemeData(
      colorScheme: scheme,
      brightness: Brightness.dark,
      useMaterial3: true,
    );
    final textTheme = base.textTheme.apply(
      bodyColor: AppPalette.ink,
      displayColor: AppPalette.ink,
    );

    OutlineInputBorder inputBorder(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: color, width: width),
        );

    return base.copyWith(
      scaffoldBackgroundColor: AppPalette.bg,
      canvasColor: AppPalette.bg,
      dividerColor: AppPalette.line,
      hintColor: AppPalette.muted,
      textTheme: textTheme,
      iconTheme: const IconThemeData(color: AppPalette.muted, size: 24),
      appBarTheme: AppBarTheme(
        backgroundColor: AppPalette.bg,
        foregroundColor: AppPalette.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      cardTheme: CardThemeData(
        color: AppPalette.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      dividerTheme: const DividerThemeData(
        color: AppPalette.line,
        thickness: 1,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: AppPalette.muted,
        titleTextStyle: textTheme.bodyLarge,
        subtitleTextStyle: textTheme.bodyMedium?.copyWith(
          color: AppPalette.muted,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppPalette.accent,
          foregroundColor: scheme.onPrimary,
          disabledBackgroundColor: AppPalette.raised,
          disabledForegroundColor: AppPalette.muted,
          surfaceTintColor: Colors.transparent,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppPalette.accent,
          side: const BorderSide(color: AppPalette.line),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: AppPalette.accent),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppPalette.bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: AppPalette.raised,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? AppPalette.accent
                : AppPalette.muted,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 12,
            color: states.contains(WidgetState.selected)
                ? AppPalette.accent
                : AppPalette.muted,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w400,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        fillColor: AppPalette.bg,
        filled: true,
        labelStyle: const TextStyle(color: AppPalette.muted),
        hintStyle: const TextStyle(color: AppPalette.muted),
        floatingLabelStyle: const TextStyle(color: AppPalette.accent),
        helperStyle: const TextStyle(color: AppPalette.muted),
        prefixIconColor: AppPalette.muted,
        suffixIconColor: AppPalette.muted,
        border: inputBorder(AppPalette.line),
        enabledBorder: inputBorder(AppPalette.line),
        focusedBorder: inputBorder(AppPalette.accent, 1.6),
        errorBorder: inputBorder(AppPalette.bad),
        focusedErrorBorder: inputBorder(AppPalette.bad, 1.6),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppPalette.surface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: AppPalette.muted,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppPalette.raised,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: AppPalette.ink),
        actionTextColor: AppPalette.accent,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppPalette.accent,
        linearTrackColor: AppPalette.line,
        circularTrackColor: AppPalette.line,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppPalette.raised,
        selectedColor: AppPalette.accent,
        labelStyle: const TextStyle(color: AppPalette.ink, fontSize: 13),
        secondaryLabelStyle: TextStyle(color: scheme.onPrimary, fontSize: 13),
        side: const BorderSide(color: AppPalette.line),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? scheme.onPrimary
              : AppPalette.muted,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppPalette.accent
              : AppPalette.line,
        ),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppPalette.accent
              : AppPalette.muted,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: AppPalette.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
