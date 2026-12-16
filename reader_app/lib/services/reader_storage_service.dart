import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/book_models.dart';

class LastPosition {
  final String blockId;
  final int page;
  const LastPosition(this.blockId, this.page);
}

/// Local persistence (shared_preferences), scoped per book_id so several
/// books never overwrite each other's position or checkpoints.
class ReaderStorageService {
  final SharedPreferences _prefs;
  ReaderStorageService._(this._prefs);

  static Future<ReaderStorageService> create() async =>
      ReaderStorageService._(await SharedPreferences.getInstance());

  String _k(String bookId, String name) => 'reader.v1.$bookId.$name';
  static const _globalPrefsKey = 'reader.v1._global.preferences';

  // ---- Preferences (per book, falling back to the last used global ones) ----
  ReaderPreferences loadPreferences(String bookId) {
    final raw = _prefs.getString(_k(bookId, 'preferences')) ?? _prefs.getString(_globalPrefsKey);
    if (raw == null) return const ReaderPreferences();
    try {
      return ReaderPreferences.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      return const ReaderPreferences();
    }
  }

  Future<void> savePreferences(String bookId, ReaderPreferences p) async {
    final raw = jsonEncode(p.toJson());
    await _prefs.setString(_k(bookId, 'preferences'), raw);
    await _prefs.setString(_globalPrefsKey, raw);
  }

  // ---- Last read position ----
  LastPosition? loadLastPosition(String bookId) {
    final blockId = _prefs.getString(_k(bookId, 'lastBlockId'));
    if (blockId == null || blockId.isEmpty) return null;
    return LastPosition(blockId, _prefs.getInt(_k(bookId, 'lastPage')) ?? 1);
  }

  Future<void> saveLastPosition(String bookId, String blockId, int page) async {
    await _prefs.setString(_k(bookId, 'lastBlockId'), blockId);
    await _prefs.setInt(_k(bookId, 'lastPage'), page);
  }

  // ---- Checkpoints ----
  List<ReadingCheckpoint> loadCheckpoints(String bookId) {
    final raw = _prefs.getString(_k(bookId, 'checkpoints'));
    if (raw == null) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map>()
          .map((m) => ReadingCheckpoint.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCheckpoints(String bookId, List<ReadingCheckpoint> items) =>
      _prefs.setString(_k(bookId, 'checkpoints'), jsonEncode(items.map((c) => c.toJson()).toList()));
}
