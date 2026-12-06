import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:embyplayer/core/emby/device_profile.dart';
import 'package:embyplayer/core/emby/emby_client.dart';
import 'package:embyplayer/core/emby/emby_models.dart';
import 'package:embyplayer/playback/playback_request.dart';
import 'package:flutter_test/flutter_test.dart';

/// 一次播放信息请求里我们关心的两样：有没有声明「图形字幕可以内嵌」、码率上限。
typedef Asked = ({bool canEmbedBitmapSubtitles, int maxStreamingBitrate});

/// 假的 Emby：按请求里的声明回答媒体源；取字幕时给一小段 srt。
class _Server implements HttpClientAdapter {
  _Server(this.respond);

  final Map<String, Object?> Function(Asked asked) respond;
  final asked = <Asked>[];
  int subtitleRequests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method == 'GET') {
      subtitleRequests++;
      return ResponseBody.fromString(
        '1\n00:00:01,000 --> 00:00:02,000\n你好\n',
        200,
        headers: {
          Headers.contentTypeHeader: ['text/plain'],
        },
      );
    }
    final body = (options.data as Map).cast<String, Object?>();
    final profile = (body['DeviceProfile'] as Map).cast<String, Object?>();
    final subtitles = (profile['SubtitleProfiles'] as List).cast<Map>();
    final question = (
      canEmbedBitmapSubtitles: subtitles.any(
        (s) => s['Format'] == 'pgssub' && s['Method'] == 'Embed',
      ),
      maxStreamingBitrate: body['MaxStreamingBitrate'] as int,
    );
    asked.add(question);
    return ResponseBody.fromString(
      jsonEncode({
        'MediaSources': [respond(question)],
        'PlaySessionId': 'session-1',
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _video = {
  'Index': 0,
  'Type': 'Video',
  'Codec': 'hevc',
  'BitDepth': 10,
  'Width': 1920,
  'Height': 1038,
  'VideoRange': 'SDR',
};
const _audio = {
  'Index': 1,
  'Type': 'Audio',
  'Codec': 'eac3',
  'Language': 'eng',
  'Channels': 6,
  'IsDefault': true,
};
const _pgs = {
  'Index': 3,
  'Type': 'Subtitle',
  'Codec': 'pgssub',
  'Language': 'chi',
  'IsDefault': true,
};
const _srtChi = {
  'Index': 4,
  'Type': 'Subtitle',
  'Codec': 'subrip',
  'Language': 'chi',
  'IsTextSubtitleStream': true,
};
const _srtEng = {
  'Index': 5,
  'Type': 'Subtitle',
  'Codec': 'subrip',
  'Language': 'eng',
  'IsTextSubtitleStream': true,
};
const _srtExternal = {
  'Index': 2,
  'Type': 'Subtitle',
  'Codec': 'subrip',
  'Language': 'chi',
  'IsDefault': true,
  'IsExternal': true,
  'IsTextSubtitleStream': true,
  'DeliveryUrl': 'Videos/42/200/Subtitles/2/0/Stream.srt?api_key=test-key',
};

/// 能直放的回答。
Map<String, Object?> _direct(List<Map<String, Object?>> subtitles) => {
  'Id': 'ms-1',
  'Name': 'main',
  'Container': 'mkv',
  'Bitrate': 8000000,
  'SupportsDirectPlay': true,
  'SupportsDirectStream': true,
  'SupportsTranscoding': true,
  'MediaStreams': [_video, _audio, ...subtitles],
};

/// 转码的回答；给了 [index] 就烧录第那条字幕，不给就不烧字幕。
Map<String, Object?> _burn(
  List<Map<String, Object?>> subtitles, {
  int? index,
  int videoBitrate = 15960000,
}) => {
  'Id': 'ms-1',
  'Name': 'main',
  'Container': 'mkv',
  'Bitrate': 8000000,
  'SupportsDirectPlay': false,
  'SupportsTranscoding': true,
  'TranscodingUrl':
      'videos/42/master.m3u8?VideoBitrate=$videoBitrate&AudioStreamIndex=1'
      '${index == null ? '' : '&SubtitleStreamIndex=$index&SubtitleMethod=Encode'}'
      '&PlaySessionId=session-1&api_key=test-key',
  'MediaStreams': [_video, _audio, ...subtitles],
};

/// 声明能内嵌图形字幕时直放，声明显示不了时转码烧录——真实服务器就是这样的。
Map<String, Object?> Function(Asked) burnUnlessEmbeddable(
  List<Map<String, Object?>> subtitles, {
  int index = 3,
}) =>
    (asked) => asked.canEmbedBitmapSubtitles
    ? _direct(subtitles)
    : _burn(subtitles, index: index);

void main() {
  const item = EmbyItem(id: '42', name: '测试片', type: EmbyItemType.movie);
  late _Server server;
  late Dio dio;
  late EmbyClient client;

  void setUp(_Server fake) {
    server = fake;
    dio = Dio()..httpClientAdapter = fake;
    client = EmbyClient(
      baseUrl: Uri.parse('http://192.168.2.29:8096'),
      dio: dio,
      deviceId: 'device-1',
      accessToken: 'access-token',
    );
  }

  group('图形字幕（PGS）怎么处理', () {
    test('只有图形字幕：原画档也转码烧录，并限到 1080p / 16 Mbps', () async {
      setUp(_Server(burnUnlessEmbeddable([_pgs])));

      final request = await requestPlayback(
        client: client,
        userId: 'user-1',
        item: item,
        quality: EmbyQualityPreset.original,
        dio: dio,
      );

      // 先按能直放的声明问一次，再按「显示不了图形字幕」问一次
      expect(server.asked, [
        (canEmbedBitmapSubtitles: true, maxStreamingBitrate: 100000000),
        (canEmbedBitmapSubtitles: false, maxStreamingBitrate: 16000000),
      ]);
      expect(request.isTranscode, isTrue);
      expect(request.quality, EmbyQualityPreset.high1080p);
      expect(request.subtitle, isNull);
      expect(await request.externalSubtitle, isNull);
      expect(request.url, contains('SubtitleMethod=Encode'));
      expect(request.url, contains('MaxWidth=1920'));
      // 没有要取的字幕：不留一个空的下载（播放页靠这个判断要不要在容器里选轨）
      expect(request.externalSubtitle, isNull);
      expect(server.subtitleRequests, 0);
    });

    test('选了远程档位：本来就要转码，只问一次', () async {
      setUp(_Server((_) => _burn([_pgs], index: 3, videoBitrate: 3600000)));

      final request = await requestPlayback(
        client: client,
        userId: 'user-1',
        item: item,
        quality: EmbyQualityPreset.remote720p,
        dio: dio,
      );

      expect(server.asked, [
        (canEmbedBitmapSubtitles: true, maxStreamingBitrate: 4000000),
      ]);
      expect(request.isTranscode, isTrue);
      expect(request.quality, EmbyQualityPreset.remote720p);
      expect(request.url, contains('MaxWidth=1280'));
      expect(request.url, contains('SubtitleMethod=Encode'));
    });

    test('有同语言的文本字幕：换成它直放，不转码', () async {
      setUp(_Server(burnUnlessEmbeddable([_pgs, _srtEng, _srtChi])));

      final request = await requestPlayback(
        client: client,
        userId: 'user-1',
        item: item,
        quality: EmbyQualityPreset.original,
        dio: dio,
      );

      expect(server.asked.length, 2);
      expect(request.isTranscode, isFalse);
      expect(request.quality, EmbyQualityPreset.original);
      // 服务器给的顺序里英语在前，要的是和图形字幕同一条语言的中文
      expect(request.subtitle?.index, 4);
      expect(request.url, contains('Static=true'));
    });

    test('只有别的语言的文本字幕：还是烧录', () async {
      setUp(_Server(burnUnlessEmbeddable([_pgs, _srtEng])));

      final request = await requestPlayback(
        client: client,
        userId: 'user-1',
        item: item,
        quality: EmbyQualityPreset.original,
        dio: dio,
      );

      expect(request.isTranscode, isTrue);
      expect(request.subtitle, isNull);
    });

    test('按字幕偏好不用显示这条字幕（比如国语片）：照常直放', () async {
      setUp(_Server((_) => _direct([_pgs])));

      final request = await requestPlayback(
        client: client,
        userId: 'user-1',
        item: item,
        quality: EmbyQualityPreset.original,
        dio: dio,
      );

      expect(server.asked.length, 2);
      expect(request.isTranscode, isFalse);
      expect(request.quality, EmbyQualityPreset.original);
      expect(request.subtitle, isNull);
    });
  });

  group('默认字幕是文本', () {
    test('外挂的：去取回来', () async {
      setUp(_Server((_) => _direct([_srtExternal])));

      final request = await requestPlayback(
        client: client,
        userId: 'user-1',
        item: item,
        quality: EmbyQualityPreset.original,
        dio: dio,
      );

      expect(server.asked.length, 1);
      expect(request.isTranscode, isFalse);
      expect(request.subtitle?.index, 2);
      final external = await request.externalSubtitle;
      expect(external?.text, contains('你好'));
      expect(external?.extension, 'srt');
      expect(server.subtitleRequests, 1);
    });

    test('容器里的：不去取，交给播放器按序号选', () async {
      setUp(
        _Server(
          (_) => _direct([
            {..._srtChi, 'IsDefault': true},
          ]),
        ),
      );

      final request = await requestPlayback(
        client: client,
        userId: 'user-1',
        item: item,
        quality: EmbyQualityPreset.original,
        dio: dio,
      );

      expect(request.subtitle?.index, 4);
      // 交给播放器按序号选，不去取：这里必须是 null 而不是「结果为 null 的下载」
      expect(request.externalSubtitle, isNull);
      expect(server.subtitleRequests, 0);
    });

    test('转码时默认字幕是文本：服务器另发，照旧去取', () async {
      // 转码不烧文本字幕；服务器在流信息里给一个取字幕的地址（容器里的也能抽出来）
      setUp(
        _Server(
          (_) => {
            ..._burn(const [], videoBitrate: 3600000),
            'MediaStreams': [
              _video,
              _audio,
              {
                'Index': 4,
                'Type': 'Subtitle',
                'Codec': 'subrip',
                'Language': 'chi',
                'IsDefault': true,
                'IsTextSubtitleStream': true,
                'DeliveryMethod': 'External',
                'DeliveryUrl':
                    'Videos/42/200/Subtitles/4/0/Stream.srt?api_key=test-key',
              },
            ],
          },
        ),
      );

      final request = await requestPlayback(
        client: client,
        userId: 'user-1',
        item: item,
        quality: EmbyQualityPreset.remote720p,
        dio: dio,
      );

      expect(request.isTranscode, isTrue);
      expect(request.subtitle?.index, 4);
      final external = await request.externalSubtitle;
      expect(external?.text, contains('你好'));
      expect(server.subtitleRequests, 1);
    });

    test('直放时容器里的文本字幕：即使服务器给了取字幕的地址也不去取', () async {
      setUp(
        _Server(
          (_) => _direct([
            {
              ..._srtChi,
              'IsDefault': true,
              'DeliveryUrl':
                  'Videos/42/200/Subtitles/4/0/Stream.srt?api_key=test-key',
            },
          ]),
        ),
      );

      final request = await requestPlayback(
        client: client,
        userId: 'user-1',
        item: item,
        quality: EmbyQualityPreset.original,
        dio: dio,
      );

      expect(request.isTranscode, isFalse);
      expect(request.subtitle?.index, 4);
      expect(request.externalSubtitle, isNull);
      expect(server.subtitleRequests, 0);
    });
  });

  test('没有字幕的片：只问一次，不指定字幕', () async {
    setUp(_Server((_) => _direct([])));

    final plan = await planPlayback(
      client: client,
      userId: 'user-1',
      item: item,
      quality: EmbyQualityPreset.original,
    );

    expect(server.asked.length, 1);
    expect(plan.isTranscode, isFalse);
    expect(plan.subtitle, isNull);
    expect(plan.playSessionId, 'session-1');
  });

  test('进度说明里不带地址里的令牌', () async {
    setUp(_Server(burnUnlessEmbeddable([_pgs])));
    final notes = <String>[];

    await requestPlayback(
      client: client,
      userId: 'user-1',
      item: item,
      quality: EmbyQualityPreset.original,
      dio: dio,
      onNote: notes.add,
    );

    expect(notes, hasLength(2));
    // 第一条是「为什么要转码」的说明，最后一条才是播放方式本身
    expect(notes.first, contains('转码把字幕烧进画面'));
    expect(notes.last, startsWith('播放「测试片」@原画：转码'));
    expect(notes.any((note) => note.contains('test-key')), isFalse);
    expect(notes.any((note) => note.contains('api_key=')), isFalse);
  });
}
