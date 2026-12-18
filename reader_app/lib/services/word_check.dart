// "Simple AI" for words: an Arabic dictionary + the book's own vocabulary,
// rules that decide which words are suspicious, correction suggestions that
// understand typical OCR dot confusions (ب ت ث ن ي / ج ح خ / …), and a safe
// word-level merge for re-read pages.
//
// THE RULES
//  1. A word the reader corrected or confirmed is never changed or flagged.
//  2. A word is suspicious only if:
//       • the OCR confidence for it is low (< 65), or
//       • it mixes Arabic with Latin letters or digits, or
//       • it is not a known word, and a known word with the same letter
//         shapes (differing only in dots) exists.
//  3. Re-reading changes only suspicious words, and only when the new reading
//     is more confident or is a known word while the old one is not.
//  4. Everything else is kept exactly as it is.
//  5. Every automatic change is shown first and can be refused one by one.

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/book_models.dart';
import 'learning_store.dart';
import 'pdf_converter.dart';

const checkingRulesText = '''
١. الكلمة التي صحّحتها أو أكّدت أنها صحيحة لا تتغير أبداً ولا تُعلَّم مرة أخرى.

٢. تُعتبر الكلمة «مشكوكاً فيها» فقط إذا:
   • كانت ثقة القراءة فيها منخفضة، أو
   • اختلطت فيها حروف عربية مع حروف إنجليزية أو أرقام، أو
   • لم تكن معروفة في القاموس ولا في الكتاب، ووُجدت كلمة معروفة لها نفس شكل الحروف وتختلف في النقاط فقط (مثل «كناب» و«كتاب»).

٣. إعادة القراءة (للسطر أو للصفحة) تغيّر الكلمات المشكوك فيها فقط، وبشرط أن تكون القراءة الجديدة أوثق أو كلمة معروفة.

٤. كل ما عدا ذلك يبقى كما هو تماماً.

٥. أي تغيير تلقائي يُعرض عليك أولاً، ويمكنك رفض أي كلمة منه.

٦. الآيات القرآنية تُقارن حرفاً حرفاً (مع الهمزات) بالنص الموثّق من مشروع «تنزيل» (٦٢٣٦ آية)، ويمكن كتابتها بالتشكيل الكامل كما في المصحف. من القائمة: «تدقيق الآيات وأسماء الله».

٧. أسماء الله الحسنى ولفظ الجلالة محميّة: الاسم المكتوب صحيحاً لا يُغيَّر أبداً، وأي كلمة تشبه اسماً من أسماء الله وفيها حرف خطأ تُعلَّم ويُقترح الاسم الصحيح أولاً.

٨. «الفحص العميق»: تُقرأ الصفحة ٣ مرات بطرق مختلفة (أحجام وتباين وأنماط قراءة مختلفة) وتُقارن كل كلمة بين القراءات والأصل:
   • إذا اتفقت كل القراءات → الكلمة مؤكدة.
   • إذا اتفقت أغلب القراءات على كلمة أخرى → تُقترح كتصحيح.
   • إذا اختلفت القراءات بلا أغلبية → يوضع تحتها خط لتراجعها بنفسك.
   المحرك قد يخطئ وهو «واثق»، لكن القراءات المختلفة نادراً ما تخطئ نفس الخطأ.

الكلمات المشكوك فيها يظهر تحتها خط برتقالي منقّط. اضغط عليها مطولاً لترى الأصل والاقتراحات.''';

// ----------------------------------------------------------------- normalising
final _diac = RegExp('[ؐ-ًؚ-ٰٟۖ-ۭـ]');
final _edgePunct = RegExp(r'^[^\p{L}\p{N}\p{M}]+|[^\p{L}\p{N}\p{M}]+$', unicode: true);
final _arabicLetter = RegExp('[ء-يٱ-ۓ]');
final _latinLetter = RegExp('[A-Za-z]');
final _digit = RegExp('[0-9٠-٩۰-۹]');
final _wordRe = RegExp(r'\S+');

