import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:embyplayer/core/connection/home_link.dart';
import 'package:embyplayer/core/emby/emby_api.dart';
import 'package:embyplayer/core/emby/emby_client.dart';
import 'package:embyplayer/core/emby/emby_models.dart';
import 'package:embyplayer/core/settings/app_settings.dart';
import 'package:embyplayer/core/settings/settings_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _lan = Uri.parse('http://192.168.2.29:8096');
final _tunnel = Uri.parse('http://127.0.0.1:18096');

const _home = EmbyPublicServerInfo(
  serverName: 'Mac-mini',
  version: '4.10.0',
  id: 'home-server',
);

const _account = EmbyAccount(
  userId: 'user-1',
  userName: 'alice',
  accessToken: 'access-token',
  serverId: 'home-server',
  serverName: 'Mac-mini',
);

/// 记录请求并返回预设应答的 HTTP 适配器。
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.onRequest);

  final Object? Function(RequestOptions options) onRequest;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final body = onRequest(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// 一条在线的链路（走局域网）。
class _Harness {
  _Harness({EmbyAccount? account = _account}) {
    link = HomeLink(
      probe: (base, {budget}) async => reach[base],
      discover: (timeout) async => null,
      now: DateTime.now,
      config: HomeLinkConfig(tunnelBase: _tunnel, rememberedLanBase: _lan),
    );
    settings = AppSettings(
      network: const HomeNetworkSettings(nodeName: 'Model-ABCD'),
      account: account,
      deviceId: 'device-1',
    );
    unauthorized = 0;
    api = EmbyApi(
      link: link,
      dio: dio,
      settings: () => settings,
      onUnauthorized: () async => unauthorized++,
    );
  }

  final reach = <Uri, EmbyPublicServerInfo?>{_lan: _home};
  final dio = Dio()..httpClientAdapter = _FakeAdapter((_) => const {});
  late final HomeLink link;
  late AppSettings settings;
  late final EmbyApi api;
  late int unauthorized;

  _FakeAdapter get adapter => dio.httpClientAdapter as _FakeAdapter;

  Future<void> goOnline() async {
    link.start();
    await pumpEventQueue();
  }
}

void main() {
  late _Harness h;

  setUp(() async {
    h = _Harness();
    await h.goOnline();
  });
  tearDown(() => h.link.dispose());

  test('用当前地址和令牌发请求', () async {
    final client = await h.api.run((client) async => client);
    expect(client.baseUrl, _lan);
    expect(client.accessToken, 'access-token');
    expect(client.deviceId, 'device-1');
    expect(client.deviceName, 'Model-ABCD');

    h.dio.httpClientAdapter = _FakeAdapter(
      (_) => {
        'ServerName': 'Mac-mini',
        'Version': '4.10.0',
        'Id': 'home-server',
      },
    );
    final info = await h.api.run((client) => client.getPublicSystemInfo());
    expect(info.serverName, 'Mac-mini');
    final request = h.adapter.requests.single;
    expect(request.uri.host, '192.168.2.29');
    expect(request.uri.path, '/System/Info/Public');
    expect(request.headers['X-Emby-Token'], 'access-token');
  });

  test('连接类失败：重新选路后仍在线就再试一次', () async {
    var calls = 0;
    final result = await h.api.run((client) async {
      if (++calls == 1) {
        throw const EmbyApiException(statusCode: 0, message: '连接超时');
      }
      return 'ok';
    });
    expect(result, 'ok');
    expect(calls, 2);
  });

  test('重试时用重新选出来的地址', () async {
    h.reach
      ..remove(_lan)
      ..[_tunnel] = _home;
    final bases = <Uri>[];
    await h.api.run((client) async {
      bases.add(client.baseUrl);
      if (bases.length == 1) {
        throw const EmbyApiException(statusCode: 0, message: '连接被拒');
      }
    });
    expect(bases, [_lan, _tunnel]);
  });

  test('服务器明确报错就不重试', () async {
    var calls = 0;
    await expectLater(
      h.api.run((client) async {
        calls++;
        throw const EmbyApiException(statusCode: 500, message: 'server error');
      }),
      throwsA(
        isA<EmbyApiException>().having((e) => e.statusCode, 'status', 500),
      ),
    );
    expect(calls, 1);
  });

  test('401：清登录态并照常抛出', () async {
    await expectLater(
      h.api.run(
        (client) async => throw const EmbyApiException(
          statusCode: 401,
          message: 'Unauthorized',
        ),
      ),
      throwsA(
        isA<EmbyApiException>().having((e) => e.isUnauthorized, '401', isTrue),
      ),
    );
    expect(h.unauthorized, 1);
  });

  test('重新选路后不在线：把失败抛出去', () async {
    h.reach.remove(_lan);
    var calls = 0;
    await expectLater(
      h.api.run((client) async {
        calls++;
        throw const EmbyApiException(statusCode: 0);
      }),
      throwsA(isA<EmbyApiException>()),
    );
    expect(calls, 1);
  });

  test('不在线或者没登录：直接说明原因', () async {
    final offline = _Harness();
    addTearDown(offline.link.dispose);
    await expectLater(
      offline.api.run((client) async => 'x'),
      throwsA(isA<StateError>()),
    );

    final signedOut = _Harness(account: null);
    addTearDown(signedOut.link.dispose);
    await signedOut.goOnline();
    expect(signedOut.api.client, isNull);
    await expectLater(
      signedOut.api.run((client) async => 'x'),
      throwsA(isA<StateError>()),
    );
  });

  group('EmbySession', () {
    late SettingsService store;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      store = SettingsService(await SharedPreferences.getInstance());
    });

    test('登录：保存令牌、用户与服务器', () async {
      h.dio.httpClientAdapter = _FakeAdapter(
        (options) => {
          'User': {
            'Id': 'user-1',
            'Name': 'alice',
            'Policy': {'IsAdministrator': true},
          },
          'AccessToken': 'new-token',
          'ServerId': 'home-server',
        },
      );
      final session = EmbySession(store: store, api: h.api);

      final user = await session.login('alice', 'pw');

      expect(user.name, 'alice');
      final account = store.load().account;
      expect(account?.accessToken, 'new-token');
      expect(account?.userId, 'user-1');
      expect(account?.serverId, 'home-server');
      expect(account?.serverName, 'Mac-mini');
      final request = h.adapter.requests.single;
      expect(request.uri.path, '/Users/AuthenticateByName');
      expect(request.headers['X-Emby-Token'], isNull);
      expect(request.data, {'Username': 'alice', 'Pw': 'pw'});

      await session.logout();
      expect(store.load().account, isNull);
    });

    test('链路不在线时不能登录', () async {
      final offline = _Harness();
      addTearDown(offline.link.dispose);
      final session = EmbySession(store: store, api: offline.api);
      await expectLater(
        session.login('alice', 'pw'),
        throwsA(isA<StateError>()),
      );
    });
  });
}
