import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show immutable;

import 'emby_models.dart';

/// Emby 接口返回了非 2xx 状态码。
class EmbyApiException implements Exception {
  const EmbyApiException({required this.statusCode, this.message});

  final int statusCode;
  final String? message;

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() =>
      'EmbyApiException($statusCode${message == null ? '' : ': $message'})';
}

@immutable
class _EmbyQuery {
  const _EmbyQuery({
    this.parentId,
    this.recursive = false,
    this.includeItemTypes,
    this.fields,
    this.startIndex,
    this.limit,
  });

  final String? parentId;
  final bool recursive;
  final List<EmbyItemType>? includeItemTypes;
  final List<String>? fields;
  final int? startIndex;
  final int? limit;

  Map<String, Object?> toQuery(String userId) => {
    'UserId': userId,
    'ParentId': ?parentId,
    'Recursive': recursive,
    'IncludeItemTypes': ?includeItemTypes?.map((t) => t.wireName).join(','),
    'Fields': ?fields?.join(','),
    'StartIndex': ?startIndex,
    'Limit': ?limit,
    'EnableTotalRecordCount': true,
  };
}

/// Emby REST API 的最小客户端（只做这个 App 用得到的那部分）。
///
/// [baseUrl] 是当前可达的服务器地址：在家里是局域网地址，在外面是 OpenP2P 隧道的本机地址。
/// 进程里可以同时存在多个指向不同地址的客户端，它们共用一个访问令牌。
class EmbyClient {
  EmbyClient({
    required this.baseUrl,
    required this._dio,
    required this.deviceId,
    this.deviceName = 'Android',
    this.clientName = 'EmbyPlayer',
    this.clientVersion = '0.1.0',
    this.accessToken,
  });

  final Uri baseUrl;
  final Dio _dio;

  /// 服务器用它区分不同设备；同一台设备应保持不变。
  final String deviceId;
  final String deviceName;
  final String clientName;
  final String clientVersion;

  final String? accessToken;

  EmbyClient withBaseUrl(Uri base) => EmbyClient(
    baseUrl: base,
    dio: _dio,
    deviceId: deviceId,
    deviceName: deviceName,
    clientName: clientName,
    clientVersion: clientVersion,
    accessToken: accessToken,
  );

  EmbyClient withAccessToken(String? token) => EmbyClient(
    baseUrl: baseUrl,
    dio: _dio,
    deviceId: deviceId,
    deviceName: deviceName,
    clientName: clientName,
    clientVersion: clientVersion,
    accessToken: token,
  );

  /// Emby 要求的鉴权头；带 `Token` 时等价于 `X-Emby-Token`。
  String get authorizationHeader {
    final buffer = StringBuffer(
      'MediaBrowser Client="$clientName", Device="$deviceName", DeviceId="$deviceId", Version="$clientVersion"',
    );
    final token = accessToken;
    if (token != null && token.isNotEmpty) buffer.write(', Token="$token"');
    return buffer.toString();
  }

  /// 把接口返回的相对地址（例如 `TranscodingUrl`）补全为可访问的绝对地址。
  ///
  /// 相对地址自己带的查询串优先于 [query]。查询值一律转成字符串；`null` 与空集合会被丢弃。
  Uri resolve(String pathOrUrl, {Map<String, Object?>? query}) {
    final rel = Uri.parse(pathOrUrl);
    if (rel.hasScheme) return rel;
    final prefix = baseUrl.path.replaceAll(RegExp(r'/+$'), '');
    final merged = <String, String>{
      for (final entry in <String, Object?>{
        ...?query,
        ...rel.queryParameters,
      }.entries)
        if (_queryValue(entry.value) case final String value
            when value.isNotEmpty)
          entry.key: value,
    };
    return baseUrl.replace(
      path: '$prefix${rel.path}',
      queryParameters: merged.isEmpty ? null : merged,
      fragment: null,
    );
  }

  static String? _queryValue(Object? value) => switch (value) {
    null => null,
    Iterable<Object?> items => items.map((item) => '$item').join(','),
    _ => '$value',
  };

  Map<String, Object> get _headers => {
    'X-Emby-Authorization': authorizationHeader,
    if (accessToken != null && accessToken!.isNotEmpty)
      'X-Emby-Token': accessToken!,
  };

  Future<Object?> _request(
    String method,
    String path, {
    Map<String, Object?>? query,
    Object? body,
  }) async {
    try {
      final response = await _dio.requestUri<Object?>(
        resolve(path, query: query),
        data: body,
        options: Options(
          method: method,
          headers: _headers,
          contentType: Headers.jsonContentType,
          responseType: ResponseType.json,
        ),
      );
      return response.data;
    } on DioException catch (e) {
      throw EmbyApiException(
        statusCode: e.response?.statusCode ?? 0,
        message: e.response?.statusMessage ?? e.message,
      );
    }
  }

