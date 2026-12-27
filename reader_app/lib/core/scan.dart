// Scanned pages (and any page whose text could not be proven exact):
// the page is rendered, the Rust core cuts it into lines and words, and the
// reader lays the word cut-outs out again at any size. Optional OCR (Tesseract)
// reads the same page; every OCR word is tied to the cut-out it came from so
// the two can always be compared. OCR is never shown as verified text.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import 'ocr_engine.dart';
import 'honorifics.dart';
import 'ocr_vote.dart';
import 'page_number.dart';
import 'word_list.dart';
import '../widgets/page_image.dart';
import 'pdfar.dart';

/// Width the page is rendered at for cutting and OCR (≈ 200-300 dpi for books).
const double scanRenderWidth = 1700;
const int _pad = 2; // must match scan.rs

/// Our own Arabic model: Tesseract's, trained further on book print. The stock
/// one has no «،», no «ىٰ» and only the digits ٠ ١, so it could never read them.
///
/// Three stages of its training read every line and the words are voted on
/// ([voteLine]). The third is only asked where the first two differ (about one
/// line in five).
const List<String> ocrModels = ['kutub', 'kutub2', 'kutub3'];

/// Bump when the model or the way it is run changes: old readings are redone.
const int ocrVersion = 16;

/// Lines are widened this much for the OCR. Arabic stacks letters and marks on
/// one another, and Tesseract writes at most one of them per step across the
/// image: at the natural width «لهذا» came out as «هذا». The model is trained
/// on lines widened the same way.
const double ocrStretch = 1.4;

class ScanWord {
  final int x0, x1; // strip coordinates
  const ScanWord(this.x0, this.x1);
}

class ScanLine {
  final int sy, sh, baseline;
  final double? size; // letter height, less than the page's in small print
  final List<ScanWord> words; // reading order (right to left)
  final List<int> pageBox; // x0 y0 x1 y1 on the rendered page
  ScanLine.fromJson(Map<String, dynamic> j)
      : sy = j['sy'] as int,
        sh = j['sh'] as int,
        baseline = j['baseline'] as int,
        size = (j['size'] as num?)?.toDouble(),
        words = [for (final w in j['words'] as List) ScanWord((w as Map)['x0'] as int, w['x1'] as int)],
        pageBox = [for (final v in j['page_box'] as List) v as int];

  /// page x of a strip x on this line
  int pageX(int stripX) => stripX + pageBox[0] - _pad;
}

sealed class ScanBlock {}

class ScanParagraph extends ScanBlock {
  final List<ScanLine> lines;
  final bool centered;
  ScanParagraph(this.lines, this.centered);
}

class ScanFigure extends ScanBlock {
  final int sy, sh, sw;
  final List<int> pageBox;
  ScanFigure(this.sy, this.sh, this.sw, this.pageBox);
}

class ScanLayout {
  final int pageW, pageH, stripW, stripH;
  final double unit;
  final bool complex;
  final List<ScanBlock> blocks;

  ScanLayout.fromJson(Map<String, dynamic> j)
      : pageW = j['page_w'] as int,
        pageH = j['page_h'] as int,
        stripW = j['strip_w'] as int,
        stripH = j['strip_h'] as int,
        unit = (j['unit'] as num).toDouble(),
        complex = j['complex'] as bool? ?? false,
        blocks = [
          for (final b in j['blocks'] as List)
            if ((b as Map)['kind'] == 'paragraph')
              ScanParagraph([for (final l in b['lines'] as List) ScanLine.fromJson(l as Map<String, dynamic>)],
                  b['centered'] as bool)
            else
              ScanFigure(b['sy'] as int, b['sh'] as int, b['sw'] as int, [for (final v in b['page_box'] as List) v as int])
        ];

  bool get isEmpty => blocks.isEmpty;
}

class OcrWord {
  final String text;
  final int conf; // 0-100, Tesseract's own estimate
  /// Box: strip coordinates when [line] is set (OCR of the cut lines),
  /// else page coordinates (OCR of the whole page).
  final int x0, y0, x1, y1;
  /// index of the text line (paragraph lines counted in order) it was read on
  final int? line;

  /// Set when [text] is not what the OCR read: that, and the verse of the
  /// Mushaf it is from (none for a page number put right).
  final String? read;
  final String? verse;

  /// No two models read anything alike here, or in most of the line: the text is
  /// wrong nine times in ten, so the picture is shown instead.
  final bool unsure;
  const OcrWord(this.text, this.conf, this.x0, this.y0, this.x1, this.y1,
      [this.line, this.read, this.verse, this.unsure = false]);
  OcrWord fromMushaf(String t, String where) => OcrWord(t, conf, x0, y0, x1, y1, line, text, where);
  OcrWord numbered(String t) => OcrWord(t, 90, x0, y0, x1, y1, line, text);

