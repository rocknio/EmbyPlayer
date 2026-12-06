import 'dart:convert';

import 'package:embyplayer/core/emby/device_profile.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('画质档位', () {
    test('远程档位都带宽度上限，原画不带', () {
      for (final preset in EmbyQualityPreset.remotePresets) {
        expect(preset.transcodingQuery, {
          'MaxWidth': '${preset.maxWidth}',
        }, reason: '${preset.label} 没有分辨率上限，Emby 会按码率给到更高的分辨率');
        expect(preset.maxWidth, isNotNull);
      }
      expect(EmbyQualityPreset.original.transcodingQuery, isEmpty);
      expect(EmbyQualityPreset.original.isOriginal, isTrue);
      for (final preset in EmbyQualityPreset.remotePresets) {
        expect(preset.isOriginal, isFalse);
      }
    });

    test('上限用 MaxWidth 而不是 MaxHeight', () {
      // 实测 4.10.0.40：服务器对 1080p 及以下的片源不理会 MaxHeight
      // （1040p 的片限高 720 仍输出 1920×1040），MaxWidth 对 1080p 和 4K 片源都生效。
      for (final preset in EmbyQualityPreset.remotePresets) {
        expect(preset.transcodingQuery, isNot(contains('MaxHeight')));
      }
    });

    test('远程默认档是约定的手机 720p/4Mbps、电视 1080p/8Mbps', () {
      expect(EmbyQualityPreset.remote720p.maxStreamingBitrate, 4000000);
      expect(EmbyQualityPreset.remote720p.maxWidth, 1280);
      expect(EmbyQualityPreset.remote1080p.maxStreamingBitrate, 8000000);
      expect(EmbyQualityPreset.remote1080p.maxWidth, 1920);
    });

    test('码率要够到 Emby 给出对应宽度档位的门槛', () {
      // 实测 4.10.0.40：总码率 ≥ 3 Mbps 才给 1280 宽，≥ 4 Mbps 才给 1920 宽；
      // 宽度上限只能往下限。想要 720p 至少 3 Mbps，想要 1080p 至少 4 Mbps。
      // （480p 档没有门槛：1.5 Mbps 给 720 宽这一级，已经够用。）
      for (final preset in EmbyQualityPreset.remotePresets) {
        final need = switch (preset.maxWidth!) {
          >= 1920 => 4.0,
          >= 1280 => 3.0,
          _ => 0.0,
        };
        expect(
          preset.maxStreamingBitrate / 1e6,
          greaterThanOrEqualTo(need),
          reason: preset.label,
        );
      }
    });

    test('档位从低到高排列，id 不重复', () {
      final presets = EmbyQualityPreset.remotePresets;
      for (var i = 1; i < presets.length; i++) {
        expect(
          presets[i].maxStreamingBitrate,
          greaterThan(presets[i - 1].maxStreamingBitrate),
        );
      }
      expect(presets.map((p) => p.id).toSet().length, presets.length);
    });

    test('相等性包含全部字段', () {
      const a = EmbyQualityPreset(id: 'x', label: 'X', maxStreamingBitrate: 1);
      const b = EmbyQualityPreset(id: 'x', label: 'X', maxStreamingBitrate: 1);
      const c = EmbyQualityPreset(
        id: 'x',
        label: 'X',
        maxStreamingBitrate: 1,
        maxWidth: 2,
      );
      expect(a, b);
      expect(a == c, isFalse);
    });
  });

  group('设备描述', () {
    final profile = const EmbyDeviceProfileBuilder().build(
      maxStreamingBitrate: EmbyQualityPreset.remote720p.maxStreamingBitrate,
    );

    List<Map<String, Object?>> maps(Object? value) => [
      for (final raw in (value as List)) Map<String, Object?>.from(raw as Map),
    ];

    test('把档位的码率上限带给服务器', () {
      expect(profile['MaxStreamingBitrate'], 4000000);
    });

    test('所有条件的枚举名都是 Emby 认识的值', () {
      // 写错不会报错：LessThanEq 会被当成 Equals，「位深 ≤ 10」变成「位深 = 10」，
      // 8-bit HEVC 全部被无谓转码（真实服务器上对照验证过）
      final conditions = [
        for (final codecProfile in maps(profile['CodecProfiles']))
          ...maps(codecProfile['Conditions']),
      ];
      expect(conditions, isNotEmpty);
      for (final condition in conditions) {
        expect(
          condition['Condition'],
          isIn(EmbyDeviceProfileBuilder.validConditionTypes),
          reason: '$condition',
        );
        // 属性名大小写必须与 Emby 一致
        expect(condition['Property'], anyOf('VideoBitDepth', 'AudioChannels'));
      }
    });

    test('H.264 只允许 8-bit，HEVC 允许到 10-bit，都是「不大于」', () {
      final byCodec = {
        for (final codecProfile in maps(profile['CodecProfiles']))
          codecProfile['Codec']: maps(codecProfile['Conditions']).single,
      };
      expect(byCodec['h264'], {
        'Condition': 'LessThanEqual',
        'Property': 'VideoBitDepth',
        'Value': '8',
      });
      expect(byCodec['hevc'], {
        'Condition': 'LessThanEqual',
        'Property': 'VideoBitDepth',
        'Value': '10',
      });
    });

    test('直放容器的名字用服务器上报的写法', () {
      final containers =
          (maps(profile['DirectPlayProfiles']).single['Container'] as String)
              .split(',')
              .toSet();
      expect(containers, containsAll(['mkv', 'mp4', 'mpegts']));
      // HEVC 与 H.264 都能直放，否则所有影片都要转码
      final videoCodecs =
          (maps(profile['DirectPlayProfiles']).single['VideoCodec'] as String)
              .split(',')
              .toSet();
      expect(videoCodecs, containsAll(['h264', 'hevc']));
    });

    test('图形字幕：默认先内嵌再烧录，按「显示不了」声明时只烧录；文本字幕外挂', () {
      // 默认声明下，默认字幕是 PGS 的影片能直放；只声明 Encode 的话，
      // 服务器会为了烧字幕整部转码——播放前会各问一次（见 planPlayback）
      List<Map<String, Object?>> subtitleProfiles({
        bool burnBitmapSubtitles = false,
      }) => maps(
        EmbyDeviceProfileBuilder(burnBitmapSubtitles: burnBitmapSubtitles)
            .build(maxStreamingBitrate: 100000000)['SubtitleProfiles'],
      );

      final normal = subtitleProfiles();
      expect(
        normal.where((s) => s['Format'] == 'pgs' || s['Format'] == 'pgssub'),
        [
          {'Format': 'pgssub', 'Method': 'Embed'},
          {'Format': 'pgs', 'Method': 'Embed'},
          {'Format': 'pgssub', 'Method': 'Encode'},
          {'Format': 'pgs', 'Method': 'Encode'},
        ],
      );
      for (final format in ['srt', 'subrip', 'ass', 'ssa']) {
        expect(
          normal.singleWhere((s) => s['Format'] == format)['Method'],
          'External',
        );
      }

      final burn = subtitleProfiles(burnBitmapSubtitles: true);
      expect(
        burn.where((s) => s['Format'] == 'pgs' || s['Format'] == 'pgssub'),
        [
          {'Format': 'pgssub', 'Method': 'Encode'},
          {'Format': 'pgs', 'Method': 'Encode'},
        ],
      );
      // 其余部分两种声明完全一样
      expect(
        EmbyDeviceProfileBuilder(burnBitmapSubtitles: true)
            .build(maxStreamingBitrate: 4000000)
          ..remove('SubtitleProfiles'),
        EmbyDeviceProfileBuilder().build(maxStreamingBitrate: 4000000)
          ..remove('SubtitleProfiles'),
      );
    });

    test('转码输出是 HLS + H.264 + AAC，音频限为立体声', () {
      final transcoding = maps(profile['TranscodingProfiles']).single;
      expect(transcoding['Protocol'], 'hls');
      expect(transcoding['VideoCodec'], 'h264');
      expect(transcoding['AudioCodec'], 'aac');
      expect(transcoding['MaxAudioChannels'], 2);
      expect(
        const EmbyDeviceProfileBuilder(maxAudioChannels: 6)
            .build(maxStreamingBitrate: 1)['TranscodingProfiles'],
        isA<List>(),
      );
    });

    test('能被序列化成 JSON', () {
      expect(() => jsonEncode(profile), returnsNormally);
    });
  });
}