/// Comparable form of a word: no punctuation at the edges, no tashkeel/tatweel,
/// alef forms unified, ى → ي.
String normWord(String w) =>
    w.replaceAll(_edgePunct, '').replaceAll(_diac, '').replaceAll(RegExp('[إأآٱ]'), 'ا').replaceAll('ى', 'ي');

const _skeletonMap = {
  'ب': 'ٮ', 'ت': 'ٮ', 'ث': 'ٮ', 'ن': 'ٮ', 'ي': 'ٮ', 'ى': 'ٮ', 'ئ': 'ٮ', //
  'ج': 'ح', 'خ': 'ح', 'ح': 'ح', 'ذ': 'د', 'د': 'د', 'ز': 'ر', 'ر': 'ر', //
  'ش': 'س', 'س': 'س', 'ض': 'ص', 'ص': 'ص', 'ظ': 'ط', 'ط': 'ط', 'غ': 'ع', 'ع': 'ع', //
  'ق': 'ف', 'ف': 'ف', 'ة': 'ه', 'ه': 'ه', 'ا': 'ا', 'ؤ': 'و', 'و': 'و',
};

/// Letter shapes without dots — words OCR easily confuses share a skeleton.
String skeleton(String n) {
  final b = StringBuffer();
  for (final ch in n.split('')) {
    b.write(_skeletonMap[ch] ?? ch);
  }
  return b.toString();
}

const _prefixes = ['وال', 'فال', 'بال', 'كال', 'لل', 'ال', 'و', 'ف', 'ب', 'ل', 'ك', 'س'];
const _suffixes = ['هما', 'ها', 'هم', 'هن', 'كم', 'كن', 'نا', 'ات', 'ون', 'ين', 'ان', 'وا', 'ه', 'ك', 'ي', 'ة'];

// ----------------------------------------------------------------- names of Allah
const _allahNames = [
  'الله', 'لله', 'اللهم', 'الرحمن', 'الرحيم', 'الملك', 'القدوس', 'السلام', 'المؤمن', 'المهيمن', 'العزيز', //
  'الجبار', 'المتكبر', 'الخالق', 'البارئ', 'المصور', 'الغفار', 'القهار', 'الوهاب', 'الرزاق', 'الفتاح', //
  'العليم', 'القابض', 'الباسط', 'الخافض', 'الرافع', 'المعز', 'المذل', 'السميع', 'البصير', 'الحكم', 'العدل', //
  'اللطيف', 'الخبير', 'الحليم', 'العظيم', 'الغفور', 'الشكور', 'العلي', 'الكبير', 'الحفيظ', 'المقيت', //
  'الحسيب', 'الجليل', 'الكريم', 'الرقيب', 'المجيب', 'الواسع', 'الحكيم', 'الودود', 'المجيد', 'الباعث', //
  'الشهيد', 'الحق', 'الوكيل', 'القوي', 'المتين', 'الولي', 'الحميد', 'المحصي', 'المبدئ', 'المعيد', 'المحيي', //
  'المميت', 'الحي', 'القيوم', 'الواجد', 'الماجد', 'الواحد', 'الأحد', 'الصمد', 'القادر', 'المقتدر', 'المقدم', //
  'المؤخر', 'الأول', 'الآخر', 'الظاهر', 'الباطن', 'الوالي', 'المتعالي', 'البر', 'التواب', 'المنتقم', 'العفو', //
  'الرؤوف', 'المقسط', 'الجامع', 'الغني', 'المغني', 'المانع', 'الضار', 'النافع', 'النور', 'الهادي', 'البديع', //
  'الباقي', 'الوارث', 'الرشيد', 'الصبور', 'الإله', 'سبحانه', 'تعالى', 'جلاله', 'ﷻ',
];
const _namePrefixes = ['', 'و', 'ف', 'ب', 'ت', 'ك', 'وب', 'فب', 'ول', 'فل'];

final Map<String, String> _nameByNorm = {for (final n in _allahNames) normWord(n): n};
final Map<String, String> _nameBySkeleton = {for (final n in _allahNames) skeleton(normWord(n)): n};

