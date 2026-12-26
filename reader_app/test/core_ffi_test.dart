// Runs the real Rust core through dart:ffi (desktop): proves that text crosses
// the FFI boundary byte-for-byte. Needs pdfar.dll / libpdfar.so:
//   PDFAR_LIB=<cargo target>/release/pdfar.dll flutter test test/core_ffi_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:book_reader/core/models.dart';
import 'package:book_reader/core/pdfar.dart';
import 'package:book_reader/core/scan.dart';
import 'package:book_reader/core/search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final lib = Platform.environment['PDFAR_LIB'];
  final skip = lib == null ? 'set PDFAR_LIB to the built core library' : null;
  const pdf = '../corpus/word2010_alhadi.pdf';

  test('UTF-8 round trip', () {
    final p = Pdfar.load(libraryPath: lib);
    const s = 'بِسْمِ اللَّهِ الرَّحْمَٰنِ ﴿١﴾ لله ﷲ abc';
    expect(p.echo(s), s);
  }, skip: skip);

  test('a sure verse is shown from the Mushaf, the rest as it was read', () {
    final p = Pdfar.load(libraryPath: lib);
    final read = 'قال: ﴿الله ور السموات والارض مثل ثوره كمشكوة فيها مصباح﴾(١) وقال'.split(' ');
    final w = withVerses([for (final t in read) OcrWord(t, 90, 0, 0, 1, 1, 0)], p.versesJson);
    expect(w.first.text, 'قال:');
    expect(w.first.verse, isNull);
    expect(w[2].text, 'نُورُ');
    expect(w[2].read, 'ور');
    expect(w[2].verse, 'النور 35');
    expect(w[9].text, startsWith('مِصْبَاحٌ﴾(١)'));
    expect(w.last.verse, isNull);
    // an engine error leaves the reading alone
    expect(withVerses(w, (_) => '{"error": "x"}').length, w.length);
  }, skip: skip);

  test('pages 1-2 equal the owner-verified text', () {
    final p = Pdfar.load(libraryPath: lib);
    final h = p.open(pdf);
    try {
      final info = jsonDecode(p.infoJson(h)) as Map<String, dynamic>;
      expect(info['page_count'], 22);
      final out = StringBuffer();
      final pages = <PageResult>[];
      for (var i = 0; i < 22; i++) {
        final r = PageResult.fromJson(jsonDecode(p.pageJson(h, i)) as Map<String, dynamic>);
        pages.add(r);
        expect(r.state, isNot(PageState.originalImage), reason: 'page ${i + 1}');
        if (i < 2) {
          out.writeln('===== page ${i + 1}');
          for (final l in r.lines) {
            out.writeln(l);
          }
        }
      }
      final verified = File('../corpus/word2010_alhadi.p1-2.verified.txt').readAsStringSync().replaceAll('\r\n', '\n');
      expect(out.toString().trim(), verified.trim());

      // search ignores harakat: plain query finds the vocalised verse text
      expect(search(pages, 'الكرامات'), isNotEmpty);
    } finally {
      p.close(h);
    }
  }, skip: skip);

  test('bad file gives an Arabic-readable error, not a crash', () {
    final p = Pdfar.load(libraryPath: lib);
    expect(() => p.open('does-not-exist.pdf'), throwsA(isA<PdfarException>()));
  }, skip: skip);
}
