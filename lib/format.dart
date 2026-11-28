/// 展示层格式化：体积、时钟。
///
/// 只放“把数字变人话”的纯函数，方便单测；不做 IO、不依赖 widget。
library;

const int _kb = 1024;
const int _mb = _kb * 1024;
const int _gb = _mb * 1024;

/// 字节数 -> `1.2 GB` / `248.0 MB` / `512 KB` / `0 MB`。
String formatBytes(int bytes) {
  if (bytes <= 0) return '0 MB';
  if (bytes >= _gb) return '${(bytes / _gb).toStringAsFixed(2)} GB';
  if (bytes >= _mb) return '${(bytes / _mb).toStringAsFixed(1)} MB';
  return '${(bytes / _kb).toStringAsFixed(0)} KB';
}

/// 一个小时内所有片段的总体积，用于标题那行 `共 248.0 MB`。
String formatSumSize(int bytes) {
  if (bytes <= 0) return '';
  return formatBytes(bytes);
}

/// 本小时内第 [secondsInHour] 秒对应的墙上时间 `08:23:45`。
///
/// 固定按北京时间（UTC+8）算，跟设备时区无关——录像时间就是按这个口径写的。
String clockInHour(int hourStartEpoch, double secondsInHour) {
  final t = DateTime.fromMillisecondsSinceEpoch(
    (hourStartEpoch + secondsInHour.floor()) * 1000,
    isUtc: true,
  ).add(const Duration(hours: 8));
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}
