// 画质档位校准：连真实 Emby，看每个档位对各类片源实际给出的播放方式与输出规格，
// 并排查「原画档为什么没有被直放」。
//
// 只在开发机上手动运行，不在 `flutter test` 的默认范围内，也不进产物：
//
//   EMBY_USER=… EMBY_PASS=… flutter test tool/calibrate_quality_test.dart --reporter expanded
//
// 只请求播放信息和 HLS 主清单（清单请求不会启动转码），服务器零转码负载；
// 不改服务器任何配置，结束时注销自己的会话。凭据只从环境变量读，不落盘。
// 报告写到 /tmp/embyplayer-lab/quality-calibration-<名称>.txt。

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:embyplayer/core/emby/device_profile.dart';
import 'package:embyplayer/core/emby/emby_client.dart';
import 'package:embyplayer/core/emby/emby_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// 服务器按设备标识区分设备，用专门的标识就不会和真实设备混在一起。
const _deviceId = 'embyplayer-quality-calibration';

const _presets = [
  ...EmbyQualityPreset.remotePresets,
  EmbyQualityPreset.original,
];

const _sweepMbps = [
  1.0, 1.2, 1.5, 2.0, 2.5, 2.75, 3.0, 3.25, 3.5, 3.75, 4.0, 5.0, 6.0, 7.0, //
  8.0, 10.0, 12.0, 14.0, 16.0, 18.0, 20.0, 25.0, 30.0, 40.0, 50.0,
];

/// 宽于 1280 的片源上试的「码率 + 宽度上限」组合。
const _caps = [
  (2500000, 1280), (4000000, 1280), (8000000, 1280), //
  (4000000, 1920), (8000000, 1920), (16000000, 1920),
];

/// 排查原画档时想看的流属性。
const _videoKeys = [
  'Codec', 'Profile', 'Level', 'BitDepth', 'Width', 'Height', 'VideoRange', //
  'VideoRangeType',
  'ColorSpace',
  'ColorTransfer',
  'ColorPrimaries',
  'IsInterlaced',
  'RealFrameRate',
  'BitRate',
  'IsDefault',
  'IsForced',
  'NalLengthSize',
  'RefFrames',
];
const _audioKeys = [
  'Codec', 'Profile', 'Channels', 'ChannelLayout', 'BitRate', 'SampleRate', //
  'Language', 'IsDefault', 'DisplayTitle',
];
const _subtitleKeys = [
  'Codec', 'Language', 'IsDefault', 'IsExternal', 'IsTextSubtitleStream', //
  'DeliveryMethod',
];

typedef _Say = void Function([String line]);

void main() {
  test(
    '各档位实际输出',
    () => _withServer('presets', _presetsReport),
    timeout: const Timeout(Duration(minutes: 5)),
  );
  test(
    '码率与分辨率上限的对照',
    () => _withServer('sweep', _sweepReport),
    timeout: const Timeout(Duration(minutes: 5)),
  );
  test(
    '原画档直放排查',
    () => _withServer('directplay', _directPlayAudit),
    timeout: const Timeout(Duration(minutes: 5)),
  );
  test(
    '设备描述每一处修正的前后对照',
    () => _withServer('profile-fixes', _profileFixesReport),
    timeout: const Timeout(Duration(minutes: 5)),
  );
  test(
    '转码时字幕选择的各种请求写法',
    () => _withServer('subtitle-control', _subtitleControlReport),
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

// ---------------------------------------------------------------- 服务器会话

/// 登录、取片单，执行 [body]，最后注销会话并把报告落盘。
Future<void> _withServer(
  String name,
  Future<void> Function(_Server, _Say) body,
) async {
  final env = Platform.environment;
  final user = env['EMBY_USER'];
  final password = env['EMBY_PASS'];
  if (user == null || user.isEmpty || password == null || password.isEmpty) {
    markTestSkipped('需要通过环境变量提供 EMBY_USER / EMBY_PASS');
    return;
  }
  final report = StringBuffer();
  void say([String line = '']) {
    report.writeln(line);
    stdout.writeln(line);
  }

  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 60),
    ),
  );
  var client = EmbyClient(
    baseUrl: Uri.parse(env['EMBY_BASE'] ?? 'http://127.0.0.1:8096'),
    dio: dio,
    deviceId: _deviceId,
    deviceName: 'quality-calibration',
  );
  try {
    final auth = await client.authenticateByName(user, password);
    client = client.withAccessToken(auth.accessToken);
    await body(_Server(dio: dio, api: client, userId: auth.user.id), say);
  } finally {
    try {
      await dio.postUri<void>(
        client.resolve('/Sessions/Logout'),
        options: Options(
          headers: {
            'X-Emby-Authorization': client.authorizationHeader,
            if (client.accessToken != null) 'X-Emby-Token': client.accessToken!,
          },
        ),
      );
    } catch (_) {
      // 注销失败不影响已有结果
    }
    dio.close();
    final out = File('/tmp/embyplayer-lab/quality-calibration-$name.txt');
    await out.parent.create(recursive: true);
    await out.writeAsString(report.toString());
    stdout.writeln('报告已写入 ${out.path}');
  }
}

