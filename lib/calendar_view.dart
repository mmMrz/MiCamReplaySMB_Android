import 'package:flutter/material.dart';

import 'naming.dart';
import 'theme.dart';

/// 月历：只显示有录像的日期，日期格里带当天小时数。
///
/// 手机竖屏没有左栏可用，所以整块放在页面主体，选中日期后再点小时。
class MonthCalendar extends StatelessWidget {
  const MonthCalendar({
    super.key,
    required this.year,
    required this.month,
    required this.hourCountByDay,
    required this.selectedDay,
    required this.onSelectDay,
    required this.onPrevMonth,
    required this.onNextMonth,
  });

  final int year;
  final int month;

  /// 当月：日 -> 该天有录像的小时数。
  final Map<int, int> hourCountByDay;
  final int? selectedDay;
  final ValueChanged<int> onSelectDay;
  final VoidCallback? onPrevMonth;
  final VoidCallback? onNextMonth;

  static const _weekLabels = ['一', '二', '三', '四', '五', '六', '日'];

  @override
  Widget build(BuildContext context) {
    final firstWeekday = DateTime(year, month, 1).weekday; // 1=周一
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final lead = firstWeekday - 1;
    final cells = lead + daysInMonth;
    final rows = (cells / 7).ceil();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              onPressed: onPrevMonth,
              icon: const Icon(Icons.chevron_left),
              visualDensity: VisualDensity.compact,
            ),
            Expanded(
              child: Center(
                child: Text(
                  '$year 年 $month 月',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            IconButton(
              onPressed: onNextMonth,
              icon: const Icon(Icons.chevron_right),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            for (final w in _weekLabels)
              Expanded(
                child: Center(
                  child: Text(
                    w,
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: 0.35),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        for (var r = 0; r < rows; r++)
          Row(
            children: [
              for (var c = 0; c < 7; c++)
                Expanded(child: _cellFor(r * 7 + c - lead, daysInMonth)),
            ],
          ),
      ],
    );
  }

  Widget _cellFor(int dayOfMonth, int daysInMonth) {
    if (dayOfMonth < 1 || dayOfMonth > daysInMonth) {
      return const SizedBox(height: 46);
    }
    final hours = hourCountByDay[dayOfMonth] ?? 0;
    final enabled = hours > 0;
    final selected = dayOfMonth == selectedDay;

    return GestureDetector(
      onTap: enabled ? () => onSelectDay(dayOfMonth) : null,
      child: Container(
        height: 46,
        margin: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: selected
              ? kMint.withValues(alpha: 0.18)
              : enabled
                  ? kPanel
                  : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: selected
              ? Border.all(color: kMint, width: 1.2)
              : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '$dayOfMonth',
              style: TextStyle(
                fontSize: 14,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: enabled
                    ? (selected ? kMint : Colors.white)
                    : Colors.white.withValues(alpha: 0.22),
              ),
            ),
            if (enabled)
              Text(
                '$hours 小时',
                style: TextStyle(
                  fontSize: 9,
                  color: selected
                      ? kMint
                      : Colors.white.withValues(alpha: 0.4),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 24 小时格子：有录像的小时点亮，点一下就进播放。
class HourGrid extends StatelessWidget {
  const HourGrid({
    super.key,
    required this.hours,
    required this.onSelectHour,
  });

  final List<HourDir> hours;
  final ValueChanged<HourDir> onSelectHour;

  @override
  Widget build(BuildContext context) {
    final byHour = <int, HourDir>{};
    for (final h in hours) {
      byHour[h.hour] = h;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var block = 0; block < 4; block++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                for (var col = 0; col < 6; col++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: _HourCell(
                        hour: block * 6 + col,
                        dir: byHour[block * 6 + col],
                        onTap: onSelectHour,
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _HourCell extends StatelessWidget {
  const _HourCell({required this.hour, required this.dir, required this.onTap});

  final int hour;
  final HourDir? dir;
  final ValueChanged<HourDir> onTap;

  @override
  Widget build(BuildContext context) {
    final available = dir != null;

    return GestureDetector(
      onTap: available ? () => onTap(dir!) : null,
      child: Container(
        height: 44,
        decoration: BoxDecoration(
          color: available ? kPanel : Colors.white.withValues(alpha: 0.03),
          borderRadius: BorderRadius.circular(8),
          border: available
              ? Border.all(color: kMint.withValues(alpha: 0.35))
              : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '${pad2(hour)} 点',
              style: TextStyle(
                fontSize: 13,
                fontWeight: available ? FontWeight.w600 : FontWeight.w400,
                color: available
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.22),
              ),
            ),
            if (available)
              Text(
                '播放',
                style: TextStyle(fontSize: 9, color: kMint),
              ),
          ],
        ),
      ),
    );
  }
}
