import 'dart:async';

import 'package:flutter/services.dart';

/// 技术验证页的自动化入口（仅调试用，正式界面不会用到）。
///
/// 用 adb 启动 App 时带上 `lab_` 开头的参数就能切换场景，不需要重新构建安装：
///
/// ```sh
/// adb shell am start -n com.songyaning.embyplayer/.MainActivity \
///   --es lab_auto node,tunnel,login --ei lab_play_index 41 --es lab_play_quality 720p
/// ```
///
/// App 已在前台时再执行同样的命令，原生侧会通过 `onNewIntent` 把新参数推过来并重新执行。
/// 参数的含义与验证页的 `--dart-define` 一致，优先级更高：
/// - `lab_auto`：逗号分隔的步骤，如 `node,tunnel,login`、`lan,lanlogin`
/// - `lab_play_index` / `lab_play_quality`：登录后自动播放片单里第几部、用什么画质
class LabLaunch {
  LabLaunch({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'embyplayer/lab';

  final MethodChannel _channel;
  final _args = StreamController<Map<String, Object?>>.broadcast();

  /// 每次拿到的启动参数（App 启动时一次，之后每次带参数的 `am start` 一次）。
  Stream<Map<String, Object?>> get args => _args.stream;

  void listen() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'launchArgs') _args.add(_asStringMap(call.arguments));
    });
  }

  Future<Map<String, Object?>> read() async {
    try {
      return _asStringMap(
        await _channel.invokeMethod<Object?>('getLaunchArgs'),
      );
    } on MissingPluginException {
      // 不是在 Android 上跑（比如测试环境）
      return const {};
    } on PlatformException {
      return const {};
    }
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
    unawaited(_args.close());
  }

  static Map<String, Object?> _asStringMap(Object? raw) => {
    if (raw case Map<Object?, Object?> map)
      for (final entry in map.entries)
        if (entry.key != null) '${entry.key}': entry.value,
  };
}