class _Server {
  _Server({required this.dio, required this.api, required this.userId});

  final Dio dio;
  final EmbyClient api;
  final String userId;

  Future<List<EmbyItem>> loadMovies() async {
    final result = <EmbyItem>[];
    for (final view in await api.getViews(userId)) {
      if (!view.isMovies) continue;
      result.addAll(
        (await api.getItems(
          userId: userId,
          parentId: view.id,
          recursive: true,
          includeItemTypes: const [EmbyItemType.movie],
          fields: const ['MediaSources'],
          enableImages: false,
        )).items,
      );
    }
    return [...result]..sort((a, b) => a.name.compareTo(b.name));
  }

  /// 拿原始 JSON 的播放信息（排查用；模型里没有的属性也能看到）。
  Future<Map<String, Object?>> playbackInfoRaw(
    String itemId, {
    required int maxStreamingBitrate,
    Map<String, Object?>? profile,
    int? subtitleStreamIndex,
    Map<String, Object?>? extraBody,
  }) async {
    final response = await dio.postUri<Object?>(
      api.resolve('/Items/$itemId/PlaybackInfo', query: {'UserId': userId}),
      data: {
        'DeviceProfile':
            profile ??
            const EmbyDeviceProfileBuilder().build(
              maxStreamingBitrate: maxStreamingBitrate,
            ),
        'MaxStreamingBitrate': maxStreamingBitrate,
        'AutoOpenLiveStream': false,
        'SubtitleStreamIndex': ?subtitleStreamIndex,
        ...?extraBody,
      },
      options: Options(
        headers: {
          'X-Emby-Authorization': api.authorizationHeader,
          'X-Emby-Token': ?api.accessToken,
        },
        contentType: Headers.jsonContentType,
        responseType: ResponseType.json,
      ),
    );
    return _asMap(response.data);
  }

  /// 取 HLS 主清单并解析出各变体的规格。不返回任何地址（里面带访问令牌）。
  Future<List<Map<String, String>>> variants(String transcodingUrl) async {
    final response = await dio.getUri<String>(
      api.resolve(transcodingUrl),
      options: Options(responseType: ResponseType.plain),
    );
    final result = <Map<String, String>>[];
    String? pending;
    for (final raw in (response.data ?? '').split('\n')) {
      final line = raw.trim();
      if (line.startsWith('#EXT-X-STREAM-INF:')) {
        pending = line.substring('#EXT-X-STREAM-INF:'.length);
      } else if (pending != null && line.isNotEmpty) {
        result.add(_attrs(pending));
        pending = null;
      }
    }
    return result;
  }
}

Map<String, Object?> _asMap(Object? value) =>
    value is Map ? value.map((k, v) => MapEntry('$k', v)) : const {};

List<Map<String, Object?>> _asMapList(Object? value) => value is List
    ? value
          .whereType<Map>()
          .map((e) => e.map((k, v) => MapEntry('$k', v)))
          .toList()
    : const [];

Map<String, String> _attrs(String text) => {
  for (final m in RegExp(r'([A-Z0-9-]+)=("[^"]*"|[^,]*)').allMatches(text))
    m[1]!: m[2]!.replaceAll('"', ''),
};

String _pick(Map<String, Object?> json, List<String> keys) => [
  for (final key in keys)
    if (json[key] != null && json[key] != false) '$key=${json[key]}',
].join(' ');

