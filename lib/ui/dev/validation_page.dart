import 'dart:async';

import 'package:embyplayer/core/emby/device_profile.dart';
import 'package:embyplayer/core/emby/emby_models.dart';
import 'package:embyplayer/ui/dev/lab_launch.dart';
import 'package:embyplayer/ui/dev/player_test_page.dart';
import 'package:embyplayer/ui/dev/validation_lab.dart';
import 'package:flutter/material.dart';

/// M0 技术验证页：分步验证「局域网发现 → 内嵌节点 → 隧道 → Emby → 播放」。
class ValidationPage extends StatefulWidget {
  const ValidationPage({super.key});

  @override
  State<ValidationPage> createState() => _ValidationPageState();
}

class _ValidationPageState extends State<ValidationPage> {
  final ValidationLab _lab = ValidationLab();
  final LabLaunch _launch = LabLaunch();
  StreamSubscription<Map<String, Object?>>? _launchSub;
  Map<String, Object?> _launchArgs = const {};

  /// 上一次执行过的场景；同一个场景不重复执行。
  String? _lastScenario;
  EmbyItem? _selected;

  static const List<EmbyQualityPreset> _presets = [
    EmbyQualityPreset.original,
    ...EmbyQualityPreset.remotePresets,
  ];

  /// 构建时用 `--dart-define` 注入的默认自动流程；运行时可以用 adb 启动参数覆盖
  /// （见 [LabLaunch]），不必为了换场景重新构建。
  ///
  /// - `LAB_AUTO`：逗号分隔的步骤，例如 `node,tunnel,login` 或 `lan,lanlogin`
  /// - `LAB_AUTO_PLAY_INDEX` / `LAB_AUTO_PLAY_QUALITY`：登录后自动播放片单里的第几部、用什么画质
  static const String _autoRun = String.fromEnvironment('LAB_AUTO');
  static const int _autoPlayIndex = int.fromEnvironment(
    'LAB_AUTO_PLAY_INDEX',
    defaultValue: -1,
  );
  static const String _autoPlayQuality = String.fromEnvironment(
    'LAB_AUTO_PLAY_QUALITY',
    defaultValue: 'original',
  );

  String _argString(String key) => switch (_launchArgs[key]) {
    final String value when value.isNotEmpty => value,
    _ => '',
  };

