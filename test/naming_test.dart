import 'package:flutter_test/flutter_test.dart';
import 'package:micam_replay_mobile/naming.dart';

void main() {
  group('片段文件名', () {
    test('真实样本', () {
      final info = parseClipFilename('09M08S_1789402148.mp4')!;
      expect(info.epoch, 1789402148);
      expect(info.offsetSeconds, 9 * 60 + 8);
      expect(info.minutesPart, 9);
      expect(info.secondsPart, 8);
    });

    test('前缀偏移加小时起点等于 EPOCH', () {
      final hour = parseHourDir('2026091500')!;
      expect(hour.startEpoch, 1789401600);

      final info = parseClipFilename('00M50S_1789401650.mp4')!;
      expect(hour.startEpoch + info.offsetSeconds, info.epoch);
    });

    test('秒为 00 的情况', () {
      final info = parseClipFilename('35M00S_1789415406.mp4')!;
      expect(info.offsetSeconds, 35 * 60);
    });

    test('拒绝非法文件名', () {
      const bad = [
        '',
        'abc.mp4',
        '09M08S.mp4',
        '09M08S_1789402148.avi',
        '99M99S_1789402148.mp4',
        '09M08S_1789402148.mp4.tmp',
        '../09M08S_1789402148.mp4',
      ];
      for (final name in bad) {
        expect(parseClipFilename(name), isNull, reason: name);
      }
    });

    test('扩展名大小写不敏感', () {
      expect(parseClipFilename('00M00S_1789401600.MP4'), isNotNull);
    });
  });

  group('小时目录', () {
    test('解析', () {
      expect(parseHourDir('2026091500')!.hour, 0);
      expect(parseHourDir('2026091500')!.startEpoch, 1789401600);
      expect(parseHourDir('2026091523')!.hour, 23);
    });

    test('拒绝', () {
      const bad = ['20260915', '20260915000', '2026131525', '2026131500', 'abcd'];
      for (final name in bad) {
        expect(parseHourDir(name), isNull, reason: name);
      }
    });
  });

  group('MAC', () {
    test('合法', () {
      expect(isMacName('78DF72155FC9'), isTrue);
      expect(isMacName('78df72155fc9'), isTrue);
    });

    test('非法', () {
      expect(isMacName('78DF72155FC'), isFalse);
      expect(isMacName('ZZZZZZZZZZZZ'), isFalse);
      expect(isMacName('2026091500'), isFalse);
    });

    test('展示格式', () {
      expect(formatMac('78DF72155FC9'), '78:DF:72:15:5F:C9');
    });
  });

  group('路径拼接', () {
    test('去掉多余斜杠', () {
      expect(joinSmbPath(['', 'a/', '/b', 'c.mp4']), 'a/b/c.mp4');
      expect(joinSmbPath(['']), '');
    });
  });

  group('轨道落点换算', () {
    // 小时起点 1789401600，三片：0s、60s、130s（第二三片之间有 10 秒空洞）。
    final hourStart = 1789401600;
    final clips = <ClipInfo>[
      parseClipFilename('00M00S_1789401600.mp4')!,
      parseClipFilename('01M00S_1789401660.mp4')!,
      parseClipFilename('02M10S_1789401730.mp4')!,
    ];

    test('片段内部', () {
      final s = locateInHour(clips, hourStart, 30)!;
      expect(s.index, 0);
      expect(s.offset, 30);
      expect(s.inGap, isFalse);
    });

    test('正好落在片段起点', () {
      final s = locateInHour(clips, hourStart, 60)!;
      expect(s.index, 1);
      expect(s.offset, 0);
    });

    test('落在空洞就跳下一片开头', () {
      final s = locateInHour(clips, hourStart, 125)!;
      expect(s.index, 2);
      expect(s.offset, 0);
      expect(s.inGap, isTrue);
    });

    test('超出末尾贴最后一片结尾', () {
      final s = locateInHour(clips, hourStart, 3599)!;
      expect(s.index, 2);
      expect(s.offset, 59);
    });

    test('负数位置夹到第一片开头', () {
      final s = locateInHour(clips, hourStart, -5)!;
      expect(s.index, 0);
      expect(s.offset, 0);
    });

    test('空列表返回 null', () {
      expect(locateInHour(const [], hourStart, 10), isNull);
    });
  });
}
