// Review & teach: one word at a time, the original scan next to the new
// reading. You say right or wrong; the app fixes it, remembers what you
// taught, asks again where the same word appears, and gets better with use.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../models/book_models.dart';
import '../services/learning_store.dart';
import '../services/page_source.dart';
import '../services/quran_check.dart';
import '../services/word_check.dart';
import '../widgets/region_image.dart';
import '../widgets/tashkeel_editor.dart';

class _Item {
  final int block;
  int start;
  String text;
  String? proposed; // a correction you taught before
  _Item(this.block, this.start, this.text, [this.proposed]);
}

class ReviewScreen extends StatefulWidget {
  final BookDocument book;
  final PageSource? source;
  final WordChecker checker;
  final LearningStore learned;
  final String ocrLang;
  final int fromBlock;
  final Future<void> Function() onSave;

  /// Page mode: every word of this page, in reading order (not only suspicious ones).
  final int? page;

  const ReviewScreen({
    super.key,
    required this.book,
    required this.source,
    required this.checker,
    required this.learned,
    required this.ocrLang,
    required this.fromBlock,
    required this.onSave,
    this.page,
  });

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  final List<_Item> _queue = [];
  int _pos = 0;
  bool _wrongPanel = false;
  bool _rereading = false;
  List<String>? _alternatives;
  final _typed = TextEditingController();
  int _confirmed = 0, _corrected = 0;
  Timer? _saveTimer;
  late int? _page = widget.page;

  /// Words that are part of a Quran verse → the word as in the Mushaf (with tashkeel).
  final Map<String, String> _mushaf = {};

  BookDocument get book => widget.book;
  LearningStore get L => widget.learned;

  @override
  void initState() {
    super.initState();
    _buildQueue();
    QuranIndex.load().then((q) {
      if (!mounted) return;
      final verses = findVerses(book, q);
      setState(() {
        for (final v in verses) {
          for (var k = 0; k < v.tokens.length; k++) {
            _mushaf['${v.blockIndex}:${v.tokens[k].start}'] = v.quranDiac[k];
          }
        }
      });
    }).catchError((Object _) {});
  }

  Future<void> _editTashkeel(_Item it, WordToken t, String word, String? mushaf) async {
    final r = await showTashkeelEditor(context, word, reference: mushaf);
    if (r != null && mounted) await _useCorrection(it, t, r);
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    widget.onSave();
    _typed.dispose();
    super.dispose();
  }

  void _buildQueue() {
    final page = _page;
    if (page != null) {
      // Every word of the page in reading order.
      for (var i = 0; i < book.blocks.length; i++) {
        final b = book.blocks[i];
        if (b.page != page || b.type == BookBlockType.pageMarker) continue;
        for (final t in tokenize(b)) {
          if (normWord(t.text).isEmpty) continue; // punctuation only
          final taught = L.correctionsFor(t.text);
          _queue.add(_Item(i, t.start, t.text, taught.isEmpty ? null : taught.first.right));
        }
      }
      return;
    }
    final n = book.blocks.length;
    final order = [for (var k = 0; k < n; k++) (widget.fromBlock + k) % n]; // from where you are reading
    for (final i in order) {
      final b = book.blocks[i];
      if (b.type == BookBlockType.pageMarker) continue;
      if (b.edited && b.lineRanges() == null) continue; // hand-edited paragraph
      for (final t in tokenize(b)) {
        final taught = L.correctionsFor(t.text);
        if (taught.isNotEmpty) {
          _queue.add(_Item(i, t.start, t.text, taught.first.right));
        } else if (widget.checker.isSuspicious(t.text, t.conf)) {
          _queue.add(_Item(i, t.start, t.text));
        }
        if (_queue.length >= 600) return;
      }
    }
  }

