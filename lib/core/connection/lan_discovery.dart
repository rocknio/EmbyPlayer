import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show immutable, visibleForTesting;

/// 局域网里发现的一台 Emby。
@immutable
class EmbyServerAddress {
  const EmbyServerAddress({
    required this.base,
    required this.serverId,
    required this.name,
  });

  /// 服务器自报的访问地址，例如 `http://192.168.2.29:8096`。
  final Uri base;
  final String serverId;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is EmbyServerAddress && other.base == base;

  @override
  int get hashCode => base.hashCode;

  @override
  String toString() => 'EmbyServerAddress($base, name=$name)';
}

typedef RawDatagramSocketFactory = Future<RawDatagramSocket> Function(
  dynamic address,
  int port,
);

/// 通过 UDP 广播在局域网里自动发现 Emby。
///
/// Emby 监听 7359 端口，收到 `Who is EmbyServer?` 后回一条 JSON：
/// `{"Address":"http://192.168.2.29:8096","Id":"…","Name":"Mac-mini"}`。
/// 在家里用它直连，就不必绕 OpenP2P 隧道。
class EmbyLanDiscovery {
  EmbyLanDiscovery({
    this.port = defaultPort,
    RawDatagramSocketFactory? socketFactory,
  }) : _socketFactory = socketFactory ?? RawDatagramSocket.bind;

  static const int defaultPort = 7359;
  static const String probeMessage = 'Who is EmbyServer?';

  final int port;
  final RawDatagramSocketFactory _socketFactory;

  /// 广播探测并等待 [timeout]。没发现时返回 null，不抛异常。
  Future<EmbyServerAddress?> discover({
    Duration timeout = const Duration(seconds: 3),
    InternetAddress? broadcast,
  }) async {
    final target = broadcast ?? InternetAddress('255.255.255.255');
    final RawDatagramSocket socket;
    try {
      socket = await _socketFactory(InternetAddress.anyIPv4, 0);
    } on SocketException {
      return null;
    }
    final completer = Completer<EmbyServerAddress?>();
    final timer = Timer(timeout, () {
      if (!completer.isCompleted) completer.complete(null);
    });
    late final StreamSubscription<RawSocketEvent> subscription;
    subscription = socket.listen(
      (event) {
        if (event != RawSocketEvent.read || completer.isCompleted) return;
        final datagram = socket.receive();
        if (datagram == null) return;
        final found = parseResponse(
          utf8.decode(datagram.data, allowMalformed: true),
        );
        if (found != null && !completer.isCompleted) completer.complete(found);
      },
      onError: (Object _) {
        if (!completer.isCompleted) completer.complete(null);
      },
    );
    try {
      socket.broadcastEnabled = true;
      socket.send(Uint8List.fromList(utf8.encode(probeMessage)), target, port);
      return await completer.future;
    } finally {
      timer.cancel();
      await subscription.cancel();
      socket.close();
    }
  }

  /// 解析服务器应答；格式不对时返回 null。
  @visibleForTesting
  EmbyServerAddress? parseResponse(String payload) {
    final Object? decoded;
    try {
      decoded = jsonDecode(payload);
    } on FormatException {
      return null;
    }
    if (decoded is! Map) return null;
    final address = decoded['Address'];
    if (address is! String || address.isEmpty) return null;
    final base = Uri.tryParse(address);
    if (base == null || !base.hasScheme || base.host.isEmpty) return null;
    return EmbyServerAddress(
      base: base,
      serverId: (decoded['Id'] as String?) ?? '',
      name: (decoded['Name'] as String?) ?? '',
    );
  }
}
