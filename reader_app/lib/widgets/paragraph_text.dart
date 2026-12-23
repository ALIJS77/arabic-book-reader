// Shows one paragraph of the book's exact text. Styling (verse colour, search
// highlight) is applied to whole words only: a span never breaks inside a word,
// so Arabic letters always join correctly. No letterSpacing is ever used.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/settings.dart';

class ParagraphText extends StatefulWidget {
  final Paragraph paragraph;
  final double fontSize;
  final double lineHeight;
  final ReaderColors colors;
  /// Inclusive word range to highlight (search result), if any.
  final (int, int)? highlight;
  final void Function(VerseMatch) onVerseTap;

  const ParagraphText({
    super.key,
    required this.paragraph,
    required this.fontSize,
    required this.lineHeight,
    required this.colors,
    required this.onVerseTap,
    this.highlight,
  });

  @override
  State<ParagraphText> createState() => _ParagraphTextState();
}

class _ParagraphTextState extends State<ParagraphText> {
  final _recognizers = <TapGestureRecognizer>[];

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  /// Word ranges of the verses quoted in this paragraph.
  List<(int, int, VerseMatch)> _verseRanges(String text) {
    final out = <(int, int, VerseMatch)>[];
    for (final v in widget.paragraph.verses) {
      final at = text.indexOf(v.bookText);
      if (at < 0) continue; // a verse that continues on the next paragraph
      final start = ' '.allMatches(text.substring(0, at)).length;
      final len = v.bookText.split(' ').length;
      out.add((start, start + len - 1, v));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
    final text = widget.paragraph.text;
    final words = text.split(' ');
    final verses = _verseRanges(text);
    final c = widget.colors;
    final base = TextStyle(
      fontFamily: 'Amiri',
      fontSize: widget.fontSize,
      height: widget.lineHeight,
      color: c.text,
    );

    VerseMatch? verseAt(int i) {
      for (final (a, b, v) in verses) {
        if (i >= a && i <= b) return v;
      }
      return null;
    }

    bool hl(int i) => widget.highlight != null && i >= widget.highlight!.$1 && i <= widget.highlight!.$2;

    final spans = <InlineSpan>[];
    var i = 0;
    while (i < words.length) {
      final v = verseAt(i);
      final h = hl(i);
      var j = i;
      while (j + 1 < words.length && verseAt(j + 1) == v && hl(j + 1) == h) {
        j++;
      }
      // words i..j share a style; the separating space after j stays plain
      final chunk = words.sublist(i, j + 1).join(' ');
      TapGestureRecognizer? rec;
      if (v != null) {
        rec = TapGestureRecognizer()..onTap = () => widget.onVerseTap(v);
        _recognizers.add(rec);
      }
      spans.add(TextSpan(
        text: chunk,
        recognizer: rec,
        style: TextStyle(
          color: v != null ? c.verse : null,
          backgroundColor: h ? c.highlight : (v != null ? c.verseBackground : null),
        ),
      ));
      if (j + 1 < words.length) spans.add(const TextSpan(text: ' '));
      i = j + 1;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.rich(
          TextSpan(style: base, children: spans),
          textAlign: TextAlign.justify,
          textDirection: TextDirection.rtl,
        ),
        if (widget.paragraph.verses.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final v in widget.paragraph.verses)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(
                      v.citationAgrees == false ? Icons.error_outline : Icons.menu_book_outlined,
                      size: 16,
                      color: v.citationAgrees == false ? Colors.orange : c.verse,
                    ),
                    label: Text('﴿ ${v.label} ﴾', style: TextStyle(fontFamily: 'Amiri', fontSize: 14, color: c.verse)),
                    onPressed: () => widget.onVerseTap(v),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