/// True if [word] is a name of Allah written correctly (with an optional و/ف/ب… prefix).
bool isAllahName(String word) {
  final n = normWord(word);
  for (final p in _namePrefixes) {
    if (n.startsWith(p) && _nameByNorm.containsKey(n.substring(p.length))) return true;
  }
  return false;
}

/// If [word] looks like a name of Allah but has a wrong letter (e.g. «اللة»,
/// «الرحمز»), returns the correct spelling (keeping the prefix); else null.
String? allahNameFix(String word) {
  final core = word.replaceAll(_edgePunct, '');
  final n = normWord(core);
  if (n.length < 3 || isAllahName(n)) return null;
  for (final p in _namePrefixes) {
    if (!n.startsWith(p)) continue;
    final stem = n.substring(p.length);
    if (stem.length < 3) continue;
    var name = _nameBySkeleton[skeleton(stem)];
    // One wrong letter in a longer name (e.g. «الرحمز» → «الرحمن»).
    if (name == null && stem.length >= 5) {
      for (final e in _nameByNorm.entries) {
        if (e.key.length >= 5 && _oneEdit(stem, e.key)) {
          name = e.value;
          break;
        }
      }
    }
    if (name != null) {
      // keep the original prefix letters as written
      final prefix = core.substring(0, math.min(p.length, core.length));
      return '$prefix$name';
    }
  }
  return null;
}

/// True when [a] and [b] differ by exactly one substitution, insertion or deletion.
bool _oneEdit(String a, String b) {
  if (a == b || (a.length - b.length).abs() > 1) return false;
  var i = 0, j = 0, edits = 0;
  while (i < a.length && j < b.length) {
    if (a[i] == b[j]) {
      i++;
      j++;
      continue;
    }
    if (++edits > 1) return false;
    if (a.length > b.length) {
      i++;
    } else if (b.length > a.length) {
      j++;
    } else {
      i++;
      j++;
    }
  }
  return edits + (a.length - i) + (b.length - j) == 1;
}

// ----------------------------------------------------------------- dictionary
class ArabicDictionary {
  final Map<String, int> freq; // normalised → frequency
  final Map<String, String> display; // normalised → most common spelling
  final Map<String, List<String>> bySkeleton; // skeleton → normalised words, most frequent first

  ArabicDictionary(this.freq, this.display, this.bySkeleton);

  /// Small dictionaries (tests, custom word lists).
  factory ArabicDictionary.fromFrequencies(Map<String, int> words) {
    final f = <String, int>{};
    final d = <String, String>{};
    words.forEach((w, c) {
      final n = normWord(w);
      f[n] = (f[n] ?? 0) + c;
      d[n] = w;
    });
    return ArabicDictionary(f, d, _indexBySkeleton(f));
  }

  static Future<ArabicDictionary>? _loading;

  static Future<ArabicDictionary> load() => _loading ??= () async {
        var raw = '', quran = '';
        try {
          raw = await rootBundle.loadString('assets/dict/ar_50k.txt');
        } catch (_) {}
        try {
          quran = await rootBundle.loadString('assets/quran/quran_simple.txt');
        } catch (_) {}
        return compute(_buildDictionary, (raw, quran));
      }();
}

ArabicDictionary _buildDictionary((String, String) input) {
  final (raw, quran) = input;
  final freq = <String, int>{};
  final display = <String, String>{};
  // Every word of the Quran is a known word (also helps classical texts).
  for (final line in quran.split('\n')) {
    final parts = line.split('\t');
    if (parts.length < 3) continue;
    for (final w in parts[2].split(' ')) {
      final n = normWord(w);
      if (n.isEmpty) continue;
      freq[n] = (freq[n] ?? 0) + 20;
      display.putIfAbsent(n, () => w.replaceAll(_diac, ''));
    }
  }
  for (final line in const LineSplitter().convert(raw)) {
    final parts = line.trim().split(' ');
    if (parts.isEmpty || parts[0].isEmpty) continue;
    final n = normWord(parts[0]);
    if (n.isEmpty || !_arabicLetter.hasMatch(n)) continue;
    final f = parts.length > 1 ? int.tryParse(parts[1]) ?? 1 : 1;
    if ((freq[n] ?? 0) < f) display[n] = parts[0].replaceAll(_diac, '');
    freq[n] = (freq[n] ?? 0) + f;
  }
  return ArabicDictionary(freq, display, _indexBySkeleton(freq));
}

