// Deep check: read a page several times in different ways and let the
// readings vote on every word. OCR engines are often confidently wrong, but
// different readings (size, contrast, layout mode) rarely make the SAME mistake.
//
// For each word of the current text:
//   • all readings agree with it        → solid (its confidence is raised)
//   • most readings agree on another word → proposed correction
//   • readings disagree, no majority     → marked uncertain (underlined) with
//                                           the alternatives kept as suggestions
// The text itself only changes for corrections the reader approves.

import 'dart:math' as math;

import '../models/book_models.dart';
import 'page_source.dart';
import 'pdf_converter.dart';
import 'word_check.dart';

/// The different ways a page is re-read.
const deepPasses = <({double width, String psm, bool contrast})>[
  (width: 2400, psm: '3', contrast: false),
  (width: 3000, psm: '6', contrast: true),
  (width: 2000, psm: '4', contrast: true),
];

class DeepPageResult {
  final int page;
  final List<WordChange> changes;
  final int uncertain; // words marked for review
  final int solid; // words all readings agreed on
  final int checked;
  DeepPageResult(this.page, this.changes, this.uncertain, this.solid, this.checked);
}

/// For each index of [a], the aligned index in [b] (same or substituted word),
/// or null if the word has no counterpart.
List<int?> alignMap(List<String> a, List<String> b) {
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
      d[i][j] = math.min(d[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1), math.min(d[i - 1][j] + 1, d[i][j - 1] + 1));
    }
  }
  final out = List<int?>.filled(n, null);
  var i = n, j = m;
  while (i > 0 && j > 0) {
    if (d[i][j] == d[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)) {
      out[i - 1] = j - 1;
      i--;
      j--;
    } else if (d[i][j] == d[i - 1][j] + 1) {
      i--;
    } else {
      j--;
    }
  }
  return out;
}

typedef _FreshLine = ({double y0, double y1, double x0, double x1, List<String> words});

int? _bestLine(SourceLine sl, List<_FreshLine> lines) {
  int? best;
  var bestOv = 0.0;
  for (var k = 0; k < lines.length; k++) {
    final f = lines[k];
    final ov = math.min(sl.y1, f.y1) - math.max(sl.y0, f.y0);
    final xov = math.min(sl.x1, f.x1) - math.max(sl.x0, f.x0);
    if (ov <= 0 || xov <= 0) continue;
    final r = ov / math.max(1e-6, math.min(sl.y1 - sl.y0, f.y1 - f.y0));
    if (r > bestOv) {
      bestOv = r;
      best = k;
    }
  }
  return bestOv >= 0.5 ? best : null;
}

final _edge = RegExp(r'^[^\p{L}\p{N}\p{M}]+|[^\p{L}\p{N}\p{M}]+$', unicode: true);
final _arabic = RegExp('[ء-ي]');
final _latin = RegExp('[A-Za-z]');

/// Reads [page] several times and votes. Updates word confidences in [book]
/// (never the text) and returns proposed corrections.
Future<DeepPageResult> deepCheckPage(
  BookDocument book,
  int page,
  PageSource src,
  WordChecker checker, {
  required String lang,
  void Function(int pass, int total)? onPass,
}) async {
  final pages = <OcrPage>[];
  for (var p = 0; p < deepPasses.length; p++) {
    onPass?.call(p + 1, deepPasses.length);
    final v = deepPasses[p];
    pages.add(await Rereader.rereadPage(src, page, lang: lang, width: v.width, psm: v.psm, contrast: v.contrast));
  }
  return voteOnPage(book, page, pages, checker);
}

