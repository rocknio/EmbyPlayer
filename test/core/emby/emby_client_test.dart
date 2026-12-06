import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:embyplayer/core/emby/device_profile.dart';
import 'package:embyplayer/core/emby/emby_client.dart';
import 'package:embyplayer/core/emby/emby_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// 记录请求并返回预设应答的 HTTP 适配器。
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.onRequest);

  final Object? Function(RequestOptions options) onRequest;
  final List<RequestOptions> requests = [];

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

void main() {
  const tick = 10000000; // 1 秒

  group('EmbyItem / EmbyMediaSource 解析', () {
    final movie = EmbyItem.fromJson({
      'Name': '汉城大劫案',
      'Id': '3583',
      'ServerId': '53b2d982a72845ee80fad287f2be90bf',
      'Type': 'Movie',
      'ProductionYear': 2024,
      'UserData': {
        'PlaybackPositionTicks': 300 * tick,
        'Played': false,
        'PlayedPercentage': 25.5,
      },
      'ImageTags': {'Primary': 'abc123'},
      'RunTimeTicks': 7200 * tick,
      'MediaSources': [
        {
          'Id': 'mediasource_3583',
          'Name': '汉城大劫案-1080p',
          'Container': 'mkv',
          'Bitrate': 9800000,
          'Size': 8500000000,
          'DefaultAudioStreamIndex': 1,
          'MediaStreams': [
            {
              'Index': 0,
              'Type': 'Video',
              'Codec': 'h264',
              'Profile': 'High',
              'BitDepth': 8,
              'Width': 1920,
              'Height': 1080,
              'VideoRangeType': 'SDR',
              'IsDefault': true,
            },
            {
              'Index': 1,
              'Type': 'Audio',
              'Codec': 'aac',
              'Channels': 2,
              'Language': 'kor',
              'IsDefault': true,
              'DisplayTitle': 'kor - AAC - Stereo - Default',
            },
          ],
        },
      ],
    });

    test('条目基本字段', () {
      expect(movie.id, '3583');
      expect(movie.type, EmbyItemType.movie);
      expect(movie.productionYear, 2024);
      expect(movie.primaryImageTag, 'abc123');
      expect(movie.runTime, const Duration(hours: 2));
      expect(movie.userData?.playbackPosition, const Duration(minutes: 5));
      expect(movie.userData?.playedPercentage, 25.5);
    });

    test('媒体源与流', () {
      final source = movie.mediaSources.single;
      expect(source.container, 'mkv');
      expect(source.bitrateMbps, 9.8);
      expect(source.defaultAudioStreamIndex, 1);
      expect(source.videoSummary, 'h264 8bit 1080p 9.8Mbps mkv');
      expect(source.videoStream?.isVideo, isTrue);
      expect(source.audioStreams.single.label, 'kor - AAC - Stereo - Default');
      expect(source.supportsDirectPlay, isFalse, reason: '条目查询里没有播放能力字段');
    });

    test('HDR 信息进入摘要', () {
      final hdr = EmbyMediaSource.fromJson({
        'Id': 'm1',
        'MediaStreams': [
          {
            'Index': 0,
            'Type': 'Video',
            'Codec': 'hevc',
            'BitDepth': 10,
            'Height': 2160,
            'VideoRange': 'HDR 10',
            'VideoRangeType': 'HDR10',
          },
        ],
        'Container': 'MKV',
        'Bitrate': 68100000,
      });
      expect(hdr.videoSummary, 'hevc 10bit 2160p HDR10 68.1Mbps mkv');
      expect(hdr.container, 'mkv');
    });

    test('未知类型归入 other', () {
      expect(EmbyItemType.fromWire('Trailer'), EmbyItemType.other);
      expect(EmbyItemType.fromWire('Episode').isVideo, isTrue);
      expect(EmbyItemType.fromWire('Season').isVideo, isFalse);
    });
  });

  group('EmbyPlaybackInfo 解析', () {
    final info = EmbyPlaybackInfo.fromJson({
      'PlaySessionId': 'ef1301aaa86d4c70a76cdba3a17da069',
      'MediaSources': [
        {
          'Id': 'mediasource_4005',
          'SupportsDirectPlay': false,
          'SupportsDirectStream': false,
          'SupportsTranscoding': true,
          'TranscodingUrl': '/videos/4005/master.m3u8?DeviceId=d&MediaSourceId=mediasource_4005&PlaySessionId=ef13&api_key=KEY&VideoCodec=h264',
          'TranscodingSubtitles': [2],
          'DirectStreamUrl': '/videos/4005/original.mkv?DeviceId=d&api_key=KEY',
          'MediaStreams': [
            {
              'Index': 2,
              'Type': 'Subtitle',
              'Codec': 'PGSSUB',
              'Language': 'chi',
              'IsDefault': true,
            },
            {
              'Index': 5,
              'Type': 'Subtitle',
              'Codec': 'Subrip',
              'Language': 'eng',
              'IsTextSubtitleStream': true,
            },
            {
              'Index': 6,
              'Type': 'Subtitle',
              'Codec': 'Subrip',
              'Language': 'eng',
              'IsExternal': true,
              'DeliveryMethod': 'External',
              'DeliveryUrl': '/Videos/4005/mediasource_4005/Subtitles/6/Stream.js?api_key=KEY',
            },
          ],
        },
      ],
    });

    test('播放能力与地址', () {
      final source = info.mediaSources.single;
      expect(info.playSessionId, 'ef1301aaa86d4c70a76cdba3a17da069');
      expect(source.supportsDirectPlay, isFalse);
      expect(source.supportsTranscoding, isTrue);
      expect(source.transcodingSubtitles, [2]);
      expect(source.transcodingUrl, startsWith('/videos/4005/master.m3u8?'));
    });

    test('字幕流区分图形 / 文本 / 外挂', () {
      final subs = info.mediaSources.single.subtitleStreams.toList();
      expect(subs[0].isTextSubtitleStream, isFalse);
      expect(subs[1].isTextSubtitleStream, isTrue);
      expect(subs[2].isExternal, isTrue);
      expect(subs[2].deliveryMethod, 'External');
      expect(subs[2].deliveryUrl, contains('Stream.js'));
      expect(subs[2].label, contains('外挂'));
    });
  });

  group('EmbyClient', () {
    late _FakeAdapter adapter;
    late EmbyClient client;

    EmbyClient build({Uri? baseUri, String? token}) {
      final base =
          baseUri ?? Uri(scheme: 'http', host: '192.168.2.29', port: 8096);
      adapter = _FakeAdapter((options) {
        if (options.uri.path.endsWith('/System/Info/Public')) {
          return {
            'ServerName': 'Mac-mini',
            'Version': '4.10.0.40',
            'Id': '53b2',
          };
        }
        if (options.uri.path.endsWith('/Users/AuthenticateByName')) {
          return {
            'User': {
              'Id': 'b58b',
              'Name': 'rocknio',
              'Policy': {'IsAdministrator': true},
            },
            'AccessToken': 'TOKEN123',
            'ServerId': '53b2',
          };
        }
        if (options.uri.path.endsWith('/Views')) {
          return {
            'Items': [
              {'Id': 'v1', 'Name': 'Movies', 'CollectionType': 'movies'},
              {'Id': 'v2', 'Name': '有声读物', 'CollectionType': 'audiobooks'},
            ],
            'TotalRecordCount': 2,
          };
        }
        if (options.uri.path.endsWith('/Items/3583/PlaybackInfo')) {
          return {
            'PlaySessionId': 'ps1',
            'MediaSources': [
              {
                'Id': 'mediasource_3583',
                'SupportsDirectPlay': true,
                'MediaStreams': [],
              },
            ],
          };
        }
        return {'Items': [], 'TotalRecordCount': 0};
      });
      final dio = Dio()..httpClientAdapter = adapter;
      return EmbyClient(
        baseUrl: base,
        dio: dio,
        deviceId: 'dev-1',
        accessToken: token,
      );
    }

    test('resolve 补全相对地址并保留其自带的查询串', () {
      client = build(token: 'TOKEN123');
      final resolved = client.resolve(
        '/videos/4005/master.m3u8?PlaySessionId=ef13&api_key=KEY&VideoCodec=h264',
      );
      expect(
        resolved.toString(),
        'http://192.168.2.29:8096/videos/4005/master.m3u8?PlaySessionId=ef13&api_key=KEY&VideoCodec=h264',
      );
      expect(client.resolve('http://other/host').host, 'other');
      expect(client.resolve('/a/b', query: {'x': '1'}).query, 'x=1');
    });

    test('鉴权头格式符合 Emby 约定', () {
      client = build(token: 'TOKEN123');
      expect(
        client.authorizationHeader,
        'MediaBrowser Client="EmbyPlayer", Device="Android", DeviceId="dev-1", Version="0.1.0", Token="TOKEN123"',
      );
      expect(build().authorizationHeader, isNot(contains('Token=')));
    });

    test('登录请求带用户名密码并返回令牌', () async {
      client = build();
      final result = await client.authenticateByName('rocknio', 'pw');
      expect(result.user.name, 'rocknio');
      expect(result.user.isAdministrator, isTrue);
      expect(result.accessToken, 'TOKEN123');
      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(
        request.uri.toString(),
        'http://192.168.2.29:8096/Users/AuthenticateByName',
      );
      expect(request.data, {'Username': 'rocknio', 'Pw': 'pw'});
      expect(
        request.headers['X-Emby-Authorization'],
        startsWith('MediaBrowser Client="EmbyPlayer"'),
      );
    });

    test('查询片单时带上令牌与类型过滤', () async {
      client = build(token: 'TOKEN123');
      final views = await client.getViews('b58b');
      expect(views.map((v) => v.name), ['Movies', '有声读物']);
      expect(views.first.isMovies, isTrue);
      final playback = await client.getPlaybackInfo(
        itemId: '3583',
        userId: 'b58b',
        deviceProfile: const EmbyDeviceProfileBuilder().build(
          maxStreamingBitrate: 8000000,
        ),
        maxStreamingBitrate: 8000000,
      );
      expect(playback.mediaSources.single.supportsDirectPlay, isTrue);
      final request = adapter.requests.last;
      expect(
        request.uri.toString(),
        contains('/Items/3583/PlaybackInfo?UserId=b58b'),
      );
      expect(request.headers['X-Emby-Token'], 'TOKEN123');
      expect((request.data as Map)['MaxStreamingBitrate'], 8000000);
      expect(
        ((request.data as Map)['DeviceProfile'] as Map)['MaxStreamingBitrate'],
        8000000,
      );
    });

    test('直放地址与图片地址带 api_key', () {
      client = build(token: 'TOKEN123');
      expect(
        client
            .directStreamUri(itemId: '3583', mediaSourceId: 'mediasource_3583')
            .toString(),
        'http://192.168.2.29:8096/Videos/3583/stream?Static=true&MediaSourceId=mediasource_3583&api_key=TOKEN123',
      );
      final image = client.imageUrl('3583', maxWidth: 400, tag: 'abc');
      expect(image.path, '/Items/3583/Images/Primary');
      expect(image.queryParameters, {
        'maxWidth': '400',
        'quality': '90',
        'tag': 'abc',
        'format': 'jpg',
        'api_key': 'TOKEN123',
      });
    });

    test('非 2xx 响应抛出带状态码的异常', () async {
      final dio = Dio()..httpClientAdapter = _RejectingAdapter();
      final failing = EmbyClient(
        baseUrl: Uri.parse('http://192.168.2.29:8096'),
        dio: dio,
        deviceId: 'dev-1',
      );
      expect(
        failing.getPublicSystemInfo(),
        throwsA(
          isA<EmbyApiException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue),
        ),
      );
    });
  });
  // 设备描述本身的测试在 device_profile_test.dart
}

class _RejectingAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    '{"error":"unauthorized"}',
    401,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}
