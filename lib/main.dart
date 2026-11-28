import 'package:flutter/material.dart';

import 'connect_page.dart';
import 'theme.dart';

void main() {
  runApp(const MicamApp());
}

class MicamApp extends StatelessWidget {
  const MicamApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: kMint,
      brightness: Brightness.dark,
    ).copyWith(primary: kMint, surface: kBg);

    return MaterialApp(
      title: '米家回看',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: kBg,
        appBarTheme: const AppBarTheme(
          backgroundColor: kBg,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: kPanel,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      home: const ConnectPage(),
    );
  }
}
