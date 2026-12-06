import 'dart:async';

import 'package:embyplayer/core/connection/home_link.dart';
import 'package:embyplayer/core/connection/node_manager.dart';
import 'package:embyplayer/core/emby/transcode_guard.dart';
import 'package:embyplayer/core/redact.dart';
import 'package:embyplayer/player/player_engine.dart';
import 'package:embyplayer/providers.dart';
import 'package:embyplayer/playback/playback_request.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// 一条可点的轨道选项。
typedef _TrackOption = ({String id, String label, VoidCallback onTap});

/// 播放测试页：一个 URL 进去，能出画面出声音，能看轨道与解码参数、切轨、调倍速。
///
/// 播放期间订阅链路变化：从局域网切到隧道（或者反过来）时地址就变了，要换地址重开并
/// 回到原来的进度。这是连接层对播放器的要求，正式播放器也照这个契约来。
class PlayerTestPage extends ConsumerStatefulWidget {
  const PlayerTestPage({super.key, required this.request});

  final PlaybackRequest request;

  @override
  ConsumerState<PlayerTestPage> createState() => _PlayerTestPageState();
}

class _PlayerTestPageState extends ConsumerState<PlayerTestPage>
    with WidgetsBindingObserver {
  late final PlayerEngine _engine = PlayerEngine();
  final List<StreamSubscription<void>> _subscriptions = [];

  bool _fullscreen = false;
  bool _playing = false;
  bool _buffering = false;
  bool _completed = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _buffer = Duration.zero;
  Tracks _tracks = const Tracks();
  VideoParams _video = const VideoParams();
  String _error = '';
  double _rate = 1;
  Timer? _statsTimer;
  Timer? _probeTimer;

  /// 兜底：万一没来得及正常关闭（调试断开、脚本被杀），到点自己关掉以停转码。
  Timer? _closeTimer;

  /// 播放期间拿着它让节点在后台也不停、链路不主动切回局域网。
  final Object _hold = Object();
  StreamSubscription<LinkState>? _linkSub;

  /// 接到链路的那一刻记下这几个对象：退出播放页时还要用它们，
  /// 而 dispose() 里 `ref` 已经不能用了。
  HomeLink? _link;
  NodeManager? _nodeManager;
  TranscodeGuard? _guard;

  /// 当前在用的地址；链路切换后从这里对比出来。
  late Uri _base = widget.request.client.baseUrl;
  ExternalSubtitle? _external;
  String? _audioId;

  bool get _isTranscode => widget.request.isTranscode;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final streams = _engine.player.stream;
    _listen(streams.playing, (bool v) => _playing = v);
    _listen(streams.buffering, (bool v) => _buffering = v);
    _listen(streams.completed, (bool v) => _completed = v);
    _listen(streams.position, (Duration v) => _position = v);
    _listen(streams.duration, (Duration v) => _duration = v);
    _listen(streams.buffer, (Duration v) => _buffer = v);
    _listen(streams.tracks, (Tracks v) {
      if (v.audio.length != _tracks.audio.length ||
          v.subtitle.length != _tracks.subtitle.length) {
        debugPrint(
          '[player] tracks: audio=${v.audio.length} '
          'subtitle=${v.subtitle.length} '
          '${v.subtitle.map((s) => '[${s.id}] ${s.language ?? '?'} ${s.title ?? ''}').join('; ')}',
        );
      }
      _tracks = v;
    });
    _listen(streams.videoParams, (VideoParams v) {
      if (v.w != _video.w ||
          v.h != _video.h ||
          v.pixelformat != _video.pixelformat) {
        debugPrint(
          '[player] video: ${v.w}x${v.h} pixfmt=${v.pixelformat} '
          'matrix=${v.colormatrix} primaries=${v.primaries} gamma=${v.gamma} '
          'levels=${v.colorlevels} light=${v.light} sigPeak=${v.sigPeak}',
        );
      }
      _video = v;
    });
    _listen(streams.error, (String v) {
      // 播放器的错误信息里直接带着含访问令牌的地址，显示与打日志前都要脱敏
      _error = redactApiKeys(v);
      debugPrint('[player] error: $_error');
    });
    // 每 2 秒往日志里打一行状态，方便在电脑上用 adb logcat 观察播放情况
    _statsTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      unawaited(_readDrops());
      if (mounted) debugPrint('[player] $_stats');
    });
    unawaited(_start());
  }

  /// 丢帧累计数（解码器 / 播放调度 / 显示端），用来判断硬解跟不跟得上。
  String _drops = '-';

  Future<void> _readDrops() async {
    final np = _engine.player.platform;
    if (np is! NativePlayer) return;
    final values = await Future.wait([
      np.getProperty('decoder-frame-drop-count'),
      np.getProperty('frame-drop-count'),
      np.getProperty('vo-drop-frame-count'),
    ]);
    if (!mounted || _shutDown) return;
    _drops = values.join('/');
  }

  String get _stats {
    final track = _engine.player.state.track;
    return 'pos=${_position.inSeconds}s dur=${_duration.inSeconds}s '
        'buf=${_buffer.inSeconds}s playing=$_playing buffering=$_buffering '
        'video=${_video.w}x${_video.h} drop=$_drops '
        'audio=${_tracks.audio.length} subtitle=${_tracks.subtitle.length} '
        'selAudio=${track.audio.id} selSub=${track.subtitle.id} '
        'error=${_error.isEmpty ? '-' : _error}';
  }

  Future<void> _start() async {
    await _engine.applyBufferProfile(
      readaheadSecs: 60,
      bufferBytes: 160 * 1024 * 1024,
    );
    await _engine.open(widget.request.url);
    _attachToLink();
    final subtitle = widget.request.externalSubtitle;
    if (subtitle != null) {
      // 服务器第一次准备这条字幕可能很慢（磁盘唤醒、内嵌字幕首次要整部读完），画面不能等它：
      // 先播，取回来再挂上。
      unawaited(_attachSubtitle(subtitle));
    } else if (!widget.request.isTranscode) {
      // 要显示的字幕在容器里：按序号选
      unawaited(_selectSubtitle());
    }
    _probeTimer = Timer(const Duration(seconds: 15), _probeConcurrentRequests);
    _closeTimer = Timer(
      const Duration(minutes: 10),
      () => _leave('验证页播放满 10 分钟'),
    );
  }

  /// 把链路、节点和转码标记接到这次播放上。验证页的自动流程里链路没启动，这里等于没接。
  void _attachToLink() {
    // 起播前页面就没了的话，什么都不占，免得占下了没人释放
    if (_shutDown) return;
    final link = ref.read(homeLinkProvider.notifier);
    _link = link.link;
    _nodeManager = ref.read(nodeManagerProvider.notifier).manager;
    _guard = ref.read(transcodeGuardProvider);
    _nodeManager?.keepAlive(_hold);
    link.pin(_hold);
    if (_isTranscode) {
      unawaited(_guard?.markStarted());
    }
    _linkSub = _link?.changes.listen(_onLinkChanged);
  }

  void _onLinkChanged(LinkState state) {
    final base = state.base;
    if (!state.isOnline || base == null || base == _base) return;
    unawaited(_reopenAt(base));
  }

  /// 换一条链路接着播：从刚才的进度往前退几秒重开，再把字幕、音轨选回去。
  Future<void> _reopenAt(Uri base) async {
    if (_shutDown) return;
    _audioId = _engine.player.state.track.audio.id;
    final resume = _position > const Duration(seconds: 4)
        ? _position - const Duration(seconds: 3)
        : null;
    debugPrint('[player] 链路变了：$base，从 ${_position.inSeconds}s 接着播');
    if (mounted) {
      setState(() {
        _error = '';
        _base = base;
      });
    }
    await _engine.open(widget.request.urlFor(base), start: resume);
    if (_shutDown) return;
    final external = _external;
    if (external != null) {
      await _engine.addExternalSubtitleText(
        external.text,
        external.title,
        language: external.language ?? 'und',
        extension: external.extension,
      );
    } else if (widget.request.externalSubtitle == null && !_isTranscode) {
      // 字幕还在取的话，取回来会自己挂上
      await _selectSubtitle();
    }
    final audioId = _audioId;
    if (audioId == null || audioId == 'auto' || audioId == 'no') return;
    for (var attempt = 0; attempt < 40; attempt++) {
      final tracks = _engine.player.state.tracks.audio;
      for (final track in tracks) {
        if (track.id == audioId) {
          await _engine.player.setAudioTrack(track);
          return;
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// 直放时 mpv 不会自己选中容器里标为默认的字幕轨（实测 selSub 一直是 auto），
  /// 这里按请求里指定的那条字幕（[PlaybackRequest.subtitle]）在容器里排第几条内嵌字幕去选：
  /// 容器里内嵌字幕轨的顺序与服务器给出的一致。
  /// 外挂字幕文件不在容器里，由 [PlaybackRequest.externalSubtitle] 另外挂上。
  Future<void> _selectSubtitle() async {
    final stream = widget.request.subtitle;
    if (stream == null || stream.isExternal || !stream.isTextSubtitleStream) {
      return;
    }
    final streams = widget.request.source.subtitleStreams
        .where((s) => !s.isExternal)
        .toList();
    final wanted = streams.indexOf(stream);
    if (wanted < 0) return;
    // 列表开头有 media_kit 放的两条合成轨（序号 auto / no），只看真正的轨
    final track = await _engine.selectSubtitleWhenReady((tracks) {
      final real = tracks.where((t) => int.tryParse(t.id) != null).toList();
      return real.length > wanted ? real[wanted] : null;
    });
    debugPrint(
      '[player] 字幕：服务器 #${stream.index} ${stream.label} → '
      '${track == null ? '没等到轨' : '[${track.id}] ${track.language} ${track.title}'}',
    );
  }

  Future<void> _attachSubtitle(Future<ExternalSubtitle?> subtitle) async {
    final stopwatch = Stopwatch()..start();
    final external = await subtitle;
    if (external == null) return;
    _external = external;
    if (!mounted || _shutDown) return;
    debugPrint(
      '[player] 挂载外挂字幕：${external.title}（.${external.extension}，'
      '取回用了 ${stopwatch.elapsedMilliseconds}ms）',
    );
    await _engine.addExternalSubtitleText(
      external.text,
      external.title,
      language: external.language ?? 'und',
      extension: external.extension,
    );
  }

  bool _shutDown = false;

  /// 停转码并释放播放器。切到后台的当下就要做，不能等 dispose()：后台里 Flutter 不出帧，
  /// 路由的退出动画走不完，dispose 可能一直不来（实测）；而且进程随后会被冻结，
  /// 停转码的请求晚一步就发不出去了。
  void _shutdown() {
    if (_shutDown) return;
    _shutDown = true;
    _statsTimer?.cancel();
    _probeTimer?.cancel();
    _closeTimer?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    // 转码任务在服务器上不会因为播放器离开而停止，要显式结束
    if (_isTranscode) {
      unawaited(
        widget.request.client
            .stopActiveEncodings()
            // 服务器确认停了才抹掉「可能有没停的转码」的标记
            .then((_) => _guard?.markStopped())
            .catchError((Object e) {
              debugPrint('[player] stopActiveEncodings failed: $e');
            }),
      );
    }
    unawaited(_engine.dispose());
    unawaited(_restoreSystemUi());
    // 释放对链路和节点的占用；nodeManager 可能还没被创建过（验证页的自动流程）
    _link?.unpin(_hold);
    _nodeManager?.release(_hold);
    unawaited(_linkSub?.cancel());
  }

  /// 退出播放页。离开时才会通知服务器结束转码——不停的话服务器会把整部片转完
  /// （实测一部 1080p 约占 13 分钟 CPU、1.3 GB 临时分片）。
  void _leave(String reason) {
    debugPrint('[player] 关闭播放页：$reason');
    _shutdown();
    if (!mounted) return;
    Navigator.of(context).maybePop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 切到后台或锁屏后没人看了，马上停掉服务器上的转码
    if (state == AppLifecycleState.paused) _leave('切到后台或锁屏');
  }

  /// 播放进行中，经同一个地址并发发几个小请求：看隧道在持续传流时还能不能新建连接
  /// （字幕、海报图都要靠这个）。
  Future<void> _probeConcurrentRequests() async {
    final client = widget.request.client;
    final host = Uri.tryParse(widget.request.url)?.authority ?? '?';
    final results = await Future.wait([
      for (var i = 0; i < 3; i++) _timed(client.getPublicSystemInfo),
    ]);
    debugPrint('[player] 并发探测（$host，播放中）：${results.join('  ')}');
  }

  Future<String> _timed(Future<Object?> Function() run) async {
    final stopwatch = Stopwatch()..start();
    try {
      await run();
      return '成功 ${stopwatch.elapsedMilliseconds}ms';
    } catch (e) {
      final text = redactApiKeys(e.toString()).replaceAll(RegExp(r'\s+'), ' ');
      return '失败 ${stopwatch.elapsedMilliseconds}ms '
          '${text.length > 120 ? text.substring(0, 120) : text}';
    }
  }

  void _listen<T>(Stream<T> stream, void Function(T value) onUpdate) {
    _subscriptions.add(
      stream.listen((value) {
        if (!mounted) return;
        onUpdate(value);
        setState(() {});
      }),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _shutdown();
    super.dispose();
  }

  Future<void> _restoreSystemUi() async {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  Future<void> _toggleFullscreen() async {
    final next = !_fullscreen;
    setState(() => _fullscreen = next);
    if (next) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      await _restoreSystemUi();
    }
  }

  @override
  Widget build(BuildContext context) {
    final video = AspectRatio(
      aspectRatio: 16 / 9,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Video(controller: _engine.videoController, controls: NoVideoControls),
          if (_buffering) const CircularProgressIndicator(),
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                '播放出错：$_error',
                style: const TextStyle(color: Colors.white),
                textAlign: TextAlign.center,
              ),
            ),
        ],
      ),
    );
    if (_fullscreen) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _toggleFullscreen();
          },
          child: Column(
            children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _engine.player.playOrPause,
                  child: Center(
                    child: SizedBox(
                      width: MediaQuery.sizeOf(context).width,
                      child: Stack(
                        alignment: Alignment.topLeft,
                        children: [
                          video,
                          Positioned(
                            top: 8,
                            left: 8,
                            child: IconButton(
                              icon: const Icon(
                                Icons.fullscreen_exit,
                                color: Colors.white70,
                              ),
                              tooltip: '退出全屏',
                              onPressed: _toggleFullscreen,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              _controls(dark: true),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(widget.request.title, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            icon: const Icon(Icons.fullscreen),
            tooltip: '全屏',
            onPressed: _toggleFullscreen,
          ),
        ],
      ),
      body: ListView(children: [video, _controls(dark: false), _buildInfo()]),
    );
  }

  Widget _controls({required bool dark}) {
    final durationMs = _duration.inMilliseconds.toDouble();
    final positionMs = _position.inMilliseconds
        .clamp(0, _duration.inMilliseconds)
        .toDouble();
    final ready = durationMs > 0;
    final foreground = dark ? Colors.white : null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                color: foreground,
                tooltip: _playing ? '暂停' : '播放',
                onPressed: _engine.player.playOrPause,
              ),
              IconButton(
                icon: const Icon(Icons.replay_10),
                color: foreground,
                tooltip: '后退 10 秒',
                onPressed: () => _engine.player.seek(
                  _position - const Duration(seconds: 10),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.forward_10),
                color: foreground,
                tooltip: '前进 10 秒',
                onPressed: () => _engine.player.seek(
                  _position + const Duration(seconds: 10),
                ),
              ),
              const Spacer(),
              Text(
                '${_format(_position)} / ${_format(_duration)}',
                style: TextStyle(color: foreground, fontSize: 12),
              ),
            ],
          ),
          if (!_fullscreen)
            Slider(
              max: ready ? durationMs : 1,
              value: ready ? positionMs : 0,
              onChanged: ready
                  ? (v) =>
                        _engine.player.seek(Duration(milliseconds: v.round()))
                  : null,
            ),
          Wrap(
            spacing: 6,
            children: [
              for (final rate in const [0.75, 1.0, 1.25, 1.5, 2.0])
                ChoiceChip(
                  label: Text('$rate×'),
                  selected: _rate == rate,
                  onSelected: (_) {
                    _engine.player.setRate(rate);
                    setState(() => _rate = rate);
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInfo() {
    final request = widget.request;
    final source = request.source;
    final video = _video;
    final selectedAudio = _engine.player.state.track.audio.id;
    final selectedSubtitle = _engine.player.state.track.subtitle.id;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            request.isTranscode
                ? '转码（${request.quality.label}）'
                : '直放（${request.quality.label}）',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          _line('源：${source.videoSummary}'),
          _line(
            '解码输出：${video.w}×${video.h}  显示 ${video.dw}×${video.dh}  ${video.pixelformat}',
          ),
          _line(
            '色彩：matrix=${video.colormatrix} primaries=${video.primaries} gamma=${video.gamma} '
            'levels=${video.colorlevels} light=${video.light} sigPeak=${video.sigPeak}',
          ),
          _line(
            '已完成：$_completed   缓冲到：${_format(_buffer)}   出错：${_error.isEmpty ? '无' : _error}',
          ),
          const SizedBox(height: 12),
          _trackList(
            title: '音轨（${_tracks.audio.length}）',
            selectedId: selectedAudio,
            options: [
              for (final t in _tracks.audio)
                (
                  id: t.id,
                  label: _trackLabel(t.language, t.title),
                  onTap: () => _engine.player.setAudioTrack(t),
                ),
            ],
          ),
          _trackList(
            title: '字幕（${_tracks.subtitle.length}）',
            selectedId: selectedSubtitle,
            options: [
              (
                id: 'no',
                label: '关闭字幕',
                onTap: () =>
                    _engine.player.setSubtitleTrack(SubtitleTrack.no()),
              ),
              for (final t in _tracks.subtitle)
                (
                  id: t.id,
                  label: _trackLabel(t.language, t.title),
                  onTap: () => _engine.player.setSubtitleTrack(t),
                ),
            ],
          ),
          if (request.isTranscode)
            _line('离开本页时会通知服务器结束转码（烧录字幕轨：${source.transcodingSubtitles}）'),
        ],
      ),
    );
  }

  static String _trackLabel(String? language, String? title) => [
    language,
    title,
  ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');

  Widget _trackList({
    required String title,
    required String selectedId,
    required List<_TrackOption> options,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        for (final option in options)
          InkWell(
            onTap: option.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                '${option.id == selectedId ? '▶ ' : '　'}${option.label}  [${option.id}]',
                style: TextStyle(
                  color: option.id == selectedId
                      ? Colors.white
                      : Colors.white70,
                  fontSize: 12,
                ),
              ),
            ),
          ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _line(String text) => Text(
    text,
    style: const TextStyle(
      color: Colors.white70,
      fontFamily: 'monospace',
      fontSize: 11,
    ),
  );

  static String _format(Duration value) {
    final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    final hours = value.inHours;
    return '${hours > 0 ? '$hours:' : ''}$minutes:$seconds';
  }
}