String _mbps(Object? bps) {
  final value = num.tryParse('${bps ?? ''}');
  return value == null ? '?' : '${(value / 1e6).toStringAsFixed(2)}M';
}

String _videoClass(EmbyMediaStream v) =>
    '${v.codec} ${v.bitDepth ?? '-'}bit ${v.height ?? '-'}p ${v.videoRangeType ?? 'SDR'}';

String _videoClassOf(Map<String, Object?> source) {
  for (final v in _asMapList(source['MediaStreams'])) {
    if (v['Type'] == 'Video') {
      return '${v['Codec']} ${v['BitDepth']}bit ${v['Height']}p ${v['VideoRangeType'] ?? v['VideoRange'] ?? 'SDR'}';
    }
  }
  return '无视频流';
}

String _transcodeSummary(Map<String, Object?> source) {
  final url = source['TranscodingUrl'];
  if (url is! String) return '无转码地址';
  final q = Uri.parse(url).queryParameters;
  final subtitle = q['SubtitleStreamIndex'];
  return '转码 视频码率上限 ${_mbps(q['VideoBitrate'])}'
      '${subtitle == null || subtitle == '-1' ? '' : '，字幕 #$subtitle ${q['SubtitleMethod']}'}';
}

/// 一个版本在某档位下的输出规格；直放时返回 null。
Future<Map<String, String>?> _variantsFor(
  _Server server,
  EmbyMediaSource source,
  Map<String, String>? extraQuery,
) async {
  if (source.supportsDirectPlay || source.transcodingUrl == null) return null;
  final uri = server.api.resolve(source.transcodingUrl!, query: extraQuery);
  final variants = await server.variants(uri.toString());
  if (variants.isEmpty) return {'RESOLUTION': '?'};
  return variants.first;
}

// ---------------------------------------------------------------- 各档位输出

Future<void> _presetsReport(_Server server, _Say say) async {
  final movies = await server.loadMovies();
  final classes = <String, List<EmbyItem>>{};
  for (final item in movies) {
    final v = item.mediaSources.firstOrNull?.videoStream;
    if (v != null) classes.putIfAbsent(_videoClass(v), () => []).add(item);
  }
  final sorted = classes.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));

  say('共 ${movies.length} 部，${sorted.length} 种规格：');
  for (final entry in sorted) {
    say('  ${entry.key}：${entry.value.length} 部');
  }

  say();
  say('每类取一部，各档位的输出分辨率（@ 后为主清单声明的总码率；「直放」= 不转码）：');
  for (final entry in sorted) {
    final item = entry.value.first;
    final source = item.mediaSources.first;
    final v = source.videoStream!;
    final cells = <String>[];
    for (final preset in _presets) {
      final info = await server.api.getPlaybackInfo(
        itemId: item.id,
        userId: server.userId,
        deviceProfile: const EmbyDeviceProfileBuilder().build(
          maxStreamingBitrate: preset.maxStreamingBitrate,
        ),
        maxStreamingBitrate: preset.maxStreamingBitrate,
      );
      final s = info.mediaSources.first;
      // 与 App 一致：转码地址带上档位的分辨率上限
      final variant = await _variantsFor(
        server,
        s,
        preset.transcodingQuery.isEmpty ? null : preset.transcodingQuery,
      );
      cells.add(
        variant == null
            ? '${preset.label}:直放'
            : '${preset.id}:${variant['RESOLUTION']}@${_mbps(variant['BANDWIDTH'])}',
      );
    }
    say(
      '「${item.name}」 ${entry.key} ${source.bitrateMbps.toStringAsFixed(1)}Mbps',
    );
    say('    ${cells.join('  ')}');

    if ((v.width ?? 0) > 1280) {
      final caps = <String>[];
      for (final (bitrate, maxWidth) in _caps) {
        final info = await server.api.getPlaybackInfo(
          itemId: item.id,
          userId: server.userId,
          deviceProfile: const EmbyDeviceProfileBuilder().build(
            maxStreamingBitrate: bitrate,
          ),
          maxStreamingBitrate: bitrate,
        );
        final variant = await _variantsFor(server, info.mediaSources.first, {
          'MaxWidth': '$maxWidth',
        });
        caps.add(
          '${bitrate ~/ 1000000}M+限宽$maxWidth:'
          '${variant?['RESOLUTION'] ?? '直放'}',
        );
      }
      say('    ${caps.join('  ')}');
    }
  }
}

