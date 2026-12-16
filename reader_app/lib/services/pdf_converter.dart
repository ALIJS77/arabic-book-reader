// On-device conversion: scanned PDF → BookDocument (reflowable text).
//
// Per page: render with PDFium (pdfrx) → OCR with Tesseract (Arabic + English)
// as hOCR (lines with positions) → then the same cleaning/structuring logic as
// the Python extractor: running headers/footers and page numbers removed (page
// numbers kept on markers), paragraphs re-joined, headings, lists, footnotes.
//
// Every finished page is cached on disk, so an interrupted conversion resumes.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:tesseract_ocr/ocr_engine_config.dart';
import 'package:tesseract_ocr/tesseract_ocr.dart';

import '../models/book_models.dart';
import 'text_repair.dart';
import 'word_check.dart';

// ----------------------------------------------------------------- data types
class OcrLine {
  final String text;
  final double x0, y0, x1, y1;
  final int par;
  final double conf;

  /// Confidence of each word (same order as the words of [text]).
  final List<int> wc;

  const OcrLine(this.text, this.x0, this.y0, this.x1, this.y1, this.par, this.conf, {this.wc = const []});

  double get height => math.max(1.0, y1 - y0);

  Map<String, dynamic> toJson() => {'t': text, 'b': [x0, y0, x1, y1], 'p': par, 'c': conf, if (wc.isNotEmpty) 'w': wc};

  factory OcrLine.fromJson(Map<String, dynamic> j) {
    final b = (j['b'] as List).map((e) => (e as num).toDouble()).toList();
    final w = j['w'];
    return OcrLine(j['t'] as String, b[0], b[1], b[2], b[3], (j['p'] as num).toInt(), (j['c'] as num).toDouble(),
        wc: w is List ? w.map((e) => (e as num).toInt()).toList() : const []);
  }
}

class OcrPage {
  final int page;
  final double width, height;
  final List<OcrLine> lines;

  /// Lines came from the PDF's own text layer (positions are not real).
  final bool textLayer;

  const OcrPage(this.page, this.width, this.height, this.lines, {this.textLayer = false});

  Map<String, dynamic> toJson() => {
        'page': page,
        'w': width,
        'h': height,
        if (textLayer) 'tl': true,
        'lines': lines.map((l) => l.toJson()).toList(),
      };

  factory OcrPage.fromJson(Map<String, dynamic> j) => OcrPage(
        (j['page'] as num).toInt(),
        (j['w'] as num).toDouble(),
        (j['h'] as num).toDouble(),
        (j['lines'] as List).map((e) => OcrLine.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
        textLayer: j['tl'] == true,
      );
}

class ConversionProgress {
  final int done;
  final int total;
  final int fromCache;

