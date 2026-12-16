import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../models/book_models.dart';
import '../services/page_source.dart';
import '../services/word_check.dart';

enum VerifyKind { updateBlock, replace, changeType, recheckPage, original, copy, bookmark }

class VerifyResult {
  final VerifyKind kind;
  final String? text; // manual edit of the whole paragraph
  final BookBlock? block; // updated block (word replaced / confirmed)
  final String? confirmWord; // normalised word confirmed as correct
  final BookBlockType? type;
  final String? message;
  const VerifyResult(this.kind, {this.text, this.block, this.confirmWord, this.type, this.message});
}

/// Long-press panel: compare a word with the original scan, get suggestions,
/// re-read it, confirm it, or fix it by hand.
Future<VerifyResult?> showVerifySheet(
  BuildContext context, {
  required BookBlock block,
  required int? charOffset,
  required PageSource? source,
  required WordChecker? checker,
  String ocrLang = 'ara',
}) {
  return showModalBottomSheet<VerifyResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _VerifySheet(
      block: block,
      charOffset: charOffset,
      source: source,
      checker: checker,
      ocrLang: ocrLang,
    ),
  );
}

/// Symbols that OCR often misses in Arabic books, for one-tap insertion.
const _symbols = ['ﷺ', '﴿', '﴾', 'ؓ', 'ؒ', '؏', 'ﷻ', '«', '»', '،', '؛', '؟', '…', 'ـ'];

class _VerifySheet extends StatefulWidget {
  final BookBlock block;
  final int? charOffset;
  final PageSource? source;
  final WordChecker? checker;
  final String ocrLang;
  const _VerifySheet({
    required this.block,
    required this.charOffset,
    required this.source,
    required this.checker,
    required this.ocrLang,
  });

  @override
  State<_VerifySheet> createState() => _VerifySheetState();
}

class _VerifySheetState extends State<_VerifySheet> {
  late final List<(int, int)>? _ranges = widget.block.lineRanges();
  late final List<WordToken> _tokens = tokenize(widget.block);
  WordToken? _token; // the word under the finger
  int? _line;
  bool _showParagraph = false;
  bool _rereading = false;
  List<String>? _ocrAlternatives;
  String? _error;

  BookBlock get b => widget.block;

  @override
  void initState() {
    super.initState();
    final off = widget.charOffset;
    if (off != null && _tokens.isNotEmpty) {
      _token = _tokens.firstWhere(
        (t) => off >= t.start && off < t.end,
        orElse: () => _tokens.lastWhere((t) => t.start <= off, orElse: () => _tokens.first),
      );
    }
    final r = _ranges;
    if (r != null) {
      _line = _token?.line;
      if (_line == null) {
        var k = 0;
        for (var j = 0; j < r.length; j++) {
          if (r[j].$1 <= (off ?? 0)) k = j;
        }
        _line = k;
      }
    }
  }

  String get _word {
    final t = _token;
    if (t == null) return '';
    final (s, e) = t.core;
    return b.text.substring(s, e);
  }

  bool get _suspicious => _token != null && (widget.checker?.isSuspicious(_token!.text, _token!.conf) ?? false);