// ---------------------------------------------------------------- 码率扫描

Future<void> _sweepReport(_Server server, _Say say) async {
  final movies = await server.loadMovies();
  // 各取一部宽银幕 4K 与 16:9 4K 的片源
  EmbyItem? scope;
  EmbyItem? wide;
  for (final item in movies) {
    final v = item.mediaSources.firstOrNull?.videoStream;
    if (v == null || (v.width ?? 0) < 3800) continue;
    if (v.width! / v.height! > 2.3) {
      scope ??= item;
    } else {
      wide ??= item;
    }
  }
  say('总码率 → 实际分辨率（不加宽度上限 | MaxWidth=1280 | MaxWidth=1920）');
  for (final item in [scope, wide]) {
    if (item == null) continue;
    final v = item.mediaSources.first.videoStream!;
    say();
    say('「${item.name}」 ${v.width}x${v.height} ${v.videoRangeType ?? 'SDR'}');
    for (final mbps in _sweepMbps) {
      final bitrate = (mbps * 1e6).round();
      final info = await server.api.getPlaybackInfo(
        itemId: item.id,
        userId: server.userId,
        deviceProfile: const EmbyDeviceProfileBuilder().build(
          maxStreamingBitrate: bitrate,
        ),
        maxStreamingBitrate: bitrate,
      );
      final s = info.mediaSources.first;
      final cells = <String>[];
      for (final cap in [null, 1280, 1920]) {
        final variant = await _variantsFor(
          server,
          s,
          cap == null ? null : {'MaxWidth': '$cap'},
        );
        cells.add(variant?['RESOLUTION'] ?? '直放');
      }
      say('  ${mbps.toStringAsFixed(2)}M：${cells.join(' | ')}');
    }
  }
}

// ---------------------------------------------------------------- 直放排查

Future<void> _directPlayAudit(_Server server, _Say say) async {
  final movies = await server.loadMovies();
  final bitrate = EmbyQualityPreset.original.maxStreamingBitrate;
  final ok = <String>[];
  final bad = <(EmbyItem, Map<String, Object?>)>[];
  for (final item in movies) {
    final json = await server.playbackInfoRaw(
      item.id,
      maxStreamingBitrate: bitrate,
    );
    final source = _asMapList(json['MediaSources']).first;
    if (source['SupportsDirectPlay'] == true) {
      ok.add('${item.name}（${_videoClassOf(source)}）');
    } else {
      bad.add((item, source));
    }
  }
  say('原画档：${ok.length} 部直放，${bad.length} 部没有直放');
  say('直放：${ok.join('、')}');

  for (final (item, source) in bad) {
    say();
    say(
      '「${item.name}」 ${_videoClassOf(source)} ${source['Container']} '
      '${_mbps(source['BitRate'])}'
      '${source['SupportsDirectStream'] == true ? '（允许重封装）' : ''}'
      '：${_transcodeSummary(source)}',
    );
    for (final raw in _asMapList(source['MediaStreams'])) {
      final keys = switch (raw['Type']) {
        'Video' => _videoKeys,
        'Audio' => _audioKeys,
        _ => _subtitleKeys,
      };
      say('    ${raw['Type']} #${raw['Index']} ${_pick(raw, keys)}');
    }
    for (final index in [-1, 999999]) {
      final retry = _asMapList(
        (await server.playbackInfoRaw(
          item.id,
          maxStreamingBitrate: bitrate,
          subtitleStreamIndex: index,
        ))['MediaSources'],
      ).first;
      say(
        '    → 显式 SubtitleStreamIndex=$index：'
        '${retry['SupportsDirectPlay'] == true ? '直放' : _transcodeSummary(retry)}',
      );
    }
    final noTranscode = _asMapList(
      (await server.playbackInfoRaw(
        item.id,
        maxStreamingBitrate: bitrate,
        extraBody: {'EnableTranscoding': false},
      ))['MediaSources'],
    ).first;
    say(
      '    → 不允许转码时：DirectPlay=${noTranscode['SupportsDirectPlay']} '
      'DirectStream=${noTranscode['SupportsDirectStream']}',
    );
  }
}