Map<String, List<String>> _indexBySkeleton(Map<String, int> freq) {
  final idx = <String, List<String>>{};
  for (final w in freq.keys) {
    (idx[skeleton(w)] ??= []).add(w);
  }
  for (final l in idx.values) {
    l.sort((a, b) => (freq[b] ?? 0).compareTo(freq[a] ?? 0));
    if (l.length > 25) l.removeRange(25, l.length);
  }
  return idx;
}

// ----------------------------------------------------------------- words in a block
class WordToken {
  final int start, end; // range in block text (the whole token)
  final String text;
  final int conf; // 0-100 (100 = unknown / trusted)
  final int? line; // source line index
  final int? wordInLine;

  const WordToken(this.start, this.end, this.text, this.conf, this.line, this.wordInLine);

  /// Range of the word without surrounding punctuation.
  (int, int) get core {
    final lead = RegExp(r'^[^\p{L}\p{N}\p{M}]*', unicode: true).firstMatch(text)!.end;
    final trail = RegExp(r'[^\p{L}\p{N}\p{M}]*$', unicode: true).firstMatch(text)!.start;
    if (trail <= lead) return (start, end);
    return (start + lead, start + trail);
  }
}

List<WordToken> tokenize(BookBlock b) {
  final ranges = b.lineRanges();
  final src = b.source;
  final out = <WordToken>[];
  final defaultConf = b.lowConfidence ? 60 : 100;
  for (final m in _wordRe.allMatches(b.text)) {
    int? li, wi;
    var conf = defaultConf;
    if (ranges != null && src != null) {
      for (var k = 0; k < ranges.length; k++) {
        if (m.start >= ranges[k].$1 && m.end <= ranges[k].$2) {
          li = k;
          break;
        }
      }
      if (li != null) {
        wi = _wordRe.allMatches(b.text.substring(ranges[li].$1, m.start)).length;
        final wc = src[li].wc;
        if (wc != null && wi < wc.length && wc.length == _wordRe.allMatches(src[li].text).length) conf = wc[wi];
      }
    }
    out.add(WordToken(m.start, m.end, m.group(0)!, conf, li, wi));
  }
  return out;
}

/// Replaces one word (keeping its punctuation) and marks it as trusted.
BookBlock replaceWord(BookBlock b, WordToken t, String newCore) {
  final (cs, ce) = t.core;
  final text = b.text.replaceRange(cs, ce, newCore);
  List<SourceLine>? src = b.source;
  if (src != null && t.line != null && t.wordInLine != null) {
    src = [...src];
    final l = src[t.line!];
    final words = l.text.split(' ');
    if (t.wordInLine! < words.length) {
      final old = words[t.wordInLine!];
      final lead = RegExp(r'^[^\p{L}\p{N}\p{M}]*', unicode: true).firstMatch(old)!.group(0)!;
      final trail = RegExp(r'[^\p{L}\p{N}\p{M}]*$', unicode: true).firstMatch(old)!.group(0)!;
      words[t.wordInLine!] = '$lead$newCore$trail';
      final wc = l.wc == null ? null : [...l.wc!];
      if (wc != null && t.wordInLine! < wc.length) wc[t.wordInLine!] = 100;
      src[t.line!] = l.withText(words.join(' '), wc: wc);
    }
  }
  return b.copyWith(text: text, source: src, edited: true);
}

/// Marks a word as confirmed-correct (confidence 100) without changing it.
BookBlock trustWord(BookBlock b, WordToken t) {
  final src = b.source;
  if (src == null || t.line == null || t.wordInLine == null) return b;
  final l = src[t.line!];
  if (l.wc == null || t.wordInLine! >= l.wc!.length) return b;
  final wc = [...l.wc!]..[t.wordInLine!] = 100;
  final s = [...src]..[t.line!] = l.withText(l.text, wc: wc);
  return b.copyWith(source: s);
}

