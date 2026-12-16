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
          if (out.any((x) => x.bookId == book.bookId)) continue; // a corrected copy exists
          out.add(BookEntry(bookId: book.bookId, title: book.title, source: BookSource.asset, path: a));
        } catch (e) {
          debugPrint('Skipping invalid asset book $a: $e');
        }
      }
    } catch (e) {
      debugPrint('Asset manifest not available: $e');
    }

    final sample = buildSampleBook();
    if (!out.any((x) => x.bookId == sample.bookId)) out.add(BookEntry(bookId: sample.bookId, title: sample.title, source: BookSource.sample));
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

  /// Opens the phone's file picker (any file type). Null when cancelled.
  Future<XFile?> pickFile() {
    // Android: no filter, because many file managers report .json/.pdf with odd
    // types and would hide them. iOS needs explicit type identifiers.
    final groups = Platform.isIOS
        ? const [
            XTypeGroup(
              label: 'PDF / JSON',
              extensions: ['pdf', 'json'],
              uniformTypeIdentifiers: ['com.adobe.pdf', 'public.json', 'public.data'],
            ),
          ]
        : const <XTypeGroup>[];
    return openFile(acceptedTypeGroups: groups);
  }

  /// True when the file starts with the PDF signature "%PDF".
  Future<bool> isPdf(XFile f) async {
    final head = <int>[];
    await for (final chunk in f.openRead(0, 5)) {
      head.addAll(chunk);
      if (head.length >= 5) break;
    }
    return head.length >= 4 && String.fromCharCodes(head.take(4)) == '%PDF';
  }

  Future<Directory> _dir(String name) async {
    final d = Directory('${(await getApplicationDocumentsDirectory()).path}/$name');
    await d.create(recursive: true);
    return d;
  }

  static String _safe(String id) => id.replaceAll(RegExp(r'[^\w\-]'), '_');

  /// Copies a picked PDF into app storage. The id is derived from the name and
  /// size, so picking the same file again resumes its conversion.
  Future<({String path, String bookId, String title})> preparePdf(XFile f) async {
    final name = f.name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
    final size = await f.length();
    final slug = name.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '').toLowerCase();
    final hash = (name.codeUnits.fold<int>(7, (h, c) => (h * 31 + c) & 0x7fffffff)).toRadixString(36);
    final bookId = 'pdf-${slug.isEmpty ? '' : '${slug.length > 24 ? slug.substring(0, 24) : slug}-'}$hash-$size';
    final target = File('${(await _dir('pdfs')).path}/${_safe(bookId)}.pdf');
    if (!await target.exists() || await target.length() != size) {
      await f.saveTo(target.path);
    }
    return (path: target.path, bookId: bookId, title: name.isEmpty ? 'كتاب' : name);
  }

  Future<BookEntry> _register(BookDocument book, String raw) async {
    final file = File('${(await _dir('books')).path}/${_safe(book.bookId)}.json');
    await file.writeAsString(raw);
    final entry = BookEntry(bookId: book.bookId, title: book.title, source: BookSource.imported, path: file.path);
    final list = _imported()..removeWhere((e) => e.bookId == book.bookId);
    list.insert(0, entry);
    await _saveImported(list);
    return entry;
  }

  /// Saves a book converted on the phone into the library.
  Future<BookEntry> saveConverted(BookDocument book) => _register(book, jsonEncode(book.toJson()));

  /// Imports a book.json picked from the phone; throws FormatException if invalid.
  Future<BookEntry> importJson(XFile f) async {
    final raw = utf8.decode(await f.readAsBytes(), allowMalformed: true);
    final BookDocument book;
    try {
      book = await compute(_parseBook, raw);
    } catch (_) {
      throw const FormatException('الملف ليس كتاباً صالحاً (PDF أو book.json)');
    }
    if (book.blocks.isEmpty) throw const FormatException('الملف لا يحتوي على نصوص');
    return _register(book, raw);
  }

  Future<void> removeImported(BookEntry e) async {
    if (e.source != BookSource.imported) return;
    try {
      final f = File(e.path!);
      if (await f.exists()) await f.delete();
    } catch (_) {}
    // Books converted on the phone: remove their PDF copy and page cache too.
    try {
      final docs = (await getApplicationDocumentsDirectory()).path;
      final pdf = File('$docs/pdfs/${_safe(e.bookId)}.pdf');
      if (await pdf.exists()) await pdf.delete();
      final cache = Directory('$docs/convert_cache/${e.bookId}');
      if (await cache.exists()) await cache.delete(recursive: true);
    } catch (_) {}
    await _saveImported(_imported()..removeWhere((x) => x.bookId == e.bookId));
  }
}
