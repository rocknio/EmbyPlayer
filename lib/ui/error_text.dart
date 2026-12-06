import 'package:dio/dio.dart';
import 'package:embyplayer/core/emby/emby_client.dart';
import 'package:embyplayer/core/redact.dart';

/// 把异常压成一句给人看的话。地址里的访问令牌一律抹掉：错误信息里常常直接带着地址。
///
/// [loggingIn]：正在登录。这时 401 的意思是账号或密码不对，而不是登录失效。
String describeError(Object error, {bool loggingIn = false}) {
  final text = switch (error) {
    EmbyApiException(:final statusCode, :final message) =>
      statusCode == 0
          ? '连不上家里服务器（超时或网络不通）'
          : statusCode == 401
          ? loggingIn
                ? '用户名或密码不对'
                : '登录已失效，请重新登录'
          : message == null || message.isEmpty
          ? '服务器返回了错误（HTTP $statusCode）'
          : '$message（HTTP $statusCode）',
    StateError(:final message) => message,
    DioException(:final type, :final message) => switch (type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => '连接家里服务器超时',
      DioExceptionType.connectionError => '连不上家里服务器',
      _ => '网络请求失败：${message ?? type.name}',
    },
    ArgumentError(:final message) => message.toString(),
    FormatException(:final message) => message,
    _ => '$error',
  };
  final short = redactApiKeys(text).replaceAll(RegExp(r'\s+'), ' ').trim();
  return short.length > 200 ? '${short.substring(0, 200)}…' : short;
}
