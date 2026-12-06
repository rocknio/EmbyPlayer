import 'package:embyplayer/core/emby/emby_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EmbyMediaSource.defaultSubtitleStream', () {
    EmbyMediaSource build({
      int? defaultIndex,
      required List<Map<String, Object?>> streams,
    }) {
      return EmbyMediaSource.fromJson({
        'Id': 'source',
        'Name': 'movie',
        'DefaultSubtitleStreamIndex': defaultIndex,
        'MediaStreams': streams,
      });
    }

    Map<String, Object?> subtitle(int index, {bool isDefault = false}) => {
      'Type': 'Subtitle',
      'Index': index,
      'Codec': 'subrip',
      'IsDefault': isDefault,
    };

    test('优先服务器选定的默认轨，哪怕它不带默认标记', () {
      final source = build(
        defaultIndex: 6,
        streams: [subtitle(4, isDefault: true), subtitle(5), subtitle(6)],
      );
      expect(source.defaultSubtitleStream?.index, 6);
    });

    test('服务器没选时取带默认标记的那条', () {
      final source = build(
        streams: [subtitle(4), subtitle(5, isDefault: true), subtitle(6)],
      );
      expect(source.defaultSubtitleStream?.index, 5);
    });

    test('都没有时取第一条；没有字幕时为 null', () {
      final first = build(streams: [subtitle(4), subtitle(5)]);
      expect(first.defaultSubtitleStream?.index, 4);
      expect(build(streams: const []).defaultSubtitleStream, isNull);
    });

    test('只在字幕流里找，不会被视频或音频的序号干扰', () {
      final source = build(
        defaultIndex: 1,
        streams: [
          {'Type': 'Video', 'Index': 0},
          {'Type': 'Audio', 'Index': 1},
          subtitle(2),
        ],
      );
      // 序号 1 是音频：当作没选，落到第一条字幕
      expect(source.defaultSubtitleStream?.index, 2);
    });
  });
}
