// Shows a scanned page as reflowed word cut-outs (exact pixels of the page),
// or as OCR text (unverified) where every word can be compared with its
// cut-out. A word that OCR did not read stays a cut-out, so nothing is lost.

import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/scan.dart';
import '../core/settings.dart';
import 'page_image.dart';

const _ar = TextStyle(fontFamily: 'Amiri');

/// Below this Tesseract confidence a word is marked as doubtful.
const int ocrDoubtful = 70;

class ScanPageView extends StatefulWidget {
  final ScanStore store;
  final String pdfPath;
  final int pageNumber; // 1-based
  final double fontSize;
  final double lineHeight;
  final ReaderColors colors;
  final bool ocrMode;

  const ScanPageView({
    super.key,
    required this.store,
    required this.pdfPath,
    required this.pageNumber,
    required this.fontSize,
    required this.lineHeight,
    required this.colors,
    required this.ocrMode,
  });

  @override
  State<ScanPageView> createState() => _ScanPageViewState();
}

class _ScanPageViewState extends State<ScanPageView> {
  ScanPage? _page;
  OcrReading? _ocr;
  String? _error;
  String? _ocrError;
  bool _ocrRunning = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ScanPageView old) {
    super.didUpdateWidget(old);
    if (old.pageNumber != widget.pageNumber || old.store != widget.store) {
      _page = null;
      _ocr = null;
      _ocrRunning = false;
      _error = null;
      _load();
    } else if (widget.ocrMode && !old.ocrMode) {
      _loadOcr();
    }
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _load() async {
    final n = widget.pageNumber;
    try {
      final p = await widget.store.page(n);
      if (!mounted || widget.pageNumber != n) return;
      setState(() => _page = p);
      if (widget.ocrMode || widget.store.hasOcr(n)) _loadOcr();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _loadOcr() async {
    if (_ocr != null || _ocrRunning) return;
    final n = widget.pageNumber;
    setState(() {
      _ocrRunning = true;
      _ocrError = null;
    });
    try {
      final r = await widget.store.ocr(n, wanted: () => mounted && widget.pageNumber == n);
      if (!mounted || widget.pageNumber != n) return;
      setState(() => _ocr = r);
    } catch (e) {
      if (mounted && widget.pageNumber == n) setState(() => _ocrError = '$e');
    } finally {
      if (mounted && widget.pageNumber == n) setState(() => _ocrRunning = false);
    }
  }

  /// strip pixels -> screen pixels
  double get _scale => widget.fontSize / ((_page?.layout.unit ?? 20) * 1.25);

  ColorFilter _tint() {
    // maps white -> background and black -> text colour, linearly
    final bg = widget.colors.background, fg = widget.colors.text;
    double a(double b, double f) => (b - f);
    return ColorFilter.matrix([
      a(bg.r, fg.r), 0, 0, 0, fg.r * 255, //
      0, a(bg.g, fg.g), 0, 0, fg.g * 255,
      0, 0, a(bg.b, fg.b), 0, fg.b * 255,
      0, 0, 0, 1, 0,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('تعذّر تقطيع الصفحة، تُعرض صورتها الأصلية.', style: _ar.copyWith(color: Colors.orange.shade800)),
        PageImage(pdfPath: widget.pdfPath, pageNumber: widget.pageNumber),
      ]);
    }
    final p = _page;
    if (p == null) {
      return SizedBox(
        height: 240,
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text('تقطيع الكلمات من صورة الصفحة…', style: _ar.copyWith(color: widget.colors.muted)),
          ]),
        ),
      );
    }
    if (p.layout.complex) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('الصفحة فيها أعمدة أو جدول، فتُعرض كما هي.', style: _ar.copyWith(color: widget.colors.muted, fontSize: 14)),
        const SizedBox(height: 6),
        PageImage(pdfPath: widget.pdfPath, pageNumber: widget.pageNumber),
      ]);
    }
    if (p.layout.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text('(صفحة فارغة)', textAlign: TextAlign.center, style: _ar.copyWith(color: widget.colors.muted)),
      );
    }
    final tint = _tint();
    final children = <Widget>[];
    if (widget.ocrMode) children.add(_ocrBanner());
    for (var bi = 0; bi < p.layout.blocks.length; bi++) {
      final b = p.layout.blocks[bi];
      switch (b) {
        case ScanFigure():
          children.add(Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Center(
              child: _StripImage(
                image: p.strip,
                src: Rect.fromLTWH(0, b.sy.toDouble(), b.sw.toDouble(), b.sh.toDouble()),
                scale: _scale,
                filter: tint,
              ),
            ),
          ));
        case ScanParagraph():
          children.add(Padding(
            padding: EdgeInsets.only(bottom: widget.fontSize * (widget.lineHeight - 1.3).clamp(0.2, 1.5)),
            child: _paragraph(p, bi, b, tint),
          ));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }

  Widget _ocrBanner() {
    final c = widget.colors;
    final String msg;
    if (_ocrRunning) {
      msg = 'جارٍ قراءة الصفحة بـ OCR…';
    } else if (_ocrError != null) {
      msg = 'تعذّرت قراءة OCR: $_ocrError';
    } else {
      msg = 'نص OCR غير موثّق: اضغط أي كلمة لمقارنتها بأصلها. الكلمات المظلّلة مشكوك فيها، والصور كلمات لم يقرأها OCR بوضوح، والآيات الملوّنة نصّها من المصحف.';
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: Colors.orange.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
      child: Row(children: [
        if (_ocrRunning) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
        if (_ocrRunning) const SizedBox(width: 8),
        Expanded(child: Text(msg, style: _ar.copyWith(color: c.text, fontSize: 13))),
      ]),
    );
  }

  // Lays the words out ourselves, right to left: Flutter places inline
  // widgets (the cut-outs) left to right even inside RTL text, which reversed
  // the words. Each row is an RTL Row on the common baseline, justified.
  Widget _paragraph(ScanPage p, int bi, ScanParagraph para, ColorFilter tint) {
    final c = widget.colors;
    final ocr = widget.ocrMode ? _ocr : null;
    final textStyle = _ar.copyWith(fontSize: widget.fontSize, height: 1.0, color: c.text);
    final scale = _scale;
    final items = <({double w, Widget child})>[];
    for (var li = 0; li < para.lines.length; li++) {
      final line = para.lines[li];
      for (var wi = 0; wi < line.words.length; wi++) {
        if (ocr != null && ocr.joined.containsKey((bi, li, wi))) continue; // shown with its word
        final w = line.words[wi];
        var src = Rect.fromLTRB(w.x0.toDouble(), line.sy.toDouble(), w.x1.toDouble(), (line.sy + line.sh).toDouble());
        for (var k = 0; ocr != null && k < line.words.length; k++) {
          if (ocr.joined[(bi, li, k)] != (bi, li, wi)) continue;
          final j = line.words[k];
          src = src.expandToInclude(Rect.fromLTRB(j.x0.toDouble(), src.top, j.x1.toDouble(), src.bottom));
        }
        final text = ocr?.textOf(bi, li, wi);
        if (text != null) {
          final conf = ocr!.confOf(bi, li, wi) ?? 0;
          final verse = ocr.verseOf(bi, li, wi);
          final style = verse != null
              ? textStyle.copyWith(color: c.verse, backgroundColor: c.verseBackground)
              : conf < ocrDoubtful ? textStyle.copyWith(backgroundColor: Colors.orange.withValues(alpha: 0.25)) : textStyle;
          final tp = TextPainter(text: TextSpan(text: text, style: style), textDirection: TextDirection.rtl, maxLines: 1)..layout();
          items.add((
            w: tp.width,
            child: GestureDetector(
              onTap: () => _compare(p, src, line.baseline, ocr.readOf(bi, li, wi), conf,
                  verse: verse, shown: text),
              child: Text(text, style: style, textDirection: TextDirection.rtl, maxLines: 1, softWrap: false),
            ),
          ));
          tp.dispose();
        } else {
          items.add((
            w: src.width * scale,
            child: GestureDetector(
              onTap: widget.ocrMode ? () => _compare(p, src, line.baseline, null, 0) : null,
              child: _StripImage(image: p.strip, src: src, scale: scale, baseline: line.baseline.toDouble(), filter: tint),
            ),
          ));
        }
      }
    }
    final gap = widget.fontSize * 0.3;
    final rowGap = widget.fontSize * (widget.lineHeight - 1.0).clamp(0.15, 1.5) * 0.6;
    return LayoutBuilder(builder: (context, cons) {
      final maxW = cons.maxWidth;
      final rows = <List<({double w, Widget child})>>[];
      var cur = <({double w, Widget child})>[];
      var used = 0.0;
      for (final it in items) {
        final w = it.w > maxW ? maxW : it.w;
        final need = cur.isEmpty ? w : used + gap + w;
        if (cur.isNotEmpty && need > maxW) {
          rows.add(cur);
          cur = [];
          used = 0;
        }
        used = cur.isEmpty ? w : used + gap + w;
        cur.add(it);
      }
      if (cur.isNotEmpty) rows.add(cur);
      final out = <Widget>[];
      for (var r = 0; r < rows.length; r++) {
        final row = rows[r];
        final natural = row.fold<double>(0, (s, it) => s + (it.w > maxW ? maxW : it.w)) + gap * (row.length - 1);
        final justify = !para.centered && r < rows.length - 1 && row.length > 1 && natural > 0.75 * maxW;
        final kids = <Widget>[];
        for (var i = 0; i < row.length; i++) {
          if (i > 0 && !justify) kids.add(SizedBox(width: gap));
          final it = row[i];
          // a row's children get unbounded width: give over-wide words the column width
          kids.add(it.w > maxW ? SizedBox(width: maxW, child: FittedBox(fit: BoxFit.scaleDown, child: it.child)) : it.child);
        }
        out.add(Padding(
          padding: EdgeInsets.only(bottom: r < rows.length - 1 ? rowGap : 0),
          child: Row(
            textDirection: TextDirection.rtl,
            mainAxisAlignment: justify
                ? MainAxisAlignment.spaceBetween
                : (para.centered ? MainAxisAlignment.center : MainAxisAlignment.start),
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: kids,
          ),
        ));
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: out);
    });
  }

  void _compare(ScanPage p, Rect src, int baseline, String? text, int conf, {String? verse, String? shown}) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('الأصل (من صورة الصفحة):', style: _ar.copyWith(fontSize: 15, color: Colors.grey.shade700)),
          const SizedBox(height: 8),
          Center(
            child: Container(
              color: Colors.white,
              padding: const EdgeInsets.all(8),
              child: _StripImage(image: p.strip, src: src, scale: 120 / src.height),
            ),
          ),
          const SizedBox(height: 16),
          if (verse != null) ...[
            Text('من المصحف (سورة $verse):', style: _ar.copyWith(fontSize: 15, color: Colors.grey.shade700)),
            const SizedBox(height: 4),
            Text(shown ?? '',
                textAlign: TextAlign.center, textDirection: TextDirection.rtl, style: _ar.copyWith(fontSize: 34, color: widget.colors.verse)),
            const SizedBox(height: 16),
          ],
          if (verse == null && text != null && shown != text) ...[
            Text('رقم الصفحة من تسلسل صفحات الكتاب:', style: _ar.copyWith(fontSize: 15, color: Colors.grey.shade700)),
            const SizedBox(height: 4),
            Text(shown ?? '', textAlign: TextAlign.center, textDirection: TextDirection.rtl, style: _ar.copyWith(fontSize: 34)),
            const SizedBox(height: 16),
          ],
          Text('قراءة OCR (غير موثّقة):', style: _ar.copyWith(fontSize: 15, color: Colors.grey.shade700)),
          const SizedBox(height: 4),
          Text(text ?? '— لم يقرأها OCR بوضوح —',
              textAlign: TextAlign.center, textDirection: TextDirection.rtl, style: _ar.copyWith(fontSize: 34)),
          if (text != null)
            Text('ثقة OCR: $conf٪${conf < ocrDoubtful ? ' (مشكوك فيها)' : ''}',
                textAlign: TextAlign.center, style: _ar.copyWith(color: conf < ocrDoubtful ? Colors.orange.shade800 : Colors.grey)),
        ]),
      ),
    );
  }
}

