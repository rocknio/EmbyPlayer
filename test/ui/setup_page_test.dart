import 'package:embyplayer/ui/setup/emby_login_form.dart';
import 'package:embyplayer/ui/setup/setup_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/home_harness.dart';

/// 按标签文字找向导里的输入框。
Finder _field(String label) => find.widgetWithText(TextFormField, label);

Finder get _save => find.text('保存并连接');
Finder get _step2 => find.text('2. 登录 Emby');
Finder get _login => find.text('登录');

/// 登录表单里的用户名、密码框。页面前面还有网络设置表单的输入框，不能直接用 first / last。
Finder _loginField(int index) => find
    .descendant(
      of: find.byType(EmbyLoginForm),
      matching: find.byType(TextField),
    )
    .at(index);

void main() {
  testWidgets('填好 OpenP2P 信息保存：设置落盘，节点按这些设置启动', (tester) {
    return withHarness(
      tester,
      const SetupPage(),
      body: (h) async {
        expect(h.node.starts, 0);
        expect(find.text('首次配置'), findsOneWidget);
        await reveal(tester, _step2);
        expect(find.textContaining('连上家里服务器之后才能登录'), findsOneWidget);

        await type(tester, _field('OpenP2P token'), ' 1234567890123456789 ');
        await tap(tester, _save);

        final network = h.store.load().network;
        // 复制来的 token 带着空白，存下来时去掉了
        expect(network.openP2pToken, '1234567890123456789');
        // 本机节点名按设备型号自动生成
        expect(network.nodeName, 'Model-ABCD');
        expect(network.homeNode, 'NeoSong.Mini');
        expect(h.node.starts, 1);
        expect(h.node.lastConfig?.token, '1234567890123456789');
        expect(h.node.lastConfig?.forward.srcPort, 18096);
        expect(h.node.lastConfig?.forward.dstPort, 8096);
        expect(h.node.lastConfig?.forward.peerNode, 'NeoSong.Mini');
        expect(find.textContaining('已保存'), findsOneWidget);
      },
    );
  });

  testWidgets('token 不合法就拦下来，不保存也不启动', (tester) {
    return withHarness(
      tester,
      const SetupPage(),
      body: (h) async {
        await type(tester, _field('OpenP2P token'), '123456789012345678901234');
        await tap(tester, _save);

        expect(
          find.text('OpenP2P token 是一串数字，在 openp2p.cn 的节点页复制'),
          findsOneWidget,
        );
        expect(h.store.load().network.openP2pToken, '');
        expect(h.node.starts, 0);
      },
    );
  });

  testWidgets('只在家里局域网用：token 留空也能保存，节点不启动', (tester) {
    return withHarness(
      tester,
      const SetupPage(),
      body: (h) async {
        await type(tester, _field('家里服务器的节点名'), 'Home.Mini');
        await tap(tester, _save);

        expect(h.store.load().network.homeNode, 'Home.Mini');
        expect(h.node.starts, 0);
      },
    );
  });

  testWidgets('连不上家里服务器：说明原因，不出登录表单', (tester) {
    return withHarness(
      tester,
      const SetupPage(),
      body: (h) async {
        await h.startLink(tester);
        await reveal(tester, _step2);

        expect(find.byType(EmbyLoginForm), findsNothing);
        expect(find.textContaining('没有配置 OpenP2P'), findsWidgets);
      },
    );
  });

  testWidgets('连上之后登录：登录态落盘', (tester) {
    return withHarness(
      tester,
      const SetupPage(),
      probeInfo: homeServer,
      onRequest: (_) => authResponse,
      body: (h) async {
        await h.startLink(tester);
        await reveal(tester, _step2);

        expect(find.byType(EmbyLoginForm), findsOneWidget);
        expect(find.textContaining('已连上「Mac-mini」'), findsOneWidget);
        expect(h.link.base, lanBase);

        await type(tester, _loginField(0), 'alice');
        await type(tester, _loginField(1), 'pw');
        await tap(tester, _login);

        final account = h.store.load().account;
        expect(account?.userName, 'alice');
        expect(account?.accessToken, 'access-token');
        expect(account?.serverName, 'Mac-mini');
        final request = h.adapter.requests.single;
        expect(request.uri.host, '192.168.2.29');
        expect(request.uri.path, '/Users/AuthenticateByName');
        // 登录成功后密码框清空
        final password = tester.widget<TextField>(_loginField(1));
        expect(password.controller?.text, '');
      },
    );
  });

  testWidgets('密码不对：提示一句，不保存登录态', (tester) {
    return withHarness(
      tester,
      const SetupPage(),
      probeInfo: homeServer,
      body: (h) async {
        h.adapter.status = 401;
        await h.startLink(tester);
        await reveal(tester, _step2);

        await type(tester, _loginField(0), 'alice');
        await type(tester, _loginField(1), 'wrong');
        await tap(tester, _login);

        expect(find.text('用户名或密码不对'), findsOneWidget);
        expect(h.store.load().account, isNull);
      },
    );
  });
}