  /// The same word with another text, confidence or [unsure].
  OcrWord but({String? text, int? conf, bool? unsure}) =>
      OcrWord(text ?? this.text, conf ?? this.conf, x0, y0, x1, y1, line, read, verse, unsure ?? this.unsure);
  Map<String, dynamic> toJson() =>
      {'t': text, 'c': conf, 'b': [x0, y0, x1, y1], if (line != null) 'l': line, if (unsure) 'u': 1};
  factory OcrWord.fromJson(Map<String, dynamic> j) {
    final b = (j['b'] as List).cast<int>();
    return OcrWord(j['t'] as String, j['c'] as int, b[0], b[1], b[2], b[3], j['l'] as int?, null, null, j['u'] == 1);
  }
}

final _arabicLetter = RegExp(r'[\u0621-\u064A\u0671-\u06D3]');
final _direction = RegExp('[\u200e\u200f]');
final _onlyDigits = RegExp(r'^[0-9\u0660-\u0669]+$');
final _endMarks = RegExp(r'[.،؛:!؟»…,;?]+$');
final _endSigns = RegExp(r'[.،؛:!؟»…,;?"”)(\[\]0-9\u0660-\u0669]+$');
final _openQuote = RegExp('^["“”«]');
final _onlyMarks = RegExp(r'^[\u064B-\u065F\u0670\u06D6-\u06ED\u0640]+$');

/// Clean-up of what Tesseract writes for Arabic text: Latin punctuation the
/// model confuses with the Arabic forms (the page has «،» but OCR says «,»).
/// Letters are never changed here.
String cleanOcrText(String t) {
  t = t.replaceAll(_direction, ''); // invisible, added by Tesseract around digits
  if (!_arabicLetter.hasMatch(t)) return t;
  return t.replaceAll(',', '،').replaceAll(';', '؛').replaceAll('?', '؟');
}

/// The words of the verses the engine is sure of, taken from the Mushaf. The
/// stored reading stays as it was read; this is done anew each time it is shown.
List<OcrWord> withVerses(List<OcrWord> words, String Function(String) find) {
  final out = [...words];
  final found = jsonDecode(find(jsonEncode([for (final w in words) [w.text, w.conf]])));
  if (found is! List) return out; // an error of the engine: as it was read
  for (final v in found.cast<Map<String, dynamic>>()) {
    final from = v['aya_from'] as int, to = v['aya_to'] as int;
    final where = '${v['sura_name']} ${from == to ? from : '$from–$to'}';
    for (final w in v['words'] as List) {
      final i = (w as List)[0] as int;
      out[i] = words[i].fromMushaf(w[1] as String, where);
    }
  }
  return out;
}

// on its own, so that nothing else is sent along to the isolate
Future<List<OcrWord>> _versesAside(List<OcrWord> words) =>
    Isolate.run(() => withVerses(words, Pdfar.load().versesJson));

/// A "word" made only of harakat (no letter) is noise from decorations.
bool isOcrNoise(String t) => _onlyMarks.hasMatch(t);

/// OCR words tied to the cut-outs: reading[(block, line, word)] = OCR words.
class OcrReading {
  final Map<(int, int, int), List<OcrWord>> byClip;
  final List<OcrWord> unplaced; // OCR words that fall on no text line (figures)

  /// Cut-outs that are part of the word read on another one: the cut leaves a
  /// full stop or a digit standing apart as its own piece, and the OCR reads it
  /// with its word. Shown as well, it would appear twice.
  final Map<(int, int, int), (int, int, int)> joined;
  OcrReading(this.byClip, this.unplaced, [this.joined = const {}]);

  /// The text of a cut-out; none where its picture is to be shown.
  String? textOf(int b, int l, int w) {
    final ws = byClip[(b, l, w)];
    if (ws == null || ws.isEmpty || ws.any((e) => e.unsure)) return null;
    return ws.map((e) => cleanOcrText(e.text)).join(' ');
  }

  /// The verse a cut-out belongs to, when all its text is the Mushaf's.
  String? verseOf(int b, int l, int w) {
    final ws = byClip[(b, l, w)];
    if (ws == null || ws.isEmpty) return null;
    return ws.every((e) => e.verse != null || !_arabicLetter.hasMatch(e.text)) ? ws.map((e) => e.verse).nonNulls.firstOrNull : null;
  }