/// Paints a sub-rectangle of the strip image, reporting its baseline so cut-outs
/// from different lines sit on one baseline when reflowed.
class _StripImage extends LeafRenderObjectWidget {
  final ui.Image image;
  final Rect src;
  final double scale;
  final double? baseline; // in strip pixels from src.top
  final ColorFilter? filter;
  const _StripImage({required this.image, required this.src, required this.scale, this.baseline, this.filter});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderStripImage(image, src, scale, baseline, filter);

  @override
  void updateRenderObject(BuildContext context, _RenderStripImage r) {
    r
      ..image = image
      ..src = src
      ..scale = scale
      ..baseline = baseline
      ..filter = filter;
    r.markNeedsLayout();
  }
}

class _RenderStripImage extends RenderBox {
  ui.Image image;
  Rect src;
  double scale;
  double? baseline;
  ColorFilter? filter;
  _RenderStripImage(this.image, this.src, this.scale, this.baseline, this.filter);

  double _effectiveScale(BoxConstraints c) {
    var s = scale;
    if (c.hasBoundedWidth && src.width * s > c.maxWidth) s = c.maxWidth / src.width; // never wider than the column
    return s;
  }

  @override
  void performLayout() {
    final s = _effectiveScale(constraints);
    size = constraints.constrain(Size(src.width * s, src.height * s));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final s = _effectiveScale(constraints);
    return constraints.constrain(Size(src.width * s, src.height * s));
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline b) =>
      baseline == null ? null : baseline! * (size.height / src.height);

  @override
  double computeMinIntrinsicWidth(double height) => src.width * scale;
  @override
  double computeMaxIntrinsicWidth(double height) => src.width * scale;
  @override
  double computeMinIntrinsicHeight(double width) => src.height * scale;
  @override
  double computeMaxIntrinsicHeight(double width) => src.height * scale;

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final paint = Paint()
      ..filterQuality = FilterQuality.medium
      ..isAntiAlias = true;
    if (filter != null) paint.colorFilter = filter;
    context.canvas.drawImageRect(image, src, offset & size, paint);
  }
}
