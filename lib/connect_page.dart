import 'package:dart_smb2/dart_smb2.dart';
import 'package:flutter/material.dart';

import 'home_shell.dart';
import 'smb_service.dart';
import 'theme.dart';

class ConnectPage extends StatefulWidget {
  const ConnectPage({super.key});

  @override
  State<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends State<ConnectPage> {
  final _host = TextEditingController(text: kDefaultHost);
  final _share = TextEditingController(text: kDefaultShare);
  final _user = TextEditingController(text: kDefaultUser);
  final _pass = TextEditingController();
  final _root = TextEditingController(text: kDefaultRootPath);

  final _smb = SmbService();
  bool _busy = false;
  bool _showPass = false;
  String? _error;
  String? _hint;

  @override
  void initState() {
    super.initState();
    SmbConfig.load().then((cfg) {
      if (!mounted) return;
      setState(() {
        _host.text = cfg.host;
        _share.text = cfg.share;
        _user.text = cfg.user;
        _pass.text = cfg.password;
        _root.text = cfg.rootPath;
      });
    });
  }

  @override
  void dispose() {
    _host.dispose();
    _share.dispose();
    _user.dispose();
    _pass.dispose();
    _root.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _hint = null;
    });

    final cfg = SmbConfig(
      host: _host.text,
      share: _share.text,
      user: _user.text,
      password: _pass.text,
      rootPath: _root.text,
    );

    try {
      await _smb.connect(cfg);
      await cfg.save();
      if (!mounted) return;
      setState(() => _busy = false);
      // pushReplacement：登录页不再压栈，进去就回不来了，
      // 只有退 App / 被断线才重新登。
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => HomeShell(smb: _smb, config: cfg),
        ),
      );
    } catch (e) {
      debugPrint('[connect] failed: $e');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _describeError(e);
        _hint = _hintFor(e);
      });
    }
  }

  /// 把底层异常翻成人话，方便判断是认证、网络还是路径问题。
  String _describeError(Object e) {
    if (e is Smb2Exception) {
      final buf = StringBuffer('连不上（${e.type.name}）：${e.message}');
      if (e.errorCode != null) buf.write(' [errno ${e.errorCode}]');
      return buf.toString();
    }
    return '连不上：$e';
  }

  String _hintFor(Object e) {
    if (e is Smb2Exception) {
      switch (e.type) {
        case Smb2ErrorType.auth:
          return '账号或密码不对。共享账号密码就是 NAS / 路由器后台里 Samba（共享）'
              '设置那一栏填的，和电脑登录密码无关。填不对就一直连不上。';
        case Smb2ErrorType.connection:
        case Smb2ErrorType.timeout:
          return '网络层就没通：确认手机连的是同一个 WiFi、地址和端口填对了、'
              '445 端口没被防火墙挡（电脑上能访问共享说明 NAS 侧开着 SMB）。';
        case Smb2ErrorType.fileNotFound:
        case Smb2ErrorType.accessDenied:
          return '连上了但找不到共享或没权限：共享名要写共享根目录的名字（不带 \\\\ 前缀），'
              '中文共享名如果一直失败，可以试试改成英文再连。';
        default:
          return '错误码 ${e.errorCode ?? '-'}，把这段原文发我。';
      }
    }
    return '把这段报错原文发我。';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 16),
                  const Text(
                    '米家回看',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '直连 NAS 的 SMB 共享，不经电脑中转',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.55),
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _host,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'NAS 地址',
                      hintText: '192.168.1.10',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _share,
                    decoration: const InputDecoration(
                      labelText: '共享名',
                      hintText: 'xiaomi_camera_videos 或 usb_share',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _root,
                    decoration: const InputDecoration(
                      labelText: '共享下的子路径（可空）',
                      hintText: 'xiaomi_camera_videos',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _user,
                          decoration: const InputDecoration(
                            labelText: '用户名（可空）',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _pass,
                          obscureText: !_showPass,
                          decoration: InputDecoration(
                            labelText: '密码（可空）',
                            suffixIcon: IconButton(
                              tooltip: _showPass ? '隐藏密码' : '查看密码',
                              onPressed: () =>
                                  setState(() => _showPass = !_showPass),
                              icon: Icon(
                                _showPass
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _busy ? null : _connect,
                    style: FilledButton.styleFrom(
                      backgroundColor: kMint,
                      foregroundColor: const Color(0xFF0C1116),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('连接并浏览'),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 14),
                    SelectableText(
                      _error!,
                      style: const TextStyle(
                        color: Color(0xFFFF8A80),
                        fontSize: 13,
                      ),
                    ),
                    if (_hint != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        _hint!,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.5),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 24),
                  Text(
                    '账号密码存在手机本地（明文），只为了少输几次。'
                    '共享建议建个只读账号。',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.35),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