  WordToken? _tokenOf(_Item it) {
    for (final t in tokenize(book.blocks[it.block])) {
      if (t.start == it.start && t.text == it.text) return t;
    }
    return null; // text changed meanwhile
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), widget.onSave);
  }

  void _next() {
    setState(() {
      _pos++;
      _wrongPanel = false;
      _alternatives = null;
      _typed.clear();
      // skip items whose word changed (e.g. fixed in bulk)
      while (_pos < _queue.length && _tokenOf(_queue[_pos]) == null) {
        _pos++;
      }
    });
    if (_pos >= _queue.length) _finish();
  }

  Future<void> _finish() async {
    await widget.onSave();
    if (!mounted) return;
    final page = _page;
    if (page != null) {
      final pages = book.blocks.where((b) => b.type != BookBlockType.pageMarker).map((b) => b.page).toSet().toList()..sort();
      final nextPage = pages.where((p) => p > page).firstOrNull;
      final goOn = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('انتهت صفحة $page ✓'),
          content: Text('أكّدت $_confirmed كلمة، وصحّحت $_corrected.\n'
              'ما تعلّمته حتى الآن: ${L.correctionCount} تصحيحاً و${L.trustedCount} كلمة صحيحة.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إنهاء')),
            if (nextPage != null)
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text('الصفحة التالية ($nextPage)')),
          ],
        ),
      );
      if (goOn == true && nextPage != null && mounted) {
        setState(() {
          _page = nextPage;
          _queue.clear();
          _pos = 0;
          _wrongPanel = false;
          _alternatives = null;
          _buildQueue();
        });
        if (_queue.isEmpty) _finish();
        return;
      }
      if (mounted) Navigator.pop(context);
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('انتهت المراجعة'),
        content: Text('أكّدت $_confirmed كلمة، وصحّحت $_corrected.\n'
            'ما تعلّمته حتى الآن: ${L.correctionCount} تصحيحاً و${L.trustedCount} كلمة صحيحة.'),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('حسناً'))],
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  // ------------------------------------------------------------ answers
  Future<void> _correct(_Item it, WordToken t) async {
    await L.trust(t.text);
    if (it.proposed != null) await L.reject(t.text, it.proposed!);
    book.confirmedWords.add(normWord(t.text));
    book.blocks[it.block] = trustWord(book.blocks[it.block], t);
    _confirmed++;
    _scheduleSave();
    _next();
  }

  Future<void> _useCorrection(_Item it, WordToken t, String right) async {
    right = right.trim();
    if (right.isEmpty) return;
    await L.learn(t.text, right);
    _replaceAt(it.block, t, right);
    _corrected++;
    _scheduleSave();

    // The same misreading elsewhere: ask again there (or fix all at once).
    final wrong = normWord(t.text);
    final others = <_Item>[];
    for (var i = 0; i < book.blocks.length; i++) {
      final b = book.blocks[i];
      if (b.type == BookBlockType.pageMarker) continue;
      for (final o in tokenize(b)) {
        if (normWord(o.text) != wrong) continue;
        if (_queue.skip(_pos + 1).any((q) => q.block == i && q.start == o.start)) continue;
        others.add(_Item(i, o.start, o.text, right));
      }
    }
    if (_page != null) {
      // Page mode keeps the reading order; same word later on this page gets the proposal.
      for (final q in _queue.skip(_pos + 1)) {
        if (normWord(q.text) == wrong) q.proposed = right;
      }
      if (others.length >= 2 && L.autoFix(t.text) != null && mounted) {
        final all = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('أطبّقه على باقي الكتاب؟'),
            content: Text('أكّدت «${t.text}» ← «$right» أكثر من مرة.\nتوجد ${others.length} مواضع أخرى في الكتاب.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لا، اسألني لاحقاً')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text('طبّق (${others.length})')),
            ],
          ),
        );
        if (all == true) {
          for (final q in others.reversed) {
            if (_queue.any((x) => x.block == q.block && x.start == q.start)) continue; // still to see on this page
            final qt = _tokenOf(q);
            if (qt == null) continue;
            _replaceAt(q.block, qt, right);
            _corrected++;
          }
          _scheduleSave();
        }
      }
      _next();
      return;
    }

    // remove queued duplicates of this word and put them right after this card
    final rest = _queue.sublist(_pos + 1).where((q) => normWord(q.text) != wrong).toList();
    final same = _queue.sublist(_pos + 1).where((q) => normWord(q.text) == wrong).toList()
      ..forEach((q) => q.proposed = right);
    _queue
      ..removeRange(_pos + 1, _queue.length)
      ..addAll(same)
      ..addAll(others)
      ..addAll(rest);

    final pending = same.length + others.length;
    if (pending >= 2 && L.autoFix(t.text) != null && mounted) {
      final all = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('أطبّقه على الباقي؟'),
          content: Text('أكّدت «${t.text}» ← «$right» أكثر من مرة.\nتوجد $pending مواضع أخرى بنفس الكلمة.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('اسألني في كل موضع')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text('طبّق على الكل ($pending)')),
          ],
        ),
      );
      if (all == true) {
        for (final q in [...same, ...others].reversed) {
          final qt = _tokenOf(q);
          if (qt == null) continue;
          _replaceAt(q.block, qt, right);
          await L.learn(qt.text, right);
          _corrected++;
        }
        _scheduleSave();
      }
    }
    _next();
  }

  /// Replaces a word and keeps the queue in step: the item for this word now
  /// shows the corrected word, and later words of the paragraph keep their place.
  void _replaceAt(int block, WordToken t, String right) {
    final before = book.blocks[block].text.length;
    book.blocks[block] = replaceWord(book.blocks[block], t, right);
    final delta = book.blocks[block].text.length - before;
    for (final q in _queue) {
      if (q.block != block) continue;
      if (q.start == t.start) {
        final nt = tokenize(book.blocks[block]).where((x) => x.start == t.start).firstOrNull;
        if (nt != null) q.text = nt.text;
      } else if (q.start > t.start) {
        q.start += delta;
      }
    }
  }

  void _back() {
    if (_pos == 0) return;
    setState(() {
      _pos--;
      _wrongPanel = false;
      _alternatives = null;
      _typed.clear();
    });
  }

  /// Confirms the current word and the rest of its line (page mode).
  Future<void> _lineCorrect(_Item it, WordToken t) async {
    final line = t.line;
    var k = _pos;
    while (k < _queue.length) {
      final q = _queue[k];
      if (q.block != it.block) break;
      final qt = _tokenOf(q);
      if (qt == null || qt.line != line || q.proposed != null) break; // stop at a taught correction
      await L.trust(qt.text);
      book.confirmedWords.add(normWord(qt.text));
      book.blocks[q.block] = trustWord(book.blocks[q.block], qt);
      _confirmed++;
      k++;
    }
    _scheduleSave();
    setState(() => _pos = k - 1);
    _next();
  }

  Future<void> _rejectProposal(_Item it, WordToken t) async {
    await L.reject(t.text, it.proposed!);
    setState(() {
      it.proposed = null;
      _wrongPanel = true;
    });
  }

  Future<void> _reread(_Item it, WordToken t) async {
    final src = widget.source;
    final b = book.blocks[it.block];
    if (src == null || t.line == null || b.source == null) return;
    setState(() => _rereading = true);
    try {
      final options = await Rereader.rereadLine(src, b.page, b.source![t.line!], lang: widget.ocrLang);
      final oldWords = b.source![t.line!].text.split(' ').map(normWord).toList();
      final alts = <String>[];
      for (final o in options) {
        final nw = o.split(' ');
        for (final (oi, ni) in alignSubstitutions(oldWords, nw.map(normWord).toList())) {
          if (oi != t.wordInLine) continue;
          final core = nw[ni].replaceAll(RegExp(r'^[^\p{L}\p{N}\p{M}]+|[^\p{L}\p{N}\p{M}]+$', unicode: true), '');
          if (core.isNotEmpty && normWord(core) != normWord(t.text) && !alts.contains(core)) alts.add(core);
        }
      }
      if (mounted) setState(() => _alternatives = alts);
    } catch (_) {
      if (mounted) setState(() => _alternatives = const []);
    } finally {
      if (mounted) setState(() => _rereading = false);
    }
  }

  // ------------------------------------------------------------ original crop
  /// Approximate position of the word on the original line (lines are
  /// measured, words are estimated from their place in the line).
  ui.Rect? _wordRegion(BookBlock b, WordToken t) {
    if (t.line == null || t.wordInLine == null || b.source == null) return null;
    final l = b.source![t.line!];
    final words = l.text.split(' ');
    if (t.wordInLine! >= words.length) return null;
    var start = 0;
    for (var k = 0; k < t.wordInLine!; k++) {
      start += words[k].length + 1;
    }
    final len = math.max(1, l.text.length);
    final f0 = start / len, f1 = (start + words[t.wordInLine!].length) / len;
    final w = l.x1 - l.x0;
    final rtl = RegExp('[\u0600-\u06FF]').hasMatch(l.text);
    final xa = rtl ? l.x1 - f1 * w : l.x0 + f0 * w;
    final xb = rtl ? l.x1 - f0 * w : l.x0 + f1 * w;
    final pad = math.max((xb - xa) * 1.3, w * 0.08);
    final padY = (l.y1 - l.y0) * 0.5;
    return ui.Rect.fromLTRB(
      math.max(0, math.max(l.x0 - 0.01, xa - pad)),
      math.max(0, l.y0 - padY),
      math.min(1, math.min(l.x1 + 0.01, xb + pad)),
      math.min(1, l.y1 + padY),
    );
  }

  // ------------------------------------------------------------ UI
  Future<void> _showLearned() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) {
        final all = L.allCorrections;
        return SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.7,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text('ما تعلّمته منك: ${all.length} تصحيحاً، ${L.trustedCount} كلمة صحيحة',
                    style: Theme.of(ctx).textTheme.titleMedium),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  children: [
                    for (final c in all)
                      ListTile(
                        title: Text('${c.wrong}  ←  ${c.right}${c.diacritics ? '   (حركات)' : ''}',
                            style: const TextStyle(fontSize: 18)),
                        subtitle: Text('صحيح: ${c.yes} مرة · خطأ: ${c.no} مرة'
                            '${c.yes >= LearningStore.autoApplyAfter && c.no == 0 ? ' · يُطبَّق تلقائياً' : ''}'),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            await L.forget(c.key, c.right);
                            setLocal(() {});
                          },
                        ),
                      ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: TextButton.icon(
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: ctx,
                      builder: (c2) => AlertDialog(
                        title: const Text('مسح كل ما تعلّمه؟'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(c2, false), child: const Text('إلغاء')),
                          FilledButton(onPressed: () => Navigator.pop(c2, true), child: const Text('مسح')),
                        ],
                      ),
                    );
                    if (ok == true) {
                      await L.reset();
                      setLocal(() {});
                    }
                  },
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('ابدأ التعلّم من جديد'),
                ),
              ),
            ],
          ),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final done = _pos >= _queue.length;
    return Scaffold(
      appBar: AppBar(
        title: Text(_page != null
            ? 'صفحة $_page · كلمة ${math.min(_pos + 1, _queue.length)} من ${_queue.length}'
            : (done ? 'مراجعة وتعليم' : 'مراجعة وتعليم  ${_pos + 1} / ${_queue.length}')),
        actions: [
          IconButton(tooltip: 'ما تعلّمه', icon: const Icon(Icons.school_outlined), onPressed: _showLearned),
        ],
      ),
      body: _queue.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                    _page != null
                        ? 'لا توجد كلمات في هذه الصفحة.'
                        : 'لا توجد كلمات تحتاج مراجعة الآن ✓\n\nجرّب «فحص عميق» أولاً ليكتشف كلمات أكثر.',
                    textAlign: TextAlign.center),
              ),
            )
          : done
              ? const SizedBox.shrink()
              : _card(theme),
    );
  }

  Widget _card(ThemeData theme) {
    final it = _queue[_pos];
    final t = _tokenOf(it);
    if (t == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _next());
      return const SizedBox.shrink();
    }
    final b = book.blocks[it.block];
    final region = _wordRegion(b, t);
    final ranges = b.lineRanges();
    final lineText = t.line != null && ranges != null ? b.text.substring(ranges[t.line!].$1, ranges[t.line!].$2) : b.text;
    final lineStart = t.line != null && ranges != null ? ranges[t.line!].$1 : 0;
    final (cs, ce) = t.core;
    final word = b.text.substring(cs, ce);
    final big = TextStyle(fontSize: 34, fontFamily: 'Amiri', fontWeight: FontWeight.bold, color: theme.colorScheme.primary);
    final mushaf = _mushaf['${it.block}:${it.start}'];
    final mushafDiffers =
        mushaf != null && (plainWord(word) != plainWord(mushaf) || diacriticsConflict(word, mushaf));

    final suggestions = _wrongPanel
        ? [
            if (mushaf != null && mushafDiffers) mushaf,
            ...?_alternatives,
            ...widget.checker.suggestions(t.text),
          ].where((w) => normWord(w) != normWord(t.text)).toSet().take(8).toList()
        : const <String>[];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_page != null) ...[
          LinearProgressIndicator(value: (_pos + 1) / _queue.length),
          const SizedBox(height: 8),
        ],
        Text('صفحة ${b.page}', style: theme.textTheme.labelMedium),
        const SizedBox(height: 8),

        // ---- the original
        Text('الأصل (من صورة الصفحة):', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        if (widget.source != null && region != null) ...[
          RegionImage(key: ValueKey('w${it.block}-${it.start}'), source: widget.source!, page: b.page, region: region, height: 120),
          const SizedBox(height: 6),
          RegionImage(
            key: ValueKey('l${it.block}-${it.start}'),
            source: widget.source!,
            page: b.page,
            region: regionFor([b.source![t.line!]]),
            height: 60,
          ),
        ] else
          Text('لا توجد صورة أصلية لهذه الكلمة.', style: theme.textTheme.bodySmall),
        const SizedBox(height: 16),

        // ---- the new reading
        Text('القراءة الجديدة:', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        Center(child: Text(word, style: big)),
        if (mushaf != null)
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                mushafDiffers ? 'في المصحف: $mushaf  ⚠️ يختلف' : 'في المصحف: $mushaf ✓',
                style: TextStyle(
                  fontSize: 22,
                  fontFamily: 'Amiri',
                  color: mushafDiffers ? theme.colorScheme.error : theme.colorScheme.primary,
                ),
              ),
            ),
          ),
        const SizedBox(height: 6),
        Text.rich(
          TextSpan(style: theme.textTheme.bodyLarge!.copyWith(height: 1.8), children: [
            TextSpan(text: lineText.substring(0, (cs - lineStart).clamp(0, lineText.length))),
            TextSpan(
              text: word,
              style: TextStyle(backgroundColor: Colors.amber.withValues(alpha: 0.45), fontWeight: FontWeight.bold),
            ),
            TextSpan(text: lineText.substring((ce - lineStart).clamp(0, lineText.length))),
          ]),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),

        // ---- a correction taught before
        if (it.proposed != null) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              'علّمتني سابقاً: «$word» ← «${it.proposed}»\nهل ينطبق هنا؟',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17, height: 1.6),
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _useCorrection(it, t, it.proposed!),
                icon: const Icon(Icons.check),
                label: Text('نعم، «${it.proposed}»'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _rejectProposal(it, t),
                icon: const Icon(Icons.close),
                label: const Text('لا'),
              ),
            ),
          ]),
        ] else ...[
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: () => _correct(it, t),
                icon: const Icon(Icons.check),
                label: const Text('صحيحة', style: TextStyle(fontSize: 18)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: () => setState(() => _wrongPanel = true),
                icon: const Icon(Icons.close),
                label: const Text('خطأ', style: TextStyle(fontSize: 18)),
              ),
            ),
          ]),
        ],

        // ---- what is the right word?
        if (_wrongPanel) ...[
          const SizedBox(height: 16),
          Text('ما الكلمة الصحيحة؟', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          if (suggestions.isNotEmpty)
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final s in suggestions)
                ActionChip(label: Text(s, style: const TextStyle(fontSize: 20)), onPressed: () => _useCorrection(it, t, s)),
            ]),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _editTashkeel(it, t, word, mushaf),
            icon: const Icon(Icons.edit_note),
            label: const Text('الخطأ في الحركات: عدّلها'),
          ),
          const SizedBox(height: 8),
          if (widget.source != null && t.line != null && _alternatives == null)
            OutlinedButton.icon(
              onPressed: _rereading ? null : () => _reread(it, t),
              icon: _rereading
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.center_focus_strong),
              label: const Text('أعد قراءتها من الأصل'),
            ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _typed,
                textInputAction: TextInputAction.done,
                onSubmitted: (v) => _useCorrection(it, t, v),
                decoration: const InputDecoration(labelText: 'أو اكتبها', border: OutlineInputBorder()),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(onPressed: () => _useCorrection(it, t, _typed.text), child: const Text('حفظ')),
          ]),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => _correct(it, t),
            child: const Text('رجعت عن رأيي: الكلمة كما هي صحيحة'),
          ),
        ],
        if (_page != null && it.proposed == null && !_wrongPanel && t.line != null) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _lineCorrect(it, t),
            icon: const Icon(Icons.done_all),
            label: const Text('باقي السطر كله صحيح'),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TextButton.icon(
              onPressed: _pos == 0 ? null : _back,
              icon: const Icon(Icons.chevron_right),
              label: const Text('السابق'),
            ),
            const SizedBox(width: 16),
            TextButton.icon(onPressed: _next, icon: const Icon(Icons.chevron_left), label: const Text('تخطَّ')),
          ],
        ),
      ],
    );
  }
}
