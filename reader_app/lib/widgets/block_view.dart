import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../models/book_models.dart';
import '../theme/reader_theme.dart';

final _rtlChar = RegExp('[֐-ࣿיִ-﷿ﹰ-﻿]');
final _ltrChar = RegExp('[A-Za-zÀ-ɏ]');

/// Direction from the first strong character; falls back to the book's.
TextDirection detectDirection(String text, {required bool fallbackRtl}) {
  for (final rune in text.runes) {
    final ch = String.fromCharCode(rune);
    if (_rtlChar.hasMatch(ch)) return TextDirection.rtl;
    if (_ltrChar.hasMatch(ch)) return TextDirection.ltr;
  }
  return fallbackRtl ? TextDirection.rtl : TextDirection.ltr;
}

/// Renders one block. Every text widget wraps (softWrap) to the available
/// width, so there is never horizontal scrolling at any font size.
class BlockView extends StatelessWidget {
  final BookBlock block;
  final ReaderPreferences prefs;
  final ReaderPalette palette;
  final bool bookRtl;
  final bool highlighted;
  final bool isFirstFootnote;

  /// Long-press on the text: receives the character offset under the finger.
  final void Function(int offset)? onLongPressAt;

  /// Ranges of suspicious words to underline (dotted orange).
  final List<(int, int)>? suspicious;

  /// Ranges of footnote references like «(3)» — shown tappable.
  final List<(int, int)>? refs;

  /// Tap on the text: receives the character offset under the finger.
  final void Function(int offset)? onTapAt;

  const BlockView({
    this.suspicious,
    this.refs,
    this.onTapAt,
    this.isFirstFootnote = false,
    this.onLongPressAt,
    super.key,
    required this.block,
    required this.prefs,
    required this.palette,
    required this.bookRtl,
    this.highlighted = false,
  });

  Text _txt(String text, {bool softWrap = true, TextDirection? textDirection, TextAlign? textAlign, TextStyle? style}) =>
      _txtAt(text, 0, softWrap: softWrap, textDirection: textDirection, textAlign: textAlign, style: style);

  /// [text] is the part of the block starting at [base] (for poetry halves).
  Text _txtAt(String text, int base,
      {bool softWrap = true, TextDirection? textDirection, TextAlign? textAlign, TextStyle? style}) {
    final marks = <(int, int, TextStyle)>[];
    final sus = const TextStyle(
      decoration: TextDecoration.underline,
      decorationStyle: TextDecorationStyle.dotted,
      decorationColor: Colors.deepOrange,
      decorationThickness: 2.5,
    );
    final ref = TextStyle(
      color: palette.accent,
      fontWeight: FontWeight.bold,
      fontSize: (style?.fontSize ?? prefs.fontSize) * 0.8,
    );
    for (final (a, b) in suspicious ?? const <(int, int)>[]) {
      marks.add((a - base, b - base, sus));
    }
    for (final (a, b) in refs ?? const <(int, int)>[]) {
      marks.add((a - base, b - base, ref));
    }
    marks.removeWhere((m) => m.$1 < 0 || m.$2 > text.length || m.$2 <= m.$1);
    if (marks.isEmpty) {
      return Text(text, softWrap: softWrap, textDirection: textDirection, textAlign: textAlign, style: style);
    }
    marks.sort((x, y) => x.$1.compareTo(y.$1));
    final spans = <TextSpan>[];
    var pos = 0;
    for (final (a, b, st) in marks) {
      if (a < pos) continue; // overlapping: keep the first
      if (a > pos) spans.add(TextSpan(text: text.substring(pos, a)));
      spans.add(TextSpan(text: text.substring(a, b), style: st));
      pos = b;
    }
    if (pos < text.length) spans.add(TextSpan(text: text.substring(pos)));
    return Text.rich(TextSpan(children: spans),
        softWrap: softWrap, textDirection: textDirection, textAlign: textAlign, style: style);
  }

  Widget _t(Text t, [int base = 0]) => onLongPressAt == null && onTapAt == null
      ? t
      : PressableText(
          onLongPressAt: (o) => onLongPressAt?.call(base + o),
          onTapAt: onTapAt == null ? null : (o) => onTapAt!(base + o),
          child: t,
        );

  /// A poem: one verse per line, the two halves («صدر * عجز») centred.
  Widget _poetry(TextStyle base, TextDirection dir) {
    final verses = <Widget>[];
    var offset = 0;
    for (final line in block.text.split('\n')) {
      final halves = <Widget>[];
      final sep = RegExp(r'\s*[*٭✱]\s*');
      var start = 0;
      for (final m in [...sep.allMatches(line), null]) {
        final end = m?.start ?? line.length;
        final half = line.substring(start, end).trim();
        if (half.isNotEmpty) {
          final at = offset + line.indexOf(half, start);
          halves.add(_t(_txtAt(half, at, textDirection: dir, textAlign: TextAlign.center, style: base), at));
        }
        if (m != null) start = m.end;
      }
      verses.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(children: halves),
      ));
      offset += line.length + 1;
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
        decoration: BoxDecoration(
          border: BorderDirectional(start: BorderSide(color: palette.divider, width: 3)),
        ),
        child: Column(children: verses),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (block.type == BookBlockType.pageMarker) return _pageMarker();

