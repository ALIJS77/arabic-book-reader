import 'package:flutter/foundation.dart';

import '../models/book_models.dart';

/// Arabic-aware normalisation: ignores tashkeel and tatweel, and treats
/// أ/إ/آ/ا, ى/ي, ة/ه, ؤ/و, ئ/ي and Arabic/Western digits as equal, so a
/// search still matches when the book (or the OCR) spells a word differently.
String normalizeArabic(String s) {
  var t = s.replaceAll(RegExp('[ؐ-ًؚ-ٰٟۖ-ۭـ]'), '');
  t = t.replaceAll(RegExp('[إأآٱ]'), 'ا').replaceAll('ى', 'ي').replaceAll('ة', 'ه');
  t = t.replaceAll('ؤ', 'و').replaceAll('ئ', 'ي');
  const eastern = '٠١٢٣٤٥٦٧٨٩';
  for (var i = 0; i < 10; i++) {
    t = t.replaceAll(eastern[i], '$i');
  }
  return t.toLowerCase();
}

class SearchHit {
  final int blockIndex;
  final int page;
  final String snippet;
  const SearchHit(this.blockIndex, this.page, this.snippet);
}

class _SearchArgs {
  final List<String> texts;
  final List<int> pages;
  final String query;
  final int limit;
  const _SearchArgs(this.texts, this.pages, this.query, this.limit);
}

List<SearchHit> _search(_SearchArgs a) {
  final q = normalizeArabic(a.query.trim());
  if (q.isEmpty) return const [];
  final hits = <SearchHit>[];
  for (var i = 0; i < a.texts.length && hits.length < a.limit; i++) {
    final original = a.texts[i];
    final norm = normalizeArabic(original);
    final pos = norm.indexOf(q);
    if (pos < 0) continue;
    // Normalisation can shorten the text slightly; use proportional position.
    final ratio = norm.isEmpty ? 0.0 : pos / norm.length;
    final center = (ratio * original.length).round();
    final start = (center - 50).clamp(0, original.length);
    final end = (center + q.length + 70).clamp(0, original.length);
    final snippet = '${start > 0 ? '… ' : ''}${original.substring(start, end).trim()}${end < original.length ? ' …' : ''}';
    hits.add(SearchHit(i, a.pages[i], snippet));
  }
  return hits;
}

/// Runs the search in a background isolate so big books don't freeze the UI.
Future<List<SearchHit>> searchBook(BookDocument book, String query, {int limit = 300}) {
  final texts = <String>[];
  final pages = <int>[];
  for (final b in book.blocks) {
    texts.add(b.type == BookBlockType.pageMarker ? '' : b.text);
    pages.add(b.page);
  }
  return compute(_search, _SearchArgs(texts, pages, query, limit));
}
