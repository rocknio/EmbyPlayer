/// 内嵌 OpenP2P 节点的 Flutter 插件（仅 Android）。
///
/// 节点由官方 gomobile AAR 提供，运行在独立进程 `:openp2p` 的 Service 里：
/// - OpenP2P 的 `stop()` 就是 `os.Exit(0)`，另有几条路径会直接结束进程，隔离后不会连累宿主 App；
/// - `runAsModule()` 会阻塞并修改整个进程的工作目录，只能在那个进程里调用；
/// - 端口转发规则没有运行时接口，只能预写 `config.json`，所以改规则等于重启节点。
library;

export 'src/method_channel_openp2p_node.dart';
export 'src/node_config.dart';
export 'src/openp2p_node.dart';
