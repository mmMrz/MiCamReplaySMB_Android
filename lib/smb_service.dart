import 'dart:io';
import 'dart:typed_data';

import 'package:dart_smb2/dart_smb2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'naming.dart';

/// 首次进入时的默认连接参数（留空，由用户自己填；不要在这里写死任何
/// 具体 NAS 地址、共享名或账号，公开仓库里更不能带）。
const String kDefaultHost = '';
const String kDefaultShare = '';
const String kDefaultRootPath = 'xiaomi_camera_videos';
const String kDefaultUser = '';

/// SMB 连接参数。rootPath 是共享根下的相对子路径（可为空）。
class SmbConfig {
  const SmbConfig({
    required this.host,
    required this.share,
    this.user = '',
    this.password = '',
    this.rootPath = '',
  });

  final String host;
  final String share;
  final String user;
  final String password;
  final String rootPath;

  Future<void> save() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString('host', host);
    await sp.setString('share', share);
    await sp.setString('user', user);
    await sp.setString('password', password);
    await sp.setString('rootPath', rootPath);
  }

  static Future<SmbConfig> load() async {
    final sp = await SharedPreferences.getInstance();
    return SmbConfig(
      host: sp.getString('host') ?? kDefaultHost,
      share: sp.getString('share') ?? kDefaultShare,
      user: sp.getString('user') ?? kDefaultUser,
      password: sp.getString('password') ?? '',
      rootPath: sp.getString('rootPath') ?? kDefaultRootPath,
    );
  }
}

/// 通过 dart_smb2（libsmb2 FFI）访问 SMB 共享。
///
/// 只做读取：列目录、按字节区间把整片 mp4 拉到本地临时文件。
class SmbService {
  Smb2Pool? _pool;
  SmbConfig? _config;

  SmbConfig? get config => _config;

  Future<void> connect(SmbConfig cfg) async {
    await disconnect();
    if (cfg.host.trim().isEmpty) {
      throw ArgumentError('SMB 地址不能为空');
    }
    if (cfg.share.trim().isEmpty) {
      throw ArgumentError('共享名不能为空');
    }

    // 多个 worker：一个用于播放下载，一个用于预取下一片。
    _pool = await Smb2Pool.connect(
      host: cfg.host.trim(),
      share: cfg.share.trim(),
      user: cfg.user.trim().isEmpty ? null : cfg.user.trim(),
      password: cfg.password,
      workers: 3,
      timeoutSeconds: 20,
    );
    _config = cfg;
  }

  Future<void> disconnect() async {
    final pool = _pool;
    _pool = null;
    _config = null;
    if (pool != null) {
      await pool.disconnect();
    }
  }

  Smb2Pool get _require {
    final pool = _pool;
    if (pool == null) throw StateError('SMB 未连接');
    return pool;
  }

  /// 摄像头目录（12 位十六进制 MAC），按名字排序。
  Future<List<String>> listDevices() async {
    final entries = await _require.listDirectory(_root());
    final macs = entries
        .where((e) => e.isDirectory && isMacName(e.name))
        .map((e) => e.name.toUpperCase())
        .toList();
    macs.sort();
    return macs;
  }

  /// 某台摄像头下的小时目录，按时间倒序（新的在前）。
  Future<List<HourDir>> listHours(String device) async {
    final entries = await _require.listDirectory(joinSmbPath([_root(), device]));
    final hours = <HourDir>[];
    for (final e in entries) {
      if (!e.isDirectory) continue;
      final parsed = parseHourDir(e.name);
      if (parsed != null) hours.add(parsed);
    }
    hours.sort((a, b) => b.startEpoch.compareTo(a.startEpoch));
    return hours;
  }

  /// 某一小时目录下的片段，按 EPOCH 正序。
  Future<List<ClipInfo>> listClips(String device, String hour) async {
    final entries = await _require
        .listDirectory(joinSmbPath([_root(), device, hour]));
    final clips = <ClipInfo>[];
    for (final e in entries) {
      if (!e.isFile) continue;
      final parsed = parseClipFilename(e.name);
      if (parsed != null) clips.add(parsed.copyWithSize(e.size));
    }
    clips.sort((a, b) => a.epoch.compareTo(b.epoch));
    return clips;
  }

  /// 把共享上的文件整片拉到 [destPath]。
  ///
  /// 返回实际落地的文件；中途失败会删掉半截文件再抛错，避免播到坏文件。
  Future<File> downloadFile(
    String smbPath,
    String destPath, {
    void Function(int done, int total)? onProgress,
  }) async {
    final pool = _require;
    final partial = File('$destPath.part');
    if (await partial.exists()) {
      await partial.delete();
    }

    final (handle, size) = await pool.openFileWithSize(smbPath);
    const chunk = 1 << 20; // 1 MB
    var written = 0;
    final raf = await partial.open(mode: FileMode.writeOnly);

    try {
      while (written < size) {
        final want = size - written < chunk ? size - written : chunk;
        final Uint8List bytes =
            await pool.readFromHandle(handle, offset: written, length: want);
        if (bytes.isEmpty) break;
        await raf.writeFrom(bytes);
        written += bytes.length;
        onProgress?.call(written, size);
      }
      await raf.flush();
    } catch (_) {
      await raf.close();
      if (await partial.exists()) await partial.delete();
      rethrow;
    } finally {
      try {
        await pool.closeHandle(handle);
      } catch (_) {
        // 句柄可能已随断线失效，忽略。
      }
    }

    await raf.close();

    if (written != size) {
      await partial.delete();
      throw StateError('片段读取不完整：$written/$size');
    }

    final file = File(destPath);
    if (await file.exists()) await file.delete();
    return partial.rename(destPath);
  }

  String _root() {
    final cfg = _config;
    return cfg == null ? '' : joinSmbPath([cfg.rootPath]);
  }
}
