import 'package:embyplayer/ui/settings/settings_page.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/home_harness.dart';

void main() {
  testWidgets('关于：版本号显示系统登记的那个，不是代码里写死的', (tester) async {
    await withHarness(
      tester,
      const SettingsPage(),
      body: (h) async {
        await reveal(tester, find.text('版本'));

        expect(find.text('$testVersionName · 观看模式'), findsOneWidget);
      },
    );
  });
}