// ----------------------------------------------------------------- the checker
class WordChecker {
  final ArabicDictionary dict;
  final Map<String, int> bookFreq;
  final Map<String, List<String>> bookBySkeleton;
  final Set<String> confirmed;

  WordChecker._(this.dict, this.bookFreq, this.bookBySkeleton, this.confirmed);

  /// Learns the book's own vocabulary from confidently read words.
  factory WordChecker(ArabicDictionary dict, BookDocument book) {
    final f = <String, int>{};
    for (final b in book.blocks) {
      if (b.type == BookBlockType.pageMarker) continue;
      for (final t in tokenize(b)) {
        if (t.conf < 85) continue;
        final n = normWord(t.text);
        if (n.length >= 2 && _arabicLetter.hasMatch(n)) f[n] = (f[n] ?? 0) + 1;
      }
    }
    f.removeWhere((_, c) => c < 3); // seen at least 3 times
    return WordChecker._(dict, f, _indexBySkeleton(f), book.confirmedWords);
  }

  bool _inLexicon(String n) => dict.freq.containsKey(n) || bookFreq.containsKey(n) || confirmed.contains(n);

  bool isKnown(String word) {
    final n = normWord(word);
    if (n.isEmpty || !_arabicLetter.hasMatch(n)) return true;
    if (_inLexicon(n)) return true;
    for (final p in _prefixes) {
      if (n.length - p.length < 2 || !n.startsWith(p)) continue;
      final s = n.substring(p.length);
      if (_inLexicon(s)) return true;
      for (final x in _suffixes) {
        if (s.length - x.length >= 2 && s.endsWith(x) && _inLexicon(s.substring(0, s.length - x.length))) return true;
      }
    }
    for (final x in _suffixes) {
      if (n.length - x.length >= 2 && n.endsWith(x) && _inLexicon(n.substring(0, n.length - x.length))) return true;
    }
    return false;
  }

  double _score(String n) =>
      math.log((dict.freq[n] ?? 0) + 1) + 3 * math.log((bookFreq[n] ?? 0) + 1) + (confirmed.contains(n) ? 10 : 0);

  /// Known words that look the same apart from dots (best first).
  List<String> suggestions(String word, {int max = 6}) {
    final n = normWord(word);
    if (n.length < 2 || !_arabicLetter.hasMatch(n)) {
      return [for (final c in LearningStore.current?.correctionsFor(word) ?? const <LearnedCorrection>[]) c.right];
    }
    final scores = <String, double>{};
    void addFrom(String key, String prefix) {
      for (final c in [...?dict.bySkeleton[key], ...?bookBySkeleton[key]]) {
        final full = '$prefix$c';
        if (full == n) continue;
        scores[full] = math.max(scores[full] ?? -1, _score(c) - (prefix.isEmpty ? 0 : 0.5));
      }
    }

    addFrom(skeleton(n), '');
    for (final p in _prefixes) {
      if (n.length - p.length >= 2 && n.startsWith(p)) addFrom(skeleton(n.substring(p.length)), p);
    }
    // Letters that YOUR scans are known to confuse (learned from corrections).
    final learned = LearningStore.current;
    if (learned != null) {
      for (var i = 0; i < n.length; i++) {
        for (final b in learned.confusedWith(n[i])) {
          final cand = n.substring(0, i) + b + n.substring(i + 1);
          if (isKnown(cand)) {
            scores[cand] = math.max(scores[cand] ?? -1, _score(cand) + 1.5 + math.log(1 + learned.confusion(n[i], b)));
          }
        }
      }
    }
    // One extra letter read by mistake (e.g. a stray mark read as a letter).
    for (var i = 0; i < n.length && n.length > 2; i++) {
      final d = n.substring(0, i) + n.substring(i + 1);
      if (_inLexicon(d)) scores[d] = math.max(scores[d] ?? -1, _score(d) - 1);
    }
    final ranked = scores.keys.toList()..sort((a, b) => scores[b]!.compareTo(scores[a]!));
    final out = ranked.take(max).map((w) => dict.display[w] ?? w).toList();
    if (learned != null) {
      final taught = [for (final c in learned.correctionsFor(word)) c.right];
      out.removeWhere(taught.contains);
      out.insertAll(0, taught); // what you taught comes first
    }
    final name = nameFix(word, 100);
    if (name != null) {
      out.remove(name);
      out.insert(0, name); // rule 7: the name of Allah first
    }
    return out.take(max).toList();
  }

