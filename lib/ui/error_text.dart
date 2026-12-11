import 'package:dio/dio.dart';
import 'package:embyplayer/core/redact.dart';

/// 把异常压成一句给人看的话。地址里的访问令牌一律抹掉：错误信息里常常直接带着地址。
String describeError(Object error) {
  final text = switch (error) {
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
