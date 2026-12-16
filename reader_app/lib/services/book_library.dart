import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/sample_book.dart';
import '../models/book_models.dart';

enum BookSource { sample, asset, imported }

class BookEntry {
  final String bookId;
  final String title;
  final BookSource source;
  final String? path; // asset key or file path

  const BookEntry({required this.bookId, required this.title, required this.source, this.path});

  Map<String, dynamic> toJson() => {'bookId': bookId, 'title': title, 'path': path};

  factory BookEntry.importedFromJson(Map<String, dynamic> j) => BookEntry(
        bookId: (j['bookId'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        source: BookSource.imported,
        path: j['path'] as String?,
      );
}

BookDocument _parseBook(String raw) =>
    BookDocument.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));

/// Lists and loads books from three places:
///  1. the built-in sample (always available),
///  2. any *.json bundled in assets/books/,
///  3. book.json files the user imported from the phone (copied to app storage).
class BookLibrary {
  static const _importedKey = 'library.v1.imported';
  final SharedPreferences _prefs;
  BookLibrary(this._prefs);

  List<BookEntry> _imported() {
    final raw = _prefs.getString(_importedKey);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .whereType<Map>()
          .map((m) => BookEntry.importedFromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveImported(List<BookEntry> list) =>
      _prefs.setString(_importedKey, jsonEncode(list.map((e) => e.toJson()).toList()));

  Future<List<BookEntry>> listBooks() async {
    final out = <BookEntry>[];
    out.addAll(_imported());

    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final assets = manifest.listAssets().where((a) => a.startsWith('assets/books/') && a.endsWith('.json'));
      for (final a in assets) {
        try {
          final book = await compute(_parseBook, await rootBundle.loadString(a));
          out.add(BookEntry(bookId: book.bookId, title: book.title, source: BookSource.asset, path: a));
        } catch (e) {
          debugPrint('Skipping invalid asset book $a: $e');
        }
      }
    } catch (e) {
      debugPrint('Asset manifest not available: $e');
    }

    final sample = buildSampleBook();
    out.add(BookEntry(bookId: sample.bookId, title: sample.title, source: BookSource.sample));
    return out;
  }

  Future<BookDocument> load(BookEntry e) async {
    switch (e.source) {
      case BookSource.sample:
        return buildSampleBook();
      case BookSource.asset:
        return compute(_parseBook, await rootBundle.loadString(e.path!));
      case BookSource.imported:
        return compute(_parseBook, await File(e.path!).readAsString());
    }
  }

  /// Lets the user pick a book.json from the phone. Returns the new entry,
  /// null if cancelled; throws FormatException for an invalid file.
  Future<BookEntry?> importFromDevice() async {
    // Android: no filter, because many file managers report .json as
    // octet-stream/text and would hide it. iOS needs explicit type identifiers.
    final groups = Platform.isIOS
        ? const [
            XTypeGroup(label: 'JSON', extensions: ['json'], uniformTypeIdentifiers: ['public.json', 'public.data']),
          ]
        : const <XTypeGroup>[];
    final XFile? f = await openFile(acceptedTypeGroups: groups);
    if (f == null) return null;
    final raw = utf8.decode(await f.readAsBytes(), allowMalformed: true);

    final BookDocument book;
    try {
      book = await compute(_parseBook, raw);
    } catch (_) {
      throw const FormatException('الملف ليس book.json صالحاً');
    }
    if (book.blocks.isEmpty) throw const FormatException('الملف لا يحتوي على نصوص (blocks)');

    final dir = Directory('${(await getApplicationDocumentsDirectory()).path}/books');
    await dir.create(recursive: true);
    final safeId = book.bookId.replaceAll(RegExp(r'[^\w\-]'), '_');
    final file = File('${dir.path}/$safeId.json');
    await file.writeAsString(raw);

    final entry = BookEntry(bookId: book.bookId, title: book.title, source: BookSource.imported, path: file.path);
    final list = _imported()..removeWhere((e) => e.bookId == book.bookId);
    list.insert(0, entry);
    await _saveImported(list);
    return entry;
  }

  Future<void> removeImported(BookEntry e) async {
    if (e.source != BookSource.imported) return;
    try {
      final f = File(e.path!);
      if (await f.exists()) await f.delete();
    } catch (_) {}
    await _saveImported(_imported()..removeWhere((x) => x.bookId == e.bookId));
  }
}
