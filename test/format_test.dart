import 'package:flutter_test/flutter_test.dart';
import 'package:micam_replay_mobile/format.dart';

void main() {
  group('formatBytes', () {
    test('零和负数都显示 0 MB', () {
      expect(formatBytes(0), '0 MB');
      expect(formatBytes(-1), '0 MB');
    });

    test('KB 档取整', () {
      expect(formatBytes(300 * 1024), '300 KB');
    });

    test('MB 档一位小数', () {
      expect(formatBytes(248 * 1024 * 1024), '248.0 MB');
    });

    test('GB 档两位小数', () {
      expect(formatBytes(1610612736), '1.50 GB');
    });
  });

  group('formatSumSize', () {
    test('没有体积返回空串，别在标题里留个孤零零的“共”', () {
      expect(formatSumSize(0), '');
    });

    test('有体积就跟 formatBytes 一致', () {
      expect(formatSumSize(248 * 1024 * 1024), '248.0 MB');
    });
  });

  group('clockInHour（固定北京时间）', () {
    // 1789401600 = 2026-09-15 00:00:00 +08:00
    const hourStart = 1789401600;

    test('小时起点', () {
      expect(clockInHour(hourStart, 0), '00:00:00');
    });

    test('片内偏移', () {
      expect(clockInHour(hourStart, 50), '00:00:50');
    });

    test('跨到 01 点', () {
      expect(clockInHour(hourStart, 60 * 60), '01:00:00');
    });

    test('小数秒向下取整，不跳秒', () {
      expect(clockInHour(hourStart, 3600.9), '01:00:00');
    });
  });
}