  static Map<String, Object?> _asMap(Object? value) =>
      value is Map ? value.map((k, v) => MapEntry(k.toString(), v)) : const {};

  static List<Map<String, Object?>> _asMapList(Object? value) => value is List
      ? value
            .whereType<Map>()
            .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
            .toList(growable: false)
      : const [];

  /// 不需要登录，通常用来探测某个地址后面是不是 Emby。
  Future<EmbyPublicServerInfo> getPublicSystemInfo() async =>
      EmbyPublicServerInfo.fromJson(
        _asMap(await _request('GET', '/System/Info/Public')),
      );

  Future<EmbyAuthenticationResult> authenticateByName(
    String username,
    String password,
  ) async => EmbyAuthenticationResult.fromJson(
    _asMap(
      await _request(
        'POST',
        '/Users/AuthenticateByName',
        body: <String, Object?>{'Username': username, 'Pw': password},
      ),
    ),
  );

  Future<List<EmbyLibrary>> getViews(String userId) async =>
      _asMapList(_asMap(await _request('GET', '/Users/$userId/Views'))['Items'])
          .map(EmbyLibrary.fromJson)
          .toList(growable: false);

  Future<EmbyQueryResult<EmbyItem>> getItems({
    required String userId,
    String? parentId,
    bool recursive = false,
    List<EmbyItemType>? includeItemTypes,
    List<String>? fields,
    int? startIndex,
    int? limit,
    bool enableImages = true,
  }) async {
    final query = _EmbyQuery(
      parentId: parentId,
      recursive: recursive,
      includeItemTypes: includeItemTypes,
      fields: fields,
      startIndex: startIndex,
      limit: limit,
    ).toQuery(userId);
    if (!enableImages) query['EnableImages'] = 'false';
    final json = _asMap(await _request('GET', '/Items', query: query));
    return EmbyQueryResult(
      items: _asMapList(json['Items'])
          .map(EmbyItem.fromJson)
          .toList(growable: false),
      totalRecordCount: switch (json['TotalRecordCount']) {
        int v => v,
        num v => v.toInt(),
        _ => 0,
      },
    );
  }

  /// 让服务器按本机的 [deviceProfile] 决定每个版本能否直放、要不要转码，并给出播放地址。
  Future<EmbyPlaybackInfo> getPlaybackInfo({
    required String itemId,
    required String userId,
    required Map<String, Object?> deviceProfile,
    int? maxStreamingBitrate,
    int? startTimeTicks,
    int? audioStreamIndex,
    int? subtitleStreamIndex,
    String? subtitleMethod,
    String? mediaSourceId,
    bool autoOpenLiveStream = false,
  }) async {
    final json = _asMap(
      await _request(
        'POST',
        '/Items/$itemId/PlaybackInfo',
        query: {'UserId': userId},
        body: <String, Object?>{
          'DeviceProfile': deviceProfile,
          'MaxStreamingBitrate': ?maxStreamingBitrate,
          'StartTimeTicks': ?startTimeTicks,
          'AudioStreamIndex': ?audioStreamIndex,
          'SubtitleStreamIndex': ?subtitleStreamIndex,
          'SubtitleMethod': ?subtitleMethod,
          'MediaSourceId': ?mediaSourceId,
          'AutoOpenLiveStream': autoOpenLiveStream,
        },
      ),
    );
    return EmbyPlaybackInfo.fromJson(json);
  }

  /// 结束服务器上属于本设备的转码任务。离开播放页时调用，别让转码空跑占 CPU。
  Future<void> stopActiveEncodings() => _request(
    'DELETE',
    '/Videos/ActiveEncodings',
    query: {'DeviceId': deviceId},
  );

  /// 直放流地址：原文件按字节范围直接送过来，播放器自己解封装。
  ///
  /// 用 `api_key` 查询参数代替请求头，因为播放器进程不一定会带自定义头。
  Uri directStreamUri({
    required String itemId,
    required String mediaSourceId,
  }) => resolve(
    '/Videos/$itemId/stream',
    query: {
      'Static': 'true',
      'MediaSourceId': mediaSourceId,
      'api_key': ?accessToken,
    },
  );

  /// 图片地址。查询串里带 `api_key`，方便直接交给图片加载组件。
  Uri imageUrl(
    String itemId, {
    String type = 'Primary',
    int? maxWidth,
    String? tag,
  }) => resolve(
    '/Items/$itemId/Images/$type',
    query: {
      'maxWidth': ?maxWidth,
      'quality': '90',
      'tag': ?tag,
      'format': 'jpg',
      'api_key': ?accessToken,
    },
  );
}
