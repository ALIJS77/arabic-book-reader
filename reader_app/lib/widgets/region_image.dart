import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../services/page_source.dart';

/// Shows a zoomable crop of the original page.
class RegionImage extends StatefulWidget {
  final PageSource source;
  final int page;
  final ui.Rect region;
  final double height;
  const RegionImage({super.key, required this.source, required this.page, required this.region, required this.height});

  @override
  State<RegionImage> createState() => RegionImageState();
}

class RegionImageState extends State<RegionImage> {
  ui.Image? _img;
  String? _error;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final width = (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context)).clamp(600.0, 2400.0);
    widget.source.render(widget.page, region: widget.region, width: width).then((img) {
      if (!mounted) {
        img?.dispose();
        return;
      }
      setState(() {
        _img = img;
        if (img == null) _error = 'تعذر عرض الأصل';
      });
    }).catchError((Object e) {
      if (mounted) setState(() => _error = 'تعذر عرض الأصل');
    });
  }

  @override
  void dispose() {
    _img?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: widget.height,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: _img != null
          ? InteractiveViewer(
              minScale: 1,
              maxScale: 6,
              child: Center(child: RawImage(image: _img, fit: BoxFit.contain)),
            )
          : Center(
              child: _error != null
                  ? Text(_error!, style: const TextStyle(color: Colors.black54))
                  : const CircularProgressIndicator(strokeWidth: 2),
            ),
    );
  }
}