/// The voting itself (pure: no OCR), given several fresh readings of [page].
DeepPageResult voteOnPage(BookDocument book, int page, List<OcrPage> fresh, WordChecker checker) {
  final readings = [
    for (final ocr in fresh)
      [
        for (final l in ocr.lines)
          (
            y0: l.y0 / ocr.height,
            y1: l.y1 / ocr.height,
            x0: l.x0 / ocr.width,
            x1: l.x1 / ocr.width,
            words: l.text.split(' '),
          ),
      ],
  ];

  // Vote word by word.
  final changes = <WordChange>[];
  var uncertain = 0, solid = 0, checked = 0;
  for (var bi = 0; bi < book.blocks.length; bi++) {
    var b = book.blocks[bi];
    if (b.page != page || b.type == BookBlockType.pageMarker || b.source == null) continue;
    if (b.edited && b.lineRanges() == null) continue; // hand-edited: trusted (rule 1)
    final tokens = tokenize(b);
    final src0 = b.source!;
    final newSource = [...src0];
    var sourceChanged = false;

    for (var li = 0; li < src0.length; li++) {
      final lineTokens = tokens.where((t) => t.line == li).toList();
      if (lineTokens.isEmpty) continue;
      final oldNorm = lineTokens.map((t) => normWord(t.text)).toList();
      // aligned readings per pass
      final aligned = <List<String?>>[];
      for (final r in readings) {
        final k = _bestLine(src0[li], r);
        if (k == null) {
          aligned.add(List<String?>.filled(lineTokens.length, null));
          continue;
        }
        final words = r[k].words;
        final map = alignMap(oldNorm, words.map(normWord).toList());
        aligned.add([for (final j in map) j == null ? null : words[j]]);
      }

      final wc = [...?src0[li].wc];
      if (wc.length != lineTokens.length) {
        wc
          ..clear()
          ..addAll(lineTokens.map((t) => t.conf));
      }
      for (var w = 0; w < lineTokens.length; w++) {
        final t = lineTokens[w];
        final old = oldNorm[w];
        if (old.isEmpty) continue;
        checked++;
        if (t.conf >= 100 || checker.confirmed.contains(old) || isAllahName(t.text)) continue; // rules 1 & 7

        // votes: the current text counts once, each reading once
        final votes = <String, int>{old: 1};
        final rawOf = <String, String>{};
        var voters = 0;
        for (final a in aligned) {
          final raw = a[w];
          if (raw == null) continue;
          final n = normWord(raw);
          if (n.isEmpty) continue;
          voters++;
          votes[n] = (votes[n] ?? 0) + 1;
          rawOf.putIfAbsent(n, () => raw.replaceAll(_edge, ''));
        }
        if (voters == 0) continue;
        final agreeing = (votes[old] ?? 1) - 1; // readings that read the same as the text
        if (agreeing == voters) {
          solid++;
          wc[w] = math.max(wc[w], 95);
          continue;
        }
        // best alternative
        final alt = votes.entries.where((e) => e.key != old).reduce((a, b) => a.value >= b.value ? a : b);
        final altRaw = rawOf[alt.key] ?? alt.key;
        final altOk = !(_arabic.hasMatch(altRaw) && _latin.hasMatch(altRaw));
        if (alt.value >= 2 && alt.value > agreeing && altOk) {
          // majority reads something else → proposed correction
          final c = WordChange(bi, t, altRaw);
          // pre-ticked unless the current word is a known word and the alternative is not
          c.accepted = checker.isKnown(altRaw) || !checker.isKnown(t.text);
          changes.add(c);
          wc[w] = math.min(wc[w], 50);
        } else {
          uncertain++;
          wc[w] = math.min(wc[w], 55); // underlined for review (conf < 65)
        }
      }
      newSource[li] = src0[li].withText(src0[li].text, wc: wc);
      sourceChanged = true;
    }
    if (sourceChanged) {
      b = b.copyWith(source: newSource);
      book.blocks[bi] = b;
    }
  }
  // Re-point changes to the updated blocks' tokens (same positions).
  final fixed = [
    for (final c in changes)
      WordChange(
        c.blockIndex,
        tokenize(book.blocks[c.blockIndex]).firstWhere((t) => t.start == c.token.start, orElse: () => c.token),
        c.newWord,
      )..accepted = c.accepted,
  ];
  return DeepPageResult(page, fixed, uncertain, solid, checked);
}
