// OCR of the cut lines: words carry their line index and strip boxes, so they
// go straight to their cut-outs; Latin punctuation becomes Arabic, and
// harakat-only noise (from decorations) is dropped.
import 'package:book_reader/core/scan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final layout = ScanLayout.fromJson({
    'page_w': 1700, 'page_h': 2400, 'unit': 40.0, 'strip_w': 600, 'strip_h': 200, 'complex': false,
    'blocks': [
      {'kind': 'figure', 'sy': 0, 'sh': 50, 'sw': 300, 'page_box': [0, 0, 300, 50]},
      {'kind': 'paragraph', 'centered': false, 'lines': [
        {'sy': 50, 'sh': 70, 'baseline': 50, 'page_box': [500, 900, 1100, 990], 'words': [
          {'x0': 400, 'x1': 600}, {'x0': 200, 'x1': 380}, {'x0': 0, 'x1': 180},
        ]},
      ]},
      {'kind': 'paragraph', 'centered': false, 'lines': [
        // its page box overlaps the line above: page boxes must not be used
        {'sy': 120, 'sh': 80, 'baseline': 55, 'page_box': [500, 960, 1100, 1060], 'words': [
          {'x0': 300, 'x1': 600}, {'x0': 0, 'x1': 280},
        ]},
      ]},
    ],
  });

  test('marks no print has are taken out', () {
    expect(cleanMarks('الشّّيح'), 'الشّيح');
    expect(cleanMarks('كَُتب'), 'كَتب');
    expect(cleanMarks('ِكتاب'), 'كتاب');
    for (final t in ['مُحَمَّدٌ', 'كلاًّ', 'هٰذا', 'عَلَىٰ', 'ٍِ'.substring(0, 1), 'شَيءٍ،']) {
      expect(cleanMarks(t), t);
    }
  });

  test('line-read words go to their cut-outs', () {
    const ocr = [
      OcrWord('ٍِ', 0, 100, 10, 140, 30, 0), // noise
      OcrWord('أهل', 92, 410, 60, 590, 110, 0),
      OcrWord('البيت,', 40, 210, 60, 370, 110, 0),
      OcrWord('كان', 93, 10, 60, 170, 110, 0),
      OcrWord('المدينة', 90, 310, 130, 590, 190, 1),
      OcrWord('وكان؟', 90, 10, 130, 270, 190, 1),
    ];
    final r = OcrReading.tie(layout, ocr);
    expect([for (var i = 0; i < 3; i++) r.textOf(1, 0, i)], ['أهل', 'البيت،', 'كان']);
    expect([for (var i = 0; i < 2; i++) r.textOf(2, 0, i)], ['المدينة', 'وكان؟']);
    expect(r.unplaced, isEmpty);
  });

  test('a word whose box drifted into a wide gap finds its cut-out', () {
    final lay = ScanLayout.fromJson({
      'page_w': 1700, 'page_h': 2400, 'unit': 26.0, 'strip_w': 1400, 'strip_h': 100, 'complex': false,
      'blocks': [
        {'kind': 'paragraph', 'centered': false, 'lines': [
          {'sy': 0, 'sh': 70, 'baseline': 50, 'page_box': [100, 900, 1500, 970],
            'words': [for (final c in [[1335, 1348], [1310, 1323], [1280, 1300], [106, 169], [0, 99]]) {'x0': c[0], 'x1': c[1]}]},
        ]},
      ],
    });
    final o = OcrReading.tie(lay, const [
      OcrWord('٢٠٠', 90, 1116, 10, 1346, 60, 0),
      OcrWord('نهج', 90, 494, 10, 995, 60, 0),
      OcrWord('البلاغة', 90, 2, 10, 100, 60, 0),
    ]);
    expect([o.textOf(0, 0, 3), o.textOf(0, 0, 4)], ['نهج', 'البلاغة']);
    expect(o.unplaced, isEmpty);
  });

  test('a word cut in two and read whole is not shown twice', () {
    ScanLayout lay(List<List<int>> clips) => ScanLayout.fromJson({
          'page_w': 1700, 'page_h': 2400, 'unit': 26.0, 'strip_w': 1400, 'strip_h': 100, 'complex': false,
          'blocks': [
            {'kind': 'paragraph', 'centered': false, 'lines': [
              {'sy': 0, 'sh': 70, 'baseline': 50, 'page_box': [100, 900, 1500, 970],
                'words': [for (final c in clips) {'x0': c[0], 'x1': c[1]}]},
            ]},
          ],
        });
    const after = OcrWord('الْهِيمِ', 95, 548, 10, 638, 60, 0);
    // «كا» and «لإبل», a gap of 5
    final split = OcrReading.tie(lay([[734, 774], [656, 729], [551, 640]]), const [OcrWord('كَالإِبِلِ', 95, 651, 10, 765, 60, 0), after]);
    expect(split.joined, {(0, 0, 0): (0, 0, 1)});
    // a word of its own that was not read stays visible
    final apart = OcrReading.tie(lay([[745, 785], [656, 729], [551, 640]]), const [OcrWord('لإبل', 95, 651, 10, 770, 60, 0), after]);
    expect(apart.joined, isEmpty);
    // so does one beside a word whose box cannot be trusted
    final wide = OcrReading.tie(lay([[106, 169], [0, 99]]), const [OcrWord('البلاغة', 95, 2, 10, 339, 60, 0)]);
    expect(wide.joined, isEmpty);
  });

  test('a full stop or digit cut apart is not shown twice', () {
    ScanLayout lay(List<List<int>> clips) => ScanLayout.fromJson({
          'page_w': 1700, 'page_h': 2400, 'unit': 42.0, 'strip_w': 600, 'strip_h': 100, 'complex': false,
          'blocks': [
            {'kind': 'paragraph', 'centered': false, 'lines': [
              {'sy': 0, 'sh': 90, 'baseline': 60, 'page_box': [500, 900, 1100, 990],
                'words': [for (final c in clips) {'x0': c[0], 'x1': c[1]}]},
            ]},
          ],
        });
    // «هرمز» and «.» are two pieces, read as one word
    final a = OcrReading.tie(lay([[200, 330], [150, 190], [0, 12]]), const [
      OcrWord('باد', 95, 205, 10, 325, 60, 0),
      OcrWord('هرمز.', 95, 5, 10, 188, 60, 0),
    ]);
    expect(a.joined, {(0, 0, 2): (0, 0, 1)});
    // a word that was not read stays visible, also after a full stop
    final b = OcrReading.tie(lay([[200, 330], [90, 190], [0, 12]]), const [OcrWord('هرمز.', 95, 205, 10, 325, 60, 0)]);
    expect(b.joined, isEmpty);
    // ... and a lone piece after a word read without punctuation
    final c = OcrReading.tie(lay([[200, 330], [0, 12]]), const [OcrWord('هرمز', 95, 205, 10, 325, 60, 0)]);
    expect(c.joined, isEmpty);
    // «السفر؟», «والقذيفة؟!!» and «"المؤمن»: the signs are pieces of their own
    final q = OcrReading.tie(lay([[200, 330], [150, 180]]), const [OcrWord('السفر؟', 95, 205, 10, 325, 60, 0)]);
    expect(q.joined, {(0, 0, 1): (0, 0, 0)});
    final e = OcrReading.tie(lay([[200, 330], [150, 180], [130, 137], [110, 117]]), const [OcrWord('والقذيفة؟!!', 95, 205, 10, 325, 60, 0)]);
    expect(e.joined.length, 3);
    final e2 = OcrReading.tie(lay([[200, 330], [150, 180], [130, 137], [110, 117]]),
        const [OcrWord('والقذيفة؟', 95, 235, 10, 325, 60, 0), OcrWord('!!', 60, 200, 10, 230, 60, 0)]);
    expect(e2.joined.length, 3);
    // «؟!» stuck together, as on a real page
    final e3 = OcrReading.tie(lay([[172, 322], [120, 156], [100, 107]]), const [OcrWord('والقذيفة؟!!', 89, 102, 10, 318, 60, 0)]);
    expect(e3.joined.length, 2);
    final o = OcrReading.tie(lay([[345, 363], [200, 330]]), const [OcrWord('"المؤمن', 95, 205, 10, 325, 60, 0)]);
    expect(o.joined, {(0, 0, 0): (0, 0, 1)});
    // a raised note «(١)» under the box of its word, and a short word that is not
    final n = OcrReading.tie(lay([[200, 330], [140, 190]]), const [OcrWord('بمسلم"(١)', 95, 145, 10, 325, 60, 0)]);
    expect(n.joined.length, 1);
    final m = OcrReading.tie(lay([[200, 330], [140, 190]]), const [OcrWord('بمسلم"(١)', 95, 205, 10, 325, 60, 0)]);
    expect(m.joined, isEmpty);
    final f = OcrReading.tie(lay([[200, 330], [170, 182]]), const [OcrWord('٨٧.', 95, 205, 10, 325, 60, 0)]);
    expect(f.joined.length, 1);
    // the page number ١١٠ is three pieces
    final d = OcrReading.tie(lay([[67, 81], [33, 52], [0, 20]]), const [OcrWord('١١٠\u200e', 95, 2, 10, 79, 60, 0)]);
    expect(d.joined.length, 2);
    expect(d.textOf(0, 0, d.joined.values.first.$3), '١١٠');
  });

  test('clean-up keeps letters and fixes punctuation only', () {
    expect(cleanOcrText('النار,'), 'النار،');
    expect(cleanOcrText('العائدين;'), 'العائدين؛');
    expect(cleanOcrText('أين?'), 'أين؟');
    expect(cleanOcrText('4,5'), '4,5'); // no Arabic letter: untouched
    expect(isOcrNoise('ٍِ'), isTrue);
    expect(isOcrNoise('كسرى'), isFalse);
  });

  test('a word of digits and signs is turned into reading order', () {
    expect(fixNumberWord('\u200e)١(\u200e'), '(١)');
    expect(fixNumberWord('.)١٢('), '(١٢).');
    expect(fixNumberWord('.)١٢(اَهيِدْهَأ\u200e', rtl: false), 'أَهْدِيهَا(١٢).');
    expect(fixNumberWord(':٤٤'), '٤٤:');
    expect(fixNumberWord(']٤٤٠['), '[٤٤٠]');
    expect(fixNumberWord('-٤٥'), '٤٥-');
    expect(fixNumberWord('.٣٠٣:٤٣'), '٣٠٣:٤٣.');
    // digits stuck to letters come turned round, in a left-to-right line all does
    // ژ stands for the percent sign
    expect(fixNumberWord('٠٠١ژ'), '١٠٠٪');
    expect(fixNumberWord('(٢٩ژ).'), '(٩٢٪).');
    expect(fixNumberWord('ژ'), '٪');
    expect(fixNumberWord('ژ)'), '٪)');
    expect(fixNumberWord('ژ٣٢', rtl: false), '٣٢٪'); // as drawn
    expect(fixNumberWord('بيژن'), 'بيژن');
    expect(fixNumberWord('حَرْباً(٦٢٠٤)'), 'حَرْباً(٤٠٢٦)');
    expect(fixNumberWord('الطاهرة:٢١١/٢'), 'الطاهرة:٢/١١٢');
    expect(fixNumberWord('،٢٠٩ح', rtl: false), 'ح٢٠٩،');
    for (final same in ['(١)', '٢٢٨', 'بهم(١).', '١٢/٣', '.', '...']) {
      expect(fixNumberWord(same), same);
    }
  });
}
