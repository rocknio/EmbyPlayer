import 'package:embyplayer/core/redact.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('把地址里的访问令牌抹掉', () {
    expect(
      redactApiKeys(
        'Can not open external file http://127.0.0.1:18096/Videos/10/'
        'mediasource_10/Subtitles/5/0/Stream.srt?api_key=abc123DEF.',
      ),
      'Can not open external file http://127.0.0.1:18096/Videos/10/'
      'mediasource_10/Subtitles/5/0/Stream.srt?api_key=<key>',
    );
  });

  test('只动令牌本身，同一地址里的其它参数保留', () {
    expect(
      redactApiKeys(
        '/videos/10/master.m3u8?api_key=abc123&VideoBitrate=3616000&x=1',
      ),
      '/videos/10/master.m3u8?api_key=<key>&VideoBitrate=3616000&x=1',
    );
  });

  test('不含令牌的文本原样返回', () {
    const text = '节点已启动：节点名 24090RA29C-27KT，user=kidrocky';
    expect(redactApiKeys(text), text);
    expect(redactApiKeys(''), '');
  });
}
