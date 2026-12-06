import 'package:flutter/foundation.dart' show immutable;

/// 画质档位 = 给服务器的总码率上限 + 转码时的分辨率上限。
///
/// Emby（实测 4.10.0.40）按「总码率」决定转码输出的基础宽度：
/// ≤ 1.2 Mbps → 640，1.5–2.75 Mbps → 720，3–3.75 Mbps → 1280，
/// 4 Mbps 以上 → 1920（片源码率低于上限时直接直放）。
/// 转码地址上的分辨率上限只能在这个基础上再往下限，提不上去。
/// 所以想要「720p / 4 Mbps」必须两样一起给：码率给够 4 Mbps，再用宽度上限压到 720p。
///
/// 上限一律用 `MaxWidth`，不用 `MaxHeight`：服务器对 1080p 及以下的片源不理会 `MaxHeight`
/// （1040p 的片限高 720 仍然输出 1920×1040），而 `MaxWidth` 对 1080p 和 4K 片源都生效。
@immutable
class EmbyQualityPreset {
  const EmbyQualityPreset({
    required this.id,
    required this.label,
    required this.maxStreamingBitrate,
    this.maxWidth,
  });

  /// 原画：码率上限开到足够大，服务器不会因为码率转码。
  static const EmbyQualityPreset original = EmbyQualityPreset(
    id: 'original',
    label: '原画',
    maxStreamingBitrate: 100000000,
  );

  /// 远程（手机）默认档。
  static const EmbyQualityPreset remote720p = EmbyQualityPreset(
    id: '720p',
    label: '720p',
    maxStreamingBitrate: 4000000,
    maxWidth: 1280,
  );

  /// 远程（电视）默认档。
  static const EmbyQualityPreset remote1080p = EmbyQualityPreset(
    id: '1080p',
    label: '1080p',
    maxStreamingBitrate: 8000000,
    maxWidth: 1920,
  );

  /// 局域网里够看的高档：1080p、16 Mbps。
  static const EmbyQualityPreset high1080p = EmbyQualityPreset(
    id: '1080p-plus',
    label: '1080p 高码率',
    maxStreamingBitrate: 16000000,
    maxWidth: 1920,
  );

  static const List<EmbyQualityPreset> remotePresets = [
    EmbyQualityPreset(
      id: '480p',
      label: '480p',
      maxStreamingBitrate: 1500000,
      maxWidth: 854,
    ),
    remote720p,
    remote1080p,
    high1080p,
  ];

  final String id;
  final String label;

  /// 总码率上限（bps），直接作为 `MaxStreamingBitrate` 发给服务器。
  final int maxStreamingBitrate;

  /// 转码输出允许的最大宽度（像素）；原画不限。
  final int? maxWidth;

  /// 是不是「原画」：不为码率转码，服务器直接给原文件。
  bool get isOriginal => maxStreamingBitrate >= original.maxStreamingBitrate;

  /// 需要转码时附加到服务器给的转码地址上的参数。
  Map<String, String> get transcodingQuery => {
    if (maxWidth != null) 'MaxWidth': '$maxWidth',
  };

  @override
  bool operator ==(Object other) =>
      other is EmbyQualityPreset &&
      other.id == id &&
      other.maxStreamingBitrate == maxStreamingBitrate &&
      other.maxWidth == maxWidth;

  @override
  int get hashCode => Object.hash(id, maxStreamingBitrate, maxWidth);

  @override
  String toString() => 'EmbyQualityPreset($label, $maxStreamingBitrate)';
}

/// 生成发给 Emby 的 `DeviceProfile`：告诉服务器这台设备能直放什么、转码要什么格式。
///
/// 底层播放器是 media_kit（libmpv + ffmpeg），解码能力覆盖 ffmpeg 的全部格式，
/// 所以直放声明得比较宽；真正需要服务器兜底的只有码率超出链路能力这一种情况。
///
/// 这里每一项都被真实服务器的行为教训过，改动前先看 `device_profile_test.dart`：
/// - `Condition` 的合法值是 `LessThanEqual`。写成 `LessThanEq` 不会报错，
///   而是被当成 `Equals`：「HEVC 位深 ≤ 10」变成「位深 = 10」，8-bit HEVC 全部被转码。
/// - 容器名要用服务器上报的名字：`.ts` 在服务器那里叫 `mpegts`，不是 `ts`。
/// - `ProfileCondition` 的属性名大小写必须和 Emby 一致（`VideoBitDepth`，不是 `VideoBitdepth`），
///   写错会被判定为不支持而无谓转码。
/// - 如果允许 H.264 10-bit，服务器会给转码流加上 `h264-videobitdepth=10`，而手机和电视的
///   硬解普遍不支持 H.264 10-bit，所以直放和转码都只声明 8-bit 的 H.264。
/// - 图形字幕（PGS）有两种声明，按需要选（[EmbyDeviceProfileBuilder.burnBitmapSubtitles]）。
///   默认先声明 `Embed`：这类影片能直放就直放。只声明 `Encode` 的话，服务器认为这台设备
///   显示不了图形字幕，默认字幕是 PGS 的影片即使选「原画」也会被整部转码来烧字幕，而且
///   码率上限照给到上百 Mbps、不限宽度（实测 4K 原盘 68 Mbps 的片会被转成 99.6 Mbps、3840 宽）。
@immutable
class EmbyDeviceProfileBuilder {
  const EmbyDeviceProfileBuilder({
    this.maxAudioChannels = 2,
    this.burnBitmapSubtitles = false,
  });

