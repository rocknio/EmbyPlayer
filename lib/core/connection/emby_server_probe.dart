import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show immutable;

String? _text(Object? value) => value is String ? value : null;

/// `GET /System/Info/Public`：不需要登录的服务器信息，用来探测某个地址后面是不是 Emby。
@immutable
class EmbyPublicServerInfo {
  const EmbyPublicServerInfo({
    required this.serverName,
    required this.version,
    required this.id,
    this.operatingSystem,
  });

  factory EmbyPublicServerInfo.fromJson(Map<String, Object?> json) =>
      EmbyPublicServerInfo(
        serverName: _text(json['ServerName']) ?? '',
        version: _text(json['Version']) ?? '',
        id: _text(json['Id']) ?? '',
        operatingSystem: _text(json['OperatingSystem']),
      );

  final String serverName;
  final String version;
  final String id;
  final String? operatingSystem;

  bool get looksLikeEmby =>
      id.isNotEmpty || serverName.isNotEmpty || version.isNotEmpty;

  @override
  String toString() => 'EmbyPublicServerInfo($serverName $version)';
}

/// 探测某个地址后面是不是一台可用的 Emby。
///
/// 经 OpenP2P 隧道时有两个坑：隧道没建好时本机端口根本没在监听（连接被拒，失败很快）；
/// 隧道中途不可用时连接能建立但请求永远不回（挂起）。所以超时要短，也不要高频轮询。
class EmbyServerProbe {
  EmbyServerProbe({Dio? dio}) : _dio = dio ?? createDio();

  /// 给探测用的短超时 HTTP 客户端。
  static Dio createDio() => Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 2),
      sendTimeout: const Duration(seconds: 3),
      receiveTimeout: const Duration(seconds: 4),
    ),
  );

  final Dio _dio;

  /// 地址后面是 Emby 则返回其公开信息，否则（连接失败、超时、不是 Emby）返回 null。
  ///
  /// [budget] 是这次探测的总时限：局域网里的服务器几十毫秒就会回应，等太久没有意义。
  Future<EmbyPublicServerInfo?> probe(Uri base, {Duration? budget}) async {
    final prefix = base.path.replaceAll(RegExp(r'/+$'), '');
    final uri = base.replace(
      path: '$prefix/System/Info/Public',
      query: null,
      fragment: null,
    );
    final cancel = CancelToken();
    // 到点就取消请求：隧道没通时这条连接会一直挂着，别让它占着节点的接受循环
    final timer = budget == null ? null : Timer(budget, () => cancel.cancel());
    try {
      final response = await _dio.getUri<Object?>(
        uri,
        cancelToken: cancel,
        options: Options(responseType: ResponseType.json),
      );
      final data = response.data;
      if (data is! Map) return null;
      final info = EmbyPublicServerInfo.fromJson(
        data.map((k, v) => MapEntry(k.toString(), v)),
      );
      return info.looksLikeEmby ? info : null;
    } on DioException {
      return null;
    } finally {
      timer?.cancel();
    }
  }

  /// 反复探测直到成功或用完 [attempts] 次；每次之间间隔 [interval]。
  Future<EmbyPublicServerInfo?> waitUntilReady(
    Uri base, {
    int attempts = 10,
    Duration interval = const Duration(seconds: 2),
    void Function(int attempt)? onAttempt,
  }) async {
    for (var attempt = 1; attempt <= attempts; attempt++) {
      onAttempt?.call(attempt);
      final info = await probe(base);
      if (info != null) return info;
      if (attempt < attempts) await Future<void>.delayed(interval);
    }
    return null;
  }
}
