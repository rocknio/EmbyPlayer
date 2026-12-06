import 'dart:async';
import 'dart:io';

import 'package:embyplayer/core/connection/log_tailer.dart';
import 'package:flutter_test/flutter_test.dart';

/// 反复检查直到条件成立；超时则失败。比写死延时稳定，不会因为机器负载抖动而误报。
Future<void> _waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('条件在 ${timeout.inSeconds} 秒内未成立');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  late Directory tempDir;
  late File logFile;
  late LogTailer tailer;
  late List<String> seen;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('log_tailer_test_');
    logFile = File('${tempDir.path}/openp2p.log');
    tailer = LogTailer(
      filePath: logFile.path,
      pollInterval: const Duration(milliseconds: 20),
    );
    seen = <String>[];
  });

  tearDown(() async {
    await tailer.dispose();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('文件尚不存在时也能启动，创建后按行吐出', () async {
    tailer.lines.listen(seen.add);
    tailer.start();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(seen, isEmpty);
    logFile.writeAsStringSync('first\nsecond\n');
    await _waitFor(() => seen.length >= 2);
    expect(seen, ['first', 'second']);
  });

  test('只吐出完整的行，半行留到下次，并去掉 CR', () async {
    logFile.writeAsStringSync('partial');
    tailer.lines.listen(seen.add);
    tailer.start();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(seen, isEmpty, reason: '没有换行符的半行不应输出');
    logFile.writeAsStringSync(' line\r\nnext\n', mode: FileMode.append);
    await _waitFor(() => seen.length >= 2);
    expect(seen, ['partial line', 'next']);
  });

  test('文件被轮转变短后从头重读新内容', () async {
    logFile.writeAsStringSync('old-1\nold-2\n');
    tailer.lines.listen(seen.add);
    tailer.start();
    await _waitFor(() => seen.length >= 2);
    expect(seen, ['old-1', 'old-2']);
    // 轮转：新文件比旧文件短，已读偏移失效
    logFile.writeAsStringSync('new-1\n');
    await _waitFor(() => seen.length >= 3);
    expect(seen, ['old-1', 'old-2', 'new-1']);
  });

  test('stop 之后不再读文件', () async {
    logFile.writeAsStringSync('a\n');
    tailer.lines.listen(seen.add);
    tailer.start();
    await _waitFor(() => seen.isNotEmpty);
    await tailer.stop();
    logFile.writeAsStringSync('b\n', mode: FileMode.append);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(seen, ['a']);
    expect(tailer.isRunning, isFalse);
  });

  test('dispose 后流正常关闭', () async {
    var done = false;
    tailer.lines.listen(null, onDone: () => done = true);
    tailer.start();
    await tailer.dispose();
    await _waitFor(() => done);
  });
}
