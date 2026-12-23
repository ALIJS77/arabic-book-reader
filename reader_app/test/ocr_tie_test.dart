// OCR words are tied to the word cut-outs in reading order, even when
// Tesseract gives a doubtful word a box far too wide (real data, page 8 of a
// scanned novel: «كانت السماء تسحّ مطراً ناعماً، وكأن الغيوم تبكي بصمت.»).
import 'package:book_reader/core/scan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('doubtful wide OCR box does not swap words', () {
    // clips in page x: (1229,1334) (1114,1216) (1010,1101) (762,999) (650,749) (505,636) (368,492) (187,353)
    const lx0 = 189; // page_box x0; strip x = page x - lx0 + 2
    final clips = [(1229, 1334), (1114, 1216), (1010, 1101), (762, 999), (650, 749), (505, 636), (368, 492), (187, 353)];
    final layout = ScanLayout.fromJson({
      'page_w': 1700, 'page_h': 2400, 'unit': 30.0, 'strip_w': 1200, 'strip_h': 110, 'complex': false,
      'blocks': [
        {'kind': 'paragraph', 'centered': false, 'lines': [
          {'sy': 0, 'sh': 105, 'baseline': 70, 'page_box': [lx0, 275, 1332, 376], 'words': [
            for (final c in clips) {'x0': c.$1 - lx0 + 2, 'x1': c.$2 - lx0 + 2},
          ]},
        ]},
      ],
    });
    // Tesseract's words in its reading order, with its boxes and confidence
    const ocr = [
      OcrWord('كانت', 96, 1231, 301, 1332, 347),
      OcrWord('السماء', 80, 1111, 271, 1228, 375),
      OcrWord('تسح', 64, 1020, 271, 1092, 375),
      OcrWord('مطراً', 87, 896, 271, 988, 375),
      OcrWord('ناعا', 27, 764, 275, 1214, 371), // box spans three words
      OcrWord('وكأن', 93, 652, 281, 747, 354),
      OcrWord('الغيوم', 88, 508, 296, 634, 376),
      OcrWord('تبكي', 84, 370, 270, 481, 380),
      OcrWord('بصمت.', 90, 189, 296, 634, 376), // box spans three words
    ];
    final r = OcrReading.tie(layout, ocr);
    final texts = [for (var i = 0; i < clips.length; i++) r.textOf(0, 0, i)];
    expect(texts, ['كانت', 'السماء', 'تسح', 'مطراً ناعا', 'وكأن', 'الغيوم', 'تبكي', 'بصمت.']);
  });
}
