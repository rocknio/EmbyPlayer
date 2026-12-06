import 'package:flutter/services.dart';

/// 系统层的小事：通知权限。
class SystemPermissions {
  const SystemPermissions._();

  static const _channel = MethodChannel('embyplayer/system');

  /// 申请通知权限，返回现在是否已授权。
  ///
  /// 节点是前台服务，会挂一条常驻通知；Android 13 起要用户授权这条通知才看得见
  /// （不授权节点照样跑）。系统已拒绝过的话不会再弹窗，直接返回 false。
  static Future<bool> requestNotifications() async {
    try {
      return await _channel.invokeMethod<bool>('requestNotifications') ?? false;
    } on MissingPluginException {
      // 不是在 Android 上跑（测试、桌面）
      return true;
    } on PlatformException {
      return false;
    }
  }
}
