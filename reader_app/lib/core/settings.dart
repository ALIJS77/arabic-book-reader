import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ReaderTheme { light, sepia, dark }

class ReaderColors {
  final Color background, text, muted, verse, verseBackground, highlight, card;
  const ReaderColors(this.background, this.text, this.muted, this.verse, this.verseBackground, this.highlight, this.card);

  static ReaderColors of(ReaderTheme t) => switch (t) {
        ReaderTheme.light => const ReaderColors(Color(0xFFFFFFFF), Color(0xFF1B1B1B), Color(0xFF6B6B6B), Color(0xFF0B5D3B),
            Color(0x140B5D3B), Color(0x66FFD54F), Color(0xFFF4F4F4)),
        ReaderTheme.sepia => const ReaderColors(Color(0xFFF6EEDC), Color(0xFF3B2F22), Color(0xFF7A6A55), Color(0xFF1F5E3A),
            Color(0x181F5E3A), Color(0x66E0A526), Color(0xFFEDE2C8)),
        ReaderTheme.dark => const ReaderColors(Color(0xFF121212), Color(0xFFE6E6E6), Color(0xFF9E9E9E), Color(0xFF7FD3A6),
            Color(0x1A7FD3A6), Color(0x55FFC107), Color(0xFF1E1E1E)),
      };
}

class Settings {
  final SharedPreferences _p;
  Settings._(this._p);

  static Settings? _instance;
  static Future<Settings> load() async => _instance ??= Settings._(await SharedPreferences.getInstance());

  static const minFont = 12.0, maxFont = 72.0;

  ReaderTheme get theme => ReaderTheme.values[(_p.getInt('theme') ?? 0).clamp(0, ReaderTheme.values.length - 1)];
  set theme(ReaderTheme t) => _p.setInt('theme', t.index);

  double get lineHeight => _p.getDouble('lineHeight') ?? 2.0;
  set lineHeight(double v) => _p.setDouble('lineHeight', v);

  double fontSize(String bookId) => _p.getDouble('font:$bookId') ?? 22;
  void setFontSize(String bookId, double v) => _p.setDouble('font:$bookId', v);

  int lastPage(String bookId) => _p.getInt('page:$bookId') ?? 0;
  void setLastPage(String bookId, int v) => _p.setInt('page:$bookId', v);
}
