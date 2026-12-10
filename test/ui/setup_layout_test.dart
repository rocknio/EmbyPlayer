import 'package:embyplayer/ui/setup/setup_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/home_harness.dart';

void main() {
  testWidgets('填写页顶对齐：内容不满一屏也不浮到中间；欢迎页是有意居中的', (tester) {
    // 常见的手机尺寸：内容不满一屏
    tester.view.physicalSize = const Size(393, 873);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return withHarness(
      tester,
      const SetupPage(),
      body: (h) async {
        // 欢迎页：品牌块在版面中间偏上
        final brand = tester.getCenter(find.text('EmbyPlayer')).dy;
        expect(brand, greaterThan(873 * 0.3));
        expect(brand, lessThan(873 * 0.6));

        await tester.tap(find.text('开始配置'));
        await settle(tester);

        // 填写页顶对齐：标题紧跟页面顶部，不浮到中间
        final heading = tester.getTopLeft(find.text('连接家里服务器')).dy;
        expect(heading, lessThan(873 * 0.15));
      },
    );
  });
}