  /// 转码时输出的声道数。手机和电视都是自带音箱，立体声足够，还能省码率。
  final int maxAudioChannels;

  /// 按「这台设备显示不了图形字幕」来声明：图形字幕只声明烧录（`Encode`）。
  /// 默认（false）先声明可以内嵌在容器里（`Embed`），这类影片能直放就直放。
  ///
  /// 这台手机的播放器在直放时确实画不出图形字幕；但两种声明各有用处，播放前会各问一次
  /// 服务器（见 `planPlayback`），所以做成开关而不是写死。
  final bool burnBitmapSubtitles;

  static const List<String> directPlayContainers = [
    'mkv',
    'mp4',
    'm4v',
    'mov',
    'mpegts',
    'ts',
    'm2ts',
    'webm',
  ];
  static const List<String> directPlayVideoCodecs = [
    'h264',
    'hevc',
    'vp9',
    'av1',
  ];
  static const List<String> directPlayAudioCodecs = [
    'aac',
    'mp3',
    'mp2',
    'ac3',
    'eac3',
    'dts',
    'dts-hd',
    'truehd',
    'flac',
    'opus',
    'vorbis',
    'pcm',
  ];

  /// `Condition` 字段的合法取值（Emby 的 `ProfileConditionType`）。
  static const Set<String> validConditionTypes = {
    'Equals',
    'NotEquals',
    'LessThanEqual',
    'GreaterThanEqual',
    'EqualsAny',
    'NotEqualsAny',
  };

  Map<String, Object?> build({required int maxStreamingBitrate}) => {
    'Name': 'EmbyPlayer Android',
    'MaxStreamingBitrate': maxStreamingBitrate,
    'MaxStaticBitrate': EmbyQualityPreset.original.maxStreamingBitrate,
    'DirectPlayProfiles': [
      {
        'Container': directPlayContainers.join(','),
        'Type': 'Video',
        'VideoCodec': directPlayVideoCodecs.join(','),
        'AudioCodec': directPlayAudioCodecs.join(','),
      },
    ],
    'TranscodingProfiles': [
      {
        'Container': 'ts',
        'Type': 'Video',
        'VideoCodec': 'h264',
        'AudioCodec': 'aac',
        'Context': 'Streaming',
        'Protocol': 'hls',
        'MaxAudioChannels': maxAudioChannels,
        'MinSegments': 1,
        'SegmentLength': 3,
      },
    ],
    'SubtitleProfiles': [
      // 文本字幕尽量按「外挂」交付：播放器自己渲染，切换字幕不用重启转码
      {'Format': 'srt', 'Method': 'External'},
      {'Format': 'subrip', 'Method': 'External'},
      {'Format': 'ass', 'Method': 'External'},
      {'Format': 'ssa', 'Method': 'External'},
      // 图形字幕（PGS）转不成文本：能内嵌就留在容器里（Embed），转码时烧进画面（Encode）。
      // 按「显示不了图形字幕」来声明时不给 Embed，服务器就会为了烧字幕去转码。
      if (!burnBitmapSubtitles) ...[
        {'Format': 'pgssub', 'Method': 'Embed'},
        {'Format': 'pgs', 'Method': 'Embed'},
      ],
      {'Format': 'pgssub', 'Method': 'Encode'},
      {'Format': 'pgs', 'Method': 'Encode'},
    ],
    'CodecProfiles': [
      {
        'Type': 'Video',
        'Codec': 'h264',
        'Conditions': [
          {
            'Condition': 'LessThanEqual',
            'Property': 'VideoBitDepth',
            'Value': '8',
          },
        ],
      },
      {
        'Type': 'Video',
        'Codec': 'hevc',
        'Conditions': [
          {
            'Condition': 'LessThanEqual',
            'Property': 'VideoBitDepth',
            'Value': '10',
          },
        ],
      },
    ],
  };
}
