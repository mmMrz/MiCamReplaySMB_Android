import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'calendar_view.dart';
import 'naming.dart';
import 'player_page.dart';
import 'smb_service.dart';
import 'theme.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, required this.smb, required this.config});

  final SmbService smb;
  final SmbConfig config;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  static const _prefsDeviceKey = 'lastDevice';

  List<String> _devices = const [];
  String? _device;
  List<HourDir> _hours = const [];

  bool _loading = true;
  String? _error;

  int _year = 0;
  int _month = 0;
  int? _day;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final devices = await widget.smb.listDevices();
      if (devices.isEmpty) {
        throw StateError('共享里没找到摄像头目录（12 位 MAC 命名的文件夹）');
      }

      final sp = await SharedPreferences.getInstance();
      final saved = sp.getString(_prefsDeviceKey);
      String device;
      if (saved != null && devices.contains(saved)) {
        device = saved;
      } else {
        // 优先选第一台真的有录像的，避免一进来对着空摄像头。
        device = await _firstDeviceWithRecordings(devices);
      }

      final hours = await widget.smb.listHours(device);
      if (!mounted) return;
      setState(() {
        _devices = devices;
        _device = device;
        _loading = false;
      });
      _applyHours(hours, resetSelection: true);
      await sp.setString(_prefsDeviceKey, device);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<String> _firstDeviceWithRecordings(List<String> devices) async {
    for (final d in devices) {
      try {
        final hours = await widget.smb.listHours(d);
        if (hours.isNotEmpty) return d;
      } catch (_) {
        continue;
      }
    }
    return devices.first;
  }

  void _applyHours(List<HourDir> hours, {bool resetSelection = false}) {
    setState(() {
      _hours = hours;
      if (hours.isEmpty) {
        _day = null;
        return;
      }
      final latest = hours.reduce(
        (a, b) => a.startEpoch >= b.startEpoch ? a : b,
      );
      if (resetSelection || _year == 0) {
        _year = latest.year;
        _month = latest.month;
        _day = latest.day;
      } else {
        final hasSelection = hours.any((h) => h.dateKey == _selectedDateKey);
        if (!hasSelection) {
          final inMonth = hours.where(
            (h) => h.year == _year && h.month == _month,
          );
          if (inMonth.isNotEmpty) {
            final last = inMonth.reduce(
              (a, b) => a.startEpoch >= b.startEpoch ? a : b,
            );
            _day = last.day;
          } else {
            _year = latest.year;
            _month = latest.month;
            _day = latest.day;
          }
        }
      }
    });
  }

  String get _selectedDateKey =>
      '$_year-${pad2(_month)}-${pad2(_day ?? 0)}';

  List<HourDir> get _selectedDayHours => _hours
      .where((h) => h.year == _year && h.month == _month && h.day == _day)
      .toList()
    ..sort((a, b) => a.hour.compareTo(b.hour));

  Map<int, int> get _hourCountByDay {
    final map = <int, int>{};
    for (final h in _hours) {
      if (h.year != _year || h.month != _month) continue;
      map[h.day] = (map[h.day] ?? 0) + 1;
    }
    return map;
  }

  /// 有数据的所有月份，用于左右翻页的边界。
  List<(int, int)> get _monthsWithData {
    final months = <(int, int)>{};
    for (final h in _hours) {
      months.add((h.year, h.month));
    }
    final list = months.toList()
      ..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
    return list;
  }

  void _stepMonth(int delta) {
    final months = _monthsWithData;
    if (months.isEmpty) return;
    final current = (_year, _month);
    final idx = months.indexOf(current);
    final next = idx + delta;
    if (next < 0 || next >= months.length) return;
    final target = months[next];
    setState(() {
      _year = target.$1;
      _month = target.$2;
      final days = _hours
          .where((h) => h.year == target.$1 && h.month == target.$2)
          .toList();
      _day = days.isEmpty
          ? null
          : days
              .reduce((a, b) => a.startEpoch >= b.startEpoch ? a : b)
              .day;
    });
  }

  bool get _canPrevMonth {
    final months = _monthsWithData;
    return months.isNotEmpty && months.first != (_year, _month);
  }

  bool get _canNextMonth {
    final months = _monthsWithData;
    return months.isNotEmpty && months.last != (_year, _month);
  }

  Future<void> _switchDevice(String device) async {
    if (device == _device) return;
    setState(() {
      _device = device;
      _loading = true;
      _hours = const [];
      _error = null;
    });
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_prefsDeviceKey, device);
    try {
      final hours = await widget.smb.listHours(device);
      if (!mounted) return;
      setState(() => _loading = false);
      _applyHours(hours, resetSelection: true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _showCameraSheet() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: kPanel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                children: [
                  const Text(
                    '选择摄像头',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  Text(
                    '${_devices.length} 台',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: 0.4),
                    ),
                  ),
                ],
              ),
            ),
            for (final d in _devices)
              ListTile(
                dense: true,
                leading: Icon(
                  d == _device
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: d == _device ? kMint : Colors.white38,
                  size: 20,
                ),
                title: Text(formatMac(d), style: const TextStyle(fontSize: 14)),
                subtitle: Text(
                  d == _device ? '当前' : '切换后可查看它自己的录像',
                  style: const TextStyle(fontSize: 11),
                ),
                onTap: () => Navigator.of(ctx).pop(d),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (picked != null && picked != _device) {
      await _switchDevice(picked);
    }
  }

  Future<void> _openHour(HourDir hour) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerPage(
          smb: widget.smb,
          device: _device!,
          hour: hour,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('米家回看', style: TextStyle(fontSize: 17)),
        actions: [
          InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: _loading ? null : _showCameraSheet,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Icon(Icons.videocam_outlined, size: 16, color: kMint),
                  const SizedBox(width: 6),
                  Text(
                    _device == null ? '摄像头' : formatMac(_device!),
                    style: const TextStyle(fontSize: 12),
                  ),
                  const Icon(Icons.arrow_drop_down, size: 18),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : _boot,
            icon: const Icon(Icons.refresh, size: 20),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _ErrorView(message: _error!, onRetry: _boot)
              : _buildBody(),
    );
  }

  Widget _buildBody() {
    final dayHours = _selectedDayHours;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_hours.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 80),
              child: Center(
                child: Text(
                  '这台摄像头在这个共享下还没有录像',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.5)),
                ),
              ),
            )
          else ...[
            Container(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.03),
                borderRadius: BorderRadius.circular(12),
              ),
              child: MonthCalendar(
                year: _year,
                month: _month,
                hourCountByDay: _hourCountByDay,
                selectedDay: _day,
                onSelectDay: (d) => setState(() => _day = d),
                onPrevMonth: _canPrevMonth ? () => _stepMonth(-1) : null,
                onNextMonth: _canNextMonth ? () => _stepMonth(1) : null,
              ),
            ),
            const SizedBox(height: 16),
            if (_day == null)
              Text(
                '选一个有录像的日期',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.white.withValues(alpha: 0.45),
                ),
              )
            else ...[
              Row(
                children: [
                  Text(
                    _selectedDateKey,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${dayHours.length} 小时有录像',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: 0.4),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              HourGrid(hours: dayHours, onSelectHour: _openHour),
            ],
          ],
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SelectableText(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 13),
            ),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onRetry, child: const Text('重试')),
          ],
        ),
      ),
    );
  }
}
