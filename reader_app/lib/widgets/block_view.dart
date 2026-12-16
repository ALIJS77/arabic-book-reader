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

  const BlockView({
    this.suspicious,
    this.isFirstFootnote = false,
    this.onLongPressAt,
    super.key,
    required this.block,
    required this.prefs,
    required this.palette,
    required this.bookRtl,
    this.highlighted = false,
  });

  Text _txt(String text, {bool softWrap = true, TextDirection? textDirection, TextAlign? textAlign, TextStyle? style}) {
    final sus = suspicious;
    if (sus == null || sus.isEmpty) {
      return Text(text, softWrap: softWrap, textDirection: textDirection, textAlign: textAlign, style: style);
    }
    final mark = TextStyle(
      decoration: TextDecoration.underline,
      decorationStyle: TextDecorationStyle.dotted,
      decorationColor: Colors.deepOrange,
      decorationThickness: 2.5,
    );
    final spans = <TextSpan>[];
    var pos = 0;
    for (final (s, e) in sus) {
      if (s < pos || e > text.length || e <= s) continue;
      if (s > pos) spans.add(TextSpan(text: text.substring(pos, s)));
      spans.add(TextSpan(text: text.substring(s, e), style: mark));
      pos = e;
    }
    if (pos < text.length) spans.add(TextSpan(text: text.substring(pos)));
    return Text.rich(TextSpan(children: spans),
        softWrap: softWrap, textDirection: textDirection, textAlign: textAlign, style: style);
  }

  Widget _t(Text t) => onLongPressAt == null ? t : PressableText(onLongPressAt: onLongPressAt!, child: t);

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
  const PressableText({super.key, required this.child, required this.onLongPressAt});

  @override
  State<PressableText> createState() => _PressableTextState();
}

class _PressableTextState extends State<PressableText> {
  final _key = GlobalKey();

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPressStart: (d) {
        var offset = 0;
        final ro = _key.currentContext?.findRenderObject();
        if (ro is RenderParagraph && ro.hasSize) {
          offset = ro.getPositionForOffset(ro.globalToLocal(d.globalPosition)).offset;
        }
        widget.onLongPressAt(offset);
      },
      child: KeyedSubtree(key: _key, child: widget.child),
    );
  }
}
