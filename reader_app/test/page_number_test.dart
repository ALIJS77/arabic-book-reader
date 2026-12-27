import 'package:book_reader/core/ocr_vote.dart';
import 'package:book_reader/core/page_number.dart';
import 'package:book_reader/core/scan.dart';
import 'package:flutter_test/flutter_test.dart';

List<OcrWord> head(String t, [String body = 'قال ١٢ رجلا']) => [
      for (final w in t.split(' ')) OcrWord(w, 90, 0, 0, 9, 9, 0),
      for (final w in body.split(' ')) OcrWord(w, 90, 0, 20, 9, 29, 1),
    ];

void main() {
  final around = {for (var p = 320; p < 332; p++) if (p != 326) p: p - 4};

  test('a page number is put right by the pages around it', () {
    String fix(String t) => withPageNumber(head(t), 326, around).where((w) => w.line == 0).map((w) => w.text).join(' ');
    expect(fix('٢٢٢ مكيال المكارم'), '٣٢٢ مكيال المكارم');
    expect(fix('٣٢٢٢ مكيال المكارم'), '٣٢٢ مكيال المكارم');
    expect(fix('في فضل الدعاء ...٣٢٣'), 'في فضل الدعاء ...٣٢٢');
    expect(fix('المقدمة ٢٢'), 'المقدمة ٣٢٢');
    // nothing like it, inside the title, or one of two
    expect(fix('حوادث سنة ٦١'), 'حوادث سنة ٦١');
    expect(fix('سنة ٣٢٣ للهجرة'), 'سنة ٣٢٣ للهجرة');
    expect(fix('٣٢٣ حوادث ٣٢٣'), '٣٢٣ حوادث ٣٢٣');
    final w = withPageNumber(head('٢٢٢ مكيال'), 326, around).first;
    expect((w.read, w.verse, w.unsure), ('٢٢٢', null, false));
  });

  test('without a sequence it stays as read', () {
    expect(expectedNumber(9, {7: 3, 8: 4}), null);
    expect(expectedNumber(9, {5: 1, 6: 90, 7: 3, 8: 40, 10: 6, 11: 77, 12: 12}), null);
    expect(expectedNumber(9, {6: 2, 7: 3, 8: 14, 10: 6}), 5);
  });

  List<OcrWord> vote(List<String> r) => voteLine([for (final t in r) head(t, '').where((w) => w.line == 0).toList()]);

  test('where no two models read alike the picture is shown', () {
    final one = vote(['باب فضل العلم', 'باب فضل العلم.', 'باب لأبط٣ العلم']);
    expect(one.any((w) => w.unsure), isFalse);
    final word = vote(['باب كتجم العلم', 'باب فضلون العلم', 'باب سرا٣ العلم']);
    expect([for (final w in word) w.unsure], [false, true, false]);
    final line = vote(['نهج لببل[لا ٤٥', 'حجج هاال ٦٣١', 'كج ١١١ ٤٠٩٥']);
    expect(line.every((w) => w.unsure), isTrue);
    expect(OcrWord.fromJson(line.first.toJson()).unsure, isTrue);
  });
}