  /// What the OCR itself read there.
  String? readOf(int b, int l, int w) =>
      byClip[(b, l, w)]?.map((e) => cleanOcrText(e.read ?? e.text)).join(' ');

  int? confOf(int b, int l, int w) {
    final ws = byClip[(b, l, w)];
    if (ws == null || ws.isEmpty) return null;
    return ws.map((e) => e.conf).reduce((a, c) => a < c ? a : c);
  }

  /// Tesseract sometimes gives a doubtful word a box far wider than the word
  /// (over its neighbours). Such a box is cut down to its largest part that no
  /// other word on the same line covers.
  static OcrWord _narrowed(OcrWord o, List<OcrWord> words) {
    final h = o.y1 - o.y0;
    if (h <= 0 || o.x1 - o.x0 <= 2.5 * h) return o;
    final covered = <(int, int)>[];
    for (final w in words) {
      if (identical(w, o) || w.line != o.line) continue;
      final ov = (w.y1 < o.y1 ? w.y1 : o.y1) - (w.y0 > o.y0 ? w.y0 : o.y0);
      if (ov < 0.5 * h) continue;
      if (w.x1 > o.x0 && w.x0 < o.x1) covered.add((w.x0, w.x1));
    }
    covered.sort((a, b) => a.$1.compareTo(b.$1));
    var best = (0, 0);
    var x = o.x0;
    for (final c in [...covered, (o.x1, o.x1)]) {
      final end = c.$1 < o.x1 ? c.$1 : o.x1;
      if (end - x > best.$2 - best.$1) best = (x, end);
      if (c.$2 > x) x = c.$2;
    }
    if (best.$2 - best.$1 < 0.3 * h) return o;
    return OcrWord(o.text, o.conf, best.$1, o.y0, best.$2, o.y1, o.line, o.read, o.verse, o.unsure);
  }

  static OcrReading tie(ScanLayout lay, List<OcrWord> words) {
    final map = <(int, int, int), List<OcrWord>>{};
    final unplaced = <OcrWord>[];
    final floating = <OcrWord>[]; // read on a cut line, but its box is on no cut-out
    final lineIdx = <(int, int)>[
      for (var bi = 0; bi < lay.blocks.length; bi++)
        if (lay.blocks[bi] case final ScanParagraph p)
          for (var li = 0; li < p.lines.length; li++) (bi, li),
    ];
    for (final w in words) {
      if (isOcrNoise(w.text)) continue;
      final o = _narrowed(w, words);
      if (w.line != null) {
        // read on one cut line: its box is in strip coordinates already
        if (w.line! < 0 || w.line! >= lineIdx.length) {
          unplaced.add(w);
          continue;
        }
        final (bi, li) = lineIdx[w.line!];
        final line = (lay.blocks[bi] as ScanParagraph).lines[li];
        var bestW = -1;
        var bestX = 0;
        for (var wi = 0; wi < line.words.length; wi++) {
          final cw = line.words[wi];
          final ov = (o.x1 < cw.x1 ? o.x1 : cw.x1) - (o.x0 > cw.x0 ? o.x0 : cw.x0);
          if (ov > bestX) {
            bestX = ov;
            bestW = wi;
          }
        }
        if (bestW < 0) {
          floating.add(w);
        } else {
          (map[(bi, li, bestW)] ??= []).add(w);
        }
        continue;
      }
      final cy = (o.y0 + o.y1) / 2;
      (int, int)? bestLine;
      var bestOv = 0.0;
      for (var bi = 0; bi < lay.blocks.length; bi++) {
        final b = lay.blocks[bi];
        if (b is! ScanParagraph) continue;
        for (var li = 0; li < b.lines.length; li++) {
          final pb = b.lines[li].pageBox;
          final ov = (o.y1 < pb[3] ? o.y1 : pb[3]) - (o.y0 > pb[1] ? o.y0 : pb[1]);
          final hx = (o.x1 < pb[2] ? o.x1 : pb[2]) - (o.x0 > pb[0] ? o.x0 : pb[0]);
          if (ov <= 0 || hx <= 0) continue;
          final score = ov.toDouble() + ((cy >= pb[1] && cy <= pb[3]) ? 1000 : 0);
          if (score > bestOv) {
            bestOv = score;
            bestLine = (bi, li);
          }
        }
      }
      if (bestLine == null) {
        unplaced.add(w);
        continue;
      }
      final line = (lay.blocks[bestLine.$1] as ScanParagraph).lines[bestLine.$2];
      var bestW = -1;
      var bestX = 0;
      for (var wi = 0; wi < line.words.length; wi++) {
        final w = line.words[wi];
        final a = line.pageX(w.x0), z = line.pageX(w.x1);
        final ov = (o.x1 < z ? o.x1 : z) - (o.x0 > a ? o.x0 : a);
        if (ov > bestX) {
          bestX = ov;
          bestW = wi;
        }
      }
      if (bestW < 0) {
        unplaced.add(w);
        continue;
      }
      (map[(bestLine.$1, bestLine.$2, bestW)] ??= []).add(w);
    }
    // Across a very wide gap (page number, gap, title) the boxes drift into the
    // gap. Such a word belongs to the one word-sized cut-out left between its
    // neighbours, if there is just one.
    for (final w in floating) {
      final (bi, li) = lineIdx[w.line!];
      final clips = (lay.blocks[bi] as ScanParagraph).lines[li].words;
      final at = words.indexOf(w);
      var from = -1, to = clips.length;
      map.forEach((k, ws) {
        if (k.$1 != bi || k.$2 != li) return;
        if (words.indexOf(ws.last) < at) from = math.max(from, k.$3);
        if (words.indexOf(ws.first) > at) to = math.min(to, k.$3);
      });
      final free = [
        for (var k = from + 1; k < to; k++)
          if (clips[k].x1 - clips[k].x0 >= lay.unit) k
      ];
      if (free.length == 1 && _arabicLetter.hasMatch(w.text)) {
        map[(bi, li, free.single)] = [w];
      } else {
        unplaced.add(w);
      }
    }
    // inside one cut-out, OCR words keep Tesseract's own reading order: the
    // boxes of doubtful words can be far too wide, so sorting by box would
    // swap words (seen: «مطراً ناعماً» shown as «ناعا مطرا»)
    final order = <OcrWord, int>{for (var i = 0; i < words.length; i++) words[i]: i};
    for (final l in map.values) {
      l.sort((a, b) => order[a]!.compareTo(order[b]!));
    }
    return OcrReading(map, unplaced, _joined(lay, map, words));
  }

