import 'dart:convert';
import 'dart:io';

import 'package:book_reader/core/ocr_vote.dart';
import 'package:book_reader/core/scan.dart';
import 'package:book_reader/core/word_list.dart';
import 'package:flutter_test/flutter_test.dart';

List<OcrWord> line(String t, [int conf = 90]) {
  var x = 1000;
  return [for (final w in t.split(' ').where((w) => w.isNotEmpty)) OcrWord(w, conf, x -= 100, 0, x + 90, 50)];
}

String vote(List<String> r) => voteLine([for (final t in r) line(t)]).map((w) => w.text).join(' ');

void main() {
  test('the word two readings agree on wins', () {
    expect(vote(['قال تجّعت الناس', 'قل تجمّعت الناس', 'قال تجمّعت النس']), 'قال تجمّعت الناس');
    expect(vote(['بحزن. ٠', 'بحزن:', 'بحزن:']), 'بحزن:');
    expect(vote(['في البيت', 'فيالبيت', 'في البيت']), 'في البيت');
    expect(vote(['فيالبيت الكبير', 'في البيت الكبير', 'في البيت الكبير']), 'في البيت الكبير');
    expect(vote(['', 'نعم', 'نعم']), 'نعم');
    expect(vote(['', '']), '');
  });

  test('a reading that is no word gives way to one that is', () {
    final words = WordList(['المنع', 'أسرى', 'قال', '-أسدى']);
    String v(List<String> r) => voteLine([for (final t in r) line(t)], words).map((w) => w.text).join(' ');
    expect(v(['قال الْمَنْمِ،', 'قال الْمَنْمِ،', 'قال الْمَنْعِ،']), 'قال الْمَنْعِ،');
    expect(v(['الْمَنْمِ،', 'الْمَنْمِ،', 'الْمَنْعِ.']), 'الْمَنْمِ،'); // other signs
    expect(v(['أسدى', 'أسدى', 'أسرى']), 'أسدى'); // rare, but a word
    expect(v(['زرارة', 'زرارة', 'زرارا']), 'زرارة'); // a name nobody knows better
  });

  test('a word with no agreement is marked doubtful', () {
    final r = voteLine([line('كتاب جديد'), line('كتاب حديد'), line('كتاب جدد')]);
    expect(r.first.conf, 90);
    expect(r.last.conf, lessThan(70));
  });

  test('the same readings need no third', () {
    expect(sameReading(line('قال نعم'), line('قال نعم', 40)), isTrue);
    expect(sameReading(line('قال نعم'), line('قال لا')), isFalse);
  });

  // measuring on the PC: VOTE_IN = json [[reading, reading, reading], ...] -> VOTE_OUT
  final f = Platform.environment['VOTE_IN'];
  test('readings from a file', () {
    final l = jsonDecode(File(f!).readAsStringSync()) as List;
    File(Platform.environment['VOTE_OUT']!).writeAsStringSync(jsonEncode([for (final r in l) vote((r as List).cast<String>())]));
  }, skip: f == null);
}