  /// Rule 7: the correct name of Allah if [word] is a misread one.
  /// «الله» and its forms are always checked; other names only when the word
  /// is not an ordinary known word (so «العين» is not taken for «الغني»).
  String? nameFix(String word, int conf) {
    final f = allahNameFix(word);
    if (f == null) return null;
    final fn = normWord(f);
    final jalalah = fn.endsWith('الله') || fn.endsWith('لله') || fn.endsWith('اللهم');
    if (jalalah || conf < 80 || !isKnown(word)) return f;
    return null;
  }

  /// Rule 2.
  bool isSuspicious(String word, int conf) {
    final n = normWord(word);
    if (n.isEmpty || confirmed.contains(n)) return false;
    if (nameFix(word, conf) != null) return true; // rule 7
    final learned = LearningStore.current;
    if (learned != null) {
      if (learned.correctionsFor(word).isNotEmpty) return true; // you taught it is a misreading
      if (learned.isTrusted(n) && conf >= 40) return false; // you said it is correct
    }
    final hasArabic = _arabicLetter.hasMatch(n);
    if (hasArabic && (_latinLetter.hasMatch(n) || _digit.hasMatch(n))) return true;
    if (conf < 65) return true;
    if (hasArabic && conf < 97 && !isKnown(n) && suggestions(n, max: 1).isNotEmpty) return true;
    return false;
  }

  /// Ranges (in block text) of suspicious words.
  List<(int, int)> suspiciousRanges(BookBlock b) {
    if (b.type == BookBlockType.pageMarker) return const [];
    if (b.edited && b.lineRanges() == null) return const []; // hand-edited paragraph: trusted
    return [
      for (final t in tokenize(b))
        if (isSuspicious(t.text, t.conf)) t.core,
    ];
  }
}

// ----------------------------------------------------------------- safe page merge
class WordChange {
  final int blockIndex;
  final WordToken token;
  final String newWord;
  bool accepted = true;
  WordChange(this.blockIndex, this.token, this.newWord);
}

/// Rule 3: compares a fresh reading of [page] with the current text and
/// proposes replacements for suspicious words only.
List<WordChange> planPageMerge(BookDocument book, int page, OcrPage fresh, WordChecker checker) {
  final changes = <WordChange>[];
  final freshLines = fresh.lines
      .map((l) => (
            y0: l.y0 / fresh.height,
            y1: l.y1 / fresh.height,
            x0: l.x0 / fresh.width,
            x1: l.x1 / fresh.width,
            words: l.text.split(' '),
            wc: l.wc,
          ))
      .toList();

  for (var i = 0; i < book.blocks.length; i++) {
    final b = book.blocks[i];
    if (b.page != page || b.type == BookBlockType.pageMarker || b.source == null) continue;
    if (b.edited && b.lineRanges() == null) continue; // rule 1
    final tokens = tokenize(b);
    for (var li = 0; li < b.source!.length; li++) {
      final sl = b.source![li];
      // Best matching fresh line by vertical overlap.
      var best = -1;
      var bestOverlap = 0.0;
      for (var k = 0; k < freshLines.length; k++) {
        final f = freshLines[k];
        final ov = math.min(sl.y1, f.y1) - math.max(sl.y0, f.y0);
        final xov = math.min(sl.x1, f.x1) - math.max(sl.x0, f.x0);
        if (ov <= 0 || xov <= 0) continue;
        final r = ov / math.max(1e-6, math.min(sl.y1 - sl.y0, f.y1 - f.y0));
        if (r > bestOverlap) {
          bestOverlap = r;
          best = k;
        }
      }
      if (best < 0 || bestOverlap < 0.5) continue;
      final oldWords = tokens.where((t) => t.line == li).toList();
      final nw = freshLines[best];
      for (final (oi, ni) in alignSubstitutions(oldWords.map((t) => normWord(t.text)).toList(),
          nw.words.map(normWord).toList())) {
        final old = oldWords[oi];
        final newRaw = nw.words[ni];
        final newCore = newRaw.replaceAll(_edgePunct, '');
        final newConf = ni < nw.wc.length ? nw.wc[ni] : 0;
        if (newCore.isEmpty) continue;
        if (!checker.isSuspicious(old.text, old.conf)) continue; // rule 3: only suspicious words
        if (isAllahName(old.text)) continue; // rule 7: a correct name of Allah is never changed
        if (_arabicLetter.hasMatch(newCore) && _latinLetter.hasMatch(newCore)) continue;
        final better = newConf >= old.conf + 10 || (checker.isKnown(newCore) && !checker.isKnown(old.text));
        if (better) changes.add(WordChange(i, old, newCore));
      }
    }
  }
  return changes;
}