  /// Only what is certain: digits under the box of a number, and a piece no wider
  /// than the punctuation its word was read with. Anything else that was not read
  /// stays visible as a cut-out.
  static Map<(int, int, int), (int, int, int)> _joined(
      ScanLayout lay, Map<(int, int, int), List<OcrWord>> map, List<OcrWord> words) {
    final out = <(int, int, int), (int, int, int)>{};
    map.forEach((at, read) {
      final (bi, li, wi) = at;
      final clips = (lay.blocks[bi] as ScanParagraph).lines[li].words;
      final text = cleanOcrText(read.last.text);
      if (_onlyDigits.hasMatch(text)) {
        if (read.last.line == null) return; // its box is not in strip coordinates
        final o = _narrowed(read.last, words);
        for (var k = 0; k < clips.length; k++) {
          final c = clips[k];
          final ov = (o.x1 < c.x1 ? o.x1 : c.x1) - (o.x0 > c.x0 ? o.x0 : c.x0);
          if (!map.containsKey((bi, li, k)) && 2 * ov > c.x1 - c.x0) out[(bi, li, k)] = at;
        }
        return;
      }
      // the signs after the word: as many pieces as they can fill. After a number
      // («٨٧.», «(١)،») only the full stop and its like.
      // «!!» may have been read as a word of its own.
      final all = [for (final w in read) cleanOcrText(w.text)].join();
      final tail = (_arabicLetter.hasMatch(all) ? _endSigns : _endMarks).firstMatch(all)?.group(0) ?? '';
      if (tail.length == all.length) return;
      var room = tail.isEmpty ? 0.0 : (0.3 + 0.35 * tail.length + (tail.contains('؟') ? 0.25 : 0)) * lay.unit;
      // a note number, or «؟!» stuck together, is as wide as a short word: only
      // under the box of its word
      final box = read.last.line != null ? _narrowed(read.last, words) : null;
      for (var k = wi + 1; k < clips.length && k <= wi + tail.length && !map.containsKey((bi, li, k)); k++) {
        final c = clips[k], w = c.x1 - c.x0;
        if (w > room) break;
        if (w > 0.9 * lay.unit &&
            (box == null || 3 * (math.min(box.x1, c.x1) - math.max(box.x0, c.x0)) < w)) {
          break;
        }
        room -= w;
        out[(bi, li, k)] = at;
      }
      // the quotation mark before it
      if (wi > 0 && !map.containsKey((bi, li, wi - 1)) && _openQuote.hasMatch(cleanOcrText(read.first.text))) {
        final c = clips[wi - 1];
        if (c.x1 - c.x0 <= 0.6 * lay.unit) out[(bi, li, wi - 1)] = at;
      }
    });
    _joinSplit(lay, map, words, out);
    return out;
  }
}

