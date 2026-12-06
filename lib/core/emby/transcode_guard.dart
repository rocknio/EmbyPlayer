import 'dart:async';

import '../settings/settings_service.dart';
import 'emby_api.dart';
import 'emby_client.dart';

/// 保证服务器上不留本设备的转码任务。
///
/// 转码一旦启动，客户端不看了服务器也会把整部片转完（实测 1080p 约 13 分钟 CPU、
/// 1.3 GB 临时分片），只有 `DELETE /Videos/ActiveEncodings` 能停。正常退出播放时会停，
/// 但 App 被划掉、进程被杀时来不及发这个请求（实测发生过）。所以开转码前先记下
/// 「可能有没停的转码」，停成功了再抹掉；下次启动补发一次。
class TranscodeGuard {
  TranscodeGuard({required this.store, required this.api});

  final SettingsService store;
  final EmbyApi api;

  /// 上次退出时是否留了转码没停。
  bool get pending => store.transcodePending;

  /// 开始看一个转码流之前调用。
  Future<void> markStarted() => store.setTranscodePending(true);

  /// 服务器确认没有本设备的转码了（或者本来就没开过）之后调用。
  Future<void> markStopped() => store.setTranscodePending(false);

  /// 上次没停干净的话补发一次停止。要等链路在线、登录态有效之后再调。
  ///
  /// 返回是否确实补发了并成功；令牌已失效时清掉标记（设备已被服务器忘记，无从补发）。
  Future<bool> reconcile() async {
    if (!pending) return false;
    try {
      await api.run((client) => client.stopActiveEncodings());
    } on EmbyApiException catch (e) {
      if (e.isUnauthorized) await markStopped();
      return false;
    } on StateError {
      // 还没登录：留着标记，登录后再补发
      return false;
    }
    await markStopped();
    return true;
  }

  /// App 启动时调用：先等链路连上（最多等 [timeout]），再补发。
  Future<bool> reconcileWhenOnline({
    Duration timeout = const Duration(seconds: 90),
  }) async {
    final link = api.link;
    if (!link.state.isOnline) {
      await link.changes
          .firstWhere((state) => state.isOnline)
          .timeout(timeout, onTimeout: () => link.state);
    }
    return reconcile();
  }
}
