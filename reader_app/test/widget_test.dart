import 'package:flutter_test/flutter_test.dart';

import 'package:book_reader/data/sample_book.dart';
import 'package:book_reader/models/book_models.dart';
import 'package:book_reader/services/book_search.dart';
import 'package:book_reader/services/page_index.dart';

void main() {
  test('book.json round-trip and tolerant parsing', () {
    final book = BookDocument.fromJson({
      'book_id': 'x',
      'title': 'ت',
      'blocks': [
        {'id': 'p001_b001', 'page': 1, 'type': 'heading', 'text': 'الفصل'},
        {'page': '2', 'type': 'page_marker', 'text': 'صفحة 2'},
        {'id': 'p002_b001', 'type': 'footnote', 'text': '(1) حاشية'},
        {'id': 'p002_b002', 'page': 2, 'type': 'weird', 'text': 'نص'},
      ],
    });
    expect(book.blocks.length, 4);
    expect(book.totalPages, 2);
    expect(book.blocks[2].page, 2); // missing page inherits previous
    expect(book.blocks[2].type, BookBlockType.footnote);
    expect(book.blocks[3].type, BookBlockType.unknown);
    expect(BookDocument.fromJson(book.toJson()).blocks.length, 4);
  });

  test('page index jumps to next page with content', () {
    final idx = PageIndex(buildSampleBook());
    expect(idx.indexForPage(1), 0);
    final i11 = idx.indexForPage(11)!; // page 11 is blank in the sample
    expect(idx.book.blocks[i11].page, 12);
  });

  test('page image pattern', () {
    const b = BookDocument(
        bookId: 'b', title: 't', language: 'ar', totalPages: 1, blocks: [],
        pageImagePattern: 'pages/page_{page:04d}.jpg');
    expect(b.pageImagePath(7), 'assets/pages/page_0007.jpg');
  });

  test('arabic search normalisation', () {
    expect(normalizeArabic('الصَّلاةُ'), normalizeArabic('الصلاه'));
    expect(normalizeArabic('إلى'), 'الي');
  });
}