/// A word cut in two («كا|لإبل») and read whole: the part that was not read
/// itself stands closer than two words ever do, and under the box of the word.
/// A box that goes beyond the pieces standing that close is not trusted.
void _joinSplit(ScanLayout lay, Map<(int, int, int), List<OcrWord>> map, List<OcrWord> words,
    Map<(int, int, int), (int, int, int)> out) {
  map.forEach((at, read) {
    final (bi, li, wi) = at;
    final clips = (lay.blocks[bi] as ScanParagraph).lines[li].words;
    bool close(int right) => clips[right].x0 - clips[right + 1].x1 < 0.3 * lay.unit;
    var first = wi, last = wi;
    while (first > 0 && close(first - 1)) {
      first--;
    }
    while (last + 1 < clips.length && close(last)) {
      last++;
    }
    for (final k in [wi - 1, wi + 1]) {
      final piece = (bi, li, k);
      if (k < first || k > last || map.containsKey(piece) || out.containsKey(piece)) continue;
      final c = clips[k];
      for (final w in read) {
        if (w.line == null || !_arabicLetter.hasMatch(w.text)) continue;
        final o = OcrReading._narrowed(w, words);
        if (o.x1 - o.x0 > clips[first].x1 - clips[last].x0 + 0.5 * lay.unit) continue;
        if (3 * (math.min(o.x1, c.x1) - math.max(o.x0, c.x0)) > c.x1 - c.x0) out[piece] = at;
      }
    }
  });
}

/// The reading of a page was given up: nobody waits for it any more.
class OcrAbandoned implements Exception {
  const OcrAbandoned();
}

class ScanPage {
  final ScanLayout layout;
  final ui.Image strip;
  final String stripPath;
  ScanPage(this.layout, this.strip, this.stripPath);
}

/// Per-book cache of cut pages and OCR, with one job at a time.
class ScanStore {
  final String bookDir; // <library>/<id>.scan<version>
  final String pdfPath;
  ScanStore(this.bookDir, this.pdfPath);

  static final Map<String, ScanStore> _stores = {};
  static ScanStore of(String libraryDir, String id, String pdfPath) {
    final v = Pdfar.load().scanVersion;
    final dir = '$libraryDir/$id.scan$v';
    return _stores.putIfAbsent(dir, () => ScanStore(dir, pdfPath));
  }

  final Map<int, Future<ScanPage>> _pages = {};
  final Map<int, Future<(ScanLayout, List<OcrWord>)>> _ocr = {};
  Future<void> _queue = Future.value();

