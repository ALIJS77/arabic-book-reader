// Quran verses and the names of Allah must be exact, letter for letter.
//
// • Verses: every passage of the book is matched against the authenticated
//   Tanzil text (6,236 verses). Matching tolerates OCR errors (dots, a missing
//   or extra letter); then each word is compared letter by letter, hamza and
//   alef maqsura included, and differences are proposed as fixes. Optionally the
//   verse is written with full tashkeel exactly as in the Tanzil text.
// • Names of Allah: see [allahNameFix] in word_check.dart.
//
// Nothing changes without the reader's approval.

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/book_models.dart';
import 'word_check.dart';

final _diacOnly = RegExp('[ؐ-ًؚ-ٰٟۖ-ۭـ]');
final _edge = RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true);

/// Letters only: punctuation and tashkeel removed, hamza forms KEPT.
String plainWord(String w) => w.replaceAll(_edge, '').replaceAll(_diacOnly, '');

class QuranIndex {
  final List<int> sura, aya; // per verse
  final List<String> wNorm, wPlain, wDiac; // per word of the whole Quran
  final List<int> wVerse;
  final Map<String, List<int>> tri; // skeleton trigram → first word position
  final Map<int, String> chapterNames;

  QuranIndex(this.sura, this.aya, this.wNorm, this.wPlain, this.wDiac, this.wVerse, this.tri, this.chapterNames);

  static Future<QuranIndex>? _loading;

  static Future<QuranIndex> load() => _loading ??= () async {
        final text = await rootBundle.loadString('assets/quran/quran_simple.txt');
        final chapters = await rootBundle.loadString('assets/quran/chapters.txt');
        return compute(_buildQuran, (text, chapters));
      }();

  /// Builds an index from raw text ("sura<TAB>aya<TAB>text" lines).
  static QuranIndex fromText(String text, String chapters) => _buildQuran((text, chapters));

  String label(int verseFrom, int verseTo) {
    final s = sura[verseFrom];
    final name = chapterNames[s] ?? 'سورة $s';
    final a = aya[verseFrom] == aya[verseTo] || sura[verseTo] != s ? '${aya[verseFrom]}' : '${aya[verseFrom]}–${aya[verseTo]}';
    return 'سورة $name: $a';
  }
}

QuranIndex _buildQuran((String, String) input) {
  final (text, chaptersRaw) = input;
  final sura = <int>[], aya = <int>[];
  final wNorm = <String>[], wPlain = <String>[], wDiac = <String>[];
  final wVerse = <int>[];
  for (final line in text.split('\n')) {
    final parts = line.split('\t');
    if (parts.length < 3) continue;
    final v = sura.length;
    sura.add(int.parse(parts[0]));
    aya.add(int.parse(parts[1]));
    for (final w in parts[2].trim().split(' ')) {
      if (w.isEmpty) continue;
      wDiac.add(w);
      wPlain.add(plainWord(w));
      wNorm.add(normWord(w));
      wVerse.add(v);
    }
  }
  final skel = wNorm.map(skeleton).toList();
  final tri = <String, List<int>>{};
  for (var g = 0; g + 2 < skel.length; g++) {
    (tri['${skel[g]} ${skel[g + 1]} ${skel[g + 2]}'] ??= []).add(g);
  }
  final names = <int, String>{};
  for (final l in chaptersRaw.split('\n')) {
    final p = l.split('\t');
    if (p.length >= 2) names[int.tryParse(p[0]) ?? 0] = p[1].trim();
  }
  return QuranIndex(sura, aya, wNorm, wPlain, wDiac, wVerse, tri, names);
}

int _lev(String a, String b, int cap) {
  if ((a.length - b.length).abs() > cap) return cap + 1;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    for (var j = 1; j <= b.length; j++) {
      cur[j] = math.min(math.min(prev[j] + 1, cur[j - 1] + 1), prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1));
    }
    prev = cur;
  }
  return prev[b.length];
}

bool _similar(String book, String quran) =>
    book == quran ||
    skeleton(book) == skeleton(quran) ||
    _lev(book, quran, 1) <= 1 ||
    (quran.length >= 5 && _lev(book, quran, 2) <= 2);

class VerseMatch {
  final int blockIndex;
  final String label;
  final List<WordToken> tokens; // book words in the span
  final List<String> quranPlain; // authenticated letters (same order)
  final List<String> quranDiac; // authenticated with tashkeel
  final List<int> fixes; // indexes (into tokens) whose letters differ
  bool accepted = true;

