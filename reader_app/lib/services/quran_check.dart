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
final _edge = RegExp(r'^[^\p{L}\p{N}\p{M}]+|[^\p{L}\p{N}\p{M}]+$', unicode: true);

/// Letters only: punctuation and tashkeel removed, hamza forms KEPT.
String plainWord(String w) => w.replaceAll(_edge, '').replaceAll(_diacOnly, '');

final _harakah = RegExp('[\u064B-\u0652]');

/// Letters with the tashkeel marks on each (superscript alef ignored).
List<(String, Set<String>)> _clusters(String w) {
  final out = <(String, Set<String>)>[];
  for (final ch in w.replaceAll(_edge, '').replaceAll('\u0640', '').split('')) {
    if (_harakah.hasMatch(ch)) {
      if (out.isNotEmpty) out.last.$2.add(ch);
    } else if (ch == '\u0670' || _diacOnly.hasMatch(ch)) {
      continue;
    } else {
      out.add((ch, <String>{}));
    }
  }
  return out;
}

/// True when the book's word has tashkeel that contradicts the Mushaf's.
/// Only marks that ARE written in the book are checked, so partially
/// vowelled text is not flagged for marks it simply leaves out.
bool diacriticsConflict(String book, String quran) {
  final a = _clusters(book), b = _clusters(quran);
  if (a.length != b.length) return false; // a letters difference is handled separately
  for (var i = 0; i < a.length; i++) {
    if (a[i].$2.isEmpty) continue;
    if (a[i].$2.length != b[i].$2.length || !a[i].$2.containsAll(b[i].$2)) return true;
  }
  return false;
}

bool hasTashkeel(String w) => _harakah.hasMatch(w);

class QuranIndex {
  final List<int> sura, aya; // per verse
  final List<String> wNorm, wPlain, wDiac; // per word of the whole Quran
  final List<int> wVerse;
  final Map<String, List<int>> tri; // skeleton trigram → first word position
  final Map<int, String> chapterNames;

  /// First word position of each verse (length = verses + 1).
  final List<int> verseStart;
  final Map<int, int> _verseByKey = {};
  final Map<String, int> _suraByName = {};

  QuranIndex(this.sura, this.aya, this.wNorm, this.wPlain, this.wDiac, this.wVerse, this.tri, this.chapterNames,
      this.verseStart) {
    for (var v = 0; v < sura.length; v++) {
      _verseByKey[sura[v] * 1000 + aya[v]] = v;
    }
    chapterNames.forEach((id, name) {
      final n = _suraKey(name);
      _suraByName[n] = id;
    });
  }

  static String _suraKey(String name) {
    var n = normWord(name.replaceAll(' ', '')).replaceAll('ة', 'ه');
    if (n.startsWith('سوره')) n = n.substring(4);
    if (n.startsWith('ال')) n = n.substring(2);
    return n;
  }

  /// Sura number from a name as written in a book («هود», «سورة الحديد», «آل عمران»).
  int? suraNumber(String name) => _suraByName[_suraKey(name)];

  /// Verse index for sura:aya, or null.
  int? verse(int s, int a) => _verseByKey[s * 1000 + a];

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
  final verseStart = List<int>.filled(sura.length + 1, wNorm.length);
  for (var g = wVerse.length - 1; g >= 0; g--) {
    verseStart[wVerse[g]] = g;
  }
  return QuranIndex(sura, aya, wNorm, wPlain, wDiac, wVerse, tri, names, verseStart);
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

