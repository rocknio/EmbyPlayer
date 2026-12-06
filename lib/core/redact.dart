import 'dart:core';

/// Emby 的播放地址用查询参数 `api_key` 带访问令牌，任何可能写进日志、显示在界面上的
/// 文本（错误信息里常常直接含地址）都要先过一遍这里。
///
/// 打印播放地址时曾经因为字符串插值少写一对花括号，把带令牌的完整地址打进了设备日志；
/// 所以脱敏不依赖调用方「只打印路径」的自觉，而是集中在出口统一处理。
final RegExp _apiKeyPattern = RegExp(r'api_key=[A-Za-z0-9._~+/=-]+');

String redactApiKeys(String text) =>
    text.replaceAll(_apiKeyPattern, 'api_key=<key>');