    final dir = detectDirection(block.text, fallbackRtl: bookRtl);
    final base = TextStyle(
      fontSize: prefs.fontSize,
      height: prefs.lineHeight,
      color: palette.text,
      fontFamily: prefs.fontFamily,
    );

    Widget child;
    switch (block.type) {
      case BookBlockType.heading:
        child = Padding(
          padding: const EdgeInsets.only(top: 22, bottom: 10),
          child: _t(_txt(
            block.text,
            softWrap: true,
            textDirection: dir,
            textAlign: TextAlign.start,
            style: base.copyWith(
              fontSize: prefs.fontSize * 1.3,
              fontWeight: FontWeight.bold,
              height: 1.4,
              color: palette.accent,
            ),
          )),
        );
        break;
      case BookBlockType.listItem:
        child = Padding(
          padding: const EdgeInsetsDirectional.only(start: 14, top: 4, bottom: 6),
          child: _t(_txt(block.text, softWrap: true, textDirection: dir, style: base)),
        );
        break;
      case BookBlockType.caption:
        child = Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: _t(_txt(
            block.text,
            softWrap: true,
            textDirection: dir,
            textAlign: TextAlign.center,
            style: base.copyWith(fontSize: prefs.fontSize * 0.85, fontStyle: FontStyle.italic, color: palette.secondary),
          )),
        );
        break;
      case BookBlockType.footnote:
        // حاشية: smaller, muted, with a short rule like printed books.
        child = Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isFirstFootnote)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6, top: 4),
                  child: SizedBox(width: 90, child: Divider(color: palette.secondary, thickness: 1, height: 1)),
                ),
              _t(_txt(
                block.text,
                softWrap: true,
                textDirection: dir,
                textAlign: TextAlign.justify,
                style: base.copyWith(fontSize: prefs.fontSize * 0.78, color: palette.secondary),
              )),
            ],
          ),
        );
        break;
      case BookBlockType.poetry:
        child = _poetry(base, dir);
        break;
      case BookBlockType.paragraph:
      case BookBlockType.unknown:
      case BookBlockType.pageMarker:
        child = Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: _t(_txt(
            block.text,
            softWrap: true,
            textDirection: dir,
            textAlign: TextAlign.justify,
            style: base,
          )),
        );
    }

    if (block.lowConfidence) {
      // Subtle hint that OCR was unsure here — check the original page.
      child = Container(
        padding: const EdgeInsetsDirectional.only(start: 8),
        decoration: BoxDecoration(
          border: BorderDirectional(start: BorderSide(color: Colors.amber.withValues(alpha: 0.6), width: 2)),
        ),
        child: child,
      );
    }

    return Directionality(
      textDirection: dir,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(
          color: highlighted ? palette.accent.withValues(alpha: 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: child,
      ),
    );
  }

  Widget _pageMarker() {
    final label = block.printedPage != null && block.printedPage != block.page.toString()
        ? '${block.text}  ·  ص ${block.printedPage}'
        : block.text;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          Expanded(child: Divider(color: palette.divider, thickness: 1)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: palette.secondary, letterSpacing: 0.3),
            ),
          ),
          Expanded(child: Divider(color: palette.divider, thickness: 1)),
        ],
      ),
    );
  }
}


/// Text that reports which character was long-pressed.
class PressableText extends StatefulWidget {
  final Text child;
  final void Function(int offset) onLongPressAt;
  final void Function(int offset)? onTapAt;
  const PressableText({super.key, required this.child, required this.onLongPressAt, this.onTapAt});

  @override
  State<PressableText> createState() => _PressableTextState();
}

class _PressableTextState extends State<PressableText> {
  final _key = GlobalKey();

  @override
  Widget build(BuildContext context) {
    int offsetAt(Offset global) {
      final ro = _key.currentContext?.findRenderObject();
      if (ro is RenderParagraph && ro.hasSize) return ro.getPositionForOffset(ro.globalToLocal(global)).offset;
      return 0;
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPressStart: (d) => widget.onLongPressAt(offsetAt(d.globalPosition)),
      onTapUp: widget.onTapAt == null ? null : (d) => widget.onTapAt!(offsetAt(d.globalPosition)),
      child: KeyedSubtree(key: _key, child: widget.child),
    );
  }
}