  /// The fix for word [k]: with tashkeel when the book writes tashkeel.
  String fixText(int k) => hasTashkeel(tokens[k].text) ? quranDiac[k] : quranPlain[k];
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
            if (plainWord(tokens[k].text) != plain[k] || diacriticsConflict(tokens[k].text, diac[k])) k,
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
int applyQuranFixes(BookDocument book, List<VerseMatch> verses, List<NameFix> names,
    {required bool withTashkeel, List<CitationFix> citations = const []}) {
  // 1. Restored verses (whole ranges). Word fixes inside them are dropped.
  final cit = <int, List<CitationFix>>{};
  for (final c in citations.where((c) => c.accepted)) {
    (cit[c.blockIndex] ??= []).add(c);
  }
  bool insideCitation(int bi, WordToken t) => cit[bi]?.any((c) => t.start >= c.start && t.end <= c.end) ?? false;

  final perBlock = <int, List<(WordToken, String)>>{};
  for (final v in verses.where((v) => v.accepted)) {
    for (var k = 0; k < v.tokens.length; k++) {
      if (insideCitation(v.blockIndex, v.tokens[k])) continue;
      final differs = v.fixes.contains(k);
      if (withTashkeel) {
        (perBlock[v.blockIndex] ??= []).add((v.tokens[k], v.quranDiac[k]));
      } else if (differs) {
        (perBlock[v.blockIndex] ??= []).add((v.tokens[k], v.fixText(k)));
      }
    }
  }
  for (final n in names.where((n) => n.accepted)) {
    if (insideCitation(n.blockIndex, n.token)) continue;
    final list = perBlock[n.blockIndex] ??= [];
    if (!list.any((e) => e.$1.start == n.token.start)) list.add((n.token, n.fixed));
  }
  var count = 0;
  // Blocks with restored verses: plain text edits, right to left.
  for (final bi in cit.keys) {
    final edits = <(int, int, String)>[
      for (final c in cit[bi]!) (c.start, c.end, c.newText),
      for (final (t, w) in perBlock.remove(bi) ?? const <(WordToken, String)>[]) (t.core.$1, t.core.$2, w),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    var text = book.blocks[bi].text;
    var lastStart = text.length + 1;
    for (final (a, e, w) in edits) {
      if (e > lastStart) continue; // overlaps a later edit
      text = text.replaceRange(a, e, w);
      lastStart = a;
      count++;
    }
    book.blocks[bi] = book.blocks[bi].copyWith(text: text.replaceAll(RegExp(r' {2,}'), ' '), edited: true);
  }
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


// ----------------------------------------------------------------- verses by reference
/// «{ … } (هود/116)», «﴿ … ﴾ (سورة الحديد: 25)», «(الحديد25/)», «(البقرة/2-5)».
final _citation = RegExp(
  r'[(\[]\s*(?:سورة\s*)?([\u0621-\u0652\u0670\u0640 ]{2,24}?)\s*[/:\-،,]?\s*'
  r'([0-9٠-٩]{1,3})(?:\s*[-–]\s*([0-9٠-٩]{1,3}))?\s*/?\s*[)\]]',
);
const _openBraces = ['{', '﴿', '﴾'];
const _closeBraces = ['}', '﴾', '﴿'];

int _num(String s) => int.parse(s.split('').map((c) {
      final i = '٠١٢٣٤٥٦٧٨٩'.indexOf(c);
      return i >= 0 ? '$i' : c;
    }).join());

class CitationFix {
  final int blockIndex;
  final int start, end; // range of the verse text inside the braces
  final String oldText;
  final String newText;
  final String label;
  bool accepted = true;
  CitationFix(this.blockIndex, this.start, this.end, this.oldText, this.newText, this.label);
}

/// Finds quotes followed by a reference to sura/verse and proposes the
/// authenticated text (with tashkeel) in their place. Works even when the
/// quoted text is completely garbled, because the reference says which verse.
List<CitationFix> findCitations(BookDocument book, QuranIndex q) {
  final out = <CitationFix>[];
  for (var bi = 0; bi < book.blocks.length; bi++) {
    final b = book.blocks[bi];
    if (b.type == BookBlockType.pageMarker) continue;
    final text = b.text;
    for (final m in _citation.allMatches(text)) {
      final s = q.suraNumber(m.group(1)!.trim());
      if (s == null) continue;
      final a1 = _num(m.group(2)!);
      final a2 = m.group(3) == null ? a1 : _num(m.group(3)!);
      final v1 = q.verse(s, a1), v2 = q.verse(s, a2);
      if (v1 == null || v2 == null || v2 < v1) continue;

      // The quote just before the reference: «{ … }».
      var close = -1;
      for (var k = m.start - 1; k >= 0 && k >= m.start - 8; k--) {
        if (_closeBraces.contains(text[k])) {
          close = k;
          break;
        }
      }
      if (close < 0) continue;
      var open = -1;
      for (var k = close - 1; k >= 0 && k >= close - 2500; k--) {
        if (_openBraces.contains(text[k])) {
          open = k;
          break;
        }
        if (text[k] == '}') break;
      }
      if (open < 0) continue;
      final inner = text.substring(open + 1, close);

      // Which part of the verse(s) was quoted?
      final g0 = q.verseStart[v1], g1 = q.verseStart[v2 + 1];
      final verseNorm = q.wNorm.sublist(g0, g1);
      final innerWords = inner.split(RegExp(r'\s+')).map(normWord).where((w) => w.length > 1).toList();
      var from = 0, to = verseNorm.length - 1;
      final hits = <int>[];
      var pos = 0;
      for (final w in innerWords) {
        for (var k = pos; k < verseNorm.length; k++) {
          if (_similar(w, verseNorm[k])) {
            hits.add(k);
            pos = k + 1;
            break;
          }
        }
      }
      if (innerWords.isNotEmpty && hits.length >= innerWords.length * 0.5 && hits.length >= 2) {
        from = hits.first;
        to = hits.last;
        // A clean quote of the whole verse often skips nothing; widen to the
        // verse edges if only a word or two are missing there.
        if (from <= 1) from = 0;
        if (verseNorm.length - 1 - to <= 1) to = verseNorm.length - 1;
      }
      final words = q.wDiac.sublist(g0 + from, g0 + to + 1);
      final whole = from == 0 && to == verseNorm.length - 1;
      final label = '${q.label(v1, v2)}${whole ? '' : ' (جزء من الآية)'}';
      final newText = ' ${words.join(' ')} ';
      if (inner.trim() == newText.trim()) continue; // already exact
      out.add(CitationFix(bi, open + 1, close, inner.trim(), newText, label));
    }
  }
  return out;
}