// ------------------------------------------------ 设备描述修正的前后对照

/// 每一部分别对应一处修正（最后两部是本来就能直放的对照组）。
const _fixTitles = [
  '空枪', '盗梦空间', '诈死游戏', // 8-bit HEVC：条件枚举名
  'CCTV6', // MPEG-TS 容器名
  '奥德赛', '低俗小说', '重生男人', '这个杀手', // 默认字幕是 PGS
  '核战边缘', 'VisionQuest.S01E03', // 对照组
];

/// 把修好的设备描述逐项改回旧写法，确认每一处修正都确实有效。
/// [legacy] 是位掩码：1 = 条件名写错，2 = 少 mpegts 容器，4 = PGS 不声明 Embed。
Map<String, Object?> _unfix(Map<String, Object?> profile, int legacy) {
  final p = jsonDecode(jsonEncode(profile)) as Map<String, dynamic>;
  // 注意要原地改：经过 _asMap / _asMapList 得到的是浅拷贝，改拷贝不影响原结构
  if (legacy & 1 != 0) {
    for (final codecProfile in (p['CodecProfiles'] as List? ?? const [])) {
      for (final condition
          in ((codecProfile as Map)['Conditions'] as List? ?? const [])) {
        if ((condition as Map)['Condition'] == 'LessThanEqual') {
          condition['Condition'] = 'LessThanEq';
        }
      }
    }
  }
  if (legacy & 2 != 0) {
    final directPlay = (p['DirectPlayProfiles'] as List).first as Map;
    directPlay['Container'] = (directPlay['Container'] as String)
        .split(',')
        .where((c) => c != 'mpegts')
        .join(',');
  }
  if (legacy & 4 != 0) {
    p['SubtitleProfiles'] = (p['SubtitleProfiles'] as List)
        .where((s) => (s as Map)['Method'] != 'Embed')
        .toList();
  }
  return p;
}

const _fixStages = [
  ('三项都未修', 7),
  ('条件名改为 LessThanEqual', 6),
  ('再加 mpegts 容器', 4),
  ('再加 PGS 内嵌（全部修好）', 0),
];

Future<void> _profileFixesReport(_Server server, _Say say) async {
  final movies = await server.loadMovies();
  final presets = [EmbyQualityPreset.remote1080p, EmbyQualityPreset.original];
  for (final keyword in _fixTitles) {
    final item = movies.where((m) => m.name.contains(keyword)).firstOrNull;
    if (item == null) {
      say('「$keyword」：库里没找到');
      continue;
    }
    say('「${item.name}」');
    for (final (stage, legacy) in _fixStages) {
      final cells = <String>[];
      for (final preset in presets) {
        final json = await server.playbackInfoRaw(
          item.id,
          maxStreamingBitrate: preset.maxStreamingBitrate,
          profile: _unfix(
            const EmbyDeviceProfileBuilder().build(
              maxStreamingBitrate: preset.maxStreamingBitrate,
            ),
            legacy,
          ),
        );
        final source = _asMapList(json['MediaSources']).first;
        cells.add(
          '${preset.label}=${await _shortOutcome(server, source, preset)}',
        );
      }
      say('    $stage：${cells.join('；')}');
    }
    // 转码时不想烧录 PGS：换一份不声明 Encode 的设备描述，看服务器怎么处理
    final preset = EmbyQualityPreset.remote1080p;
    final noBurnIn = jsonDecode(
      jsonEncode(
        const EmbyDeviceProfileBuilder().build(
          maxStreamingBitrate: preset.maxStreamingBitrate,
        ),
      ),
    ) as Map<String, dynamic>;
    noBurnIn['SubtitleProfiles'] = (noBurnIn['SubtitleProfiles'] as List)
        .where((s) => (s as Map)['Method'] != 'Encode')
        .toList();
    final source = _asMapList(
      (await server.playbackInfoRaw(
        item.id,
        maxStreamingBitrate: preset.maxStreamingBitrate,
        profile: noBurnIn,
      ))['MediaSources'],
    ).first;
    say('    去掉 PGS 烧录后：1080p=${await _shortOutcome(server, source, preset)}');
  }
}

// ------------------------------------------------ 转码时的字幕选择

