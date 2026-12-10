import 'package:embyplayer/ui/shell/app_shell.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/home_harness.dart';

void main() {
  testWidgets('三个 Tab 都能显示；在线时首页是局域网，媒体库还是占位', (tester) {
    return withHarness(
      tester,
      const AppShell(),
      prefs: signedInPrefs,
      probeInfo: homeServer,
      // 服务器上没有电影库，也没有条目
      onRequest: (_) => {'Items': <Object>[], 'TotalRecordCount': 0},
      body: (h) async {
        await h.startLink(tester);

        // 首页
        expect(find.text('EmbyPlayer'), findsOneWidget);
        expect(find.text('局域网'), findsOneWidget);
        expect(find.text('服务器上没有找到电影'), findsOneWidget);
        // 片单是向服务器要的（先取媒体库列表再取条目），走的都是局域网地址、带着令牌
        expect(h.adapter.requests.map((r) => r.uri.path), [
          '/Users/user-1/Views',
          '/Items',
        ]);
        for (final request in h.adapter.requests) {
          expect(request.uri.host, '192.168.2.29');
          expect(request.headers['X-Emby-Token'], 'access-token');
        }

        // 媒体库（M2 才做）
        await tap(tester, find.text('媒体库'));
        expect(find.textContaining('媒体库还在做'), findsOneWidget);

        // 设置
        await tap(tester, find.text('设置'));
        expect(find.text('家里网络'), findsOneWidget);
        // 登录都在 Emby 网页端里做，设置页不再有账号区
        expect(find.text('账号'), findsNothing);
        // 调试构建里没带 token，不显示技术验证入口
        expect(find.text('技术验证'), findsNothing);

        // 切回首页：状态还留着
        await tap(tester, find.text('首页'));
        expect(find.text('局域网'), findsOneWidget);
      },
    );
  });
}
