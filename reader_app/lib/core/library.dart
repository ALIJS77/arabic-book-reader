// The book library: each PDF is copied into the app's storage under its
// SHA-256, and its extraction is cached next to it (keyed by the pipeline
// version, so a newer core re-extracts automatically).

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'models.dart';
import 'pdfar.dart';

class Book {
  final String id; // sha256
  final String title;
  final int pageCount;
  final int exactPages;
  final int imagePages;
  final DateTime added;

  Book(this.id, this.title, this.pageCount, this.exactPages, this.imagePages, this.added);

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'pages': pageCount,
        'exact': exactPages,
        'image': imagePages,
        'added': added.toIso8601String(),
      };

  factory Book.fromJson(Map<String, dynamic> j) => Book(j['id'] as String, j['title'] as String, j['pages'] as int,
      j['exact'] as int, j['image'] as int, DateTime.parse(j['added'] as String));
}

class Progress {
  final int done, total;
  const Progress(this.done, this.total);
}

class Library {
  final Directory dir;
  Library._(this.dir);

  static Library? _instance;
  static Future<Library> open() async {
    if (_instance != null) return _instance!;
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}books');
    await dir.create(recursive: true);
    return _instance = Library._(dir);
  }

  File get _index => File('${dir.path}/library.json');
  String pdfPath(String id) => '${dir.path}/$id.pdf';
  File _cache(String id, int version) => File('${dir.path}/$id.v$version.json');

  Future<List<Book>> books() async {
    if (!await _index.exists()) return [];
    final list = jsonDecode(await _index.readAsString()) as List;
    return [for (final b in list) Book.fromJson(b as Map<String, dynamic>)]..sort((a, b) => b.added.compareTo(a.added));
  }

  Future<void> _save(List<Book> books) async {
    final tmp = File('${_index.path}.tmp');
    await tmp.writeAsString(jsonEncode([for (final b in books) b.toJson()]));
    await tmp.rename(_index.path);
  }

  /// Copies [sourcePath] into the library and extracts it.
  Future<Book> add(String sourcePath, String title, void Function(Progress) onProgress) async {
    final staging = File('${dir.path}/incoming-${DateTime.now().microsecondsSinceEpoch}.pdf');
    await File(sourcePath).copy(staging.path);
    try {
      final (info, pages) = await _extract(staging.path, onProgress);
      final pdf = File(pdfPath(info.sha256));
      if (!await pdf.exists()) {
        await staging.rename(pdf.path);
      }
      await _writeCache(info, pages);
      final book = Book(
        info.sha256,
        title,
        info.pageCount,
        pages.where((p) => p['state'] != 'ORIGINAL_IMAGE').length,
        pages.where((p) => p['state'] == 'ORIGINAL_IMAGE').length,
        DateTime.now(),
      );
      final all = (await books()).where((b) => b.id != book.id).toList()..add(book);
      await _save(all);
      return book;
    } finally {
      if (await staging.exists()) await staging.delete();
    }
  }

  Future<(DocInfo, List<Map<String, dynamic>>)> _extract(String path, void Function(Progress) onProgress) async {
    DocInfo? info;
    final pages = <Map<String, dynamic>>[];
    await for (final e in extractInBackground(path)) {
      switch (e) {
        case ExtractInfo():
          final i = DocInfo.fromJson(e.info);
          info = i;
          onProgress(Progress(0, i.pageCount));
        case ExtractPage():
          pages.add(e.page);
          onProgress(Progress(e.index + 1, info?.pageCount ?? 0));
        case ExtractDone():
          break;
        case ExtractError():
          throw PdfarException(e.message);
      }
    }
    if (info == null || pages.length != info.pageCount) throw PdfarException('لم تكتمل قراءة الملف');
    return (info, pages);
  }

  Future<void> _writeCache(DocInfo info, List<Map<String, dynamic>> pages) async {
    final f = _cache(info.sha256, info.pipelineVersion);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode({
      'info': {'pipeline_version': info.pipelineVersion, 'sha256': info.sha256, 'page_count': info.pageCount},
      'pages': pages,
    }));
    await tmp.rename(f.path);
  }

  /// Loads a book's pages; re-extracts when the cache is missing or older
  /// than the native core's pipeline version.
  Future<List<PageResult>> load(Book book, void Function(Progress) onProgress) async {
    final version = Pdfar.load().pipelineVersion;
    final f = _cache(book.id, version);
    if (!await f.exists()) {
      final (info, pages) = await _extract(pdfPath(book.id), onProgress);
      await _writeCache(info, pages);
    }
    final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    return [for (final p in j['pages'] as List) PageResult.fromJson(p as Map<String, dynamic>)];
  }

  Future<void> remove(Book book) async {
    final all = (await books()).where((b) => b.id != book.id).toList();
    await _save(all);
    for (final f in dir.listSync()) {
      final name = f.uri.pathSegments.last;
      if (name.startsWith(book.id)) await f.delete(recursive: true);
    }
  }
}