/// 默认字幕轨是 PGS、同时带文本字幕的影片，在必然转码的档位上试各种「选字幕 / 关字幕」写法。
Future<void> _subtitleControlReport(_Server server, _Say say) async {
  final movies = await server.loadMovies();
  final item = movies.firstWhere(
    (m) => m.name.contains('奥德赛'),
    orElse: () => movies.firstWhere(
      (m) => m.mediaSources.first.subtitleStreams.isNotEmpty,
    ),
  );
  final preset = EmbyQualityPreset.remote720p;
  Map<String, Object?> fullProfile() => const EmbyDeviceProfileBuilder().build(
    maxStreamingBitrate: preset.maxStreamingBitrate,
  );
  Map<String, Object?> withoutSubtitleProfiles() =>
      jsonDecode(jsonEncode(fullProfile())) as Map<String, dynamic>
        ..['SubtitleProfiles'] = <Object?>[];

  say(
    '「${item.name}」@${preset.label}（${preset.maxStreamingBitrate ~/ 1000}k + 限宽 ${preset.maxWidth}）',
  );
  for (final source in item.mediaSources.first.subtitleStreams) {
    say(
      '    可选字幕 #${source.index} ${source.language ?? '-'} ${source.codec}'
      '${source.isTextSubtitleStream ? ' 文本' : ' 图形'}${source.isDefault ? ' 默认' : ''}',
    );
  }
  final attempts = <(String, Map<String, Object?>?, Map<String, Object?>?)>[
    ('不指定（服务器自选默认轨）', null, null),
    ('SubtitleStreamIndex=6（文本轨）', {'SubtitleStreamIndex': 6}, null),
    ('SubtitleStreamIndex=3（另一条 PGS）', {'SubtitleStreamIndex': 3}, null),
    ('SubtitleStreamIndex=-1', {'SubtitleStreamIndex': -1}, null),
    ('SubtitleStreamIndex=-2', {'SubtitleStreamIndex': -2}, null),
    (
      'SubtitleStreamIndex=2147483647',
      {'SubtitleStreamIndex': 2147483647},
      null,
    ),
    ('SubtitleMethod=None', {'SubtitleMethod': 'None'}, null),
    ('EnableSubtitles=false', {'EnableSubtitles': false}, null),
    ('设备描述不声明任何字幕', null, withoutSubtitleProfiles()),
    (
      '设备描述只声明文本外挂',
      null,
      jsonDecode(jsonEncode(fullProfile())) as Map<String, dynamic>
        ..['SubtitleProfiles'] = [
          for (final s in fullProfile()['SubtitleProfiles'] as List)
            if ((s as Map)['Method'] == 'External') s,
        ],
    ),
  ];
  for (final (label, extraBody, profile) in attempts) {
    final source = _asMapList(
      (await server.playbackInfoRaw(
        item.id,
        maxStreamingBitrate: preset.maxStreamingBitrate,
        profile: profile,
        extraBody: extraBody,
      ))['MediaSources'],
    ).first;
    say('    $label → ${await _shortOutcome(server, source, preset)}');
  }
}

/// 一个版本在某档位下的简短结论；转码时顺带取主清单看实际分辨率。
Future<String> _shortOutcome(
  _Server server,
  Map<String, Object?> source,
  EmbyQualityPreset preset,
) async {
  if (source['SupportsDirectPlay'] == true) {
    final subtitles = _asMapList(source['MediaStreams'])
        .where((s) => s['Type'] == 'Subtitle');
    final methods = {
      for (final s in subtitles)
        '${s['Codec']}:${s['DeliveryMethod'] ?? '留在容器里'}',
    };
    return '直放${methods.isEmpty ? '' : '（字幕 ${methods.join('/')}）'}';
  }
  final url = source['TranscodingUrl'];
  if (url is! String) return '不可播放';
  final uri = server.api.resolve(url, query: preset.transcodingQuery);
  final q = uri.queryParameters;
  final variants = await server.variants(uri.toString());
  final resolution = variants.isEmpty ? '?' : variants.first['RESOLUTION'];
  final subtitle = q['SubtitleStreamIndex'];
  return '转码 $resolution 视频${_mbps(q['VideoBitrate'])} '
      '${subtitle == null ? '不烧录字幕' : '字幕 #$subtitle ${q['SubtitleMethod']}'}';
}
