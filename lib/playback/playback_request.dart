import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show immutable;

import '../core/emby/device_profile.dart';
import '../core/emby/emby_client.dart';
import '../core/emby/emby_models.dart';
import '../core/redact.dart';

/// 转码时由播放器自己加载的外挂字幕（服务器不烧录，内容已经取回）。
@immutable
class ExternalSubtitle {
  const ExternalSubtitle({
    required this.text,
    required this.title,
    required this.extension,
    this.language,
  });

  final String text;
  final String title;

  /// 落盘用的扩展名，由字幕编码决定（`srt` / `ass` …）。
  final String extension;
  final String? language;
}

/// 服务器对一次播放的安排：直放还是转码、用哪个档位、要显示哪条文本字幕。
typedef PlaybackPlan = ({
  EmbyMediaSource source,

  /// 是不是服务器实时转码的流；离开播放页时要通知服务器停掉。
  bool isTranscode,

  /// 实际按哪个档位问的。选的是原画却为了烧录字幕必须转码时，这里会换成有上限的档位。
  EmbyQualityPreset quality,
  String? playSessionId,

  /// 这次播放要显示的那条文本字幕；图形字幕烧进了画面，或者不用显示字幕时为 null。
  ///
  /// 直放时它在容器里（播放器按序号选）或者是外挂文件（取回来挂上）；
  /// 转码时是服务器另行交付的那条（流信息里带了取字幕的地址）。
  EmbyMediaStream? subtitle,
});

/// 一次播放请求：算好播放地址后交给播放页。
@immutable
class PlaybackRequest {
  const PlaybackRequest({
    required this.itemId,
    required this.title,
    required this.isTranscode,
    required this.source,
    required this.playSessionId,
    required this.quality,
    required this.client,
    required this.subtitle,
    this.externalSubtitle,
  });

  final String itemId;
  final String title;

  /// 是不是服务器实时转码的流；离开播放页时要通知服务器停掉。
  final bool isTranscode;
  final EmbyMediaSource source;
  final String? playSessionId;
  final EmbyQualityPreset quality;

  /// 用来发和这次播放有关的请求（取字幕、停转码）。
  final EmbyClient client;

  /// 这次播放要显示的那条文本字幕（见 [PlaybackPlan.subtitle]）：在容器里的由播放器按序号选，
  /// 要从服务器取的由 [externalSubtitle] 取回后挂上。
  final EmbyMediaStream? subtitle;

  /// 要显示的字幕需要从服务器取时才有：一个还没完成的下载；不用取（字幕在容器里、
  /// 已经烧进画面、或者没有字幕）时为 null。
  /// 服务器首次要从影片里抽取这条字幕，可能要几十秒到几分钟，所以不在这里等；
  /// 结果为 null 表示没取到（没字幕，不影响播放）。
  final Future<ExternalSubtitle?>? externalSubtitle;

  /// 当前地址下的播放地址（带访问令牌，别打进日志）。
  String get url => urlFor(client.baseUrl);

  /// 服务器给的是相对地址：换一条链路（局域网 ↔ 隧道）照样能接着播，
  /// 转码会话也还是同一个。
  String urlFor(Uri base) => _playbackUrl(
    client.withBaseUrl(base),
    itemId: itemId,
    source: source,
    quality: quality,
  );
}

String _playbackUrl(
  EmbyClient client, {
  required String itemId,
  required EmbyMediaSource source,
  required EmbyQualityPreset quality,
}) {
  if (source.supportsDirectPlay) {
    return source.directStreamUrl != null
        ? client.resolve(source.directStreamUrl!).toString()
        : client
              .directStreamUri(itemId: itemId, mediaSourceId: source.id)
              .toString();
  }
  // 分辨率上限（MaxHeight）服务器不会自己加，要附在转码地址上
  return client
      .resolve(source.transcodingUrl!, query: quality.transcodingQuery)
      .toString();
}

