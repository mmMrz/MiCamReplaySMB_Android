import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 磁盘级片段缓存：
///
/// 目录结构 `<appSupport>/micam_cache/<MAC>/<YYYYMMDDHH>/<片段名>.mp4`。
/// 上限 [maxBytes]（默认 2 GB），超出按「最久未使用」淘汰，索引存在
/// `cache_index.json` 里（相对路径 -> [体积, 最后使用秒]）。
///
/// 只做两件事：命中查询 + 登记 + 淘汰；下载由 SmbService 负责。
class ClipCache {
  ClipCache._(this.root, this._index);

  static const int maxBytes = 2 * 1024 * 1024 * 1024;

  final Directory root;

  /// 相对路径 -> [体积, 最后使用时间（epoch 秒）]
  final Map<String, List<int>> _index;

  Timer? _flushTimer;

  static Future<ClipCache> open() async {
    final base = await getApplicationSupportDirectory();
    final root = Directory('${base.path}/micam_cache');
    if (!await root.exists()) await root.create(recursive: true);

    final idxFile = File('${root.path}/cache_index.json');
    Map<String, List<int>> index = {};
    if (await idxFile.exists()) {
      try {
        final raw = jsonDecode(await idxFile.readAsString());
        if (raw is Map) {
          raw.forEach((k, v) {
            if (v is List && v.length == 2) {
              index['$k'] = [(v[0] as num).toInt(), (v[1] as num).toInt()];
            }
          });
        }
      } catch (_) {
        index = {};
      }
    }
    return ClipCache._(root, index);
  }

  File fileFor(String device, String hourName, String fileName) =>
      File('${root.path}/$device/$hourName/$fileName');

  String _relOf(File f) {
    final prefix = '${root.path}${Platform.pathSeparator}';
    return f.path.startsWith(prefix) ? f.path.substring(prefix.length) : f.path;
  }

  /// 命中：文件在、体积非 0，就算命中，并刷新最后使用时间。
  /// 索引缺失时按文件系统实际情况兜底补登。
  Future<File?> hit(String device, String hourName, String fileName) async {
    final f = fileFor(device, hourName, fileName);
    final rel = _relOf(f);
    final len = await _lenOf(f);
    if (len == null) {
      if (_index.containsKey(rel)) {
        _index.remove(rel);
        _scheduleFlush();
      }
      return null;
    }
    final rec = _index[rel];
    if (rec == null || rec[0] != len) {
      _index[rel] = [len, _now()];
      _scheduleFlush();
    } else {
      rec[1] = _now();
      _scheduleFlush();
    }
    return f;
  }

  /// 下载完成后登记。
  Future<void> register(File f, int size) async {
    _index[_relOf(f)] = [size, _now()];
    _scheduleFlush();
  }

  int get totalBytes => _index.values.fold(0, (s, v) => s + v[0]);

  /// 实际占盘多少字节（直接扫目录，不受索引是否最新影响）。
  static Future<int> measureOnDisk() async {
    final base = await getApplicationSupportDirectory();
    final root = Directory('${base.path}/micam_cache');
    if (!await root.exists()) return 0;
    var total = 0;
    await for (final e in root.list(recursive: true, followLinks: false)) {
      if (e is File) {
        try {
          total += await e.length();
        } catch (_) {
          // 个别文件读不到就算了。
        }
      }
    }
    return total;
  }

  /// 清空全部缓存（含索引），返回清掉多少字节。
  Future<int> clear() async {
    var removed = 0;
    try {
      final ents = await root.list().toList();
      for (final e in ents) {
        try {
          if (e is File) removed += await e.length();
          await e.delete(recursive: true);
        } catch (_) {
          // 删不掉的跳过。
        }
      }
    } catch (_) {
      // 目录本身异常也不让设置页崩。
    }
    _index.clear();
    if (!await root.exists()) await root.create(recursive: true);
    await flush();
    return removed;
  }

  /// 超出上限就删最久未用的，直到降到上限的 80%，给后续写入留余量。
  /// [protectPrefix] 是当前正在看的小时（相对路径前缀，如
  /// `78DF72155FC9/2026091500`），不淘汰它。
  Future<void> evict({String? protectPrefix}) async {
    var total = totalBytes;
    if (total <= maxBytes) return;
    final floor = maxBytes * 0.8 ~/ 1;

    final entries = _index.entries
        .where((e) =>
            protectPrefix == null ||
            !e.key.startsWith('$protectPrefix${Platform.pathSeparator}'))
        .toList()
      ..sort((a, b) => a.value[1].compareTo(b.value[1]));

    for (final e in entries) {
      if (total <= floor) break;
      try {
        final f = File('${root.path}${Platform.pathSeparator}${e.key}');
        if (await f.exists()) await f.delete();
      } catch (_) {
        // 删不掉就跳过，别让清理拖垮播放。
      }
      total -= e.value[0];
      _index.remove(e.key);
    }
    _scheduleFlush();
  }

  Future<void> flush() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    try {
      final idxFile = File('${root.path}/cache_index.json');
      await idxFile.writeAsString(jsonEncode(_index));
    } catch (_) {
      // 索引写失败不影响播放，下次启动按文件兜底重建。
    }
  }

  void _scheduleFlush() {
    _flushTimer?.cancel();
    _flushTimer = Timer(const Duration(seconds: 3), flush);
  }

  Future<void> dispose() async {
    await flush();
  }

  Future<int?> _lenOf(File f) async {
    try {
      if (!await f.exists()) return null;
      final len = await f.length();
      return len <= 0 ? null : len;
    } catch (_) {
      return null;
    }
  }

  int _now() => DateTime.now().millisecondsSinceEpoch ~/ 1000;
}
