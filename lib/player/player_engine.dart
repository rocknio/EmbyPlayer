/// 播放器内核：media_kit（libmpv）的薄封装。
///
/// 移植自云序 OpenListPlayer 的 `player_backend.dart`（去掉 iOS 分支），保留了那批
/// 真机验证过的 Android 规避配置。与数据源无关：调用方给一个 URL，它负责出画面和声音。
library;

import 'dart:io';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';

/// 将 HTTP 请求头格式化为 mpv `http-header-fields` 属性字符串（CRLF 分隔，过滤非法控制字符）。
String formatMpvHttpHeaders(Map<String, String> headers) {
  if (headers.isEmpty) return '';
  return headers.entries
      .map((e) {
        final k = e.key.replaceAll(RegExp(r'[\r\n]'), '').trim();
        final v = e.value.replaceAll(RegExp(r'[\r\n]'), '').trim();
        return (k.isEmpty || v.isEmpty) ? '' : '$k: $v';
      })
      .where((line) => line.isNotEmpty)
      .join('\r\n');
}

class PlayerEngine {
  PlayerEngine({int initialBufferBytes = 160 * 1024 * 1024}) {
    _player = Player(
      configuration: PlayerConfiguration(
        bufferSize: initialBufferBytes,
        osc: false,
        logLevel: MPVLogLevel.warn,
      ),
    );
    _videoController = VideoController(_player, configuration: _videoConfig());
  }

  late final Player _player;
  late final VideoController _videoController;

  /// 当前主媒体的 HTTP 请求头，加载外挂字幕后要恢复回去。
  Map<String, String> _mediaHeaders = const {};

  /// 挂载过的外挂字幕临时文件，释放时清理。
  final List<File> _subtitleFiles = [];

  Player get player => _player;
  VideoController get videoController => _videoController;

  /// 平台相关的视频输出配置。
  ///
  /// Android（HyperOS / Android 16 + mt6878 Mali）：`vo=gpu` 不出帧——mpv 自建 EGL 上下文
  /// 渲染到 SurfaceTexture 在该设备上静默失败。`mediacodec_embed` 让 MediaCodec 硬解直接
  /// 渲染进 Surface，mpv 完全不碰 GL。
  static VideoControllerConfiguration _videoConfig() {
    if (Platform.isAndroid) {
      return const VideoControllerConfiguration(
        vo: 'mediacodec_embed',
        hwdec: 'mediacodec',
      );
    }
    return const VideoControllerConfiguration();
  }

  /// 缓冲档位、网络超时与平台音频输出。
  Future<void> applyBufferProfile({
    required int readaheadSecs,
    required int bufferBytes,
    Duration networkTimeout = const Duration(seconds: 60),
  }) async {
    final np = _player.platform;
    if (np is! NativePlayer) return;
    // media_kit 默认把 mpv 的 network-timeout 设成 5 秒。家里的服务器闲置后要先唤醒硬盘
    // （约 8 秒），打开直放流、等转码出首段都会超过 5 秒而失败（实测直放直接打不开）。
    await np.setProperty('network-timeout', '${networkTimeout.inSeconds}');
    await np.setProperty('demuxer-readahead-secs', '$readaheadSecs');
    await np.setProperty('demuxer-max-bytes', '$bufferBytes');
    if (Platform.isAndroid) {
      // media_kit 默认 ao=opensles 在部分 Android 16 设备上会让 mpv core 线程 SIGSEGV，
      // 改用 Android 原生 AudioTrack 输出
      await np.setProperty('ao', 'audiotrack');
    }
  }

  Future<void> open(
    String url, {
    Map<String, String> headers = const {},
    Duration? start,
    bool play = true,
  }) async {
    _mediaHeaders = Map.unmodifiable(headers);
    final np = _player.platform;
    if (np is NativePlayer) {
      await np.setProperty(
        'http-header-fields',
        formatMpvHttpHeaders(_mediaHeaders),
      );
    }
    await _player.open(
      Media(url, httpHeaders: _mediaHeaders, start: start),
      play: play,
    );
  }

  /// 加载不在容器里的外挂字幕（Emby 的独立字幕文件）。
  Future<void> addExternalSubtitle(
    String url,
    String title, {
    String language = 'und',
    Map<String, String> headers = const {},
  }) async {
    final np = _player.platform;
    if (np is! NativePlayer) return;
    await np.setProperty('http-header-fields', formatMpvHttpHeaders(headers));
    try {
      await np.command(['sub-add', url, 'select', title, language]);
    } finally {
      // 恢复主媒体的请求头，保证主媒体 seek 时发起的 Range 重连仍然带正确的头
      await np.setProperty(
        'http-header-fields',
        formatMpvHttpHeaders(_mediaHeaders),
      );
    }
  }

  /// 把一段字幕文本落成临时文件后挂载并选中。
  ///
  /// 不让 mpv 自己去网络上取字幕：mpv 打开外部字幕只等约 5 秒，而服务器准备一条字幕
  /// 可能更久；由调用方先把内容取回来再交给播放器。
  Future<void> addExternalSubtitleText(
    String text,
    String title, {
    String language = 'und',
    String extension = 'srt',
  }) async {
    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}${Platform.pathSeparator}'
      'subtitle_${DateTime.now().microsecondsSinceEpoch}.$extension',
    );
    await file.writeAsString(text, flush: true);
    _subtitleFiles.add(file);
    await addExternalSubtitle(file.path, title, language: language);
    // 新加的轨序号最大，重名时取最后一条
    await selectSubtitleWhenReady((tracks) {
      SubtitleTrack? added;
      for (final track in tracks) {
        if (track.title == title && track.language == language) added = track;
      }
      return added;
    });
  }

  /// 等到字幕轨列表里出现想选的那条就选中它，返回选中的轨；2 秒内没等到返回 null。
  ///
  /// 刚打开媒体或刚 `sub-add` 时轨道列表不是马上就有；而且这两件事之后 mpv 都不一定
  /// 按默认规则选字幕（`sub-add` 的 select 标志在主文件还在加载时不生效，直放时也不会
  /// 自己选容器里标为默认的那条），所以字幕轨一律显式选。
  /// 注意 media_kit 会在列表开头放两条合成的轨（序号 `auto` / `no`），按需滤掉。
  Future<SubtitleTrack?> selectSubtitleWhenReady(
    SubtitleTrack? Function(List<SubtitleTrack> tracks) pick,
  ) async {
    for (var attempt = 0; attempt < 40; attempt++) {
      final track = pick(_player.state.tracks.subtitle);
      if (track != null) {
        await _player.setSubtitleTrack(track);
        return track;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return null;
  }

  Future<void> dispose() async {
    for (final file in _subtitleFiles) {
      try {
        await file.delete();
      } on FileSystemException {
        // 临时文件删不掉不影响使用
      }
    }
    await _player.dispose();
  }
}
