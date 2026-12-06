import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/anime_theme.dart';
import 'presentation/shell/main_shell.dart';

class KuroasaeApp extends ConsumerWidget {
  const KuroasaeApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeSettingsProvider);
    final accent = theme.preset.accent;

    return MaterialApp(
      title: 'Kuroasae',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        colorScheme: ColorScheme.dark(
          primary: accent,
          secondary: theme.preset.secondaryAccent,
          surface: const Color(0xFF101018),
        ),
        scaffoldBackgroundColor: Colors.black,
        snackBarTheme: const SnackBarThemeData(
          backgroundColor: Color(0xFF1F1F2E),
          contentTextStyle: TextStyle(color: Colors.white),
          behavior: SnackBarBehavior.floating,
        ),
      ),
      home: const MainShell(),
    );
  }
}
