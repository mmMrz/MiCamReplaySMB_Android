import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'naming.dart';
import 'theme.dart';

/// 整小时的可拖动轨道：横轴是 0..3600 秒，缺片留暗；
/// 亮块 = 已缓存到本地、拖过去能秒开的片段。
class HourTrack extends StatefulWidget {
  const HourTrack({
    super.key,
    required this.hourStart,
    required this.clips,
    required this.position,
    required this.cached,
    required this.onScrubStart,
    required this.onScrub,
    required this.onScrubEnd,
  });

  /// 本小时起点的 EPOCH 秒。
  final int hourStart;
  final List<ClipInfo> clips;

  /// 当前位置：本小时内的秒数（可为小数）。
  final double position;

  /// 已经落到本地磁盘的片段下标。
  final Set<int> cached;

  final VoidCallback onScrubStart;
  final ValueChanged<double> onScrub;
  final ValueChanged<double> onScrubEnd;

  @override
  State<HourTrack> createState() => _HourTrackState();
}

class _HourTrackState extends State<HourTrack> {
  static const double _padH = 16;
  static const double _trackH = 24;

  double? _lastLocalX;
  double _width = 0;

  double _secFromDx(double dx) {
    final usable = _width - _padH * 2;
    if (usable <= 0) return 0;
    return ((dx - _padH) / usable * 3600).clamp(0, 3600).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _width = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (d) {
            widget.onScrubStart();
            _lastLocalX = d.localPosition.dx;
            widget.onScrub(_secFromDx(d.localPosition.dx));
          },
          onHorizontalDragUpdate: (d) {
            _lastLocalX = d.localPosition.dx;
            widget.onScrub(_secFromDx(d.localPosition.dx));
          },
          onHorizontalDragEnd: (_) {
            widget.onScrubEnd(_secFromDx(_lastLocalX ?? _padH));
          },
          onHorizontalDragCancel: () {
            widget.onScrubEnd(_secFromDx(_lastLocalX ?? _padH));
          },
          onTapDown: (d) {
            widget.onScrubStart();
            _lastLocalX = d.localPosition.dx;
            widget.onScrub(_secFromDx(d.localPosition.dx));
          },
          onTapUp: (d) =>
              widget.onScrubEnd(_secFromDx(d.localPosition.dx)),
          child: SizedBox(
            height: _trackH + 18,
            child: CustomPaint(
              painter: _TrackPainter(
                hourStart: widget.hourStart,
                clips: widget.clips,
                position: widget.position,
                cached: widget.cached,
                padH: _padH,
                trackH: _trackH,
              ),
              size: Size(constraints.maxWidth, _trackH + 18),
            ),
          ),
        );
      },
    );
  }
}

class _TrackPainter extends CustomPainter {
  _TrackPainter({
    required this.hourStart,
    required this.clips,
    required this.position,
    required this.cached,
    required this.padH,
    required this.trackH,
  });

  final int hourStart;
  final List<ClipInfo> clips;
  final double position;
  final Set<int> cached;
  final double padH;
  final double trackH;

  @override
  void paint(Canvas canvas, Size size) {
    final usable = size.width - padH * 2;
    if (usable <= 0) return;
    final top = (size.height - trackH) / 2 - 4;
    final rect = Rect.fromLTWH(padH, top, usable, trackH);
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(6));

    // 底：整小时（含缺片区域）
    canvas.drawRRect(rrect, Paint()..color = const Color(0xFF232A32));

    // 每片：已缓存 = 亮块（拖过去秒开），未缓存 = 暗淡
    final segPaint = Paint();
    for (var i = 0; i < clips.length; i++) {
      final start = clips[i].epoch - hourStart;
      final x = padH + start / 3600 * usable;
      final w = (60 / 3600) * usable;
      segPaint.color = cached.contains(i)
          ? kMint.withValues(alpha: 0.92)
          : kMint.withValues(alpha: 0.16);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, top + 3, w < 1 ? 1 : w, trackH - 6),
          const Radius.circular(2),
        ),
        segPaint,
      );
    }

    // 刻度：每 10 分钟一根细线（不写数字，横轴含义靠当前位置读）
    final tickPaint = Paint()..color = Colors.white.withValues(alpha: 0.10);
    for (var m = 10; m < 60; m += 10) {
      final x = padH + (m * 60) / 3600 * usable;
      canvas.drawLine(
        Offset(x, top + trackH),
        Offset(x, top + trackH + 4),
        tickPaint,
      );
    }

    // 当前位置
    final px = padH + position / 3600 * usable;
    final linePaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 2;
    canvas.drawLine(
      Offset(px, top - 3),
      Offset(px, top + trackH + 3),
      linePaint,
    );
    canvas.drawCircle(
      Offset(px, top - 6),
      5,
      Paint()..color = kMint,
    );
    canvas.drawCircle(
      Offset(px, top - 6),
      2,
      Paint()..color = const Color(0xFF0C1116),
    );
  }

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.position != position ||
      !setEquals(old.cached, cached) ||
      old.clips.length != clips.length ||
      old.hourStart != hourStart;
}
