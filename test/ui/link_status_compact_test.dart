import 'dart:async';

import 'package:embyplayer/providers.dart';
import 'package:embyplayer/ui/connection/connection_page.dart';
import 'package:embyplayer/ui/connection/link_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/home_harness.dart';

/// 已完成配置、没配 OpenP2P（只在家里局域网用）：没有重连弹窗盖着。
const _lanOnly = <String, Object>{'setup.done': true};

/// 紧凑状态条里带底色的那一块（卡片）。
///
/// 按钮自己里面也有 Material（胶囊形），这里只认圆角矩形那块。
Finder get _statusCard => find.descendant(
  of: find.byType(LinkStatusCard),
  matching: find.byWidgetPredicate(
    (widget) => widget is Material && widget.shape is RoundedRectangleBorder,
  ),
);

void main() {
  testWidgets('紧凑状态条：就绪只是一行；连不上才套卡片，原因另起一行、不写服务器名', (tester) {
    return withHarness(
      tester,
      const LinkStatusCard(compact: true),
      prefs: _lanOnly,
      body: (h) async {
        // 连接中：徽标 + 卡片。徽标已经写了「正在连接」，不再重复一行
        h.probe.gate = Completer<void>();
        h.container.read(homeLinkProvider.notifier).start();
        await settle(tester);
        expect(find.text('正在连接'), findsOneWidget);
        expect(find.textContaining('正在连接家里服务器'), findsNothing);
        expect(_statusCard, findsOneWidget);

        // 连不上：徽标在上、原因在下
        h.probe.gate!.complete();
        await settle(tester);
        expect(find.text('连不上家里服务器'), findsOneWidget);
        expect(_statusCard, findsOneWidget);
        final badge = tester.getRect(find.text('连不上家里服务器'));
        final reason = tester.getRect(find.textContaining('没有配置 OpenP2P'));
        expect(reason.top, greaterThanOrEqualTo(badge.bottom));
        // 连不上时不认识服务器是哪台，就不写名字
        expect(find.text('Emby'), findsNothing);

        // 就绪：一行带过，不套卡片——一切正常时它不该比入口更抢眼
        h.probe.info = homeServer;
        h.container.read(homeLinkProvider.notifier).refresh(eager: true);
        await settle(tester);
        expect(find.text('局域网'), findsOneWidget);
        expect(find.text('Mac-mini'), findsOneWidget);
        expect(_statusCard, findsNothing);
      },
    );
  });

  testWidgets('连接页：连不上时只留一个重试入口（卡片下的按钮），连接中是状态条里的图标', (tester) {
    return withHarness(
      tester,
      const ConnectionPage(),
      prefs: _lanOnly,
      body: (h) async {
        h.probe.gate = Completer<void>();
        h.container.read(homeLinkProvider.notifier).start();
        await settle(tester);
        expect(find.byTooltip('重试'), findsOneWidget);
        expect(find.text('重试'), findsNothing);

        h.probe.gate!.complete();
        await settle(tester);
        expect(find.text('重试'), findsOneWidget);
        expect(find.byTooltip('重试'), findsNothing);
      },
    );
  });
}
