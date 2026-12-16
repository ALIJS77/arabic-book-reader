import 'dart:io';

import 'package:flutter/material.dart';

import '../models/book_models.dart';

/// Full-screen zoomable view of the original scanned page, for checking
/// doubtful OCR words, numbers or diagrams. Closing it returns to the exact
/// reading position (the reader underneath is untouched).
class OriginalPageViewer extends StatefulWidget {
  final BookDocument book;
  final int initialPage;

  const OriginalPageViewer({super.key, required this.book, required this.initialPage});

  @override
  State<OriginalPageViewer> createState() => _OriginalPageViewerState();
}

class _OriginalPageViewerState extends State<OriginalPageViewer> {
  late int _page = widget.initialPage;
  final _transform = TransformationController();

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _go(int delta) {
    final next = (_page + delta).clamp(1, widget.book.totalPages);
    if (next == _page) return;
    setState(() {
      _page = next;
      _transform.value = Matrix4.identity();
    });
  }

  Widget _message(IconData icon, String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 56, color: Colors.white54),
              const SizedBox(height: 16),
              Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, height: 1.6)),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final path = widget.book.pageImagePath(_page);
    Widget body;
    if (path == null) {
      body = _message(Icons.image_not_supported_outlined,
          'لا توجد صور للصفحات الأصلية لهذا الكتاب.\n\nشغّل أداة الاستخراج مع الخيار --render-pages ثم انسخ مجلد pages إلى assets/pages في التطبيق.');
    } else {
      final notFound = _message(Icons.broken_image_outlined, 'صورة الصفحة $_page غير موجودة:\n$path');
      final image = path.startsWith('/')
          ? Image.file(File(path), fit: BoxFit.contain, errorBuilder: (_, __, ___) => notFound)
          : Image.asset(path, fit: BoxFit.contain, errorBuilder: (_, __, ___) => notFound);
      body = InteractiveViewer(
        transformationController: _transform,
        minScale: 1,
        maxScale: 6,
        child: Center(child: image),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('الصفحة الأصلية $_page'),
      ),
      body: SafeArea(child: body),
      bottomNavigationBar: SafeArea(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            // In RTL the "previous" arrow points right.
            TextButton.icon(
              onPressed: _page > 1 ? () => _go(-1) : null,
              icon: const Icon(Icons.chevron_right, color: Colors.white),
              label: const Text('السابقة', style: TextStyle(color: Colors.white)),
            ),
            Text('$_page / ${widget.book.totalPages}', style: const TextStyle(color: Colors.white70)),
            TextButton.icon(
              onPressed: _page < widget.book.totalPages ? () => _go(1) : null,
              icon: const Icon(Icons.chevron_left, color: Colors.white),
              label: const Text('التالية', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }
}
