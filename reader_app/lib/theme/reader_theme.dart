import 'package:flutter/material.dart';

import '../models/book_models.dart';

class ReaderPalette {
  final Color background;
  final Color text;
  final Color secondary;
  final Color accent;
  final Color divider;
  final Color bar;
  final Brightness brightness;

  const ReaderPalette({
    required this.background,
    required this.text,
    required this.secondary,
    required this.accent,
    required this.divider,
    required this.bar,
    required this.brightness,
  });

  static ReaderPalette of(ReaderThemeMode mode) {
    switch (mode) {
      case ReaderThemeMode.light:
        return const ReaderPalette(
          background: Color(0xFFFFFFFF),
          text: Color(0xFF1E1E1E),
          secondary: Color(0xFF7A7A7A),
          accent: Color(0xFF1F6F5C),
          divider: Color(0xFFE2E2E2),
          bar: Color(0xFFF6F6F6),
          brightness: Brightness.light,
        );
      case ReaderThemeMode.sepia:
        return const ReaderPalette(
          background: Color(0xFFF5ECD7),
          text: Color(0xFF3B2F22),
          secondary: Color(0xFF8C7A62),
          accent: Color(0xFF8A5A2B),
          divider: Color(0xFFDCCBA8),
          bar: Color(0xFFEDE1C6),
          brightness: Brightness.light,
        );
      case ReaderThemeMode.dark:
        return const ReaderPalette(
          background: Color(0xFF121212),
          text: Color(0xFFE3E3E3),
          secondary: Color(0xFF9A9A9A),
          accent: Color(0xFF7FC8B2),
          divider: Color(0xFF2C2C2C),
          bar: Color(0xFF1C1C1C),
          brightness: Brightness.dark,
        );
    }
  }

  static String label(ReaderThemeMode mode) {
    switch (mode) {
      case ReaderThemeMode.light:
        return 'فاتح';
      case ReaderThemeMode.sepia:
        return 'ورقي';
      case ReaderThemeMode.dark:
        return 'داكن';
    }
  }

  ThemeData toThemeData() {
    final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: brightness).copyWith(
      primary: accent,
      surface: bar,
      onSurface: text,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      // AppBar / BottomAppBar colours are set directly on the widgets so the
      // code compiles across Flutter versions (their theme classes changed).
      dividerColor: divider,
      iconTheme: IconThemeData(color: text),
    );
  }
}
