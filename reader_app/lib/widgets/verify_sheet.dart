import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../models/book_models.dart';
import '../services/page_source.dart';

enum VerifyKind { replace, changeType, recheckPage, original, copy, bookmark }

class VerifyResult {
  final VerifyKind kind;
  final String? text;
  final List<SourceLine>? source;
  final BookBlockType? type;
  const VerifyResult(this.kind, {this.text, this.source, this.type});
}

/// Long-press panel: compare a word/line with the original scan, re-read it,
/// or fix it by hand.
Future<VerifyResult?> showVerifySheet(
  BuildContext context, {
  required BookBlock block,
  required int? charOffset,
  required PageSource? source,
  String ocrLang = 'ara',
}) {
  return showModalBottomSheet<VerifyResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _VerifySheet(block: block, charOffset: charOffset, source: source, ocrLang: ocrLang),
  );
}

/// Symbols that OCR often misses in Arabic books, for one-tap insertion.
const _symbols = ['ﷺ', '﴿', '﴾', 'ؓ', 'ؒ', '؏', 'ﷻ', '«', '»', '،', '؛', '؟', '…', 'ـ'];

class _VerifySheet extends StatefulWidget {
  final BookBlock block;
  final int? charOffset;
  final PageSource? source;
  final String ocrLang;
  const _VerifySheet({required this.block, required this.charOffset, required this.source, required this.ocrLang});

  @override
  State<_VerifySheet> createState() => _VerifySheetState();
}

class _VerifySheetState extends State<_VerifySheet> {
  late final List<(int, int)>? _ranges = widget.block.lineRanges();
  int? _line; // index of the source line under the finger
  (int, int)? _word; // word range in block text
  bool _showParagraph = false;
  bool _rereading = false;
  List<String>? _options;
  String? _error;

  BookBlock get b => widget.block;

  @override
  void initState() {
    super.initState();
    final off = widget.charOffset;
    if (off != null && b.text.isNotEmpty) {
      var i = off.clamp(0, b.text.length - 1);
      if (b.text[i].trim().isEmpty && i > 0) i--;
      var s = i, e = i;
      while (s > 0 && b.text[s - 1].trim().isNotEmpty) {
        s--;
      }
      while (e < b.text.length && b.text[e].trim().isNotEmpty) {
        e++;
      }
      if (e > s) _word = (s, e);
      final r = _ranges;
      if (r != null) {
        // The line containing the offset (or the last line starting before it).
        var k = 0;
        for (var j = 0; j < r.length; j++) {
          if (r[j].$1 <= i) k = j;
        }
        _line = k;
      }
    } else if (_ranges != null) {
      _line = 0;
    }
  }

  String get _wordText => _word == null ? '' : b.text.substring(_word!.$1, _word!.$2);

  Future<void> _rereadLine() async {
    final src = widget.source;
    final li = _line;
    if (src == null || li == null || b.source == null) return;
    setState(() {
      _rereading = true;
      _error = null;
      _options = null;
    });
    try {
      final opts = await Rereader.rereadLine(src, b.page, b.source![li], lang: widget.ocrLang);
      if (!mounted) return;
      setState(() => _options = opts);
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذرت إعادة القراءة: $e');
    } finally {
      if (mounted) setState(() => _rereading = false);
    }
  }

  void _applyLine(String newLine) {
    final li = _line!, r = _ranges!;
    final (s, e) = r[li];
    final text = b.text.replaceRange(s, e, newLine);
    final src = [...b.source!];
    src[li] = src[li].withText(newLine);
    Navigator.pop(context, VerifyResult(VerifyKind.replace, text: text, source: src));
  }

  Future<void> _manualEdit() async {
    final c = TextEditingController(text: b.text);
    if (_word != null) c.selection = TextSelection(baseOffset: _word!.$1, extentOffset: _word!.$2);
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
    final w = _word;
    if (w == null || w.$1 < base || w.$2 > base + text.length) return Text(text, style: style);
    final s = w.$1 - base, e = w.$2 - base;
    return Text.rich(TextSpan(style: style, children: [
      TextSpan(text: text.substring(0, s)),
      TextSpan(text: text.substring(s, e), style: TextStyle(backgroundColor: hl, fontWeight: FontWeight.bold)),
      TextSpan(text: text.substring(e)),
    ]));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final src = widget.source;
    final hasLines = _line != null && b.source != null && src != null;
    final hl = Colors.amber.withValues(alpha: 0.45);
    final textStyle = theme.textTheme.bodyLarge!.copyWith(height: 1.8);

    final current = hasLines && !_showParagraph
        ? _highlighted(b.text.substring(_ranges![_line!].$1, _ranges![_line!].$2), _ranges![_line!].$1, textStyle, hl)
        : _highlighted(b.text, 0, textStyle, hl);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
      child: ListView(
        shrinkWrap: true,
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.paddingOf(context).bottom),
        children: [
          Text(
            _word == null ? 'تدقيق النص – صفحة ${b.page}' : 'تدقيق «$_wordText» – صفحة ${b.page}',
            style: theme.textTheme.titleMedium,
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
            Text('لا توجد صورة أصلية لهذا الكتاب للمقارنة، لكن يمكنك التعديل يدوياً.',
                style: theme.textTheme.bodySmall),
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

          // ---- Re-read options
          if (_rereading)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Row(children: [
                SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                SizedBox(width: 12),
                Text('جارٍ إعادة قراءة السطر بتركيز…'),
              ]),
            ),
          if (_error != null) Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          if (_options != null) ...[
            Text(_options!.isEmpty ? 'لم أستطع قراءة السطر بشكل مختلف.' : 'اختر القراءة الصحيحة:',
                style: theme.textTheme.labelLarge),
            for (final o in _options!)
              Card(
                margin: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  title: Text(o, style: textStyle),
                  trailing: o == b.text.substring(_ranges![_line!].$1, _ranges![_line!].$2)
                      ? const Text('(الحالي)')
                      : const Icon(Icons.check_circle_outline),
                  onTap: () => _applyLine(o),
                ),
              ),
            const SizedBox(height: 8),
          ],

          // ---- Actions
          if (hasLines && !_rereading)
            FilledButton.icon(
              onPressed: _rereadLine,
              icon: const Icon(Icons.center_focus_strong),
              label: const Text('أعد قراءة السطر بتركيز'),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _manualEdit,
            icon: const Icon(Icons.edit_outlined),
            label: const Text('تعديل يدوي'),
          ),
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
          if (src != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(context, const VerifyResult(VerifyKind.recheckPage)),
              icon: const Icon(Icons.document_scanner_outlined),
              label: Text('أعد قراءة الصفحة ${b.page} كاملة'),
            ),
            if (hasLines) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(context, const VerifyResult(VerifyKind.original)),
                icon: const Icon(Icons.image_search_outlined),
                label: const Text('عرض الصفحة الأصلية كاملة'),
              ),
            ],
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
