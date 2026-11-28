/// 小米摄像头录像命名解析。
///
/// 与 `app/replay/naming.py` 保持同一套规则（已验证过的事实，不要各写一套）：
///
///     <root>/<MAC>/<YYYYMMDDHH>/<MM>M<SS>S_<EPOCH>.mp4
///
/// - 文件名里的 EPOCH 是权威时间，前缀只用于展示/交叉校验。
/// - 片段间隔实测 60~70 秒波动，不能用序号推算全局时间轴。
/// - 时间按北京时间（UTC+8，无夏令时）解释。
library;

/// 每个片段的标称时长（实测 60 秒整）。
const int defaultClipSeconds = 60;

/// 北京时间相对 UTC 的偏移。
const Duration cstOffset = Duration(hours: 8);

final RegExp _clipRe = RegExp(
  r'^(\d{1,3})M(\d{1,2})S_(\d{10})\.mp4$',
  caseSensitive: false,
);
final RegExp _hourRe = RegExp(r'^(\d{10})$');
final RegExp _macRe = RegExp(r'^[0-9A-Fa-f]{12}$');

String pad2(int v) => v.toString().padLeft(2, '0');

/// 一个录像片段的解析结果。
class ClipInfo {
  const ClipInfo({
    required this.fileName,
    required this.epoch,
    required this.offsetSeconds,
    required this.minutesPart,
    required this.secondsPart,
    this.size = 0,
  });

  final String fileName;

  /// 片段开始的 Unix 秒级时间戳（权威时间）。
  final int epoch;

  /// 文件名前缀表达的、相对本小时起点的秒偏移。
  final int offsetSeconds;
  final int minutesPart;
  final int secondsPart;

  /// 文件字节数（由目录列举带回，解析函数本身不关心）。
  final int size;

  DateTime get startTime =>
      DateTime.fromMillisecondsSinceEpoch(epoch * 1000);

  String get startLabel {
    final t = startTime;
    return '${pad2(t.hour)}:${pad2(t.minute)}:${pad2(t.second)}';
  }

  ClipInfo copyWithSize(int bytes) => ClipInfo(
        fileName: fileName,
        epoch: epoch,
        offsetSeconds: offsetSeconds,
        minutesPart: minutesPart,
        secondsPart: secondsPart,
        size: bytes,
      );
}

/// 解析片段文件名，不符合小米命名规则时返回 null。
ClipInfo? parseClipFilename(String fileName) {
  final m = _clipRe.firstMatch(fileName);
  if (m == null) return null;

  final minutes = int.parse(m.group(1)!);
  final seconds = int.parse(m.group(2)!);
  final epoch = int.parse(m.group(3)!);

  // 分/秒超出合理范围说明被改过名或来自其他设备，按无效处理。
  if (minutes > 59 || seconds > 59) return null;
  if (epoch <= 0) return null;

  return ClipInfo(
    fileName: fileName,
    epoch: epoch,
    offsetSeconds: minutes * 60 + seconds,
    minutesPart: minutes,
    secondsPart: seconds,
  );
}

/// 小时目录 YYYYMMDDHH 的解析结果。
class HourDir {
  const HourDir({
    required this.name,
    required this.year,
    required this.month,
    required this.day,
    required this.hour,
    required this.startEpoch,
  });

  final String name;
  final int year;
  final int month;
  final int day;
  final int hour;

  /// 该小时起点的 Unix 秒。
  final int startEpoch;

  DateTime get startTime =>
      DateTime.fromMillisecondsSinceEpoch(startEpoch * 1000);

  /// 日期键，用于按天分组：2026-09-15。
  String get dateKey => '$year-${pad2(month)}-${pad2(day)}';
}

/// 解析小时目录名 YYYYMMDDHH；非法返回 null。
HourDir? parseHourDir(String name) {
  if (!_hourRe.hasMatch(name)) return null;

  final year = int.parse(name.substring(0, 4));
  final month = int.parse(name.substring(4, 6));
  final day = int.parse(name.substring(6, 8));
  final hour = int.parse(name.substring(8, 10));

  // 用 UTC 构造再回读，能一眼识别 2026131525 这类越界值。
  final wall = DateTime.utc(year, month, day, hour);
  if (wall.year != year || wall.month != month || wall.day != day) {
    return null;
  }
  if (wall.hour != hour) return null;

  // wall 是北京时间的墙上时间，减去 8 小时得到真实 UTC 时刻。
  final startEpoch = wall.subtract(cstOffset).millisecondsSinceEpoch ~/ 1000;

  return HourDir(
    name: name,
    year: year,
    month: month,
    day: day,
    hour: hour,
    startEpoch: startEpoch,
  );
}

/// 判断目录名是否形如摄像头 MAC（12 位十六进制）。
bool isMacName(String name) => _macRe.hasMatch(name);

/// A1B2C3D4E5F6 -> A1:B2:C3:D4:E5:F6。
String formatMac(String mac) {
  if (!isMacName(mac)) return mac;
  final upper = mac.toUpperCase();
  final parts = <String>[];
  for (var i = 0; i < 12; i += 2) {
    parts.add(upper.substring(i, i + 2));
  }
  return parts.join(':');
}

/// SMB 路径拼接：去掉多余斜杠，空片段自动忽略。
String joinSmbPath(Iterable<String> parts) =>
    parts.where((p) => p.isNotEmpty).map(_trimSlashes).join('/');

/// 轨道拖动落点的换算结果。
class HourSeek {
  const HourSeek({
    required this.index,
    required this.offset,
    required this.inGap,
  });

  /// 目标片段下标。
  final int index;

  /// 片段内偏移秒数。
  final int offset;

  /// 落点是否在缺片空洞里（会跳到下一片开头）。
  final bool inGap;
}

/// 把"本小时内第几秒"换算成"第几片 + 片内偏移"。
///
/// 每片按 60 秒铺在轨道上；落在片段之间的空洞时跳到后面第一片开头，
/// 超出末尾时贴到最后一片末尾。clips 必须按 EPOCH 升序。
HourSeek? locateInHour(List<ClipInfo> clips, int hourStart, double targetSeconds) {
  if (clips.isEmpty) return null;
  final t = targetSeconds.clamp(0, 3600).toDouble();

  for (var i = 0; i < clips.length; i++) {
    final s = clips[i].epoch - hourStart;
    if (t >= s && t < s + defaultClipSeconds) {
      return HourSeek(index: i, offset: (t - s).floor(), inGap: false);
    }
  }

  for (var i = 0; i < clips.length; i++) {
    final s = clips[i].epoch - hourStart;
    if (s > t) {
      return HourSeek(index: i, offset: 0, inGap: true);
    }
  }

  return HourSeek(
    index: clips.length - 1,
    offset: defaultClipSeconds - 1,
    inGap: true,
  );
}

String _trimSlashes(String s) =>
    s.replaceAll(RegExp(r'^/+'), '').replaceAll(RegExp(r'/+$'), '');
