import 'dart:math' as math;

import 'package:embyplayer/app.dart';
import 'package:embyplayer/core/emby/transcode_guard.dart';
import 'package:embyplayer/core/settings/app_settings.dart';
import 'package:embyplayer/providers.dart';
import 'package:embyplayer/ui/app_theme.dart';
import 'package:embyplayer/ui/connection/connection_page.dart';
import 'package:embyplayer/ui/setup/setup_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../support/home_harness.dart';

/// WCAG 的相对亮度。
double _luminance(Color c) {
  double channel(double v) =>
      v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

double _contrast(Color a, Color b) {
  final la = _luminance(a), lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// [fg] 以 [alpha] 盖在 [bg] 上之后的颜色（和界面合成的方式一致）。
Color _over(Color fg, double alpha, Color bg) {
  int mix(double front, double back) =>
      ((front * alpha + back * (1 - alpha)) * 255).round();
  return Color.fromRGBO(mix(fg.r, bg.r), mix(fg.g, bg.g), mix(fg.b, bg.b), 1);
}

/// 已完成配置、没配 OpenP2P（只在家里局域网用）：连接页不被重连弹窗盖着。
const _lanOnly = <String, Object>{'setup.done': true};

/// 启动时「补发停止转码」要等链路在线。测试里链路一直不在线，等不到，
/// 收尾时反而抛错，所以换成什么都不做的。
class _NoReconcileGuard extends TranscodeGuard {
  _NoReconcileGuard({required super.store, required super.api});

  @override
  Future<bool> reconcileWhenOnline({
    Duration timeout = const Duration(seconds: 90),
  }) async => false;
}

final _noReconcile = <Override>[
  transcodeGuardProvider.overrideWith(
    (ref) => _NoReconcileGuard(
      store: ref.watch(settingsServiceProvider),
      api: ref.watch(embyApiProvider),
    ),
  ),
];

SystemUiOverlayStyle _overlayStyle(WidgetTester tester) => tester
    .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
    )
    .value;

Brightness _brightnessOf(WidgetTester tester, Finder page) =>
    Theme.of(tester.element(page)).brightness;

void main() {
  final palettes = {'深色': AppPalette.dark, '浅色': AppPalette.light};

  for (final entry in palettes.entries) {
    final p = entry.value;
    final name = entry.key;

    test('$name：正文、次要文字、主色、状态色在自己的底色上都不低于 4.5:1', () {
      for (final base in [p.bg, p.surface, p.raised]) {
        expect(_contrast(p.ink, base), greaterThanOrEqualTo(4.5));
        expect(_contrast(p.muted, base), greaterThanOrEqualTo(4.5));
        expect(_contrast(p.accent, base), greaterThanOrEqualTo(4.5));
      }
      expect(_contrast(p.muted, p.fieldFill), greaterThanOrEqualTo(4.5));
      // 主色底上的按钮文字
      expect(_contrast(p.onAccent, p.accent), greaterThanOrEqualTo(4.5));
      // 状态徽标：状态色的字，落在它自己 14% 的淡底上
      for (final tone in [p.good, p.warn, p.bad]) {
        final chip = _over(tone, 0.14, p.surface);
        expect(_contrast(tone, chip), greaterThanOrEqualTo(4.5));
      }
    });

    test('$name：要靠它认出控件的描边不低于 3:1', () {
      for (final base in [p.fieldFill, p.surface, p.bg]) {
        expect(_contrast(p.fieldLine, base), greaterThanOrEqualTo(3));
      }
    });

    test('$name：浮动标签平时是次要色，聚焦才用主色，出错跟错', () {
      final theme = p == AppPalette.dark ? AppTheme.dark : AppTheme.light;
      final style = theme.inputDecorationTheme.floatingLabelStyle;
      expect(style, isA<WidgetStateTextStyle>());
      final stateful = style! as WidgetStateTextStyle;
      expect(stateful.resolve({}).color, p.muted);
      expect(stateful.resolve({WidgetState.focused}).color, p.accent);
      expect(stateful.resolve({WidgetState.error}).color, p.bad);
    });
  }

  testWidgets('深浅色设置：选了立刻换、落盘；冷启动按存的来', (tester) {
    return withHarness(
      tester,
      const EmbyPlayerApp(),
      prefs: _lanOnly,
      app: (home) => home,
      overrides: _noReconcile,
      body: (h) async {
        // 没选过：跟着系统（测试环境是浅色）
        final page = find.byType(ConnectionPage);
        expect(_brightnessOf(tester, page), Brightness.light);

        // 进设置选深色
        await tester.tap(find.byTooltip('设置'));
        await settle(tester);
        await tap(tester, find.text('深色'));
        expect(h.preferences.getString('appearance.theme'), 'dark');
        expect(
          _brightnessOf(tester, find.byType(Scaffold).first),
          Brightness.dark,
        );

        // 连接页也换了
        await tester.binding.handlePopRoute();
        await settle(tester);
        expect(_brightnessOf(tester, page), Brightness.dark);

        // 设置里存的就是深色
        expect(
          h.container.read(appSettingsProvider).themeMode,
          AppThemeMode.dark,
        );
      },
    );
  });

  testWidgets('冷启动：存了浅色就用浅色，不看系统', (tester) {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    return withHarness(
      tester,
      const EmbyPlayerApp(),
      prefs: {'setup.done': true, 'appearance.theme': 'light'},
      app: (home) => home,
      overrides: _noReconcile,
      body: (h) async {
        expect(
          _brightnessOf(tester, find.byType(ConnectionPage)),
          Brightness.light,
        );
      },
    );
  });

  testWidgets('状态栏图标跟着主题明暗：没有顶栏的配置向导也对得上', (tester) {
    // 系统是深色、App 跟随系统：界面深色，状态栏图标该是浅的
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    return withHarness(
      tester,
      const EmbyPlayerApp(),
      // 没配置过：首页是配置向导
      app: (home) => home,
      overrides: _noReconcile,
      body: (h) async {
        expect(find.byType(SetupPage), findsOneWidget);
        expect(_overlayStyle(tester).statusBarIconBrightness, Brightness.light);
        expect(
          _overlayStyle(tester).systemNavigationBarIconBrightness,
          Brightness.light,
        );
      },
    );
  });

  testWidgets('状态栏图标：App 里选了浅色就用深色图标，哪怕系统是深色', (tester) {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    return withHarness(
      tester,
      const EmbyPlayerApp(),
      prefs: {'appearance.theme': 'light'},
      app: (home) => home,
      overrides: _noReconcile,
      body: (h) async {
        expect(_overlayStyle(tester).statusBarIconBrightness, Brightness.dark);
      },
    );
  });
}
