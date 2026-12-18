// Repairs for Arabic text taken from a PDF's own text layer, which is often
// damaged by font encodings: the «لله» ligature becomes «ہلل», «ال» comes out
// as «لا», tanween/shadda marks get separated from their letters, and lines
// come out in the wrong order.

import 'word_check.dart';

final _marks = RegExp('^[ً-ْٰ]+\$');
final _startsWithMark = RegExp('^[ً-ْٰ]');
final _presentationForms = RegExp('[ﭐ-ﷱﷳ-ﷹ﷼-﷽ﹰ-﻿]');
final _wrongLetters = RegExp('[ہۃ]'); // Urdu heh / teh — signs of a broken font map
final _edge = RegExp(r'^[^\p{L}\p{N}\p{M}]+|[^\p{L}\p{N}\p{M}]+$', unicode: true);

/// True when a page's text layer is too damaged to trust; the page should be
/// read from its image (OCR) instead.
bool looksBroken(String text) {
  final tokens = text.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
  if (tokens.isEmpty) return false;
  var orphan = 0;
  for (final t in tokens) {
    if (_marks.hasMatch(t) || _startsWithMark.hasMatch(t)) orphan++;
  }
  final wrong = _wrongLetters.allMatches(text).length;
  final pres = _presentationForms.allMatches(text).length;
  final score = (orphan + 3 * wrong + pres) / tokens.length;
  return orphan >= 3 || score > 0.02;
}

/// Fixes for single characters / ligatures that are wrong regardless of context.
String fixLigatures(String s) => s
    .replaceAll(RegExp('ہل\\s*ّ?\\s*ل'), 'لله') // «ہلل», «ہل ل», «ہلّ ل» → «لله»
    .replaceAll('ﷲ', 'الله') // ﷲ
    .replaceAll('ہ', 'ه')
    .replaceAll('ۃ', 'ة')
    .replaceAll('ی', 'ي')
    .replaceAll('ک', 'ك');

/// «لاتي» → «التي», «لاإمام» → «الإمام», «وبلاتلاي» → «وبالتالي»: tries swapping
/// «لا» back to «ال» and keeps the version that is a known word.
String fixLamAlef(String word, WordChecker checker) {
  final core = word.replaceAll(_edge, '');
  if (core.length < 3 || !core.contains('لا') || checker.isKnown(core)) return word;
  final positions = <int>[];
  var i = core.indexOf('لا');
  while (i >= 0 && positions.length < 3) {
    positions.add(i);
    i = core.indexOf('لا', i + 2);
  }
  for (var mask = 1; mask < (1 << positions.length); mask++) {
    final chars = core.split('');
    for (var k = 0; k < positions.length; k++) {
      if (mask & (1 << k) != 0) {
        chars[positions[k]] = 'ا';
        chars[positions[k] + 1] = 'ل';
      }
    }
    final candidate = chars.join();
    if (checker.isKnown(candidate)) return word.replaceFirst(core, candidate);
  }
  return word;
}

/// Repairs a page of text-layer text (lines separated by \n).
String repairText(String text, WordChecker? checker) {
  var lines = fixLigatures(text).replaceAll('\r', '').split('\n');

  // A line that starts with an orphan tanween/shadda was moved up: the real
  // order is the next line first (the mark belonged to its last word).
  final out = <String>[];
  for (var k = 0; k < lines.length; k++) {
    final line = lines[k].trim();
    final first = line.split(RegExp(r'\s+')).first;
    if (line.isNotEmpty && _marks.hasMatch(first) && k + 1 < lines.length && lines[k + 1].trim().isNotEmpty) {
      out.add('${lines[k + 1].trim()}${first.length == 1 ? first : ''} ${line.substring(first.length).trim()}');
      k++;
      continue;
    }
    out.add(line);
  }
  lines = out;

  // Remaining orphan marks are noise.
  lines = [
    for (final l in lines)
      l.split(' ').where((t) => t.isEmpty || !_marks.hasMatch(t)).join(' ').replaceAll(RegExp(r'\s{2,}'), ' ').trim(),
  ];

  if (checker != null) {
    lines = [for (final l in lines) l.split(' ').map((w) => fixLamAlef(w, checker)).join(' ')];
  }
  return lines.join('\n');
}

/// Word-level repair used on existing books (proposed, not applied silently).
String repairWord(String word, WordChecker checker) => fixLamAlef(fixLigatures(word), checker);
