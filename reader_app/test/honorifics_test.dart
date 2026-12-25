import 'package:book_reader/core/honorifics.dart';
import 'package:book_reader/core/scan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String spell(String t) =>
      spellHonorifics([for (final w in t.split(' ')) OcrWord(w, 90, 0, 0, 9, 9, 0)]).map((w) => w.text).join(' ');

  test('after a woman named alone the sign is hers', () {
    expect(spell('ماتت أمنا فاطمة _ قال'), 'ماتت أمنا فاطمة عليها السلام قال');
    expect(spell('فاطمة الزّهراء _: أنتم'), 'فاطمة الزّهراء عليها السلام: أنتم');
    expect(spell('عن زينب ©'), 'عن زينب عليها السلام');
    expect(spell('عن علي وفاطمة _ قال'), 'عن علي وفاطمة عليهما السلام قال');
    expect(spell('علي وفاطمة الزهراء _'), 'علي وفاطمة الزهراء عليهما السلام');
  });

  test('a drawn sign is spelled out', () {
    expect(spell('وقال ©: الناس أعداء ما جهلوا'), 'وقال عليه السلام: الناس أعداء ما جهلوا');
    expect(spell('قال©: نعم'), 'قال عليه السلام: نعم');
    expect(spell('(عن الرسول #)'), '(عن الرسول صلى الله عليه وآله وسلم)');
    expect(spell('الحسين _ إلى'), 'الحسين عليهما السلام إلى');
    expect(spell('رسول الله <، فقال'), 'رسول الله صلى الله عليه وآله، فقال');
    expect(spell('ذكر النبي #©'), 'ذكر النبي صلى الله عليه وآله وسلم');
  });

  test('a real star, plus or number is left alone', () {
    expect(spell('* * *'), '* * *');
    expect(spell('ثم * * * قال'), 'ثم * * * قال');
    expect(spell('المجموع 3+4 كتب'), 'المجموع 3+4 كتب');
  });

  test('a doubtful sign after the Prophet is his', () {
    String two(String a, int conf) => spellHonorifics([OcrWord(a, 90, 9, 0, 20, 9, 0), OcrWord('©', conf, 0, 0, 8, 9, 0)]).last.text;
    expect(two('النبيّ', 50), 'صلى الله عليه وآله وسلم');
    expect(two('النبيّ', 90), 'عليه السلام'); // read alike by most: kept
    expect(two('الإمام', 40), 'عليه السلام');
  });

  test('the box and the confidence stay with the sign', () {
    final o = spellHonorifics(const [OcrWord('قال', 90, 50, 0, 80, 9, 2), OcrWord('©', 70, 10, 1, 40, 9, 2)]).last;
    expect([o.text, o.conf, o.x0, o.x1, o.line], ['عليه السلام', 70, 10, 40, 2]);
  });
}