  Future<T> _serial<T>(Future<T> Function() job) {
    final c = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        c.complete(await job());
      } catch (e, st) {
        c.completeError(e, st);
      }
    });
    return c.future;
  }

  String _json(int page) => '$bookDir/p$page.json';
  String _png(int page) => '$bookDir/p$page.png';
  String _ocrFile(int page) => '$bookDir/p$page.ocr$ocrVersion.json';

  bool hasOcr(int page) => File(_ocrFile(page)).existsSync();

  /// Cut-outs of a page (1-based), from cache or computed now.
  Future<ScanPage> page(int pageNumber) {
    final f = _pages.remove(pageNumber);
    if (f != null) return _pages[pageNumber] = f; // now the latest
    // a picture is some 20 MB: the pages left behind are let go (a page still
    // on the screen keeps its own hold on it)
    while (_pages.length >= 6) {
      _pages.remove(_pages.keys.first);
    }
    final fut = _loadOrCut(pageNumber);
    _pages[pageNumber] = fut;
    fut.then<void>((_) {}, onError: (Object _) {
      _pages.remove(pageNumber);
    }); // allow retry
    return fut;
  }

  Future<ScanPage> _loadOrCut(int pageNumber) async {
    final jf = File(_json(pageNumber));
    final pf = File(_png(pageNumber));
    if (!(await jf.exists() && await pf.exists())) {
      await _serial(() => _cut(pageNumber));
    }
    final lay = ScanLayout.fromJson(jsonDecode(await jf.readAsString()) as Map<String, dynamic>);
    final codec = await ui.instantiateImageCodec(await pf.readAsBytes());
    final frame = await codec.getNextFrame();
    return ScanPage(lay, frame.image, pf.path);
  }

  Future<(List<int>, int, int)> _render(int pageNumber) async {
    final doc = await PdfDocs.open(pdfPath);
    final page = doc.pages[pageNumber - 1];
    final scale = scanRenderWidth / page.width;
    final w = (page.width * scale).roundToDouble(), h = (page.height * scale).roundToDouble();
    final img = await page.render(fullWidth: w, fullHeight: h, backgroundColor: 0xFFFFFFFF);
    if (img == null) throw StateError('تعذّر رسم الصفحة');
    try {
      return (img.pixels.toList(growable: false), img.width, img.height);
    } finally {
      img.dispose();
    }
  }

  Future<void> _cut(int pageNumber) async {
    await Directory(bookDir).create(recursive: true);
    final (px, w, h) = await _render(pageNumber);
    final tmpPng = '${_png(pageNumber)}.tmp';
    final json = await Isolate.run(() => Pdfar.load().segment(px, w, h, w * 4, 4, tmpPng));
    final j = jsonDecode(json) as Map<String, dynamic>;
    if (j['error'] != null) throw StateError('${j['error']}');
    await File(tmpPng).rename(_png(pageNumber));
    final tmpJson = File('${_json(pageNumber)}.tmp');
    await tmpJson.writeAsString(json);
    await tmpJson.rename(_json(pageNumber));
  }

  /// Who still waits for the reading of a page.
  final Map<int, List<bool Function()>> _wanted = {};

  /// Gives up a page nobody waits for any more, so that the page the reader
  /// jumped to is not read after all those passed on the way.
  void _checkWanted(int pageNumber) {
    if (_wanted[pageNumber]?.any((w) => w()) ?? false) return;
    _ocr.remove(pageNumber); // asked for again, it starts anew
    _wanted.remove(pageNumber);
    throw const OcrAbandoned();
  }

  /// OCR of a page, tied to its cut-outs. It stops with [OcrAbandoned] once
  /// [wanted] is false for everyone who asked for the page.
  Future<OcrReading> ocr(int pageNumber, {bool Function()? wanted}) async {
    final (layout, words) = await _words(pageNumber, wanted);
    // anew each time: a page read before its neighbours has its number put
    // right once they are known
    return OcrReading.tie(layout, withPageNumber(words, pageNumber, await _numbersAround(pageNumber)));
  }

  Future<(ScanLayout, List<OcrWord>)> _words(int pageNumber, bool Function()? wanted) {
    (_wanted[pageNumber] ??= []).add(wanted ?? () => true);
    final f = _ocr[pageNumber];
    if (f != null) return f;
    final fut = () async {
      final sp = await page(pageNumber);
      final of = File(_ocrFile(pageNumber));
      if (!await of.exists()) await _serial(() => _runOcr(pageNumber));
      final words = [
        for (final w in jsonDecode(await of.readAsString()) as List) OcrWord.fromJson(w as Map<String, dynamic>)
      ];
      return (sp.layout, await _versesAside(words));
    }();
    _ocr[pageNumber] = fut;
    fut.then<void>((_) {
      _wanted.remove(pageNumber);
    }, onError: (Object e) {
      if (e is OcrAbandoned) return; // already forgotten, maybe asked for anew
      _ocr.remove(pageNumber);
      _wanted.remove(pageNumber);
    });
    return fut;
  }

  /// The page numbers read so far (none: a page without one).
  final Map<int, int?> _numbers = {};

  /// Those of the pages nearest to [page] that have been read.
  Future<Map<int, int>> _numbersAround(int page) async {
    final name = RegExp('^p(\\d+)\\.ocr$ocrVersion\\.json\$');
    final pages = [
      await for (final f in Directory(bookDir).list())
        if (name.firstMatch(f.uri.pathSegments.last) case final m?) int.parse(m[1]!)
    ]..sort((a, b) => (a - page).abs().compareTo((b - page).abs()));
    final out = <int, int>{};
    for (final p in pages.take(30)) {
      if (p == page) continue;
      if (!_numbers.containsKey(p)) {
        final words = jsonDecode(await File(_ocrFile(p)).readAsString()) as List;
        _numbers[p] = pageNumberIn([for (final w in words) OcrWord.fromJson(w as Map<String, dynamic>)])?.$2;
      }
      if (_numbers[p] case final n?) out[p] = n;
      if (out.length == 12) break;
    }
    return out;
  }

  /// OCR reads the cut lines, not the page, and one line at a time: Tesseract
  /// sees a single line of text and nothing else, so it can neither merge lines,
  /// drop one, nor read a decoration, and every word is tied to its line by
  /// construction. The crop and its margin match what the model was trained on
  /// (ocr_training/).
  Future<void> _runOcr(int pageNumber) async {
    _checkWanted(pageNumber);
    await Directory(bookDir).create(recursive: true);
    final sp = await page(pageNumber);
    final lay = sp.layout;
    final lines = [for (final b in lay.blocks) if (b is ScanParagraph) ...b.lines];
    // the picture of a line, and where its corner lies in the strip
    Future<(File, int, int)> picture(int i) async {
      final l = lines[i];
      // small print (a footnote) in a picture of its own size: in one made for
      // the page's letters it comes out too small to read
      final unit = l.size ?? lay.unit;
      final pad = (0.25 * unit).round().clamp(unit < lay.unit ? 4 : 6, 100);
      final left = l.words.map((w) => w.x0).reduce(math.min);
      final right = l.words.map((w) => w.x1).reduce(math.max);
      // the same height around the baseline for every line, so that a lone
      // digit is not blown up to the size of a whole line
      final above = math.max(l.baseline, (1.65 * unit).round());
      final below = math.max(l.sh - l.baseline, (0.9 * unit).round());
      final top = pad + above - l.baseline; // where the strip row starts in the image
      final file = File('$bookDir/ocr-input$i.png');
      await file.writeAsBytes(
          await _linePng(sp.strip, ui.Rect.fromLTWH(left.toDouble(), l.sy.toDouble(), (right - left).toDouble(), l.sh.toDouble()),
              ui.Offset(pad.toDouble(), top.toDouble()), right - left + 2 * pad, above + below + 2 * pad));
      return (file, left - pad, l.sy - top);
    }

    final todo = [for (var i = 0; i < lines.length; i++) if (lines[i].words.isNotEmpty) i];
    final read = <int, List<OcrWord>>{};
    final known = await WordList.load;
    var k = 0;
    // each lane takes the next line that is left
    Future<void> lane(int n) async {
      while (k < todo.length) {
        _checkWanted(pageNumber);
        final i = todo[k++];
        final (tmp, dx, dy) = await picture(i);
        final readings = <List<OcrWord>>[];
        for (final model in ocrModels) {
          if (readings.length == 2 && sameReading(readings[0], readings[1])) break;
          readings.add(parseHocrWords(await OcrEngine.read(n, model, tmp.path)));
        }
        int stripX(int x) => (x / ocrStretch).round() + dx;
        read[i] = [
          for (final o in spellHonorifics(voteLine(readings, known)))
            OcrWord(o.text, o.conf, stripX(o.x0), o.y0 + dy, stripX(o.x1), o.y1 + dy, i, null, null, o.unsure)
        ];
      }
    }

    try {
      await Future.wait([for (var n = 0; n < OcrEngine.lanes; n++) lane(n)]);
      final words = [for (final i in todo) ...read[i]!];
      final out = File('${_ocrFile(pageNumber)}.tmp');
      await out.writeAsString(jsonEncode([for (final w in words) w.toJson()]));
      await out.rename(_ocrFile(pageNumber));
    } on PlatformException catch (e) {
      throw StateError('OCR: ${e.message}');
    } finally {
      await for (final f in Directory(bookDir).list()) {
        if (f is File && f.uri.pathSegments.last.startsWith('ocr-input')) await f.delete();
      }
      OcrEngine.restWhenIdle();
    }
  }

  /// The part [src] of the strip drawn at [at] on a white [w] x [h] image, which
  /// is then widened by [ocrStretch], as PNG.
  static Future<Uint8List> _linePng(ui.Image strip, ui.Rect src, ui.Offset at, int w, int h) async {
    final rec = ui.PictureRecorder();
    ui.Canvas(rec)
      ..scale(ocrStretch, 1)
      ..drawRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), ui.Paint()..color = const ui.Color(0xFFFFFFFF))
      ..drawImageRect(strip, src, at & src.size, ui.Paint()..filterQuality = ui.FilterQuality.high);
    final img = await rec.endRecording().toImage((w * ocrStretch).round(), h);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return png!.buffer.asUint8List();
  }
}