  List<String> get _steps {
    final fromArgs = _argString('lab_auto');
    return (fromArgs.isEmpty ? _autoRun : fromArgs)
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  int get _playIndex => switch (_launchArgs['lab_play_index']) {
    final int index when index >= 0 => index,
    _ => _autoPlayIndex,
  };

  String get _playQuality {
    final fromArgs = _argString('lab_play_quality');
    return fromArgs.isEmpty ? _autoPlayQuality : fromArgs;
  }

  @override
  void initState() {
    super.initState();
    _launch.listen();
    _launchSub = _launch.args.listen(_onLaunchArgs);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _onLaunchArgs(await _launch.read());
    });
  }

  void _onLaunchArgs(Map<String, Object?> args) {
    _launchArgs = args;
    final steps = _steps;
    final index = _playIndex;
    if (steps.isEmpty && index < 0) return;
    final scenario = '$steps|$index|$_playQuality';
    if (scenario == _lastScenario) return;
    _lastScenario = scenario;
    unawaited(_autorun());
  }

  Future<void> _autorun() async {
    // 上一个场景的播放页如果还开着先关掉：关闭时会通知服务器结束转码，
    // 等它完全退出（步骤不再处于执行中）再开始新的场景。
    if (mounted) {
      Navigator.of(
        context,
        rootNavigator: true,
      ).popUntil((route) => route.isFirst);
    }
    var waited = 0;
    while (_lab.busy && waited < 100) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      waited++;
    }
    final steps = _steps;
    debugPrint('[lab] 自动流程：$steps');
    for (final step in steps) {
      switch (step) {
        case 'lan':
          await _lab.discoverLan();
        case 'stopnode':
          await _lab.stopNode();
        case 'node':
          await _lab.startNode();
        case 'tunnel':
          _lab.setUseTunnel(true);
          await _lab.waitTunnel();
        case 'login':
          await _lab.login();
        case 'lanlogin':
          _lab.setUseTunnel(false);
          await _lab.login();
        default:
          debugPrint('[lab] 未知步骤：$step');
      }
    }
    final index = _playIndex;
    if (index < 0) return;
    if (index >= _lab.movies.length) {
      debugPrint('[lab] 片单只有 ${_lab.movies.length} 部，无法自动播放第 $index 部');
      return;
    }
    setState(() => _selected = _lab.movies[index]);
    final quality = _presets.firstWhere(
      (p) => p.id == _playQuality,
      orElse: () => EmbyQualityPreset.original,
    );
    await _play(quality);
  }

  @override
  void dispose() {
    _launchSub?.cancel();
    _launch.dispose();
    _lab.dispose();
    super.dispose();
  }

  Future<void> _play(EmbyQualityPreset quality) async {
    final item = _selected;
    if (item == null) return;
    await _lab.run(() async {
      final request = await _lab.preparePlayback(item, quality);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlayerTestPage(request: request),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('技术验证')),
      body: ListenableBuilder(
        listenable: _lab,
        builder: (context, _) {
          final lab = _lab;
          final enabled = !lab.busy;
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              if (lab.busy) const LinearProgressIndicator(minHeight: 2),
              if (lab.error != null) _errorCard(lab.error!),
              _section(
                context,
                title: '1. 局域网发现',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: _button(
                        '发现局域网 Emby',
                        enabled ? lab.discoverLan : null,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _mono(
                      lab.lanServer == null
                          ? '未发现'
                          : '${lab.lanServer!.name}  ${lab.lanServer!.base}  v${lab.lanInfo?.version ?? '?'}',
                    ),
                  ],
                ),
              ),
              _section(
                context,
                title: '2. 内嵌 OpenP2P 节点',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        _button('启动节点', enabled ? lab.startNode : null),
                        _button('停止节点', enabled ? lab.stopNode : null),
                        _button(
                          '刷新进程状态',
                          enabled ? lab.refreshNodeState : null,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text('节点状态：${lab.nodeStatus.summary}'),
                    Text(
                      '进程存活：${lab.nodeRunning}    直连失败：${lab.nodeStatus.directFailureCount}'
                      '    中转失败：${lab.nodeStatus.relayFailureCount}'
                      '    连接握手超时：${lab.nodeStatus.connectTimeoutCount}',
                    ),
                    if (lab.nodeStatus.lastError != null)
                      Text('最近错误：${lab.nodeStatus.lastError}'),
                    if (lab.handle != null)
                      _mono('日志：${lab.handle!.logFilePath}'),
                  ],
                ),
              ),
              _section(
                context,
                title: '3. 隧道（${lab.tunnelBase}）',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        _button('探测一次', enabled ? lab.probeTunnel : null),
                        _button('等到隧道就绪', enabled ? lab.waitTunnel : null),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _mono(
                      lab.tunnelInfo == null
                          ? '隧道不可用'
                          : '可用：${lab.tunnelInfo!.serverName} v${lab.tunnelInfo!.version}',
                    ),
                  ],
                ),
              ),
              _section(
                context,
                title: '4. Emby 登录与片单',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Emby 走隧道（关＝走局域网）'),
                      value: lab.useTunnel,
                      onChanged: lab.setUseTunnel,
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: _button('登录并取片单', enabled ? lab.login : null),
                    ),
                    const SizedBox(height: 8),
                    if (lab.movies.isEmpty)
                      const Text('（未登录或片单为空）')
                    else
                      DropdownButton<EmbyItem>(
                        isExpanded: true,
                        value: _selected,
                        items: [
                          for (final movie in lab.movies)
                            DropdownMenuItem(
                              value: movie,
                              child: Text(
                                '${movie.name}  ·  ${movie.mediaSources.isEmpty ? '' : movie.mediaSources.first.videoSummary}',
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                        ],
                        onChanged: (item) => setState(() => _selected = item),
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final preset in _presets)
                          _button(
                            '播放 ${preset.label}',
                            _selected == null || !enabled
                                ? null
                                : () => _play(preset),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              _section(
                context,
                title: '事件（从节点日志解析）',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (lab.events.isEmpty) const Text('（暂无）'),
                    for (final line in _tail(lab.events, 30)) _mono(line),
                  ],
                ),
              ),
              _section(
                context,
                title: '节点日志（最近 60 行）',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: lab.clearLog,
                        child: const Text('清空'),
                      ),
                    ),
                    if (lab.log.isEmpty) const Text('（暂无）'),
                    for (final line in _tail(lab.log, 60)) _mono(line),
                  ],
                ),
              ),
              _section(
                context,
                title: '操作记录',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final line in _tail(lab.notes, 20)) _mono(line),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  List<String> _tail(List<String> source, int count) =>
      source.skip((source.length - count).clamp(0, source.length)).toList();

  Widget _errorCard(String message) {
    return Card(
      color: Theme.of(context).colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: SelectableText(
          message,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
        ),
      ),
    );
  }

  Widget _section(
    BuildContext context, {
    required String title,
    required Widget child,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );
  }

  Widget _button(String label, VoidCallback? onPressed) {
    return FilledButton.tonal(onPressed: onPressed, child: Text(label));
  }

  Widget _mono(String text) => Text(
    text,
    style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
    softWrap: true,
  );
}