  Future<void> _rereadLine() async {
    final src = widget.source;
    final li = _line;
    final t = _token;
    if (src == null || li == null || b.source == null) return;
    setState(() {
      _rereading = true;
      _error = null;
      _ocrAlternatives = null;
    });
    try {
      final options = await Rereader.rereadLine(src, b.page, b.source![li], lang: widget.ocrLang);
      // Rule 3: keep only the alternatives for THIS word, found by aligning
      // each new reading of the line with the current one.
      final alts = <String>[];
      if (t != null && t.wordInLine != null) {
        final oldWords = b.source![li].text.split(' ').map(normWord).toList();
        for (final o in options) {
          final newWords = o.split(' ');
          for (final (oi, ni) in alignSubstitutions(oldWords, newWords.map(normWord).toList())) {
            if (oi != t.wordInLine) continue;
            final core = newWords[ni].replaceAll(RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true), '');
            if (core.isNotEmpty && normWord(core) != normWord(_word) && !alts.contains(core)) alts.add(core);
          }
        }
      }
      if (!mounted) return;
      setState(() => _ocrAlternatives = alts);
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذرت إعادة القراءة: $e');
    } finally {
      if (mounted) setState(() => _rereading = false);
    }
  }

  void _useWord(String w) {
    Navigator.pop(
      context,
      VerifyResult(VerifyKind.updateBlock, block: replaceWord(b, _token!, w), message: 'تم تصحيح «$_word» إلى «$w» ✓'),
    );
  }

  void _confirm() {
    final t = _token!;
    Navigator.pop(
      context,
      VerifyResult(
        VerifyKind.updateBlock,
        block: trustWord(b, t),
        confirmWord: normWord(t.text),
        message: 'تم: «$_word» صحيحة ولن تتغير',
      ),
    );
  }

  Future<void> _manualEdit() async {
    final c = TextEditingController(text: b.text);
    final t = _token;
    if (t != null) {
      final (s, e) = t.core;
      c.selection = TextSelection(baseOffset: s, extentOffset: e);
    }
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعديل يدوي'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: c,
                autofocus: true,
                minLines: 3,
                maxLines: 10,
                decoration: const InputDecoration(border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final sym in _symbols)
                    ActionChip(
                      label: Text(sym, style: const TextStyle(fontSize: 18)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        final sel = c.selection;
                        final start = sel.isValid ? sel.start : c.text.length;
                        final end = sel.isValid ? sel.end : c.text.length;
                        c.value = TextEditingValue(
                          text: c.text.replaceRange(start, end, sym),
                          selection: TextSelection.collapsed(offset: start + sym.length),
                        );
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    c.dispose();
    if (text == null || text.isEmpty || !mounted) return;
    Navigator.pop(context, VerifyResult(VerifyKind.replace, text: text));
  }

  Widget _highlighted(String text, int base, TextStyle style, Color hl) {
    final t = _token;
    if (t == null) return Text(text, style: style);
    final (ws, we) = t.core;
    if (ws < base || we > base + text.length) return Text(text, style: style);
    final s = ws - base, e = we - base;
    return Text.rich(TextSpan(style: style, children: [
      TextSpan(text: text.substring(0, s)),
      TextSpan(text: text.substring(s, e), style: TextStyle(backgroundColor: hl, fontWeight: FontWeight.bold)),
      TextSpan(text: text.substring(e)),
    ]));
  }

  Widget _chips(List<String> words) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final w in words)
            ActionChip(
              avatar: const Icon(Icons.swap_horiz, size: 18),
              label: Text(w, style: const TextStyle(fontSize: 18)),
              onPressed: () => _useWord(w),
            ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final src = widget.source;
    final hasLines = _line != null && b.source != null && src != null;
    final hl = Colors.amber.withValues(alpha: 0.45);
    final textStyle = theme.textTheme.bodyLarge!.copyWith(height: 1.8);
    final t = _token;
    final suggestions = t == null || widget.checker == null ? const <String>[] : widget.checker!.suggestions(_word);

    final current = hasLines && !_showParagraph
        ? _highlighted(b.text.substring(_ranges![_line!].$1, _ranges![_line!].$2), _ranges![_line!].$1, textStyle, hl)
        : _highlighted(b.text, 0, textStyle, hl);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
      child: ListView(
        shrinkWrap: true,
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.paddingOf(context).bottom),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  t == null ? 'تدقيق النص – صفحة ${b.page}' : 'تدقيق «$_word» – صفحة ${b.page}',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (t != null)
                Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(_suspicious ? Icons.help_outline : Icons.check, size: 16),
                  label: Text(_suspicious ? 'مشكوك فيها' : 'تبدو سليمة'),
                ),
            ],
          ),
          const SizedBox(height: 12),

          // ---- Original scan
          if (hasLines) ...[
            Row(
              children: [
                Text('الأصل:', style: theme.textTheme.labelLarge),
                const Spacer(),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: false, label: Text('السطر')),
                    ButtonSegment(value: true, label: Text('الفقرة')),
                  ],
                  selected: {_showParagraph},
                  onSelectionChanged: (s) => setState(() => _showParagraph = s.first),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _RegionImage(
              key: ValueKey('${b.id}-$_showParagraph-$_line'),
              source: src,
              page: b.page,
              region: regionFor(_showParagraph ? b.source! : [b.source![_line!]]),
              height: _showParagraph ? 260 : 90,
            ),
          ] else if (src != null)
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(context, const VerifyResult(VerifyKind.original)),
              icon: const Icon(Icons.image_search_outlined),
              label: Text('قارن مع الصفحة الأصلية ${b.page}'),
            )
          else
            Text('لا توجد صورة أصلية لهذا الكتاب للمقارنة، لكن يمكنك التعديل يدوياً.', style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),

          // ---- Current text
          Text('النص الحالي:', style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              border: Border.all(color: theme.dividerColor),
              borderRadius: BorderRadius.circular(8),
            ),
            child: current,
          ),
          const SizedBox(height: 12),

          // ---- Word helper
          if (t != null) ...[
            if (suggestions.isNotEmpty) ...[
              Text('اقتراحات القاموس لـ «$_word»:', style: theme.textTheme.labelLarge),
              const SizedBox(height: 6),
              _chips(suggestions),
              const SizedBox(height: 12),
            ],
            if (_rereading)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Row(children: [
                  SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                  SizedBox(width: 12),
                  Text('أعيد قراءة السطر بتركيز…'),
                ]),
              ),
            if (_error != null) Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            if (_ocrAlternatives != null) ...[
              Text(
                _ocrAlternatives!.isEmpty ? 'إعادة القراءة قرأت الكلمة بنفس الشكل «$_word».' : 'إعادة القراءة اقترحت:',
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: 6),
              if (_ocrAlternatives!.isNotEmpty) _chips(_ocrAlternatives!),
              const SizedBox(height: 12),
            ],
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _confirm,
                    icon: const Icon(Icons.verified_outlined),
                    label: const Text('الكلمة صحيحة'),
                  ),
                ),
                if (hasLines && !_rereading) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _rereadLine,
                      icon: const Icon(Icons.center_focus_strong),
                      label: const Text('أعد قراءتها'),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
          ],

          // ---- Other actions
          OutlinedButton.icon(
            onPressed: _manualEdit,
            icon: const Icon(Icons.edit_outlined),
            label: const Text('تعديل يدوي'),
          ),
          if (src != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(context, const VerifyResult(VerifyKind.recheckPage)),
              icon: const Icon(Icons.document_scanner_outlined),
              label: Text('دقّق الصفحة ${b.page} (يغيّر المشكوك فيه فقط)'),
            ),
          ],
          if (b.type == BookBlockType.heading || b.type == BookBlockType.paragraph) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(
                context,
                VerifyResult(
                  VerifyKind.changeType,
                  type: b.type == BookBlockType.heading ? BookBlockType.paragraph : BookBlockType.heading,
                ),
              ),
              icon: Icon(b.type == BookBlockType.heading ? Icons.notes : Icons.title),
              label: Text(b.type == BookBlockType.heading ? 'اجعلها فقرة عادية (بدون عريض ولون)' : 'اجعلها عنواناً'),
            ),
          ],
          if (hasLines) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(context, const VerifyResult(VerifyKind.original)),
              icon: const Icon(Icons.image_search_outlined),
              label: const Text('عرض الصفحة الأصلية كاملة'),
            ),
          ],
          const Divider(height: 24),
          Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: () => Navigator.pop(context, const VerifyResult(VerifyKind.copy)),
                  icon: const Icon(Icons.copy),
                  label: const Text('نسخ الفقرة'),
                ),
              ),
              Expanded(
                child: TextButton.icon(
                  onPressed: () => Navigator.pop(context, const VerifyResult(VerifyKind.bookmark)),
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: const Text('علامة هنا'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Shows a zoomable crop of the original page.
class _RegionImage extends StatefulWidget {
  final PageSource source;
  final int page;
  final ui.Rect region;
  final double height;
  const _RegionImage({super.key, required this.source, required this.page, required this.region, required this.height});

  @override
  State<_RegionImage> createState() => _RegionImageState();
}

class _RegionImageState extends State<_RegionImage> {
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
