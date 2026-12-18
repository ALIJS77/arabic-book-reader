import 'package:flutter_test/flutter_test.dart';

import 'package:book_reader/data/sample_book.dart';
import 'package:book_reader/models/book_models.dart';
import 'package:book_reader/services/book_search.dart';
import 'package:book_reader/services/page_index.dart';
import 'package:book_reader/services/pdf_converter.dart';
import 'package:book_reader/services/deep_check.dart';
import 'package:book_reader/services/learning_store.dart';
import 'package:book_reader/services/quran_check.dart';
import 'package:book_reader/services/text_repair.dart';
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

  group('damaged PDF text (real samples from «الإمام الهادي قدوة وأسوة»)', () {
    test('a damaged text layer is detected, a clean one is not', () {
      const garbled = 'وقد قال ربّنا سبحانه : { ف\n'
          'ِ ِم َ ين } (هود/\n'
          'ُ ُ وا م ْجر\n'
          'ِ ِيه َ و َكان\n'
          'ُوا ف\n'
          'ِف\n'
          'ْر\n'
          'ُت\n'
          'َ ُم َ وا مآ ا\n'
          'حمد ہلل رب العالمين';
      expect(looksBroken(garbled), true);
      expect(looksBroken('وكان يقود أولئك البقية الصالحة نبي مرسل أو وصي نبي أو عالم رباني يتوارثون الدعوة إلى الله'), false);
    });

    test('repairs: «ہلل», orphan tanween with swapped lines', () {
      expect(repairText('حمد ہلل رب العالمين', null), 'حمد لله رب العالمين');
      expect(repairText('ً : هل تكفي أحدنا صلة بالأئمة\nأفكر في نفسي أحيانا', null),
          'أفكر في نفسي أحياناً : هل تكفي أحدنا صلة بالأئمة');
    });

    test('«لا» swapped back to «ال» only when it makes a known word', () {
      final dict = ArabicDictionary.fromFrequencies({'التي': 900, 'الإمام': 500, 'السلام': 500, 'لا': 900});
      final c = WordChecker(dict, BookDocument(bookId: 'x', title: '', language: 'ar', totalPages: 1, blocks: []));
      expect(fixLamAlef('لاتي', c), 'التي');
      expect(fixLamAlef('لاإمام', c), 'الإمام');
      expect(fixLamAlef('لاسلام', c), 'السلام');
      expect(fixLamAlef('لا', c), 'لا');
    });

    final q = QuranIndex.fromText(
      '4\t65\tفَلَا وَرَبِّكَ لَا يُؤْمِنُونَ حَتَّىٰ يُحَكِّمُوكَ فِيمَا شَجَرَ بَيْنَهُمْ ثُمَّ لَا يَجِدُوا فِي أَنفُسِهِمْ حَرَجًا مِّمَّا قَضَيْتَ وَيُسَلِّمُوا تَسْلِيمًا\n'
          '11\t116\tفَلَوْلَا كَانَ مِنَ الْقُرُونِ مِن قَبْلِكُمْ أُولُو بَقِيَّةٍ يَنْهَوْنَ عَنِ الْفَسَادِ فِي الْأَرْضِ إِلَّا قَلِيلًا مِّمَّنْ أَنجَيْنَا مِنْهُمْ وَاتَّبَعَ الَّذِينَ ظَلَمُوا مَا أُتْرِفُوا فِيهِ وَكَانُوا مُجْرِمِينَ\n'
          '57\t25\tلَقَدْ أَرْسَلْنَا رُسُلَنَا بِالْبَيِّنَاتِ وَأَنزَلْنَا مَعَهُمُ الْكِتَابَ وَالْمِيزَانَ لِيَقُومَ النَّاسُ بِالْقِسْطِ وَأَنزَلْنَا الْحَدِيدَ فِيهِ بَأْسٌ شَدِيدٌ وَمَنَافِعُ لِلنَّاسِ وَلِيَعْلَمَ اللَّهُ مَن يَنصُرُهُ وَرُسُلَهُ بِالْغَيْبِ إِنَّ اللَّهَ قَوِيٌّ عَزِيزٌ\n',
      '4\tالنساء\n11\tهود\n57\tالحديد\n',
    );
    BookDocument one(String t) => BookDocument(
          bookId: 'c',
          title: 't',
          language: 'ar',
          totalPages: 1,
          blocks: [BookBlock(id: 'p001_b001', page: 1, type: BookBlockType.paragraph, text: t)],
        );

    test('verse restored from its reference: partial quote with OCR errors', () {
      final book = one('وقد قال ربنا سبحانه : { فلولا كان من القرون من قبلكم اولو بقيه ينهون عن الفساد في الارض } (هود/116) وكان');
      final fixes = findCitations(book, q);
      expect(fixes.length, 1);
      expect(fixes.single.label, contains('هود'));
      expect(fixes.single.label, contains('جزء'));
      applyQuranFixes(book, const [], const [], withTashkeel: false, citations: fixes);
      expect(book.blocks.single.text,
          'وقد قال ربنا سبحانه : { فَلَوْلَا كَانَ مِنَ الْقُرُونِ مِن قَبْلِكُمْ أُولُو بَقِيَّةٍ يَنْهَوْنَ عَنِ الْفَسَادِ فِي الْأَرْضِ } (هود/116) وكان');
    });

    test('verse restored from its reference even when completely garbled («الحديد25/»)', () {
      final book = one('يقول : { ل ْد ِ َق ْر َسل َ ْن أ ُ ِ ي ٌ ز } (الحديد25/) ان ما');
      final fixes = findCitations(book, q);
      expect(fixes.length, 1);
      applyQuranFixes(book, const [], const [], withTashkeel: false, citations: fixes);
      expect(book.blocks.single.text, startsWith('يقول : { لَقَدْ أَرْسَلْنَا'));
      expect(book.blocks.single.text, endsWith('قَوِيٌّ عَزِيزٌ } (الحديد25/) ان ما'));
    });

    test('poetry keeps one verse per line', () {
      final page = OcrPage(1, 1000, 2000, const [
        OcrLine('فأنشده وهو جالس عنده :', 100, 200, 900, 240, 1, 95),
        OcrLine('باتوا على قلل الأجبال تحرسهم * غلب الرجال فلم تنفعهم القلل', 100, 260, 900, 300, 2, 95),
        OcrLine('واستنزلوا بعد عز من معاقلهم * واسكنوا حفرا يا بئسما نزلوا', 100, 305, 900, 345, 2, 95),
      ]);
      final book = buildBook([page], bookId: 'p', title: 't', totalPages: 1);
      expect(book.blocks.length, 2);
      expect(book.blocks[1].type, BookBlockType.poetry);
      expect(book.blocks[1].text.split('\n').length, 2);
    });
  });

  group('learning from your answers', () {
    tearDown(() => LearningStore.current = null);

    test('a correction is proposed, auto-applied after 2 confirmations, stopped by a rejection', () async {
      final L = LearningStore.memory();
      LearningStore.current = L;
      await L.learn('كناب', 'كتاب');
      expect(L.correctionsFor('كناب').first.right, 'كتاب');
      expect(L.autoFix('كناب'), isNull); // once: only proposed
      await L.learn('كناب', 'كتاب');
      expect(L.autoFix('كناب'), 'كتاب'); // twice: applied automatically
      await L.reject('كناب', 'كتاب');
      expect(L.autoFix('كناب'), isNull); // you said no once: ask again
    });

    test('taught words: misreading is suspicious and its correction comes first; trusted word is not', () async {
      final L = LearningStore.memory();
      LearningStore.current = L;
      final dict = ArabicDictionary.fromFrequencies({'كتاب': 100, 'الصلوة': 1});
      final c = WordChecker(dict, BookDocument(bookId: 'l', title: '', language: 'ar', totalPages: 1, blocks: []));
      await L.learn('كناب', 'كتاب');
      expect(c.isSuspicious('كناب', 99), true);
      expect(c.suggestions('كناب').first, 'كتاب');
      await L.trust('السموات'); // an old spelling you confirmed
      expect(c.isSuspicious('السموات', 70), false);
    });

    test('letter confusions learned from corrections fix words never seen before', () async {
      final L = LearningStore.memory();
      LearningStore.current = L;
      await L.learn('الكتام', 'الكتاب'); // «ب» read as «م»
      await L.learn('الصحام', 'الصحاب');
      final dict = ArabicDictionary.fromFrequencies({'حساب': 200});
      final c = WordChecker(dict, BookDocument(bookId: 'l', title: '', language: 'ar', totalPages: 1, blocks: []));
      expect(c.suggestions('حسام'), contains('حساب'));
    });

    test('confirmed corrections are applied to a new book', () async {
      final L = LearningStore.memory();
      await L.learn('كناب', 'كتاب');
      await L.learn('كناب', 'كتاب');
      final book = BookDocument(bookId: 'n', title: '', language: 'ar', totalPages: 1, blocks: [
        BookBlock(id: 'p001_b001', page: 1, type: BookBlockType.paragraph, text: 'هذا كناب مفيد، وكناب آخر.'),
      ]);
      expect(applyLearned(book, L), 1); // «وكناب» is another word form: not touched
      expect(book.blocks.single.text, 'هذا كتاب مفيد، وكناب آخر.');
    });
  });

  group('tashkeel (diacritics) count', () {
    tearDown(() => LearningStore.current = null);

    test('a word keeps its final tanween as part of the word', () {
      final b = BookBlock(id: 'x', page: 1, type: BookBlockType.paragraph, text: 'هذا كتابٌ، مفيد');
      final t = tokenize(b)[1];
      expect(b.text.substring(t.core.$1, t.core.$2), 'كتابٌ');
      expect(replaceWord(b, t, 'كتابًا').text, 'هذا كتابًا، مفيد');
    });

    test('a diacritics-only correction is learned for that exact spelling', () async {
      final L = LearningStore.memory();
      await L.learn('كَتَبَ', 'كُتُبٌ');
      expect(L.correctionsFor('كَتَبَ').first.right, 'كُتُبٌ');
      expect(L.correctionsFor('كَتَبَ').first.diacritics, true);
      expect(L.correctionsFor('كتب'), isEmpty); // the bare word is not affected
    });

    test('verse tashkeel is checked against the Mushaf (only marks the book writes)', () {
      expect(diacriticsConflict('الرَّحْمُنِ', 'الرَّحْمَٰنِ'), true); // wrong vowel
      expect(diacriticsConflict('الرحمنِ', 'الرَّحْمَٰنِ'), false); // partial tashkeel, correct
      expect(diacriticsConflict('الرحمن', 'الرَّحْمَٰنِ'), false); // no tashkeel at all
      final q = QuranIndex.fromText(
        '112\t1\tقُلْ هُوَ اللَّهُ أَحَدٌ\n112\t2\tاللَّهُ الصَّمَدُ\n',
        '112\tالإخلاص\n',
      );
      final book = BookDocument(bookId: 'd', title: '', language: 'ar', totalPages: 1, blocks: [
        BookBlock(id: 'p001_b001', page: 1, type: BookBlockType.paragraph, text: '﴿قُلْ هُوَ اللَّهُ أَحَدُ اللَّهُ الصَّمَدُ﴾'),
      ]);
      final v = findVerses(book, q);
      expect(v.single.fixes.length, 1);
      applyQuranFixes(book, v, const [], withTashkeel: false);
      expect(book.blocks.single.text, '﴿قُلْ هُوَ اللَّهُ أَحَدٌ اللَّهُ الصَّمَدُ﴾');
    });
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
