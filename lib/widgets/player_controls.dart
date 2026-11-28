import 'package:flutter/material.dart';

import '../theme.dart';

/// 底部播放控件：后退 10 秒 / 上一段 / 播放暂停 / 下一段 / 前进 10 秒。
///
/// 只负责排布和回调，状态（是否可播、是否在播、上一下一段是否可用）
/// 由播放页给。播放/暂停的图标刷新必须由父级在状态变化后自己触发重建。
class PlayerControls extends StatelessWidget {
  const PlayerControls({
    super.key,
    required this.canPlay,
    required this.isPlaying,
    required this.hasPrev,
    required this.hasNext,
    required this.onSeekBy,
    required this.onPrev,
    required this.onNext,
    required this.onTogglePlay,
    this.padding = const EdgeInsets.fromLTRB(12, 2, 12, 14),
  });

  final bool canPlay;
  final bool isPlaying;
  final bool hasPrev;
  final bool hasNext;

  /// 正数前进、负数后退（秒）。
  final void Function(double seconds) onSeekBy;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final Future<void> Function() onTogglePlay;

  /// 控件行外边距（横屏底部条更贴边时用得到）。
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            tooltip: '后退 10 秒',
            onPressed: canPlay ? () => onSeekBy(-10) : null,
            icon: const Icon(Icons.replay_10, size: 24),
          ),
          IconButton(
            tooltip: '上一段',
            onPressed: hasPrev ? onPrev : null,
            icon: const Icon(Icons.skip_previous, size: 26),
          ),
          IconButton(
            onPressed: canPlay ? onTogglePlay : null,
            iconSize: 46,
            icon: Icon(
              isPlaying ? Icons.pause_circle_filled : Icons.play_circle_fill,
              color: kMint,
            ),
          ),
          IconButton(
            tooltip: '下一段',
            onPressed: hasNext ? onNext : null,
            icon: const Icon(Icons.skip_next, size: 26),
          ),
          IconButton(
            tooltip: '前进 10 秒',
            onPressed: canPlay ? () => onSeekBy(10) : null,
            icon: const Icon(Icons.forward_10, size: 24),
          ),
        ],
      ),
    );
  }
}
