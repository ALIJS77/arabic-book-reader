// Several readings of one text line, voted on word by word. Each model drops or
// mistakes a letter in other places than the others do, so the word two of them
// agree on is right more often than any one of them.
import 'dart:math' as math;

import 'scan.dart' show OcrWord;
import 'word_list.dart';

/// Readings [a] and [b] say the same: a third one cannot change the vote.
bool sameReading(List<OcrWord> a, List<OcrWord> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].text != b[i].text) return false;
  }
  return true;
}

/// Matching pairs (index in a, index in b) of a longest common subsequence.
List<(int, int)> _common<T>(List<T> a, List<T> b) {
  final n = a.length, m = b.length;
  final t = List.generate(n + 1, (_) => List.filled(m + 1, 0));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      t[i][j] = a[i] == b[j] ? t[i + 1][j + 1] + 1 : math.max(t[i + 1][j], t[i][j + 1]);
    }
  }
  final out = <(int, int)>[];
  for (var i = 0, j = 0; i < n && j < m;) {
    if (a[i] == b[j]) {
      out.add((i++, j++));
    } else if (t[i + 1][j] >= t[i][j + 1]) {
      i++;
    } else {
      j++;
    }
  }
  return out;
}

double _alike(String a, String b) {
  if (a == b) return 1;
  if (a.isEmpty || b.isEmpty) return 0;
  return 2 * _common(a.codeUnits, b.codeUnits).length / (a.length + b.length);
}

/// Index of the text nearest to all the others; the first one on a tie.
int _middle(List<String> t) {
  var best = 0;
  var top = -1.0;
  for (var i = 0; i < t.length; i++) {
    final s = t.fold(0.0, (s, x) => s + _alike(t[i], x));
    if (s > top + 1e-9) {
      top = s;
      best = i;
    }
  }
  return best;
}

/// The words of a line from its [readings]. A word keeps the box of the reading
/// it is taken from. One no two readings agree on is marked doubtful. With
/// [words], a reading that is no word gives way to one that is.
List<OcrWord> voteLine(List<List<OcrWord>> readings, [WordList? words]) {
  if (readings.length == 1) return readings.single;
  final pivot = _middle([for (final r in readings) r.map((w) => w.text).join(' ')]);
  final base = readings[pivot];
  // what each reading has in the place of each word of the base, the base first
  final slots = [
    for (final w in base) [<OcrWord>[w]]
  ];
  for (var k = 0; k < readings.length; k++) {
    if (k == pivot) continue;
    final r = readings[k];
    var i = 0, j = 0;
    for (final (a, b) in [
      ..._common([for (final w in base) w.text], [for (final w in r) w.text]),
      (base.length, r.length),
    ]) {
      if (a - i == b - j) {
        for (; i < a; i++, j++) {
          slots[i].add([r[j]]);
        }
      } else if (a > i) {
        slots[i].add(r.sublist(j, b));
        for (i++; i < a; i++) {
          slots[i].add(const []);
        }
      }
      if (a < base.length) slots[a].add([r[b]]);
      i = a + 1;
      j = b + 1;
    }
  }
  final out = <OcrWord>[];
  for (final s in slots) {
    final texts = [for (final c in s) c.map((w) => w.text).join(' ')];
    final votes = [for (final t in texts) texts.where((x) => x == t).length];
    final most = votes.reduce(math.max);
    final middle = most * 2 > texts.length ? votes.indexOf(most) : _middle(texts);
    final better = s[middle].length == 1 ? words?.better(texts[middle], texts) : null;
    if (better != null) {
      out.addAll([for (final o in s[better]) _with(o, math.min(o.conf, 50))]);
    } else if (most * 2 > texts.length) {
      final same = [for (var i = 0; i < s.length; i++) if (votes[i] == most) s[i]];
      for (var w = 0; w < same.first.length; w++) {
        final o = same.first[w];
        out.add(_with(o, same.map((c) => c[w].conf).reduce(math.max)));
      }
    } else {
      out.addAll([for (final o in s[middle]) _with(o, math.min(o.conf, 50))]);
    }
  }
  return out;
}

OcrWord _with(OcrWord o, int conf) => OcrWord(o.text, conf, o.x0, o.y0, o.x1, o.y1, o.line);
