// Words of written Arabic, without harakat (ocr_training/mkwords.py). Used only
// to choose between readings of a printed word, never to write another one.
import 'package:flutter/services.dart' show rootBundle;

class WordList {
  /// place of a word by how common it is; the rare ones are only known to exist
  final Map<String, int> _place = {};
  final Set<String> _rare = {};

  WordList(Iterable<String> lines) {
    for (final l in lines) {
      if (l.startsWith('-')) {
        _rare.add(l.substring(1));
      } else if (l.isNotEmpty) {
        _place[l] = _place.length;
      }
    }
  }

  static final Future<WordList> load =
      rootBundle.loadString('assets/words.txt', cache: false).then((t) => WordList(t.split('\n')));

  static final _marks = RegExp('[\u064b-\u0652\u0670\u0640]');
  static final _notLetter = RegExp('[^\u0621-\u064a]');
  static final _letter = RegExp('[\u0621-\u064a]');

  static String _letters(String w) => w.replaceAll(_marks, '').replaceAll(_notLetter, '');
  static String _rest(String w) => w.replaceAll(_marks, '').replaceAll(_letter, '');

  /// Of the [readings] of one word, the one to take in place of [chosen]: where
  /// the chosen one is no word at all («المنم») and another reading with as many
  /// letters and the same signs is a common one («المنع»), that. Else null.
  int? better(String chosen, List<String> readings) {
    final c = _letters(chosen);
    if (c.length < 3 || _place.containsKey(c) || _rare.contains(c)) return null;
    int? best;
    var votes = 0, place = 0;
    for (var i = 0; i < readings.length; i++) {
      final r = readings[i];
      if (r.contains(' ')) continue;
      final l = _letters(r), p = _place[l];
      if (p == null || l.length != c.length || _rest(r) != _rest(chosen)) continue;
      final n = readings.where((x) => x == r).length;
      if (best == null || n > votes || (n == votes && p < place)) (best, votes, place) = (i, n, p);
    }
    return best;
  }
}
