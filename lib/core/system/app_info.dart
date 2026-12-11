import 'package:flutter/services.dart';

/// 系统层的小事：问系统这个 App 的版本号。
class AppInfo {
  const AppInfo._();

  static const _channel = MethodChannel('embyplayer/system');

  /// 系统里登记的版本号（「设置 → 应用信息」显示的那个），来自安装包；
  /// 「关于」里显示它，不在代码里写死。拿不到时给 null（测试、桌面）。
  static Future<String?> versionName() async {
    try {
      return await _channel.invokeMethod<String>('getVersionName');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
