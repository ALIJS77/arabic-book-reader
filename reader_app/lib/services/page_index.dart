import 'dart:math' as math;

import '../models/book_models.dart';

/// Precomputed lookups so page jumps are O(1) even for very large books,
/// plus a cheap height estimator used to scroll near off-screen blocks.
class PageIndex {
  final BookDocument book;
  final Map<int, String> firstBlockIdByPage = {};
  final Map<int, int> firstBlockIndexByPage = {};
  final Map<String, int> indexByBlockId = {};
  late final List<int> availablePages;

  PageIndex(this.book) {
    for (var i = 0; i < book.blocks.length; i++) {
      final b = book.blocks[i];
      indexByBlockId.putIfAbsent(b.id, () => i);
      if (!firstBlockIndexByPage.containsKey(b.page)) {
        firstBlockIndexByPage[b.page] = i;
        firstBlockIdByPage[b.page] = b.id;
      }
    }
    availablePages = firstBlockIndexByPage.keys.toList()..sort();
  }

  int get firstPage => availablePages.isEmpty ? 1 : availablePages.first;
  int get lastPage => availablePages.isEmpty ? 1 : availablePages.last;

  /// Block index for [page]; if that page has no text (blank / image page),
  /// the next page that has content is used, else the previous one.
  int? indexForPage(int page) {
    if (availablePages.isEmpty) return null;
    final direct = firstBlockIndexByPage[page];
    if (direct != null) return direct;
    for (final p in availablePages) {
      if (p >= page) return firstBlockIndexByPage[p];
    }
    return firstBlockIndexByPage[availablePages.last];
  }

  // ---------------- Height estimation ----------------
  List<double>? _offsets;
  String? _offsetsKey;

  /// Estimated distance from the top of the list to the top of [index].
  double estimatedOffset(int index, {required double width, required double fontSize, required double lineHeight}) {
    final key = '${width.round()}|$fontSize|$lineHeight';
    if (_offsets == null || _offsetsKey != key) {
      _offsets = _computeOffsets(width, fontSize, lineHeight);
      _offsetsKey = key;
    }
    final o = _offsets!;
    return o[index.clamp(0, o.length - 1)];
  }

  List<double> _computeOffsets(double width, double fontSize, double lineHeight) {
    final out = List<double>.filled(book.blocks.length + 1, 0);
    var acc = 0.0;
    for (var i = 0; i < book.blocks.length; i++) {
      out[i] = acc;
      acc += estimateHeight(book.blocks[i], width: width, fontSize: fontSize, lineHeight: lineHeight);
    }
    out[book.blocks.length] = acc;
    return out;
  }

  static double estimateHeight(BookBlock b,
      {required double width, required double fontSize, required double lineHeight}) {
    if (b.type == BookBlockType.pageMarker) return 56;
    if (b.type == BookBlockType.poetry) {
      final verses = '\n'.allMatches(b.text).length + 1;
      return verses * 2 * fontSize * lineHeight + 28;
    }
    final scale = switch (b.type) {
      BookBlockType.heading => 1.3,
      BookBlockType.caption => 0.85,
      BookBlockType.footnote => 0.78,
      _ => 1.0,
    };
    final fs = fontSize * scale;
    final charsPerLine = math.max(8, (width / (fs * 0.5)).floor());
    final lines = math.max(1, (b.text.length / charsPerLine).ceil());
    final vertical = b.type == BookBlockType.heading ? 32.0 : 14.0;
    return lines * fs * lineHeight + vertical;
  }
}
