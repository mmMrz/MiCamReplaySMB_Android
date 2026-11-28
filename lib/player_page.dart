import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import 'clip_cache.dart';
import 'format.dart';
import 'hour_track.dart';
import 'naming.dart';
import 'smb_service.dart';
import 'widgets/download_overlay.dart';
import 'widgets/player_controls.dart';

/// 一小时一个可拖动的视频轨道：
/// 整片拉到本地临时目录 -> 本地播放 -> 播完接下一片；拖动轨道跨片段定位。
class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.smb,
    required this.device,
    required this.hour,
  });

  final SmbService smb;
  final String device;
  final HourDir hour;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> with WidgetsBindingObserver {
  late final int _hourStart = widget.hour.startEpoch;

  List<ClipInfo> _clips = const [];
  int _index = 0;

  VideoPlayerController? _ctl;

  /// 上一个控制器的画面（切片段时先留着显示，避免黑屏闪一下）。
  VideoPlayerController? _prevCtl;

  /// 当前实际该显示哪个控制器。
  VideoPlayerController? get _viewCtl => _ctl ?? _prevCtl;

  ClipCache? _cache;

  /// 是否还在这个页面（退出后停掉后台整小时预缓存）。
  bool _alive = true;

  /// 整小时静默预缓存是否在跑。
  bool _sweeping = false;

  bool _loading = true;
  String? _error;

  bool _download = false;
  double _dlProgress = 0;

  /// 本小时内的秒数（播放进度）。
  double _pos = 0;

  /// 拖动中的临时位置。
  bool _dragging = false;
  double _dragPos = 0;

  bool _finished = false;
  bool _advancing = false;

  /// 这一小时里已经确认在本地的片段（下标 -> 文件）。
  final Map<int, File> _ready = {};

  /// 正在下载中的片段（同一下标并发请求共享同一个 Future，避免重复拉）。
  final Map<int, Future<File>> _inflight = {};

  /// 切换片段令牌，丢弃过期异步结果。
  int _gen = 0;

  int _lastPaintedSec = -1;
  double _lastPaintedFrac = -1;

  // —— 横屏手势相关 ——
  /// 控制条是否可见（单击切换）。
  bool _chromeVisible = true;

  /// 亮度：靠一层黑色遮罩压暗（0 = 原图，0.8 = 很暗）。
  double _dim = 0;

  /// 音量（0..1，作用在播放器上）。
  double _volume = 1;

  /// 手势提示文字 + 消失计时。
  String? _hud;
  Timer? _hudTimer;

  /// 竖滑开始时落在左半还是右半。
  bool _vDragLeft = false;
  double _lastTapX = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 播放页允许自由旋转，退出时恢复竖屏。
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    _boot();
  }

  @override
  void didChangeMetrics() {
    _syncSystemUi();
    if (mounted) setState(() => _chromeVisible = true);
  }

  /// 横屏时进沉浸式（隐藏状态栏/导航栏），竖屏恢复。
  void _syncSystemUi() {
    if (!mounted) return;
    final wide = MediaQuery.of(context).orientation == Orientation.landscape;
    SystemChrome.setEnabledSystemUIMode(
      wide ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
  }

  Future<void> _toggleFullscreen() async {
    final wide = MediaQuery.of(context).orientation == Orientation.landscape;
    if (wide) {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
    } else {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
    _syncSystemUi();
  }

  @override
  void dispose() {
    _hudTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _gen++;
    _alive = false;
    _ctl?.dispose();
    _prevCtl?.dispose();
    // 退出页面只收尾索引，缓存目录保留（下次进来直接读本地）。
    _cache?.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    try {
      final clips = await widget.smb.listClips(widget.device, widget.hour.name);
      if (clips.isEmpty) throw StateError('这一小时没有可播放的片段');
      final cache = await ClipCache.open();
      if (!mounted) return;
      setState(() {
        _clips = clips;
        _cache = cache;
        _loading = false;
      });
      await _startAt(0);
      // 进到这一小时就开始整小时静默缓存，拖到哪都不用等。
      _sweepCache();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  int _startOf(int i) => _clips[i].epoch - _hourStart;

  String _smbPathOf(int i) => joinSmbPath([
        widget.smb.config?.rootPath ?? '',
        widget.device,
        widget.hour.name,
        _clips[i].fileName,
      ]);

  /// 拿本地文件：内存表 -> 磁盘缓存命中 -> 才去 SMB 拉。
  /// 同一片段并发请求共用一次下载。
  Future<File> _ensureLocal(int i) {
    final known = _ready[i];
    if (known != null) return _existsThenRelaunch(i, known);
    final running = _inflight[i];
    if (running != null) return running;
    final fut = _loadLocal(i);
    _inflight[i] = fut;
    return fut.whenComplete(() => _inflight.remove(i));
  }

  /// `_ready` 里记的文件可能被系统清掉了，掉链子就重来。
  Future<File> _existsThenRelaunch(int i, File known) async {
    if (await known.exists()) return known;
    _ready.remove(i);
    return _ensureLocal(i);
  }

  Future<File> _loadLocal(int i) async {
    final cache = _cache;
    if (cache == null) throw StateError('缓存目录未就绪');
    final clip = _clips[i];
    final hit = await cache.hit(widget.device, widget.hour.name, clip.fileName);
    if (hit != null) {
      _ready[i] = hit;
      if (mounted) setState(() {});
      return hit;
    }

    final dest = cache.fileFor(widget.device, widget.hour.name, clip.fileName);
    await dest.parent.create(recursive: true);
    final file = await widget.smb.downloadFile(
      _smbPathOf(i),
      dest.path,
      onProgress: (done, total) {
        if (!mounted || _index != i) return;
        setState(() => _dlProgress = total == 0 ? 0 : done / total);
      },
    );
    _ready[i] = file;
    await cache.register(file, await file.length());
    // 轨道上的“已缓存亮块”跟着长。
    if (mounted) setState(() {});
    return file;
  }

  /// 后台把这小时的片段全缓存到磁盘：每次挑离当前位置最近的一片，
  /// 所以拖动插队时能优先补上。连续失败 3 次就停（一般是网络断了）。
  Future<void> _sweepCache() async {
    if (_sweeping || _clips.isEmpty) return;
    _sweeping = true;
    try {
      var failStreak = 0;
      while (_alive && mounted) {
        final i = _nearestMissing();
        if (i == null) break;
        try {
          await _ensureLocal(i);
          await _cache?.evict(
            protectPrefix: '${widget.device}/${widget.hour.name}',
          );
          failStreak = 0;
        } catch (_) {
          failStreak++;
          if (failStreak >= 3) break;
        }
      }
    } finally {
      _sweeping = false;
    }
  }

  /// 离当前播放位置最近、还没到本地的一片。
  int? _nearestMissing() {
    for (var d = 1; d < _clips.length; d++) {
      final ahead = _index + d;
      if (ahead < _clips.length && _isMissing(ahead)) return ahead;
      final behind = _index - d;
      if (behind >= 0 && _isMissing(behind)) return behind;
    }
    return _isMissing(_index) ? _index : null;
  }

  bool _isMissing(int i) =>
      !_ready.containsKey(i) && !_inflight.containsKey(i);

  Future<void> _startAt(int i, {int offset = 0}) async {
    if (i < 0 || i >= _clips.length) return;
    final token = ++_gen;
    // 双缓冲：旧控制器先暂停但继续显示最后一帧，等新的初始化好了再销毁，
    // 这样跨片段拖动不会中间黑一下。
    final old = _ctl;
    if (old != null) {
      old.pause().catchError((_) {});
      _prevCtl = old;
    }
    _ctl = null;
    _advancing = false;

    final startSec = _startOf(i) + offset;
    setState(() {
      _index = i;
      _finished = false;
      _error = null;
      _download = !_ready.containsKey(i);
      _dlProgress = 0;
      _pos = startSec.toDouble();
      _lastPaintedSec = -1;
      _lastPaintedFrac = -1;
    });

    try {
      final file = await _ensureLocal(i);
      if (!mounted || token != _gen) return;

      final ctl = VideoPlayerController.file(file);
      await ctl.initialize();
      if (!mounted || token != _gen) {
        await ctl.dispose();
        return;
      }

      if (offset > 0) {
        await ctl.seekTo(Duration(milliseconds: offset * 1000));
      }
      await ctl.setVolume(_volume);
      ctl.addListener(() => _onTick(ctl, token));

      final prev = _prevCtl;
      _prevCtl = null;
      setState(() {
        _ctl = ctl;
        _download = false;
        _dlProgress = 0;
      });
      await ctl.play();
      // 新画面已经在播了，旧的才销毁。
      prev?.dispose().catchError((_) {});

      _sweepCache();
    } catch (e) {
      if (!mounted || token != _gen) return;
      setState(() {
        _download = false;
        _error = '$e';
      });
    }
  }

  void _onTick(VideoPlayerController ctl, int token) {
    if (token != _gen || !ctl.value.isInitialized || _dragging) return;
    final v = ctl.value;
    final sec = _startOf(_index) + v.position.inMilliseconds / 1000.0;

    // 每 0.25 秒刷一次界面，别为了进度条把 UI 拖死。
    final whole = sec.floor();
    final frac = (sec - whole);
    if (whole != _lastPaintedSec || (frac - _lastPaintedFrac).abs() > 0.25) {
      _lastPaintedSec = whole;
      _lastPaintedFrac = frac;
      if (mounted) setState(() => _pos = sec);
    }

    if (v.duration.inMilliseconds > 0 &&
        v.position >= v.duration &&
        !v.isPlaying &&
        !_advancing) {
      _advancing = true;
      _advance(token);
    }
  }

  Future<void> _advance(int token) async {
    if (token != _gen) return;
    if (_index + 1 < _clips.length) {
      await _startAt(_index + 1);
    } else if (mounted) {
      setState(() {
        _finished = true;
        _pos = 3600;
      });
    }
  }

  /// 由本小时内的秒数定位。落在当前片段里就直接在现有播放器上 seek，
  /// 不重建控制器、不重新拉片。
  Future<void> _seekTo(double t) async {
    final seek = locateInHour(_clips, _hourStart, t);
    if (seek == null) return;

    final ctl = _ctl;
    if (seek.index == _index &&
        ctl != null &&
        ctl.value.isInitialized &&
        !_download &&
        !_advancing) {
      setState(() {
        _pos = (_startOf(_index) + seek.offset).toDouble();
        _finished = false;
      });
      await ctl.seekTo(Duration(milliseconds: seek.offset * 1000));
      if (!ctl.value.isPlaying) await ctl.play();
      return;
    }

    await _startAt(seek.index, offset: seek.offset);
  }

  double get _displayPos => _dragging ? _dragPos : _pos;

  /// 显示用片段号：拖动时跟着手指算，别等松手才变。
  int get _displayIndex {
    if (!_dragging) return _index;
    final seek = locateInHour(_clips, _hourStart, _dragPos);
    return seek?.index ?? _index;
  }

  String _clockOf(double secondsInHour) => clockInHour(_hourStart, secondsInHour);

  int get _gapCount {
    var gaps = 0;
    for (var i = 0; i + 1 < _clips.length; i++) {
      final next = _startOf(i + 1);
      final end = _startOf(i) + 60;
      if (next - end > 2) gaps++;
    }
    return gaps;
  }

  String get _sizeLabel =>
      formatSumSize(_clips.fold<int>(0, (sum, c) => sum + c.size));

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).orientation == Orientation.landscape;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: wide
          ? null
          : AppBar(
              backgroundColor: Colors.black,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${widget.hour.dateKey} ${pad2(widget.hour.hour)}:00',
                    style: const TextStyle(fontSize: 15),
                  ),
                  if (_clips.isNotEmpty)
                    Text(
                      '${_clips.length} 段'
                      '${_sizeLabel.isEmpty ? '' : ' · 共 $_sizeLabel'}',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.white.withValues(alpha: 0.45),
                      ),
                    ),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: '全屏横屏',
                  onPressed: _toggleFullscreen,
                  icon: const Icon(Icons.fullscreen, size: 22),
                ),
              ],
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _viewCtl == null
              ? _buildError()
              : wide
                  ? _buildWideBody()
                  : _buildBody(),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SelectableText(
              _error ?? '未知错误',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFFFF8A80)),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () => _startAt(_index),
              child: const Text('重试本片'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    final ctl = _viewCtl;

    return Column(
      children: [
        Expanded(
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (ctl != null)
                AspectRatio(
                  aspectRatio: ctl.value.aspectRatio,
                  child: VideoPlayer(ctl),
                ),
              // 只有一片画面都没有（首次加载）时才盖遮罩，避免切换瞬间闪黑
              if (_download && ctl == null)
                DownloadOverlay(progress: _dlProgress, clip: _clips[_index]),
              if (_finished)
                const Text(
                  '这一小时播完了',
                  style: TextStyle(color: Colors.white70, fontSize: 15),
                ),
              if (_error != null && ctl != null)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 8,
                  child: Text(
                    '下一片出错：$_error',
                    style: const TextStyle(
                      color: Color(0xFFFF8A80),
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
        ),
        _buildTrackBar(),
        _buildControls(),
      ],
    );
  }

  void _showHud(String text) {
    _hudTimer?.cancel();
    setState(() => _hud = text);
    _hudTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _hud = null);
    });
  }

  /// 横屏：视频铺满。单击隐藏/显示控制条，双击左右侧 ±10 秒，
  /// 左半竖滑调亮度、右半竖滑调音量。
  Widget _buildWideBody() {
    final ctl = _viewCtl;

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _chromeVisible = !_chromeVisible),
          onDoubleTapDown: (d) => _lastTapX = d.localPosition.dx,
          onDoubleTap: () {
            final delta = _lastTapX < w / 2 ? -10.0 : 10.0;
            _seekTo(_pos + delta);
            _showHud(delta < 0 ? '« 10 秒' : '10 秒 »');
          },
          onVerticalDragStart: (d) {
            _vDragLeft = d.localPosition.dx < w / 2;
          },
          onVerticalDragUpdate: (d) {
            // 统一方向：上拉（dy 为负）= 增加，下拉 = 减少。
            if (_vDragLeft) {
              // 上拉变亮：遮罩从 0（原图）到 0.85（最暗）
              final next = (_dim + d.delta.dy / (h * 0.55)).clamp(0.0, 0.85);
              if (next != _dim) setState(() => _dim = next);
              _showHud('亮度 ${(100 - _dim / 0.85 * 100).round()}%');
            } else {
              final next =
                  (_volume - d.delta.dy / (h * 0.55)).clamp(0.0, 1.0);
              if (next != _volume) {
                setState(() => _volume = next);
                _ctl?.setVolume(next);
              }
              _showHud('音量 ${(_volume * 100).round()}%');
            }
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (ctl != null)
                Center(
                  child: AspectRatio(
                    aspectRatio: ctl.value.aspectRatio,
                    child: VideoPlayer(ctl),
                  ),
                ),
              // 亮度遮罩（只压暗画面，不碰系统亮度）
              if (_dim > 0)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Container(
                      color: Colors.black.withValues(alpha: _dim),
                    ),
                  ),
                ),
              if (_download && ctl == null)
                DownloadOverlay(
                  progress: _dlProgress,
                  clip: _clips[_index],
                ),
              if (_finished)
                const Center(
                  child: Text(
                    '这一小时播完了',
                    style: TextStyle(color: Colors.white70, fontSize: 15),
                  ),
                ),
              // 顶部：返回 + 标题（单击可一起隐藏）
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  ignoring: !_chromeVisible,
                  child: AnimatedOpacity(
                    opacity: _chromeVisible ? 1 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Container(
                      padding: EdgeInsets.only(
                        left: 4,
                        right: 4,
                        top: MediaQuery.of(context).viewPadding.top,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.7),
                            Colors.transparent,
                          ],
                        ),
                      ),
                      child: Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: const Icon(Icons.arrow_back, size: 22),
                          ),
                          Text(
                            '${widget.hour.dateKey} '
                            '${pad2(widget.hour.hour)}:00 · '
                            '${_clips.length} 段',
                            style: const TextStyle(fontSize: 12),
                          ),
                          const Spacer(),
                          IconButton(
                            tooltip: '退出全屏',
                            onPressed: _toggleFullscreen,
                            icon: const Icon(Icons.fullscreen_exit, size: 22),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // 底部：轨道 + 控件，贴屏幕底
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  ignoring: !_chromeVisible,
                  child: AnimatedOpacity(
                    opacity: _chromeVisible ? 1 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Container(
                      padding: const EdgeInsets.only(bottom: 4),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.82),
                            Colors.black.withValues(alpha: 0.45),
                            Colors.transparent,
                          ],
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_error != null && ctl != null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                              child: Text(
                                '下一片出错：$_error',
                                style: const TextStyle(
                                  color: Color(0xFFFF8A80),
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          _buildTrackBar(),
                          _buildControls(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // 手势提示
              if (_hud != null)
                Center(
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        _hud!,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTrackBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 6, 0, 0),
      child: Column(
        children: [
          // 缺片提示放在轨道上方，别把轨道和操作按钮顶开
          if (_gapCount > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                '本小时有 $_gapCount 处缺片，拖到空白会自动跳到下一段',
                style: TextStyle(
                  fontSize: 10,
                  color: Colors.white.withValues(alpha: 0.3),
                ),
              ),
            ),
          HourTrack(
            hourStart: _hourStart,
            clips: _clips,
            position: _displayPos,
            cached: _ready.keys.toSet(),
            onScrubStart: () {
              setState(() {
                _dragging = true;
                _dragPos = _pos;
              });
              final ctl = _ctl;
              if (ctl != null && ctl.value.isPlaying) ctl.pause();
            },
            onScrub: (sec) => setState(() => _dragPos = sec),
            onScrubEnd: (sec) {
              setState(() => _dragging = false);
              _seekTo(sec);
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 2, 18, 0),
            child: Row(
              children: [
                Text(
                  '第 ${_displayIndex + 1}/${_clips.length} 段 · '
                  '${_clockOf(_displayPos)}',
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.white.withValues(alpha: 0.55),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildControls() {
    final ctl = _ctl;
    final canPlay = ctl != null && ctl.value.isInitialized;

    return PlayerControls(
      canPlay: canPlay,
      isPlaying: canPlay && ctl.value.isPlaying,
      hasPrev: _index > 0,
      hasNext: _index + 1 < _clips.length,
      onSeekBy: (delta) => _seekTo(_pos + delta),
      onPrev: () => _startAt(_index - 1),
      onNext: () => _startAt(_index + 1),
      onTogglePlay: _togglePlay,
    );
  }

  /// 暂停后进度不再变化、`_onTick` 不会触发重建，所以这里必须自己刷状态，
  /// 否则播放/暂停图标不更新。
  Future<void> _togglePlay() async {
    final ctl = _ctl;
    if (ctl == null) return;
    if (ctl.value.isPlaying) {
      await ctl.pause();
    } else {
      await ctl.play();
    }
    if (mounted) setState(() {});
  }
}
