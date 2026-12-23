// The cut-outs of a scanned line must come out right to left, in reading order.
import 'dart:ui' as ui;

import 'package:book_reader/core/scan.dart';
import 'package:book_reader/core/settings.dart';
import 'package:book_reader/widgets/scan_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeStore extends ScanStore {
  final ScanPage p;
  _FakeStore(this.p) : super('unused', 'unused.pdf');
  @override
  Future<ScanPage> page(int pageNumber) async => p;
  @override
  bool hasOcr(int page) => false;
}

void main() {
  testWidgets('words of a line are laid out right to left', (t) async {
    final img = (await t.runAsync(() => createTestImage(width: 300, height: 40)))!;
    // three words; reading order = right to left on the page (x descending)
    final layout = ScanLayout.fromJson({
      'page_w': 400, 'page_h': 100, 'unit': 20.0, 'strip_w': 300, 'strip_h': 40, 'complex': false,
      'blocks': [
        {'kind': 'paragraph', 'centered': false, 'lines': [
          {'sy': 0, 'sh': 40, 'baseline': 28, 'page_box': [50, 10, 346, 46], 'words': [
            {'x0': 200, 'x1': 300}, {'x0': 100, 'x1': 180}, {'x0': 0, 'x1': 60},
          ]},
        ]},
      ],
    });
    final store = _FakeStore(ScanPage(layout, img, 'x.png'));
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 1000,
          child: ScanPageView(
            store: store, pdfPath: 'x.pdf', pageNumber: 1, fontSize: 25, lineHeight: 1.6,
            colors: ReaderColors.of(ReaderTheme.light), ocrMode: false,
          ),
        ),
      ),
    ));
    await t.pump();
    final boxes = t.renderObjectList<RenderBox>(find.byWidgetPredicate((w) => w.runtimeType.toString() == '_StripImage')).toList();
    expect(boxes.length, 3);
    final xs = [for (final b in boxes) b.localToGlobal(Offset.zero).dx];
    // widget order follows the words list; the first word must be rightmost
    expect(xs[0] > xs[1] && xs[1] > xs[2], isTrue, reason: 'x positions: $xs');
  });
}
