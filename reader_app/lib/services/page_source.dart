// Access to the original scanned page (from the PDF or from page images),
// plus focused re-reading (OCR) of a line or a whole page.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:tesseract_ocr/tesseract_ocr.dart';

import '../models/book_models.dart';
import 'pdf_converter.dart';

abstract class PageSource {
  static PageSource? forBook(BookDocument b) {
    final p = b.pageImagePattern;
    if (p == null || p.isEmpty) return null;
    if (p.startsWith('pdf:')) return PdfPageSource(p.substring(4));
    return ImagePageSource(b);
  }

  /// Page height ÷ width.
  Future<double> aspect(int page);

  /// Renders [region] (0..1 page coordinates; whole page if null) so that the
  /// region is [width] pixels wide.
  Future<ui.Image?> render(int page, {ui.Rect? region, required double width});
}

class PdfPageSource extends PageSource {
  final String path;
  PdfPageSource(this.path);

  static final Map<String, Future<PdfDocument>> _docs = {};
  Future<PdfDocument> get _doc => _docs.putIfAbsent(path, () => PdfDocument.openFile(path));

  @override
  Future<double> aspect(int page) async {
    final p = (await _doc).pages[page - 1];
    return p.height / p.width;
  }

  @override
  Future<ui.Image?> render(int page, {ui.Rect? region, required double width}) async {
    final doc = await _doc;
    if (page < 1 || page > doc.pages.length) return null;
    final p = doc.pages[page - 1];
    final r = region ?? const ui.Rect.fromLTWH(0, 0, 1, 1);
    final fullW = width / r.width;
    final fullH = fullW * p.height / p.width;
    final img = await p.render(
      x: (r.left * fullW).round(),
      y: (r.top * fullH).round(),
      width: math.max(1, (r.width * fullW).round()),
      height: math.max(1, (r.height * fullH).round()),
      fullWidth: fullW,
      fullHeight: fullH,
      backgroundColor: 0xFFFFFFFF,
    );
    if (img == null) return null;
    try {
      return await img.createImage();
    } finally {
      img.dispose();
    }
  }
}

class ImagePageSource extends PageSource {
  final BookDocument book;
  ImagePageSource(this.book);

  Future<ui.Image?> _full(int page) async {
    final path = book.pageImagePath(page);
    if (path == null) return null;
    try {
      final Uint8List bytes = path.startsWith('/')
          ? await File(path).readAsBytes()
          : (await rootBundle.load(path)).buffer.asUint8List();
      final codec = await ui.instantiateImageCodec(bytes);
      return (await codec.getNextFrame()).image;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<double> aspect(int page) async {
    final img = await _full(page);
    if (img == null) return 1.4;
    final a = img.height / img.width;
    img.dispose();
    return a;
  }

  @override
  Future<ui.Image?> render(int page, {ui.Rect? region, required double width}) async {
    final full = await _full(page);
    if (full == null) return null;
    final r = region ?? const ui.Rect.fromLTWH(0, 0, 1, 1);
    final src = ui.Rect.fromLTWH(r.left * full.width, r.top * full.height, r.width * full.width, r.height * full.height);
    final outW = width.round().clamp(1, 6000);
    final outH = (outW * src.height / src.width).round().clamp(1, 6000);
    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec);
    canvas.drawRect(ui.Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()), ui.Paint()..color = const ui.Color(0xFFFFFFFF));
    canvas.drawImageRect(full, src, ui.Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
        ui.Paint()..filterQuality = ui.FilterQuality.high);
    final pic = rec.endRecording();
    final out = await pic.toImage(outW, outH);
    pic.dispose();
    full.dispose();
    return out;
  }
}

/// Region around a set of lines, with a little margin.
ui.Rect regionFor(List<SourceLine> lines) {
  var x0 = 1.0, y0 = 1.0, x1 = 0.0, y1 = 0.0;
  for (final l in lines) {
    x0 = math.min(x0, l.x0);
    y0 = math.min(y0, l.y0);
    x1 = math.max(x1, l.x1);
    y1 = math.max(y1, l.y1);
  }
  final lineH = lines.isEmpty ? 0.02 : (lines.first.y1 - lines.first.y0);
  final padX = 0.015, padY = lineH * 0.45;
  return ui.Rect.fromLTRB(
    math.max(0, x0 - padX),
    math.max(0, y0 - padY),
    math.min(1, x1 + padX),
    math.min(1, y1 + padY),
  );
}

