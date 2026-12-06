import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 增量读取一个持续追加的日志文件，按行吐出新内容。
///
/// OpenP2P 的日志超过 1MB 会轮转成 `.log.0`，新文件从 0 开始；这里发现文件变短就重新打开。
class LogTailer {
  LogTailer({
    required this.filePath,
    this.pollInterval = const Duration(milliseconds: 600),
    Future<RandomAccessFile> Function(String path)? open,
  }) : _open = open ?? _openFile;

  /// 节点日志文件的完整路径。
  final String filePath;
  final Duration pollInterval;
  final Future<RandomAccessFile> Function(String path) _open;

  static Future<RandomAccessFile> _openFile(String path) => File(path).open();

  final StreamController<String> _lines = StreamController<String>.broadcast();
  RandomAccessFile? _file;
  int _offset = 0;
  String _pending = '';
  Timer? _timer;
  bool _polling = false;
  bool _disposed = false;

  /// 每次轮询读到的完整行（不带换行符）。
  Stream<String> get lines => _lines.stream;

  bool get isRunning => _timer != null;

  void start() {
    if (_timer != null || _disposed) return;
    _timer = Timer.periodic(pollInterval, (_) => unawaited(_poll()));
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    await _closeFile();
  }

  Future<void> dispose() async {
    _disposed = true;
    await stop();
    await _lines.close();
  }

  Future<void> _closeFile() async {
    final file = _file;
    _file = null;
    if (file != null) await file.close();
  }

  Future<void> _poll() async {
    if (_polling) return;
    _polling = true;
    try {
      final file = await _currentFile();
      if (file == null) return;
      final length = await file.length();
      if (length < _offset) {
        // 文件被轮转：关掉旧文件，下一轮从新文件开头读
        await _closeFile();
        return;
      }
      if (length == _offset) return;
      await file.setPosition(_offset);
      final bytes = await file.read(length - _offset);
      _offset += bytes.length;
      _consume(utf8.decode(bytes, allowMalformed: true));
    } catch (_) {
      // 文件暂时不可读（正在轮转、被删）：下一轮再试
    } finally {
      _polling = false;
    }
  }

  Future<RandomAccessFile?> _currentFile() async {
    final existing = _file;
    if (existing != null) return existing;
    if (_disposed) return null;
    try {
      _file = await _open(filePath);
      _offset = 0;
      _pending = '';
      return _file;
    } on FileSystemException {
      return null; // 日志还没创建：节点第一次启动时要等几秒
    }
  }

  void _consume(String chunk) {
    _pending += chunk;
    var newline = _pending.indexOf('\n');
    while (newline >= 0) {
      final line = _pending.substring(0, newline).replaceAll('\r', '');
      if (line.isNotEmpty && !_lines.isClosed) _lines.add(line);
      _pending = _pending.substring(newline + 1);
      newline = _pending.indexOf('\n');
    }
  }
}