  VerseMatch(this.blockIndex, this.label, this.tokens, this.quranPlain, this.quranDiac, this.fixes);
}

/// Finds Quran passages (at least [minWords] words) in every block.
List<VerseMatch> findVerses(BookDocument book, QuranIndex q, {int minWords = 4}) {
  final out = <VerseMatch>[];
  for (var bi = 0; bi < book.blocks.length; bi++) {
    final b = book.blocks[bi];
    if (b.type == BookBlockType.pageMarker) continue;
    final toks = tokenize(b);
    final ws = <(WordToken, String)>[];
    for (final t in toks) {
      final n = normWord(t.text);
      if (n.isNotEmpty) ws.add((t, n));
    }
    var i = 0;
    while (i + 2 < ws.length) {
      final key = '${skeleton(ws[i].$2)} ${skeleton(ws[i + 1].$2)} ${skeleton(ws[i + 2].$2)}';
      int? bestG;
      var bestM = 0;
      for (final g in q.tri[key] ?? const <int>[]) {
        var m = 0;
        while (i + m < ws.length && g + m < q.wNorm.length && _similar(ws[i + m].$2, q.wNorm[g + m])) {
          m++;
        }
        if (m > bestM) {
          bestM = m;
          bestG = g;
        }
      }
      if (bestG != null && bestM >= minWords) {
        final g = bestG;
        final tokens = [for (var k = 0; k < bestM; k++) ws[i + k].$1];
        final plain = [for (var k = 0; k < bestM; k++) q.wPlain[g + k]];
        final diac = [for (var k = 0; k < bestM; k++) q.wDiac[g + k]];
        final fixes = [
          for (var k = 0; k < bestM; k++)
            if (plainWord(tokens[k].text) != plain[k]) k,
        ];
        out.add(VerseMatch(bi, q.label(q.wVerse[g], q.wVerse[g + bestM - 1]), tokens, plain, diac, fixes));
        i += bestM;
      } else {
        i++;
      }
    }
  }
  return out;
}

class NameFix {
  final int blockIndex;
  final WordToken token;
  final String fixed;
  bool accepted = true;
  NameFix(this.blockIndex, this.token, this.fixed);
}

/// Words that look like a name of Allah but have a wrong letter.
List<NameFix> findNameFixes(BookDocument book, WordChecker checker) {
  final out = <NameFix>[];
  for (var bi = 0; bi < book.blocks.length; bi++) {
    final b = book.blocks[bi];
    if (b.type == BookBlockType.pageMarker) continue;
    for (final t in tokenize(b)) {
      if (checker.confirmed.contains(normWord(t.text))) continue;
      final f = checker.nameFix(t.text, t.conf);
      if (f != null) out.add(NameFix(bi, t, f));
    }
  }
  return out;
}

/// Applies the accepted fixes. With [withTashkeel] the whole verse is written
/// exactly as the Tanzil text (with tashkeel); otherwise only wrong letters
/// are fixed.
int applyQuranFixes(BookDocument book, List<VerseMatch> verses, List<NameFix> names, {required bool withTashkeel}) {
  final perBlock = <int, List<(WordToken, String)>>{};
  for (final v in verses.where((v) => v.accepted)) {
    for (var k = 0; k < v.tokens.length; k++) {
      final differs = v.fixes.contains(k);
      if (withTashkeel) {
        (perBlock[v.blockIndex] ??= []).add((v.tokens[k], v.quranDiac[k]));
      } else if (differs) {
        (perBlock[v.blockIndex] ??= []).add((v.tokens[k], v.quranPlain[k]));
      }
    }
  }
  for (final n in names.where((n) => n.accepted)) {
    final list = perBlock[n.blockIndex] ??= [];
    if (!list.any((e) => e.$1.start == n.token.start)) list.add((n.token, n.fixed));
  }
  var count = 0;
  perBlock.forEach((bi, list) {
    list.sort((a, b) => b.$1.start.compareTo(a.$1.start)); // right to left keeps ranges valid
    var b = book.blocks[bi];
    for (final (t, w) in list) {
      b = replaceWord(b, t, w);
      count++;
    }
    book.blocks[bi] = b;
  });
  return count;
}
