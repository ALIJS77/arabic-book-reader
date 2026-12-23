// Search uses a matching key (no marks, unified alef/hamza/ya/teh marbuta)
// so «الله» finds «اللـه» and «اللَّه». The key is never displayed: results
// point at words of the book's exact text.

import 'models.dart';

bool _isMark(int c) =>
    (c >= 0x0610 && c <= 0x061A) ||
    (c >= 0x064B && c <= 0x065F) ||
    c == 0x0670 ||
    (c >= 0x06D6 && c <= 0x06ED) ||
    (c >= 0x08D3 && c <= 0x08FF);

String skeleton(String word) {
  final out = StringBuffer();
  for (final r in word.runes) {
    if (_isMark(r) || r == 0x0640 || r == 0x0621) continue;
    final c = switch (r) {
      0x0623 || 0x0625 || 0x0622 || 0x0671 => 0x0627, // أ إ آ ٱ → ا
      0x0649 || 0x0626 => 0x064A, // ى ئ → ي
      0x0624 => 0x0648, // ؤ → و
      0x0629 => 0x0647, // ة → ه
      _ => r,
    };
    if ((c >= 0x0621 && c <= 0x064A) || (c >= 0x30 && c <= 0x39) || (c >= 0x0660 && c <= 0x0669)) {
      out.writeCharCode(c);
    } else if (c < 0x0590 && String.fromCharCode(c).toLowerCase() != String.fromCharCode(c).toUpperCase()) {
      out.write(String.fromCharCode(c).toLowerCase());
    }
  }
  return out.toString();
}

class SearchHit {
  final int pageIndex; // 0-based
  final int paragraphIndex;
  final int wordStart, wordEnd; // inclusive word indices in the paragraph
  final String snippet;
  const SearchHit(this.pageIndex, this.paragraphIndex, this.wordStart, this.wordEnd, this.snippet);
}

List<SearchHit> search(List<PageResult> pages, String query, {int limit = 500}) {
  final q = query.split(RegExp(r'\s+')).map(skeleton).where((s) => s.isNotEmpty).toList();
  if (q.isEmpty) return const [];
  final hits = <SearchHit>[];
  for (var p = 0; p < pages.length; p++) {
    final paras = pages[p].paragraphs;
    for (var k = 0; k < paras.length; k++) {
      final words = paras[k].text.split(' ');
      final sk = words.map(skeleton).toList();
      for (var i = 0; i + q.length <= words.length; i++) {
        var ok = true;
        for (var j = 0; j < q.length && ok; j++) {
          // whole words, except the last query word which may be a prefix
          ok = j == q.length - 1 ? sk[i + j].contains(q[j]) : sk[i + j] == q[j];
        }
        if (!ok) continue;
        final a = (i - 6).clamp(0, words.length);
        final b = (i + q.length + 6).clamp(0, words.length);
        hits.add(SearchHit(p, k, i, i + q.length - 1,
            '${a > 0 ? '… ' : ''}${words.sublist(a, b).join(' ')}${b < words.length ? ' …' : ''}'));
        if (hits.length >= limit) return hits;
      }
    }
  }
  return hits;
}
