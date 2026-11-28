import 'package:flutter/material.dart';

import 'library_page.dart';
import 'settings_page.dart';
import 'smb_service.dart';
import 'theme.dart';

/// 连接成功后的主界面：底部两个 Tab（查看回放 / 设置）。
/// 它是根路由，返回键等于退出 App，不会再回到连接页。
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.smb, required this.config});

  final SmbService smb;
  final SmbConfig config;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      body: IndexedStack(
        index: _tab,
        children: [
          LibraryPage(smb: widget.smb, config: widget.config),
          const SettingsPage(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        height: 56,
        backgroundColor: kPanel,
        indicatorColor: kMint.withValues(alpha: 0.18),
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.play_circle_outline),
            selectedIcon: Icon(Icons.play_circle, color: kMint),
            label: '回放',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings, color: kMint),
            label: '设置',
          ),
        ],
      ),
    );
  }
}