/// Word alignment (edit distance); returns (oldIndex, newIndex) pairs that are
/// substitutions (different words in the same position).
List<(int, int)> alignSubstitutions(List<String> a, List<String> b) {
  final n = a.length, m = b.length;
  final d = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
  for (var i = 0; i <= n; i++) {
    d[i][0] = i;
  }
  for (var j = 0; j <= m; j++) {
    d[0][j] = j;
  }
  for (var i = 1; i <= n; i++) {
    for (var j = 1; j <= m; j++) {
      final sub = d[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
      d[i][j] = math.min(sub, math.min(d[i - 1][j] + 1, d[i][j - 1] + 1));
    }
  }
  final out = <(int, int)>[];
  var i = n, j = m;
  while (i > 0 && j > 0) {
    final same = a[i - 1] == b[j - 1];
    if (d[i][j] == d[i - 1][j - 1] + (same ? 0 : 1)) {
      if (!same) out.add((i - 1, j - 1));
      i--;
      j--;
    } else if (d[i][j] == d[i - 1][j] + 1) {
      i--;
    } else {
      j--;
    }
  }
  return out.reversed.toList();
}

/// Applies accepted changes (rule 5: only those the reader kept).
void applyChanges(BookDocument book, List<WordChange> changes) {
  final byBlock = <int, List<WordChange>>{};
  for (final c in changes.where((c) => c.accepted)) {
    (byBlock[c.blockIndex] ??= []).add(c);
    LearningStore.current?.learn(c.token.text, c.newWord); // approved corrections teach the app
  }
  byBlock.forEach((i, list) {
    list.sort((a, b) => b.token.start.compareTo(a.token.start)); // right-to-left so ranges stay valid
    var b = book.blocks[i];
    for (final c in list) {
      final fresh = tokenize(b).firstWhere((t) => t.start == c.token.start, orElse: () => c.token);
      b = replaceWord(b, fresh, c.newWord);
    }
    book.blocks[i] = b;
  });
}


/// Applies corrections you confirmed enough times ([LearningStore.autoApplyAfter])
/// and never rejected. Returns how many words were changed.
int applyLearned(BookDocument book, LearningStore learned) {
  var count = 0;
  for (var i = 0; i < book.blocks.length; i++) {
    var b = book.blocks[i];
    if (b.type == BookBlockType.pageMarker) continue;
    final tokens = tokenize(b).reversed; // right to left keeps ranges valid
    for (final t in tokens) {
      if (book.confirmedWords.contains(normWord(t.text))) continue;
      final fix = learned.autoFix(t.text);
      if (fix == null) continue;
      b = replaceWord(b, t, fix);
      count++;
    }
    book.blocks[i] = b;
  }
  return count;
}
