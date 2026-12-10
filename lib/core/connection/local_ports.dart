/// 本机回环端口上有没有人在听。
///
/// 用来实现「先探测、再自建」：另一个 App（比如 OpenListPlayer）可能已经用同一个
/// token 建好了隧道，把家里端口转发到本机。它映射的端口能连上，就直接借来用，
/// 不必再起一个节点。
///
/// Android 上读不到 `/proc/net/tcp`（实测 Permission denied），所以只能对约定的
/// 候选端口逐个试连，不能枚举谁在听。
library;

import 'dart:io';

/// 试连一次 `127.0.0.1:port`，能建上就是有人在听。
Future<bool> isPortListening(
  int port, {
  Duration timeout = const Duration(milliseconds: 350),
}) async {
  if (port < 1 || port > 65535) return false;
  try {
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      port,
      timeout: timeout,
    );
    socket.destroy();
    return true;
  } on SocketException {
    return false;
  }
}