/// 向服务器问出这次播放怎么播。只发播放信息请求：不取字幕、不启动转码。
///
/// 默认字幕是图形字幕（PGS）时直放画不出来（解码器直接把画面画到屏幕，叠不上位图）。
/// 用户要的是「字幕烧录播放」，但不能一律把图形字幕声明成只能烧录：实测那样会让有文本
/// 字幕的 4K 原盘也被整部转码（99.6 Mbps、3840 宽，软件编码跟不上实时）。所以分三步：
///
/// 1. 先按能直放的声明问一次。本来就要转码（码率不够）的话就用它：转码时服务器会把
///    该显示的图形字幕烧进画面。
/// 2. 能直放、但服务器选定的默认字幕是图形字幕：再按「这台设备显示不了图形字幕」问一次，
///    看按用户的字幕偏好服务器会不会为了这条字幕转码。不会（比如国语片不需要字幕）就照常直放。
/// 3. 会烧录：有同一语言的文本字幕就换成它、照常直放；一条都没有才真的转码烧录。
///    烧录时选的要是原画，按 [EmbyQualityPreset.high1080p] 限到 1080p / 16 Mbps——
///    服务器对原画档的转码不限宽度、码率上限上百 Mbps，软件编码扛不住。
///
/// [onNote] 用来向外报进度（验证页记到事件里，正式界面打日志）；内容已经脱敏。
Future<PlaybackPlan> planPlayback({
  required EmbyClient client,
  required String userId,
  required EmbyItem item,
  required EmbyQualityPreset quality,
  void Function(String note)? onNote,
}) async {
  Future<EmbyPlaybackInfo> ask(
    EmbyQualityPreset preset, {
    bool burnBitmapSubtitles = false,
  }) => client.getPlaybackInfo(
    itemId: item.id,
    userId: userId,
    deviceProfile: EmbyDeviceProfileBuilder(
      burnBitmapSubtitles: burnBitmapSubtitles,
    ).build(maxStreamingBitrate: preset.maxStreamingBitrate),
    maxStreamingBitrate: preset.maxStreamingBitrate,
  );

  var info = await ask(quality);
  if (info.mediaSources.isEmpty) throw StateError('服务器没有给出可播放的版本');
  var source = info.mediaSources.first;
  var effective = quality;
  final defaultSubtitle = source.defaultSubtitleStream;
  EmbyMediaStream? subtitle = defaultSubtitle;

  // 能直放、而默认字幕是图形字幕时，才需要替它拿主意
  if (source.supportsDirectPlay &&
      defaultSubtitle != null &&
      !defaultSubtitle.isTextSubtitleStream) {
    final chosen = defaultSubtitle;
    final burnQuality = quality.isOriginal
        ? EmbyQualityPreset.high1080p
        : quality;
    final burned = await ask(burnQuality, burnBitmapSubtitles: true);
    if (burned.mediaSources.isEmpty) throw StateError('服务器没有给出可播放的版本');
    final burnedSource = burned.mediaSources.first;
    final wanted = burnedSubtitleOf(burnedSource);
    if (wanted == null) {
      // 按用户的字幕偏好不用显示这条字幕：照常直放
      onNote?.call(
        '默认字幕「${chosen.label}」是图形字幕，直放画不出来；'
        '按字幕偏好这台设备不用显示它，照常直放',
      );
      subtitle = null;
    } else {
      final text = textSubtitleIn(source, wanted.language);
      if (text != null) {
        onNote?.call(
          '默认字幕「${chosen.label}」是图形字幕，直放画不出来：'
          '换成文本字幕「${text.label}」直放',
        );
        subtitle = text;
      } else {
        info = burned;
        source = burnedSource;
        effective = burnQuality;
        subtitle = null;
        onNote?.call(
          '默认字幕「${chosen.label}」是图形字幕，直放画不出来，'
          '又没有${wanted.language ?? ''}的文本字幕可换：'
          '转码把字幕烧进画面（上限 ${burnQuality.label}）',
        );
      }
    }
  }

  if (!source.supportsDirectPlay) {
    // 转码时文本字幕不烧进画面，服务器另发给播放器自己显示（流信息里带取字幕的地址）；
    // 图形字幕已经烧进画面，不用管
    final delivered = source.defaultSubtitleStream;
    subtitle =
        delivered != null &&
            delivered.isTextSubtitleStream &&
            delivered.deliveryUrl != null
        ? delivered
        : null;
  }

  return (
    source: source,
    isTranscode: !source.supportsDirectPlay,
    quality: effective,
    playSessionId: info.playSessionId,
    subtitle: subtitle,
  );
}

/// 转码地址里服务器准备烧进画面的那条字幕；不转码或不烧字幕时为 null。
EmbyMediaStream? burnedSubtitleOf(EmbyMediaSource source) {
  if (source.supportsDirectPlay) return null;
  final url = source.transcodingUrl;
  if (url == null) return null;
  final query = Uri.parse(url).queryParameters;
  if (query['SubtitleMethod'] != 'Encode') return null;
  final index = int.tryParse(query['SubtitleStreamIndex'] ?? '');
  if (index == null || index < 0) return null;
  final matches = source.subtitleStreams.where((s) => s.index == index);
  return matches.isEmpty ? null : matches.first;
}

/// 同一种语言的文本字幕里挑一条（不要强制字幕）。
/// 没有这种语言的就返回 null——换一种语言的字幕不是用户要的，不如烧录原来的。
/// [language] 不明时取第一条文本字幕。
EmbyMediaStream? textSubtitleIn(EmbyMediaSource source, String? language) {
  final text = source.subtitleStreams
      .where((s) => s.isTextSubtitleStream && !s.isForced)
      .toList(growable: false);
  if (text.isEmpty) return null;
  if (language == null || language.isEmpty) return text.first;
  for (final stream in text) {
    if (stream.language == language) return stream;
  }
  return null;
}

