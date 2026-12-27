// The page number in the running head. It is small, stands alone and has no
// neighbours to help, so the OCR gets about one in five wrong (٢٢٦ for ٣٢٦).
// The pages around it know better: they are numbered in sequence.
import 'dart:math' as math;

import 'scan.dart' show OcrWord;

final _digit = RegExp('[٠-٩0-9]');
final _number = RegExp(r'^\.*([٠-٩]{1,4})\.*$');

int _int(String s) => int.parse(String.fromCharCodes([for (final c in s.codeUnits) c - 0x0660 + 0x30]));
String _arabic(int n) => String.fromCharCodes([for (final c in '$n'.codeUnits) c - 0x30 + 0x0660]);

/// Where the page number stands among the [words] of a page and what was read:
/// the only number of the first line, at its beginning or end.
(int, int)? pageNumberIn(List<OcrWord> words) {
  if (words.isEmpty || words.first.line != 0) return null;
  var end = 0;
  while (end < words.length && words[end].line == 0) {
    end++;
  }
  final at = [for (var i = 0; i < end; i++) if (_digit.hasMatch(words[i].text)) i];
  if (at.length != 1 || (at.single != 0 && at.single != end - 1)) return null;
  final m = _number.firstMatch(words[at.single].text);
  return m == null ? null : (at.single, _int(m[1]!));
}

/// The number page [page] must have, from those read on the pages around it
/// (page -> number): at least three of them, and most of the nearest twelve,
/// have to be in one sequence.
int? expectedNumber(int page, Map<int, int> read) {
  final near = [for (final p in read.keys) if (p != page) p]
    ..sort((a, b) => (a - page).abs().compareTo((b - page).abs()));
  final votes = <int, int>{};
  final n = math.min(12, near.length);
  for (final p in near.take(n)) {
    votes.update(read[p]! - p, (v) => v + 1, ifAbsent: () => 1);
  }
  for (final MapEntry(key: offset, value: v) in votes.entries) {
    if (v >= 3 && 2 * v > n && page + offset > 0) return page + offset;
  }
  return null;
}

/// One digit wrong, missing or too many, or the digits of one in the other.
bool _misread(String a, String b) {
  bool within(String s, String t) {
    var i = 0;
    for (var j = 0; i < s.length && j < t.length; j++) {
      if (s[i] == t[j]) i++;
    }
    return i == s.length;
  }

  if (a.length == b.length) {
    return [for (var i = 0; i < a.length; i++) if (a[i] != b[i]) i].length == 1;
  }
  return (a.length - b.length).abs() <= 2 && (within(a, b) || within(b, a));
}

/// The page's words with its number put right. What is nothing like the number
/// the page must have is left: it may be something else.
List<OcrWord> withPageNumber(List<OcrWord> words, int page, Map<int, int> read) {
  final found = pageNumberIn(words);
  final must = expectedNumber(page, read);
  if (found == null || must == null) return words;
  final (i, n) = found;
  if (n != must && !_misread('$n', '$must')) return words;
  final w = words[i];
  if (n == must) return w.unsure ? ([...words]..[i] = w.numbered(w.text)) : words;
  return [...words]..[i] = w.numbered(w.text.replaceFirst(RegExp('[٠-٩]+'), _arabic(must)));
}
