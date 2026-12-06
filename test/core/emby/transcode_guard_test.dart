import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:embyplayer/core/connection/home_link.dart';
import 'package:embyplayer/core/emby/emby_api.dart';
import 'package:embyplayer/core/emby/emby_models.dart';
import 'package:embyplayer/core/emby/transcode_guard.dart';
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
    final response = onRequest(options) as (int, Object?);
    return ResponseBody.fromString(
      jsonEncode(response.$2),
      response.$1,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _Harness {
  _Harness(this.store) {
    link = HomeLink(
      probe: (base, {budget}) async => reach[base],
      discover: (timeout) async => null,
      now: DateTime.now,
      config: HomeLinkConfig(tunnelBase: _tunnel, rememberedLanBase: _lan),
    );
    dio.httpClientAdapter = _FakeAdapter((_) => (200, const {}));
    guard = TranscodeGuard(
      store: store,
      api: EmbyApi(
        link: link,
        dio: dio,
        settings: () => const AppSettings(
          deviceId: 'device-1',
          account: EmbyAccount(
            userId: 'user-1',
            userName: 'alice',
            accessToken: 'access-token',
            serverId: 'home-server',
          ),
        ),
        onUnauthorized: () async {},
      ),
    );
  }

  final reach = <Uri, EmbyPublicServerInfo?>{_lan: _home};
  final dio = Dio();
  late final HomeLink link;
  late final TranscodeGuard guard;
  final SettingsService store;

  _FakeAdapter get adapter => dio.httpClientAdapter as _FakeAdapter;
}

void main() {
  late _Harness h;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    h = _Harness(SettingsService(await SharedPreferences.getInstance()));
    h.reach[_lan] = _home;
    h.link.start();
    await pumpEventQueue();
  });
  tearDown(() => h.link.dispose());

  test('开了转码没停：补发一次停止，然后抹掉标记', () async {
    await h.guard.markStarted();
    expect(h.guard.pending, isTrue);

    expect(await h.guard.reconcile(), isTrue);

    expect(h.guard.pending, isFalse);
    final request = h.adapter.requests.single;
    expect(request.method, 'DELETE');
    expect(request.uri.path, '/Videos/ActiveEncodings');
    expect(request.uri.queryParameters['DeviceId'], 'device-1');
    expect(request.headers['X-Emby-Token'], 'access-token');
    // 再调一次不会重复发
    expect(await h.guard.reconcile(), isFalse);
    expect(h.adapter.requests.length, 1);
  });

  test('令牌失效：清掉标记，不再纠缠', () async {
    await h.guard.markStarted();
    h.dio.httpClientAdapter = _FakeAdapter(
      (_) => (401, {'error': 'unauthorized'}),
    );

    expect(await h.guard.reconcile(), isFalse);
    expect(h.guard.pending, isFalse);
  });

  test('启动时先等链路连上再补发', () async {
    h.reach.clear();
    h.link.refreshNow();
    await pumpEventQueue();
    await h.guard.markStarted();

    var settled = false;
    final pending = h.guard.reconcileWhenOnline().then((sent) {
      settled = true;
      return sent;
    });
    await pumpEventQueue();
    expect(settled, isFalse);

    h.reach[_tunnel] = _home;
    h.link.refreshNow();
    await pumpEventQueue();

    expect(await pending, isTrue);
    expect(h.guard.pending, isFalse);
  });
}
