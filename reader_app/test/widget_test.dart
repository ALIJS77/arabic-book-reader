import 'package:flutter_test/flutter_test.dart';

import 'package:book_reader/data/sample_book.dart';
import 'package:book_reader/models/book_models.dart';
import 'package:book_reader/services/book_search.dart';
import 'package:book_reader/services/page_index.dart';
import 'package:book_reader/services/pdf_converter.dart';
import 'package:book_reader/services/deep_check.dart';
import 'package:book_reader/services/quran_check.dart';
import 'package:book_reader/services/word_check.dart';

void main() {
  test('hOCR parsing keeps lines, words, paragraphs and confidence', () {
    final hocr = _hocrPage([
      _hocrLine(1, 40, 30, 'كتاب الاختبار'),
      _hocrLine(2, 300, 60, 'الفصل الأول') ,
      _hocrLine(3, 400, 40, 'هذه فقرة طويلة &amp; فيها') + _hocrLine(4, 445, 40, 'سطر ثان من الفقرة.'),
    ]);
    final lines = parseHocr(hocr);
    expect(lines.length, 4);
    expect(lines[2].text, 'هذه فقرة طويلة & فيها');
    expect(lines[2].par, lines[3].par);
    expect(lines[1].par, isNot(lines[2].par));
    expect(lines[0].conf, 91);
    expect(lines[1].y1 - lines[1].y0, 60);
  });

  test('page structure: running header and page numbers removed, heading, paragraph, footnote', () {
    final pages = <OcrPage>[];
    for (var p = 1; p <= 4; p++) {
      final lines = <OcrLine>[
        OcrLine('كتاب الاختبار', 600, 40, 1200, 70, 1, 95), // running header
        if (p == 1) OcrLine('الفصل الأول', 600, 300, 1200, 360, 2, 95),
        OcrLine('هذه فقرة من الصفحة $p تمتد على أكثر من سطر', 100, 400, 1700, 440, 3, 95),
        OcrLine('وهذا السطر الثاني منها.', 100, 445, 1700, 485, 3, 95),
        OcrLine('فقرة ثانية قصيرة في الصفحة.', 100, 520, 1700, 560, 4, 95),
        OcrLine('(1) حاشية صغيرة في أسفل الصفحة', 100, 2200, 1700, 2228, 5, 95),
        OcrLine('تكملة الحاشية', 100, 2232, 1700, 2260, 5, 95),
        OcrLine('${p + 10}', 850, 2500, 950, 2540, 6, 95), // printed page number
      ];
      pages.add(OcrPage(p, 1800, 2600, lines));
    }
    final book = buildBook(pages, bookId: 'b', title: 't', totalPages: 4);
    final texts = book.blocks.map((b) => b.text).toList();
    expect(texts.where((t) => t.contains('كتاب الاختبار')), isEmpty);
    expect(book.blocks.first.type, BookBlockType.heading);
    expect(book.blocks[1].text, 'هذه فقرة من الصفحة 1 تمتد على أكثر من سطر وهذا السطر الثاني منها.');
    expect(book.blocks.where((b) => b.type == BookBlockType.footnote).length, 4);
    final marker = book.blocks.firstWhere((b) => b.type == BookBlockType.pageMarker);
    expect(marker.page, 2);
    expect(marker.printedPage, '12');
    expect(texts.where((t) => t.trim() == '12'), isEmpty);
  });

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

  test('line positions are kept and map back into the paragraph text', () {
    final page = OcrPage(1, 1000, 2000, const [
      OcrLine('السطر الأول من الفقرة', 100, 300, 900, 340, 1, 90),
      OcrLine('والسطر الثاني منها.', 100, 345, 900, 385, 1, 90),
    ]);
    final book = buildBook([page], bookId: 'x', title: 't', totalPages: 1);
    final b = book.blocks.single;
    expect(b.source!.length, 2);
    expect(b.source!.first.y0, closeTo(0.15, 1e-9));
    final r = b.lineRanges()!;
    expect(b.text.substring(r[1].$1, r[1].$2), 'والسطر الثاني منها.');
    // correcting a line and round-tripping through JSON
    final fixed = b.copyWith(text: b.text.replaceRange(r[0].$1, r[0].$2, 'السطر الاول المصحح'), edited: true);
    final back = BookBlock.fromJson(fixed.toJson());
    expect(back.edited, true);
    expect(back.source!.length, 2);
    expect(back.text.startsWith('السطر الاول المصحح'), true);
  });

  group('word rules', () {
    final dict = ArabicDictionary.fromFrequencies({'كتاب': 500, 'العلم': 300, 'في': 900, 'هذا': 800, 'من': 900});
    BookDocument bookWith(String line, List<int> wc) {
      final page = OcrPage(1, 1000, 2000, [OcrLine(line, 100, 300, 900, 340, 1, 90, wc: wc)]);
      return buildBook([page], bookId: 'w', title: 't', totalPages: 1);
    }

    test('dot error is suspicious and gets the right suggestion; correct words are not', () {
      final book = bookWith('هذا كناب في العلم', [96, 90, 96, 96]);
      final c = WordChecker(dict, book);
      expect(c.isSuspicious('كناب', 90), true);
      expect(c.suggestions('كناب').first, 'كتاب');
      expect(c.isSuspicious('كتاب', 90), false);
      expect(c.isSuspicious('والكتاب', 90), false); // prefix + known word
      expect(c.isSuspicious('كتابx', 99), true); // mixed Arabic + Latin
      expect(c.isSuspicious('العلم', 40), true); // low confidence
      book.confirmedWords.add('كناب');
      expect(c.isSuspicious('كناب', 40), false); // rule 1: confirmed
    });

    test('page merge changes only suspicious words', () {
      final book = bookWith('هذا كناب في العلم', [96, 70, 96, 96]);
      final c = WordChecker(dict, book);
      // The fresh reading differs in TWO words: a suspicious one and a correct one.
      final fresh = OcrPage(1, 2000, 4000, [OcrLine('هدا كتاب في العلم', 200, 600, 1800, 680, 1, 95, wc: [60, 95, 96, 96])]);
      final changes = planPageMerge(book, 1, fresh, c);
      expect(changes.length, 1);
      expect(changes.single.token.text, 'كناب');
      expect(changes.single.newWord, 'كتاب');
      applyChanges(book, changes);
      expect(book.blocks.single.text, 'هذا كتاب في العلم'); // «هذا» untouched
    });

    test('replacing a word keeps punctuation and marks it trusted', () {
      final book = bookWith('قال: «كناب»، ثم', [96, 60, 96]);
      final b = book.blocks.single;
      final t = tokenize(b)[1];
      final nb = replaceWord(b, t, 'كتاب');
      expect(nb.text, 'قال: «كتاب»، ثم');
      expect(tokenize(nb)[1].conf, 100);
    });
  });

  group('Quran and names of Allah', () {
    final q = QuranIndex.fromText(
      '2\t255\tاللَّهُ لَا إِلَٰهَ إِلَّا هُوَ الْحَيُّ الْقَيُّومُ ۚ لَا تَأْخُذُهُ سِنَةٌ وَلَا نَوْمٌ\n'
          '112\t1\tقُلْ هُوَ اللَّهُ أَحَدٌ\n'
          '112\t2\tاللَّهُ الصَّمَدُ\n',
      '2\tالبقرة\n112\tالإخلاص\n',
    );
    BookDocument bookOf(String text) => BookDocument(
          bookId: 'q',
          title: 't',
          language: 'ar',
          totalPages: 1,
          blocks: [BookBlock(id: 'p001_b001', page: 1, type: BookBlockType.paragraph, text: text)],
        );

    test('verse with OCR errors is found and fixed letter by letter (hamza included)', () {
      final book = bookOf('قال تعالى: ﴿اللة لا إله إلا هو الحي الفيوم﴾ وقال ﴿قل هو الله احد الله الصمد﴾ انتهى');
      final verses = findVerses(book, q);
      expect(verses.length, 2);
      expect(verses[0].label, contains('البقرة'));
      expect(verses[1].label, contains('الإخلاص'));
      applyQuranFixes(book, verses, const [], withTashkeel: false);
      expect(book.blocks.single.text, 'قال تعالى: ﴿الله لا إله إلا هو الحي القيوم﴾ وقال ﴿قل هو الله أحد الله الصمد﴾ انتهى');
    });

    test('verse can be written with full tashkeel', () {
      final book = bookOf('﴿قل هو الله أحد الله الصمد﴾');
      final verses = findVerses(book, q);
      applyQuranFixes(book, verses, const [], withTashkeel: true);
      expect(book.blocks.single.text, '﴿قُلْ هُوَ اللَّهُ أَحَدٌ اللَّهُ الصَّمَدُ﴾');
    });

    test('names of Allah: misread name fixed, correct name and ordinary words untouched', () {
      final dict = ArabicDictionary.fromFrequencies({'العين': 300, 'في': 900});
      final book = bookOf('وتوكل على اللة الرحمز وفي العين دمعة والله غفور');
      final c = WordChecker(dict, book);
      final fixes = findNameFixes(book, c);
      expect(fixes.map((f) => f.fixed).toList(), ['الله', 'الرحمن']);
      expect(c.isSuspicious('العين', 90), false);
      expect(c.isSuspicious('والله', 90), false);
      expect(c.suggestions('اللة').first, 'الله');
    });
  });

  test('deep check: majority corrects a confidently-wrong word; disagreement is flagged; agreement confirmed', () {
    final dict = ArabicDictionary.fromFrequencies({'العلم': 300, 'نور': 300, 'والجهل': 100, 'ظلام': 100});
    // The engine was "confident" (92) about the wrong word «نوز».
    final page = OcrPage(1, 1000, 2000, [OcrLine('العلم نوز والجهل ظلام', 100, 300, 900, 340, 1, 92, wc: [96, 92, 95, 90])]);
    final book = buildBook([page], bookId: 'd', title: 't', totalPages: 1);
    final c = WordChecker(dict, book);
    OcrPage reading(String text) => OcrPage(1, 2000, 4000, [OcrLine(text, 200, 600, 1800, 680, 1, 90)]);
    final r = voteOnPage(book, 1, [
      reading('العلم نور والجهل ظلام'),
      reading('العلم نور والجهل طلام'),
      reading('العلم نور والجهل ظلام'),
    ], c);
    expect(r.changes.length, 1);
    expect(r.changes.single.token.text, 'نوز');
    expect(r.changes.single.newWord, 'نور');
    expect(r.changes.single.accepted, true);
    // «ظلام»: 2 of 3 readings agree with the text → not changed
    expect(r.changes.any((x) => x.token.text == 'ظلام'), false);
    applyChanges(book, r.changes);
    expect(book.blocks.single.text, 'العلم نور والجهل ظلام');
  });

  test('page image pattern', () {
    final b = BookDocument(
        bookId: 'b', title: 't', language: 'ar', totalPages: 1, blocks: [],
        pageImagePattern: 'pages/page_{page:04d}.jpg');
    expect(b.pageImagePath(7), 'assets/pages/page_0007.jpg');
  });

  test('arabic search normalisation', () {
    expect(normalizeArabic('الصَّلاةُ'), normalizeArabic('الصلاه'));
    expect(normalizeArabic('إلى'), 'الي');
  });
}


String _hocrLine(int id, int y, int h, String words) {
  final ws = words.split(' ');
  final spans = [
    for (var i = 0; i < ws.length; i++)
      "<span class='ocrx_word' id='w_${id}_$i' title='bbox 100 $y 200 ${y + h}; x_wconf 91'>${ws[i]}</span>"
  ];
  return "<span class='ocr_line' id='line_$id' title=\"bbox 100 $y 1700 ${y + h}; baseline 0 -5; x_size $h\">${spans.join(' ')}</span>";
}

String _hocrPage(List<String> pars) => "<div class='ocr_page' title='bbox 0 0 1800 2600'><div class='ocr_carea'>"
    "${pars.map((p) => "<p class='ocr_par' dir='rtl'>$p</p>").join()}</div></div>";
