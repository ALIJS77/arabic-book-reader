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

  test('clean-up keeps letters and fixes punctuation only', () {
    expect(cleanOcrText('النار,'), 'النار،');
    expect(cleanOcrText('العائدين;'), 'العائدين؛');
    expect(cleanOcrText('أين?'), 'أين؟');
    expect(cleanOcrText('4,5'), '4,5'); // no Arabic letter: untouched
    expect(isOcrNoise('ٍِ'), isTrue);
    expect(isOcrNoise('كسرى'), isFalse);
  });
}