/// 向服务器要播放安排，并顺手开始取回要由播放器自己加载的字幕。
Future<PlaybackRequest> requestPlayback({
  required EmbyClient client,
  required String userId,
  required EmbyItem item,
  required EmbyQualityPreset quality,
  required Dio dio,
  void Function(String note)? onNote,
}) async {
  final stopwatch = Stopwatch()..start();
  final plan = await planPlayback(
    client: client,
    userId: userId,
    item: item,
    quality: quality,
    onNote: onNote,
  );
  final directPlay = !plan.isTranscode;
  // 地址里带访问令牌，只打印路径与几个关键参数
  final uri = Uri.parse(
    _playbackUrl(
      client,
      itemId: item.id,
      source: plan.source,
      quality: plan.quality,
    ),
  );
  final shown = [
    for (final key in const [
      'Static',
      'VideoBitrate',
      'MaxWidth',
      'MaxHeight',
      'AudioStreamIndex',
      'SubtitleStreamIndex',
      'SubtitleMethod',
    ])
      if (uri.queryParameters[key] case final value?) '$key=$value',
  ].join(' ');
  onNote?.call(
    '播放「${item.name}」@${quality.label}：${directPlay ? '直放' : '转码'}'
    '（PlaybackInfo ${stopwatch.elapsedMilliseconds}ms）'
    ' ${uri.path}  $shown',
  );
  return PlaybackRequest(
    itemId: item.id,
    title: item.name,
    isTranscode: plan.isTranscode,
    source: plan.source,
    playSessionId: plan.playSessionId,
    quality: plan.quality,
    client: client,
    subtitle: plan.subtitle,
    externalSubtitle: _fetchExternalSubtitle(
      dio,
      client,
      plan.subtitle,
      isTranscode: plan.isTranscode,
      onNote: onNote,
    ),
  );
}

/// 需要的话，开始取回要由播放器自己加载的那条字幕；不需要取时给 null。
///
/// - 直放：只有外挂字幕文件要取，容器里的播放器自己能读。
/// - 转码：服务器把文本字幕另行交付，流信息里带着取字幕的地址。
///
/// 内容由这里取回，不让 mpv 自己去网络上拿：mpv 等字幕只等 5 秒，而服务器第一次准备
/// 一条字幕要把整部片读完（机械盘上实测 1080p 约 50 秒），之后才有缓存；客户端提前
/// 断开的话这次抽取就白做了。所以给足时间、不随播放页退出而取消。
Future<ExternalSubtitle?>? _fetchExternalSubtitle(
  Dio dio,
  EmbyClient client,
  EmbyMediaStream? stream, {
  required bool isTranscode,
  void Function(String note)? onNote,
}) {
  if (stream == null ||
      !stream.isTextSubtitleStream ||
      stream.deliveryUrl == null ||
      (!isTranscode && !stream.isExternal)) {
    return null;
  }
  return _downloadSubtitle(dio, client, stream, onNote: onNote);
}

/// 取一条字幕。取不到返回 null，不影响播放。
Future<ExternalSubtitle?> _downloadSubtitle(
  Dio dio,
  EmbyClient client,
  EmbyMediaStream stream, {
  void Function(String note)? onNote,
}) async {
  final stopwatch = Stopwatch()..start();
  try {
    final text = await dio.getUri<String>(
      client.resolve(stream.deliveryUrl!),
      options: Options(
        responseType: ResponseType.plain,
        sendTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(minutes: 10),
      ),
    );
    final subtitle = ExternalSubtitle(
      text: text.data ?? '',
      title: stream.label,
      extension: _subtitleExtension(stream.codec),
      language: stream.language,
    );
    onNote?.call(
      '外挂字幕「${subtitle.title}」已取回：'
      '${subtitle.text.length} 字符，${stopwatch.elapsedMilliseconds}ms',
    );
    return subtitle;
  } catch (e) {
    onNote?.call(
      '外挂字幕「${stream.label}」取回失败'
      '（${stopwatch.elapsedMilliseconds}ms）：${_shortError(e)}',
    );
    return null;
  }
}

String _subtitleExtension(String? codec) => switch (codec) {
  'ass' || 'ssa' => 'ass',
  'webvtt' => 'vtt',
  _ => 'srt',
};

/// 错误摘要：压成一行、截短、去掉地址里的令牌。
String _shortError(Object e) {
  final text = redactApiKeys(e.toString()).replaceAll(RegExp(r'\s+'), ' ');
  return text.length > 160 ? '${text.substring(0, 160)}…' : text;
}