  /// Pages whose embedded text was damaged and were read from the image.
  final int brokenTextPages;
  const ConversionProgress(this.done, this.total, this.fromCache, [this.brokenTextPages = 0]);
}

class CancelFlag {
  bool cancelled = false;
}

// ----------------------------------------------------------------- hOCR parsing
final _lineStart = RegExp(
    r'''<span\s+class=['"](?:ocr_line|ocr_header|ocr_caption|ocr_textfloat)['"][^>]*?title=['"]([^'"]*)['"][^>]*>''');
final _wordRe =
    RegExp(r'''<span\s+class=['"]ocrx_word['"][^>]*?title=['"]([^'"]*)['"][^>]*>(.*?)</span>''', dotAll: true);
final _parStart = RegExp(r'''<p\s+class=['"]ocr_par['"]''');
final _bboxRe = RegExp(r'bbox\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)');
final _wconfRe = RegExp(r'x_wconf\s+(\d+)');
final _tagRe = RegExp(r'<[^>]+>');

String _unescape(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

List<OcrLine> parseHocr(String hocr) {
  final parPositions = _parStart.allMatches(hocr).map((m) => m.start).toList();
  final starts = _lineStart.allMatches(hocr).toList();
  final lines = <OcrLine>[];
  for (var i = 0; i < starts.length; i++) {
    final m = starts[i];
    final end = i + 1 < starts.length ? starts[i + 1].start : hocr.length;
    final content = hocr.substring(m.end, end);
    final words = <String>[];
    final confs = <double>[];
    for (final w in _wordRe.allMatches(content)) {
      final t = _unescape((w.group(2) ?? '').replaceAll(_tagRe, '')).trim();
      if (t.isEmpty) continue;
      words.add(t);
      final c = _wconfRe.firstMatch(w.group(1) ?? '');
      confs.add(c == null ? 100 : double.parse(c.group(1)!));
    }
    if (words.isEmpty) continue;
    final bb = _bboxRe.firstMatch(m.group(1) ?? '');
    if (bb == null) continue;
    final par = parPositions.where((p) => p <= m.start).length;
    lines.add(OcrLine(
      words.join(' '),
      double.parse(bb.group(1)!),
      double.parse(bb.group(2)!),
      double.parse(bb.group(3)!),
      double.parse(bb.group(4)!),
      par,
      confs.reduce((a, b) => a + b) / confs.length,
      wc: confs.map((c) => c.round()).toList(),
    ));
  }
  return lines;
}

// ----------------------------------------------------------------- cleaning
const _digits = '0-9٠-٩۰-۹';
final _pageNumRe = RegExp(
  '^[\\s\\-–—_()\\[\\]{}|.,:·•ـ*~]*'
  '(?:(?:صفحة|الصفحة|ص|page|p\\.?|pg\\.?)\\s*[:.\\-]?\\s*)?'
  '([$_digits]{1,4})'
  '(?:\\s*(?:/|of|من)\\s*[$_digits]{1,4})?'
  '[\\s\\-–—_()\\[\\]{}|.,:·•ـ*~]*\$',
  caseSensitive: false,
);
final _decorativeRe = RegExp('^[\\s\\-–—_=*~•·.ـ#◆◇❖✦✧❀⁂☆★○●□■|/\\\\<>«»]+\$');
final _diacriticsRe = RegExp('[ؐ-ًؚ-ٰٟۖ-ۭـ]');
final _nonLetterRe = RegExp(r'[^\p{L}]', unicode: true);

String _westernDigits(String s) {
  const a = '٠١٢٣٤٥٦٧٨٩', p = '۰۱۲۳۴۵۶۷۸۹';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = a.indexOf(ch), j = p.indexOf(ch);
    b.write(i >= 0 ? '$i' : (j >= 0 ? '$j' : ch));
  }
  return b.toString();
}

String _normalizeForRepeat(String t) => t
    .replaceAll(_diacriticsRe, '')
    .replaceAll(RegExp('[إأآٱ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .replaceAll(_nonLetterRe, '')
    .toLowerCase();

double _median(Iterable<double> xs) {
  final l = xs.toList()..sort();
  return l.isEmpty ? 1 : l[l.length ~/ 2];
}

/// (index, isTop) of lines in the header/footer bands.
List<(int, bool)> _marginCandidates(OcrPage p, {double frac = 0.08, int edge = 2}) {
  if (p.lines.isEmpty) return const [];
  final order = List.generate(p.lines.length, (i) => i)..sort((a, b) => p.lines[a].y0.compareTo(p.lines[b].y0));
  final first = order.take(edge).toSet();
  final last = order.skip(math.max(0, order.length - edge)).toSet();
  final out = <(int, bool)>[];
  for (var i = 0; i < p.lines.length; i++) {
    final l = p.lines[i];
    if (first.contains(i) && l.y1 <= p.height * frac) {
      out.add((i, true));
    } else if (last.contains(i) && l.y0 >= p.height * (1 - frac)) {
      out.add((i, false));
    }
  }
  return out;
}

(List<OcrPage>, Map<int, String>) cleanPages(List<OcrPage> pages, {int minRepeat = 3}) {
  final counts = <String, int>{};
  for (final p in pages) {
    final seen = <String>{};
    for (final (i, top) in _marginCandidates(p)) {
      final key = _normalizeForRepeat(p.lines[i].text);
      if (key.length < 2) continue;
      final k = '${top ? 'T' : 'B'}|$key';
      if (seen.add(k)) counts[k] = (counts[k] ?? 0) + 1;
    }
  }
  final repeated = counts.entries.where((e) => e.value >= minRepeat).map((e) => e.key).toSet();
  final medianH = _median(pages.expand((p) => p.lines.map((l) => l.height)));

  final printed = <int, String>{};
  final out = <OcrPage>[];
  for (final p in pages) {
    final drop = <int>{};
    for (final (i, top) in _marginCandidates(p)) {
      final l = p.lines[i];
      final num = _pageNumRe.firstMatch(l.text.trim());
      if (num != null) {
        printed.putIfAbsent(p.page, () => _westernDigits(num.group(1)!));
        drop.add(i);
      } else if (_decorativeRe.hasMatch(l.text)) {
        drop.add(i);
      } else if (repeated.contains('${top ? 'T' : 'B'}|${_normalizeForRepeat(l.text)}') && l.height < medianH * 1.6) {
        drop.add(i);
      }
    }
    final kept = <OcrLine>[];
    for (var i = 0; i < p.lines.length; i++) {
      if (!drop.contains(i) && !_decorativeRe.hasMatch(p.lines[i].text)) kept.add(p.lines[i]);
    }
    out.add(OcrPage(p.page, p.width, p.height, kept, textLayer: p.textLayer));
  }
  return (out, printed);
}

// ----------------------------------------------------------------- structure
final _headingWords = RegExp(
  r'^\s*(الفصل|الباب|المبحث|المطلب|الجزء|الكتاب|القسم|المقدمة|مقدمة|الخاتمة|خاتمة|تمهيد|فهرس|الفهرس|'
  r'chapter|part|section|introduction|preface|conclusion|contents|appendix)(\s|$|:)',
  caseSensitive: false,
);
final _listRe = RegExp(r'^\s*(?:[-–•▪●◦*]|\(?[0-9٠-٩]{1,3}[)\.\-–]|\(?[أ-ي][)\-–]|\(?[a-zA-Z][)\.])\s+');
final _captionRe = RegExp(r'^\s*(شكل|الشكل|جدول|الجدول|صورة|figure|fig\.|table)\s*(رقم\s*)?[0-9٠-٩]+', caseSensitive: false);
final _footStart = RegExp(r'^\s*[(\[]?[0-9٠-٩]{1,3}[)\]]?[\s\-–.:]');
final _sentenceEnd = RegExp(r'[.!?؟:;؛»”")\]]\s*$');
final _latin = RegExp(r'[A-Za-z]');

final _poetrySep = RegExp(r'\s[*٭✱]\s|\s[*٭✱]|[*٭✱]\s');
bool _isVerseLine(OcrLine l) => _poetrySep.hasMatch(l.text) && l.text.length < 140;

String _join(List<OcrLine> lines) {
  var out = '';
  for (final l in lines) {
    final t = l.text.trim();
    if (out.isEmpty) {
      out = t;
    } else if (out.endsWith('-') && out.length > 1 && _latin.hasMatch(out[out.length - 2])) {
      out = out.substring(0, out.length - 1) + t;
    } else {
      out = '$out $t';
    }
  }
  return out.replaceAll(RegExp(r'\s+'), ' ').trim();
}

(List<OcrLine>, List<OcrLine>) _splitFootnotes(OcrPage p, double medianH) {
  final lines = p.lines;
  if (lines.length < 2) return (lines, const []);
  var start = lines.length;
  for (var i = lines.length - 1; i >= 0; i--) {
    final l = lines[i];
    if (l.height < medianH * 0.86 && l.y0 > p.height * 0.45) {
      start = i;
    } else {
      break;
    }
  }
  final foot = lines.sublist(start);
  if (foot.isEmpty || (foot.length < 2 && !_footStart.hasMatch(foot.first.text))) return (lines, const []);
  return (lines.sublist(0, start), foot);
}

List<List<OcrLine>> _paragraphs(List<OcrLine> lines, double medianH) {
  final paras = <List<OcrLine>>[];
  for (final l in lines) {
    if (paras.isEmpty) {
      paras.add([l]);
      continue;
    }
    final prev = paras.last.last;
    final gap = l.y0 - prev.y1;
    final samePar = l.par == prev.par;
    final bigGap = gap > medianH * 0.9;
    final sizeJump = l.height > prev.height * 1.35 || prev.height > l.height * 1.35;
    final startsList = _listRe.hasMatch(l.text);
    final poetryBoundary = _isVerseLine(l) != _isVerseLine(prev); // poems stay separate from prose
    final continues = !_sentenceEnd.hasMatch(prev.text) && gap <= medianH * 0.6;
    if ((samePar || continues || (_isVerseLine(l) && _isVerseLine(prev))) &&
        !bigGap &&
        !sizeJump &&
        !startsList &&
        !poetryBoundary) {
      paras.last.add(l);
    } else {
      paras.add([l]);
    }
  }
  return paras;
}

BookBlockType _classify(List<OcrLine> lines, String text, double medianH) {
  final avgH = lines.map((l) => l.height).reduce((a, b) => a + b) / lines.length;
  final few = lines.length <= 2;
  if (_captionRe.hasMatch(text) && text.length <= 160) return BookBlockType.caption;
  // Headings must be clearly bigger and short, or a short chapter title
  // ("الفصل الأول…") that is not a sentence. Bigger-printed verses or emphasised
  // sentences stay normal paragraphs.
  final clearlyBigger = avgH >= medianH * 1.45 && text.length <= 50 && lines.length == 1;
  final chapterTitle = _headingWords.hasMatch(text) && text.length <= 45 && !_sentenceEnd.hasMatch(text) && avgH >= medianH * 0.95;
  if (few && (clearlyBigger || chapterTitle)) {
    return BookBlockType.heading;
  }
  if (_listRe.hasMatch(text)) return BookBlockType.listItem;
  return BookBlockType.paragraph;
}

BookDocument buildBook(
  List<OcrPage> raw, {
  required String bookId,
  required String title,
  required int totalPages,
  String? pageImagePattern,
  String? ocrLang,
}) {
  final (pages, printed) = cleanPages(raw);
  final medianH = _median(pages.expand((p) => p.lines.map((l) => l.height)));
  final blocks = <BookBlock>[];
  String pad(int n) => n.toString().padLeft(3, '0');

  final sorted = [...pages]..sort((a, b) => a.page.compareTo(b.page));
  for (var idx = 0; idx < sorted.length; idx++) {
    final p = sorted[idx];
    if (idx > 0) {
      blocks.add(BookBlock(
        id: 'p${pad(p.page)}_marker',
        page: p.page,
        type: BookBlockType.pageMarker,
        text: 'صفحة ${p.page}',
        printedPage: printed[p.page],
      ));
    }
    var n = 0;
    List<SourceLine>? src(List<OcrLine> ls) => p.textLayer
        ? null
        : [
            for (final l in ls)
              SourceLine(l.text, l.x0 / p.width, l.y0 / p.height, l.x1 / p.width, l.y1 / p.height,
                  wc: l.wc.isEmpty ? null : l.wc)
          ];
    final (body, foot) = _splitFootnotes(p, medianH);
    for (final para in _paragraphs(body, medianH)) {
      final poetry = para.where(_isVerseLine).length * 2 >= para.length;
      // Poems keep one verse per line («صدر * عجز»).
      final text = poetry ? para.map((l) => l.text.trim()).join('\n') : _join(para);
      if (text.isEmpty) continue;
      n++;
      final conf = para.map((l) => l.conf).reduce((a, b) => a + b) / para.length;
      blocks.add(BookBlock(
        id: 'p${pad(p.page)}_b${pad(n)}',
        page: p.page,
        type: poetry ? BookBlockType.poetry : _classify(para, text, medianH),
        text: text,
        lowConfidence: conf < 60,
        source: src(para),
      ));
    }
    final notes = <List<OcrLine>>[];
    for (final l in foot) {
      if (notes.isEmpty || _footStart.hasMatch(l.text)) {
        notes.add([l]);
      } else {
        notes.last.add(l);
      }
    }
    for (final fn in notes) {
      final text = _join(fn);
      if (text.isEmpty) continue;
      n++;
      blocks.add(BookBlock(
        id: 'p${pad(p.page)}_b${pad(n)}',
        page: p.page,
        type: BookBlockType.footnote,
        text: text,
        source: src(fn),
      ));
    }
  }
  return BookDocument(
    bookId: bookId,
    title: title,
    language: 'ar',
    totalPages: totalPages,
    blocks: blocks,
    pageImagePattern: pageImagePattern,
    ocrLang: ocrLang,
  );
}

// ----------------------------------------------------------------- converter
/// Shared Tesseract settings.
OCRConfig ocrConfig(String lang, String psm) => OCRConfig(
      language: lang,
      engine: OCREngine.tesseract,
      options: {'tessedit_pageseg_mode': psm, 'preserve_interword_spaces': '1'},
    );

class PdfConverter {
  /// Pixel width pages are rendered at for OCR (≈ 250-300 dpi for book pages).
  static const double renderWidth = 1800;

  static Future<Directory> _cacheDir(String bookId) async {
    final d = Directory('${(await getApplicationDocumentsDirectory()).path}/convert_cache/$bookId');
    await d.create(recursive: true);
    return d;
  }

  static Future<void> clearCache(String bookId) async {
    try {
      final d = Directory('${(await getApplicationDocumentsDirectory()).path}/convert_cache/$bookId');
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
  }

  static Future<int> pageCount(String pdfPath) async {
    final doc = await PdfDocument.openFile(pdfPath);
    try {
      return doc.pages.length;
    } finally {
      await doc.dispose();
    }
  }

  /// Converts [pdfPath]. Returns null when cancelled (finished pages stay cached).
  static Future<BookDocument?> convert({
    required String pdfPath,
    required String bookId,
    required String title,
    bool useTextLayer = true,
    String language = 'ara',
    int? firstPage,
    int? lastPage,
    required void Function(ConversionProgress) onProgress,
    required CancelFlag cancel,
  }) async {
    final cache = await _cacheDir(bookId);
    // Cached pages read with another language setting are redone.
    final meta = File('${cache.path}/meta.txt');
    final oldLang = await meta.exists() ? (await meta.readAsString()).trim() : null;
    if (oldLang != language) {
      for (final f in cache.listSync().whereType<File>()) {
        if (f.path.endsWith('.json')) await f.delete();
      }
      await meta.writeAsString(language);
    }
    final tmpPng = File('${(await getTemporaryDirectory()).path}/ocr_page.png');
    final doc = await PdfDocument.openFile(pdfPath);
    try {
      final total = doc.pages.length;
      final from = (firstPage ?? 1).clamp(1, total);
      final to = (lastPage ?? total).clamp(from, total);
      final count = to - from + 1;
      final results = <OcrPage>[];
      var cached = 0;
      var broken = 0;
      WordChecker? repairChecker;
      if (useTextLayer) {
        try {
          repairChecker = WordChecker(
            await ArabicDictionary.load(),
            BookDocument(bookId: '_', title: '', language: 'ar', totalPages: 1, blocks: []),
          );
        } catch (_) {}
      }
      for (var pno = from; pno <= to; pno++) {
        if (cancel.cancelled) return null;
        final cacheFile = File('${cache.path}/p_${pno.toString().padLeft(4, '0')}.json');
        if (await cacheFile.exists()) {
          try {
            results.add(OcrPage.fromJson(jsonDecode(await cacheFile.readAsString()) as Map<String, dynamic>));
            cached++;
            onProgress(ConversionProgress(pno - from + 1, count, cached, broken));
            continue;
          } catch (_) {/* corrupt cache: redo the page */}
        }
        final page = doc.pages[pno - 1];
        OcrPage? result;

        if (useTextLayer) {
          final raw = await page.loadText();
          final text = raw?.fullText ?? '';
          if (text.replaceAll(RegExp(r'\s'), '').length >= 40) {
            if (looksBroken(text)) {
              broken++; // damaged embedded text: read this page from its image
            } else {
              result = _fromTextLayer(pno, repairText(text, repairChecker));
            }
          }
        }

        if (result == null) {
          final scale = renderWidth / page.width;
          final w = page.width * scale, h = page.height * scale;
          final pdfImage = await page.render(fullWidth: w, fullHeight: h, backgroundColor: 0xFFFFFFFF);
          if (pdfImage == null) {
            result = OcrPage(pno, w, h, const []);
          } else {
            final ui.Image img = await pdfImage.createImage();
            pdfImage.dispose();
            final png = await img.toByteData(format: ui.ImageByteFormat.png);
            final iw = img.width.toDouble(), ih = img.height.toDouble();
            img.dispose();
            await tmpPng.writeAsBytes(png!.buffer.asUint8List(), flush: true);
            final hocr = await TesseractOcr.extractHocr(tmpPng.path, config: ocrConfig(language, '3'));
            result = OcrPage(pno, iw, ih, parseHocr(hocr));
          }
        }
        await cacheFile.writeAsString(jsonEncode(result.toJson()));
        results.add(result);
        onProgress(ConversionProgress(pno - from + 1, count, cached, broken));
      }
      return buildBook(results,
          bookId: bookId, title: title, totalPages: total, pageImagePattern: 'pdf:$pdfPath', ocrLang: language);
    } finally {
      await doc.dispose();
      try {
        if (await tmpPng.exists()) await tmpPng.delete();
      } catch (_) {}
    }
  }

  /// Pages that already contain real text: keep lines, fake positions.
  static OcrPage _fromTextLayer(int pno, String text) {
    final rawLines = text.replaceAll('\r', '').split('\n');
    final lines = <OcrLine>[];
    var par = 0;
    var y = 0.0;
    for (final l in rawLines) {
      final t = l.trim();
      if (t.isEmpty) {
        par++;
      } else {
        lines.add(OcrLine(t, 0, y, 1000, y + 10, par, 100));
      }
      y += 12;
    }
    return OcrPage(pno, 1000, math.max(y, 12), lines, textLayer: true);
  }
}
