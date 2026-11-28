import 'package:flutter/material.dart';

import '../naming.dart';
import '../theme.dart';

/// 首次加载某片段时的进度遮罩（只在“一片画面都没有”的时候盖，
/// 切换片段时有旧帧顶着，不盖）。
class DownloadOverlay extends StatelessWidget {
  const DownloadOverlay({
    super.key,
    required this.progress,
    required this.clip,
  });

  final double progress;
  final ClipInfo clip;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black.withValues(alpha: 0.6),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '拉取片段 ${clip.startLabel}',
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: 180,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                color: kMint,
                backgroundColor: Colors.white24,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${(progress * 100).toStringAsFixed(0)}%',
            style: TextStyle(
              fontSize: 12,
              color: Colors.white.withValues(alpha: 0.6),
            ),
          ),
        ],
      ),
    );
  }
}
