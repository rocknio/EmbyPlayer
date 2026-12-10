import 'package:embyplayer/ui/setup/emby_login_form.dart';
import 'package:embyplayer/ui/setup/setup_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/home_harness.dart';

/// 按标签文字找向导里的输入框。
Finder _field(String label) => find.widgetWithText(TextField, label);

Finder get _start => find.text('开始配置');
Finder get _save => find.text('保存并连接');
Finder get _advanced => find.text('高级设置');
Finder get _tokenRequired => find.text('请填写 OpenP2P token');

/// 登录表单（回退用，回退路径保留着）里的用户名、密码框。
Finder _loginField(int index) => find
    .descendant(
      of: find.byType(EmbyLoginForm),
      matching: find.byType(TextField),
    )
    .at(index);

/// 从欢迎页走进填写页。
Future<void> _toForm(WidgetTester tester) async {
  await tester.tap(_start);
  await settle(tester);
}

/// 展开「高级设置」。
Future<void> _openAdvanced(WidgetTester tester) async {
  await tap(tester, _advanced);
}

bool _isEnabled(WidgetTester tester, Finder finder) =>
    tester.widget<FilledButton>(finder).onPressed != null;

void main() {
  testWidgets('欢迎页先说要准备什么，开始配置进入填写', (tester) {
    return withHarness(
      tester,
      const SetupPage(),
      body: (h) async {
        expect(find.text('EmbyPlayer'), findsOneWidget);
        expect(find.textContaining('Emby 和 LunaTV'), findsOneWidget);
        expect(find.textContaining('只需一步'), findsOneWidget);
        // 要准备的两样东西，填的时候才知道要去哪找就晚了
        expect(find.text('OpenP2P token'), findsOneWidget);
        expect(find.text('家里服务器的节点名'), findsOneWidget);
        expect(find.textContaining('只在家里 Wi-Fi 用的话'), findsOneWidget);

        await _toForm(tester);
        expect(find.text('连接家里服务器'), findsOneWidget);
        expect(_field('OpenP2P token'), findsOneWidget);
        expect(_field('家里服务器的节点名'), findsOneWidget);
        expect(find.text('OpenP2P 内网穿透'), findsOneWidget);
        expect(find.text('仅家里 Wi-Fi'), findsOneWidget);
        // OpenP2P 是什么、代价是什么，选它的时候就说清楚
        expect(find.textContaining('互助的内网穿透网络'), findsOneWidget);
        expect(find.textContaining('也会替别人中转流量'), findsOneWidget);
        // 可选参数收着，不在第一次要填的路径上
        expect(_field('家里 Emby 的端口'), findsNothing);
        expect(_field('这台设备的节点名（留空自动生成）'), findsNothing);
      },
    );
  });

  testWidgets('没输入之前不报错；「保存」保持可点，点了才指出差什么', (tester) {
    return withHarness(
      tester,
      const SetupPage(),
      body: (h) async {
        await _toForm(tester);

        // 一进来是干净的：没有红字催人，按钮也没置灰
        expect(_tokenRequired, findsNothing);
        expect(
          _isEnabled(tester, find.widgetWithText(FilledButton, '保存并连接')),
          isTrue,
        );

        await tap(tester, _save);

        expect(_tokenRequired, findsOneWidget);
        expect(h.store.load().setupDone, isFalse);

        // 填对了错误立刻消失
        await type(tester, _field('OpenP2P token'), '1234567890123456789');
        expect(_tokenRequired, findsNothing);
      },
    );
  });

  testWidgets('token 不合法拦下来，不保存', (tester) {
    return withHarness(
      tester,
      const SetupPage(),
      body: (h) async {
        await _toForm(tester);
        await type(tester, _field('OpenP2P token'), '123456789012345678901234');
        await tap(tester, _save);

        expect(
          find.text('OpenP2P token 是一串数字，在 openp2p.cn 的节点页复制'),
          findsOneWidget,
        );
        expect(h.store.load().setupDone, isFalse);
        expect(h.node.starts, 0);
      },
    );
  });

  testWidgets('只在家里 Wi-Fi：不用填 token，直接保存，节点不启动', (tester) {
    return withHarness(
      tester,
      const SetupPage(),
      body: (h) async {
        await _toForm(tester);
        await tap(tester, find.text('仅家里 Wi-Fi'));
        expect(_field('OpenP2P token'), findsNothing);

        await tap(tester, _save);
        await settle(tester);

        final settings = h.store.load();
        expect(settings.network.openP2pToken, '');
        expect(settings.setupDone, isTrue);
        expect(h.node.starts, 0);
      },
    );
  });

  testWidgets('高级设置默认收起；展开后按 Emby、LunaTV、隧道分组', (tester) {
    return withHarness(
      tester,
      const SetupPage(),
      body: (h) async {
        await _toForm(tester);
        expect(_field('家里 Emby 的端口'), findsNothing);

        await _openAdvanced(tester);
        expect(find.text('Emby'), findsOneWidget);
        expect(find.text('LunaTV'), findsOneWidget);
        expect(find.text('OpenList'), findsOneWidget);
        expect(find.text('隧道'), findsOneWidget);
        expect(_field('家里 Emby 的端口'), findsOneWidget);
        expect(_field('Emby 本机转发端口'), findsOneWidget);
        expect(_field('家里 Emby 的局域网地址'), findsOneWidget);
        expect(_field('家里 LunaTV 的端口'), findsOneWidget);
        expect(_field('LunaTV 本机转发端口'), findsOneWidget);
        expect(_field('家里 OpenList 的端口'), findsOneWidget);
        expect(_field('OpenList 本机转发端口'), findsOneWidget);
        expect(find.text('给别人的节点共享带宽'), findsOneWidget);
        expect(_field('这台设备的节点名（留空自动生成）'), findsOneWidget);

        // 只在家里局域网用：隧道那组（共享带宽、本机节点名）用不上
        await tester.drag(
          find.byType(SingleChildScrollView).first,
          const Offset(0, 6000),
        );
        await settle(tester);
        await tap(tester, find.text('仅家里 Wi-Fi'));
        await _openAdvanced(tester);
        expect(find.text('给别人的节点共享带宽'), findsNothing);
        expect(_field('这台设备的节点名（留空自动生成）'), findsNothing);
      },
    );
  });

  testWidgets('填好 token 直接保存：设置落盘、节点带两条转发启动、向导完成、草稿清掉', (tester) {
    return withHarness(
      tester,
      const SetupPage(),
      body: (h) async {
        expect(h.node.starts, 0);
        await _toForm(tester);
        await type(tester, _field('OpenP2P token'), '1234567890123456789');

        // 高级设置里都有默认值，不必展开
        await tap(tester, _save);
        await settle(tester);

        final settings = h.store.load();
        expect(settings.network.openP2pToken, '1234567890123456789');
        // 本机节点名按设备型号自动生成
        expect(settings.network.nodeName, 'Model-ABCD');
        expect(settings.network.homeNode, 'NeoSong.Mini');
        // 没动的可选项用了默认值
        expect(settings.network.embyPort, 8096);
        expect(settings.network.localPort, 18096);
        expect(settings.network.lunaPort, 3000);
        expect(settings.network.lunaLocalPort, 13000);
        expect(settings.network.shareBandwidthMbps, 10);
        expect(settings.setupDone, isTrue);
        expect(h.node.starts, 1);
        expect(h.node.lastConfig?.token, '1234567890123456789');
        // Emby 和 LunaTV 各一条转发，指向同一台家里节点
        final forwards = h.node.lastConfig?.forwards ?? const [];
        expect(forwards, hasLength(3));
        expect(forwards[0].appName, 'emby');
        expect(forwards[0].srcPort, 18096);
        expect(forwards[0].dstPort, 8096);
        expect(forwards[0].peerNode, 'NeoSong.Mini');
        expect(forwards[1].appName, 'lunatv');
        expect(forwards[1].srcPort, 13000);
        expect(forwards[1].dstPort, 3000);
        expect(forwards[1].peerNode, 'NeoSong.Mini');
        // 和 OpenListPlayer 约定的那条：共用隧道时谁先起谁建全量
        expect(forwards[2].appName, 'openlist');
        expect(forwards[2].srcPort, 15244);
        expect(forwards[2].dstPort, 5244);
        expect(forwards[2].peerNode, 'NeoSong.Mini');
        // 配置已保存，草稿用不上了
        expect(h.store.loadSetupDraft(), isNull);
      },
    );
  });

  testWidgets('高级参数非法：点保存才报错，自动展开高级设置并指出差什么', (tester) {
    return withHarness(
      tester,
      const SetupPage(),
      body: (h) async {
        await _toForm(tester);
        await type(tester, _field('OpenP2P token'), '1234567890123456789');
        // 收着的高级设置里有个非法端口
        await _openAdvanced(tester);
        await type(tester, _field('家里 LunaTV 的端口'), '99999');
        expect(find.text('1–65535 之间的端口号'), findsNothing);

        // 收起来再点保存：要能展开并指出是哪个字段
        await tap(tester, _advanced);
        await tap(tester, _save);
        await settle(tester);

        expect(find.text('1–65535 之间的端口号'), findsOneWidget);
        expect(h.store.load().setupDone, isFalse);
        expect(h.node.starts, 0);
      },
    );
  });

  testWidgets('填写页按系统返回键回欢迎页，填的内容还留着', (tester) {
    return withHarness(
      tester,
      const SetupPage(),
      body: (h) async {
        await _toForm(tester);
        await type(tester, _field('OpenP2P token'), '1234567890123456789');

        await tester.binding.handlePopRoute();
        await settle(tester);
        expect(_start, findsOneWidget);

        await _toForm(tester);
        expect(
          tester.widget<TextField>(_field('OpenP2P token')).controller?.text,
          '1234567890123456789',
        );
      },
    );
  });

  testWidgets('草稿：填到一半被打断，再进向导接着填', (tester) {
    return withHarness(
      tester,
      const SetupPage(),
      body: (h) async {
        await _toForm(tester);
        await type(tester, _field('OpenP2P token'), '1234567890123456789');
        await type(tester, _field('家里服务器的节点名'), 'NeoSong.Mini');
        // 草稿缓一缓才写，等它落下去
        await tester.pump(const Duration(milliseconds: 500));

        // 模拟进程被杀后重新打开向导：换一棵新的页面树
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: h.container,
            child: const MaterialApp(home: SetupPage()),
          ),
        );
        await settle(tester);

        expect(_start, findsOneWidget);
        await _toForm(tester);
        expect(
          tester.widget<TextField>(_field('OpenP2P token')).controller?.text,
          '1234567890123456789',
        );
        expect(
          tester.widget<TextField>(_field('家里服务器的节点名')).controller?.text,
          'NeoSong.Mini',
        );
      },
    );
  });

  // 登录表单不再出现在向导里（登录在 Emby 网页端做），但回退路径还保留着，
  // 直接 pump 它本身验证行为没坏。

  testWidgets('登录表单（回退用）：登录成功，登录态落盘', (tester) {
    return withHarness(
      tester,
      const Scaffold(body: EmbyLoginForm()),
      probeInfo: homeServer,
      onRequest: (_) => authResponse,
      body: (h) async {
        await h.startLink(tester);

        await type(tester, _loginField(0), 'alice');
        await type(tester, _loginField(1), 'pw');
        await tester.tap(find.text('登录'));
        await settle(tester);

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

  testWidgets('登录表单（回退用）：密码不对，提示一句，不保存登录态', (tester) {
    return withHarness(
      tester,
      const Scaffold(body: EmbyLoginForm()),
      probeInfo: homeServer,
      body: (h) async {
        h.adapter.status = 401;
        await h.startLink(tester);

        await type(tester, _loginField(0), 'alice');
        await type(tester, _loginField(1), 'wrong');
        await tester.tap(find.text('登录'));
        await settle(tester);

        expect(find.text('用户名或密码不对'), findsOneWidget);
        expect(h.store.load().account, isNull);
      },
    );
  });
}
