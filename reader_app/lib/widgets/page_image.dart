// Renders an original PDF page with PDFium (pdfrx).

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

class PdfDocs {
  static final Map<String, Future<PdfDocument>> _docs = {};
  static Future<PdfDocument> open(String path) => _docs.putIfAbsent(path, () => PdfDocument.openFile(path));
}

class PageImage extends StatefulWidget {
  final String pdfPath;
  final int pageNumber; // 1-based
  /// Render scale relative to the layout width (2 or more for zooming).
  final double quality;

  const PageImage({super.key, required this.pdfPath, required this.pageNumber, this.quality = 1.0});

  @override
  State<PageImage> createState() => _PageImageState();
}

class _PageImageState extends State<PageImage> {
  ui.Image? _image;
  double? _aspect;
  String? _error;
  int _token = 0;
  double _renderedWidth = 0;

  @override
  void didUpdateWidget(PageImage old) {
    super.didUpdateWidget(old);
    if (old.pageNumber != widget.pageNumber || old.pdfPath != widget.pdfPath) {
      _image?.dispose();
      _image = null;
      _renderedWidth = 0;
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  Future<void> _render(double width) async {
    final token = ++_token;
    try {
      final doc = await PdfDocs.open(widget.pdfPath);
      final p = doc.pages[widget.pageNumber - 1];
      final scale = width / p.width;
      final img = await p.render(fullWidth: p.width * scale, fullHeight: p.height * scale, backgroundColor: 0xFFFFFFFF);
      if (img == null) throw 'تعذّر عرض الصفحة';
      final ui = await img.createImage();
      img.dispose();
      if (!mounted || token != _token) {
        ui.dispose();
        return;
      }
      setState(() {
        _image?.dispose();
        _image = ui;
        _aspect = p.width / p.height;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final want = (c.maxWidth.isFinite ? c.maxWidth : 400) * dpr * widget.quality;
      if ((want - _renderedWidth).abs() > 1) {
        _renderedWidth = want;
        WidgetsBinding.instance.addPostFrameCallback((_) => _render(want));
      }
      if (_error != null) return Padding(padding: const EdgeInsets.all(16), child: Text(_error!));
      final img = _image;
      if (img == null) {
        return AspectRatio(aspectRatio: _aspect ?? 0.7, child: const Center(child: CircularProgressIndicator()));
      }
      return AspectRatio(aspectRatio: _aspect!, child: RawImage(image: img, fit: BoxFit.contain));
    });
  }
}

/// Full-screen, zoomable original page with page navigation.
class OriginalPageScreen extends StatefulWidget {
  final String pdfPath;
  final int pageNumber;
  final int pageCount;
  const OriginalPageScreen({super.key, required this.pdfPath, required this.pageNumber, required this.pageCount});

  @override
  State<OriginalPageScreen> createState() => _OriginalPageScreenState();
}

class _OriginalPageScreenState extends State<OriginalPageScreen> {
  late int _page = widget.pageNumber;
  final _transform = TransformationController();

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _go(int p) {
    if (p < 1 || p > widget.pageCount) return;
    _transform.value = Matrix4.identity();
    setState(() => _page = p);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade800,
      appBar: AppBar(
        title: Text('الصفحة الأصلية $_page', style: const TextStyle(fontFamily: 'Amiri')),
        actions: [
          IconButton(tooltip: 'السابقة', icon: const Icon(Icons.arrow_forward), onPressed: () => _go(_page - 1)),
          IconButton(tooltip: 'التالية', icon: const Icon(Icons.arrow_back), onPressed: () => _go(_page + 1)),
        ],
      ),
      body: InteractiveViewer(
        transformationController: _transform,
        minScale: 1,
        maxScale: 8,
        child: Center(child: PageImage(pdfPath: widget.pdfPath, pageNumber: _page, quality: 2.5)),
      ),
    );
  }
}