class Rereader {
  static Future<String> _ocr(ui.Image img, {required String psm, required String lang, bool hocr = false}) async {
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    final f = File('${(await getTemporaryDirectory()).path}/reread_${DateTime.now().microsecondsSinceEpoch}.png');
    await f.writeAsBytes(png!.buffer.asUint8List(), flush: true);
    try {
      final cfg = ocrConfig(lang, psm);
      return hocr ? await TesseractOcr.extractHocr(f.path, config: cfg) : await TesseractOcr.extractText(f.path, config: cfg);
    } finally {
      try {
        await f.delete();
      } catch (_) {}
    }
  }

  static String _clean(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Reads one line again, focused and at several sizes. Returns distinct
  /// readings (best guess first).
  static Future<List<String>> rereadLine(PageSource src, int page, SourceLine line, {String lang = 'ara'}) async {
    final region = regionFor([line]);
    final aspect = await src.aspect(page);
    final regionAspect = (region.height * aspect) / region.width; // height/width in pixels
    final textShare = (line.y1 - line.y0) / region.height;
    final out = <String>[];
    // Target text heights in pixels: Tesseract reads best around 30-60 px.
    for (final (h, psm) in [(48.0, '7'), (72.0, '7'), (48.0, '6'), (96.0, '13')]) {
      final width = (h / textShare) / regionAspect;
      final img = await src.render(page, region: region, width: width.clamp(300, 5000).toDouble());
      if (img == null) continue;
      try {
        final t = _clean(await _ocr(img, psm: psm, lang: lang));
        if (t.isNotEmpty && !out.contains(t)) out.add(t);
      } finally {
        img.dispose();
      }
    }
    return out;
  }

  /// Reads a whole page again ([width] px wide, Tesseract layout mode [psm],
  /// optionally in high-contrast grayscale).
  static Future<OcrPage> rereadPage(
    PageSource src,
    int page, {
    String lang = 'ara',
    double width = 2600,
    String psm = '3',
    bool contrast = false,
  }) async {
    var img = await src.render(page, width: width);
    if (img == null) throw 'تعذر عرض الصفحة الأصلية';
    if (contrast) {
      final hi = await _highContrast(img);
      img.dispose();
      img = hi;
    }
    final w = img.width.toDouble(), h = img.height.toDouble();
    try {
      final hocr = await _ocr(img, psm: psm, lang: lang, hocr: true);
      return OcrPage(page, w, h, parseHocr(hocr));
    } finally {
      img.dispose();
    }
  }

  /// Grayscale with stronger contrast: faint or uneven scans read better.
  static Future<ui.Image> _highContrast(ui.Image src) async {
    const c = 1.7;
    const o = (1 - c) * 128;
    const m = <double>[
      0.299 * c, 0.587 * c, 0.114 * c, 0, o, //
      0.299 * c, 0.587 * c, 0.114 * c, 0, o, //
      0.299 * c, 0.587 * c, 0.114 * c, 0, o, //
      0, 0, 0, 1, 0,
    ];
    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec);
    canvas.drawImage(src, ui.Offset.zero, ui.Paint()..colorFilter = const ui.ColorFilter.matrix(m));
    final pic = rec.endRecording();
    final out = await pic.toImage(src.width, src.height);
    pic.dispose();
    return out;
  }

  /// Builds the new blocks for [page] from a re-read. For books converted on
  /// the phone the whole-book cache is used, so running headers are still
  /// recognised and removed.
  static Future<List<BookBlock>> blocksForPage(BookDocument book, OcrPage newPage) async {
    final pages = <OcrPage>[];
    try {
      final dir = Directory('${(await getApplicationDocumentsDirectory()).path}/convert_cache/${book.bookId}');
      if (await dir.exists()) {
        final cacheFile = File('${dir.path}/p_${newPage.page.toString().padLeft(4, '0')}.json');
        await cacheFile.writeAsString(jsonEncode(newPage.toJson()));
        for (final f in dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json'))) {
          try {
            pages.add(OcrPage.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>));
          } catch (_) {}
        }
      }
    } catch (_) {}
    if (!pages.any((p) => p.page == newPage.page)) pages.add(newPage);
    final rebuilt = buildBook(pages, bookId: book.bookId, title: book.title, totalPages: book.totalPages, ocrLang: book.ocrLang);
    return rebuilt.blocks.where((b) => b.page == newPage.page && b.type != BookBlockType.pageMarker).toList();
  }
}