final _wordRe = RegExp(r'''<span\s+class=['"]ocrx_word['"][^>]*?title=['"]([^'"]*)['"][^>]*>(.*?)</span>''', dotAll: true);
final _bboxRe = RegExp(r'bbox\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)');
final _wconfRe = RegExp(r'x_wconf\s+(\d+)');
final _rtlRe = RegExp(r'''<p\s+class=['"]ocr_par['"][^>]*dir=['"]rtl['"]''');
final _tagRe = RegExp(r'<[^>]+>');

String _unescape(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

final _bidiRe = RegExp('[\u200e\u200f\u202a-\u202e]');
final _letterRe = RegExp('[\u0621-\u064a]');

/// The model has no ٪ and writes ژ for it, a letter these books do not use
/// (ocr_training/synthp.py).
const _percent = 'ژ';
final _digitRe = RegExp('[٠-٩0-9]');

/// A number with what is printed inside it: ٩٣/٥, ٤٣:٣٠٣.
final _numberRe = RegExp('[٠-٩0-9]+(?:[:/.,،-][٠-٩0-9]+)*');

String _turned(String s) => String.fromCharCodes(s.runes.toList().reversed);

/// Puts a word with a number into reading order. Tesseract leaves a word of
/// digits and signs as it is drawn: ")١(" is the note (١), ":٤٤" is "٤٤:",
/// "]٤٤٠[" is [٤٤٠]. A word with letters it turns round, in a right-to-left
/// line with the digits too: "حربا(٦٢٠٤)" is «حربا(٤٠٢٦)»; in a line it takes
/// for left-to-right such a word stays as drawn: ".)١(اهدي", "،٢٠٩ح".
String fixNumberWord(String t, {bool rtl = true}) {
  t = t.replaceAll(_bidiRe, '');
  if (!_digitRe.hasMatch(t)) return _letterRe.hasMatch(t) ? t : t.replaceAll(_percent, '٪');
  // all but the numbers changes places
  String redraw(String s) => _turned(s).replaceAllMapped(_numberRe, (m) => _turned(m[0]!));
  // Tesseract takes the ژ for a letter: only the digits are turned
  if (rtl && t.contains(_percent) && !_letterRe.hasMatch(t)) {
    return t.replaceAllMapped(_numberRe, (m) => _turned(m[0]!)).replaceAll(_percent, '٪');
  }
  if (!_letterRe.hasMatch(t)) {
    final open = t.indexOf(RegExp(r'[(\[]')), close = t.indexOf(RegExp(r'[)\]]'));
    return (open >= 0 && close > open ? t : redraw(t)).replaceAll(_percent, '٪');
  }
  if (rtl) return t.replaceAllMapped(_numberRe, (m) => _turned(m[0]!));
  if (_letterRe.matchAsPrefix(t) != null) return t;
  return redraw(t).replaceAllMapped(RegExp('[«»]'), (m) => m[0] == '«' ? '»' : '«');
}

final _sameMark = RegExp('([\u064b-\u0652\u0670])\\1+');
final _twoVowels = RegExp('([\u064b-\u0650\u0652])[\u064b-\u0650\u0652]+');
final _strayMark = RegExp('^[\u064b-\u0652\u0670]+(?=.*[\u0621-\u064a])');

/// Takes out marks no print has: the same one twice («الشّّيح»), two vowels on
/// one letter, a mark before the first letter of a word.
String cleanMarks(String t) => t
    .replaceAllMapped(_sameMark, (m) => m[1]!)
    .replaceAllMapped(_twoVowels, (m) => m[1]!)
    .replaceFirst(_strayMark, '');

/// Words of a Tesseract hOCR document with their boxes and confidence.
List<OcrWord> parseHocrWords(String hocr) {
  final out = <OcrWord>[];
  final rtl = _rtlRe.hasMatch(hocr);
  for (final m in _wordRe.allMatches(hocr)) {
    final t = cleanMarks(fixNumberWord(_unescape((m.group(2) ?? '').replaceAll(_tagRe, '')).trim(), rtl: rtl));
    if (t.isEmpty) continue;
    final title = m.group(1) ?? '';
    final b = _bboxRe.firstMatch(title);
    if (b == null) continue;
    final c = _wconfRe.firstMatch(title);
    out.add(OcrWord(t, c == null ? 0 : int.parse(c.group(1)!), int.parse(b.group(1)!), int.parse(b.group(2)!),
        int.parse(b.group(3)!), int.parse(b.group(4)!)));
  }
  // a line taken for left-to-right comes in the order it is drawn
  int rightFirst(OcrWord a, OcrWord b) => (b.x0 + b.x1).compareTo(a.x0 + a.x1);
  if (!rtl) return out..sort(rightFirst);
  // numbers next to each other come from left to right even in a right-to-left line: «[٤٤٠] ٤٥-»
  bool number(OcrWord w) => _digitRe.hasMatch(w.text) && !_letterRe.hasMatch(w.text);
  for (var i = 0; i < out.length; i++) {
    var j = i;
    while (j < out.length && number(out[j])) {
      j++;
    }
    if (j - i > 1) out.setRange(i, j, out.sublist(i, j)..sort(rightFirst));
    if (j > i) i = j;
  }
  return out;
}
