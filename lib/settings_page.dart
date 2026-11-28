import 'package:flutter/material.dart';

import 'clip_cache.dart';
import 'format.dart';
import 'theme.dart';

/// 设置页：目前只有“清除缓存”，显示当前实际占用。
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  int? _bytes;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final b = await ClipCache.measureOnDisk();
    if (!mounted) return;
    setState(() => _bytes = b);
  }

  Future<void> _clear() async {
    final size = _bytes;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kPanel,
        title: const Text('清除缓存', style: TextStyle(fontSize: 16)),
        content: Text(
          size == null
              ? '确定删掉本地所有已缓存的录像片段？'
              : '确定删掉本地缓存的 ${formatBytes(size)} 录像片段？'
                  '\n下次观看要重新从 NAS 下载。',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _busy = true);
    try {
      final cache = await ClipCache.open();
      await cache.clear();
    } catch (_) {
      // 清不掉也别卡界面，刷新一下数字就行。
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _bytes = 0;
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final size = _bytes;

    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        title: const Text('设置', style: TextStyle(fontSize: 17)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: [
          Container(
            decoration: BoxDecoration(
              color: kPanel,
              borderRadius: BorderRadius.circular(12),
            ),
            child: ListTile(
              leading: const Icon(Icons.delete_sweep_outlined, color: kMint),
              title: const Text('清除缓存', style: TextStyle(fontSize: 14)),
              subtitle: Text(
                size == null ? '正在统计…' : '当前占用 ${formatBytes(size)}',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.white.withValues(alpha: 0.5),
                ),
              ),
              trailing: _busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : TextButton(
                      onPressed: size == null || size == 0 ? null : _clear,
                      child: const Text('清理'),
                    ),
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              '缓存上限 2 GB，超出后自动淘汰最久没看的片段。',
              style: TextStyle(
                fontSize: 11,
                color: Colors.white.withValues(alpha: 0.35),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
