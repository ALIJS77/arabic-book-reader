import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/book_models.dart';
import '../services/deep_check.dart';
import '../services/page_index.dart';
import '../services/page_source.dart';
import '../services/quran_check.dart';
import '../services/word_check.dart';
import '../services/reader_storage_service.dart';
import '../theme/reader_theme.dart';
import '../widgets/block_view.dart';
import '../widgets/checkpoints_sheet.dart';
import '../widgets/dialogs.dart';
import '../widgets/original_page_viewer.dart';
import '../widgets/search_sheet.dart';
import '../widgets/verify_sheet.dart';

class ReaderScreen extends StatefulWidget {
  final BookDocument book;
  final ReaderStorageService storage;

  /// Called after the reader corrects text, to persist the book.
  final Future<void> Function(BookDocument book)? onSave;

  const ReaderScreen({super.key, required this.book, required this.storage, this.onSave});

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> with WidgetsBindingObserver {
  static const double _hPad = 20;

  late PageIndex _index = PageIndex(widget.book);
  late final PageSource? _pageSource = PageSource.forBook(widget.book);

  /// Dictionary + rules for suspicious words (loads in the background).
  WordChecker? _checker;
  final Map<int, List<(int, int)>> _suspCache = {};
  final ScrollController _scroll = ScrollController();
  final GlobalKey _viewportKey = GlobalKey();

  /// One GlobalKey per block index (created lazily) + the set of indices
  /// currently built by ListView.builder (visible or in its cache area).
  final Map<int, GlobalKey> _keys = {};
  final Set<int> _mounted = {};

  /// Only the page badge listens to this, so scrolling never rebuilds the list.
  late final ValueNotifier<int> _currentPage;
  int _activeIndex = 0;

  late ReaderPreferences _prefs;
  late List<ReadingCheckpoint> _checkpoints;
  late List<bool> _isFirstFootnote;

  Timer? _throttle;
  Timer? _saveDebounce;
  Timer? _highlightTimer;
  int? _highlightIndex;
  bool _jumping = false;
  double _contentWidth = 320;

  /// Context *inside* the reader Theme, so dialogs/sheets use reader colours.
  BuildContext? _themedContext;

  BookDocument get book => widget.book;
  BuildContext get _ctx => _themedContext ?? context;

  // ------------------------------------------------------------------ life cycle
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _prefs = widget.storage.loadPreferences(book.bookId);
    _checkpoints = widget.storage.loadCheckpoints(book.bookId);
    _computeFootnoteFlags();

    final last = widget.storage.loadLastPosition(book.bookId);
    final lastIndex = last == null ? null : _index.indexByBlockId[last.blockId];
    _activeIndex = lastIndex ?? 0;
    _currentPage = ValueNotifier(book.blocks.isEmpty ? 1 : book.blocks[_activeIndex].page);
    _scroll.addListener(_onScroll);
    ArabicDictionary.load().then((dict) {
      if (!mounted) return;
      setState(() {
        _checker = WordChecker(dict, book);
        _suspCache.clear();
      });
    });

    // Auto-resume where the reader stopped last time.
    if (lastIndex != null && lastIndex > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await _jumpToIndex(lastIndex, animate: false, highlight: false);
        _toast('متابعة القراءة من صفحة ${book.blocks[lastIndex].page}');
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _savePositionNow();
  }

  @override
  void dispose() {
    _savePositionNow();
    WidgetsBinding.instance.removeObserver(this);
    _throttle?.cancel();
    _saveDebounce?.cancel();
    _highlightTimer?.cancel();
    _scroll.dispose();
    _currentPage.dispose();
    super.dispose();
  }

  void _computeFootnoteFlags() {
    _isFirstFootnote = List.generate(
      book.blocks.length,
      (i) => book.blocks[i].type == BookBlockType.footnote && (i == 0 || book.blocks[i - 1].type != BookBlockType.footnote),
    );
  }

  // ------------------------------------------------------------- position tracking
  GlobalKey _keyFor(int i) => _keys.putIfAbsent(i, () => GlobalKey());

  void _onScroll() {
    if (_jumping) return;
    if (_throttle?.isActive ?? false) return;
    _throttle = Timer(const Duration(milliseconds: 120), _updateActiveFromViewport);
  }

  /// Finds the first block whose bottom edge is below the top of the viewport.
  void _updateActiveFromViewport() {
    if (!mounted) return;
    final vp = _viewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (vp == null || !vp.hasSize) return;
    final vpTop = vp.localToGlobal(Offset.zero).dy;
    final indices = _mounted.toList()..sort();
    for (final i in indices) {
      final box = _keys[i]?.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final top = box.localToGlobal(Offset.zero).dy - vpTop;
      if (top + box.size.height > 24) {
        _setActive(i);
        return;
      }
    }
  }

  void _setActive(int i) {
    if (book.blocks.isEmpty) return;
    _activeIndex = i.clamp(0, book.blocks.length - 1);
    final page = book.blocks[_activeIndex].page;
    if (_currentPage.value != page) _currentPage.value = page;
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 800), _savePositionNow);
  }

  void _savePositionNow() {
    if (book.blocks.isEmpty) return;
    final b = book.blocks[_activeIndex];
    widget.storage.saveLastPosition(book.bookId, b.id, b.page);
  }

  // ------------------------------------------------------------------ navigation
  double _estimate(int i) =>
      _index.estimatedOffset(i, width: _contentWidth, fontSize: _prefs.fontSize, lineHeight: _prefs.lineHeight);

  /// Scrolls so block [target] is at the top.
  /// - If it is already built: Scrollable.ensureVisible.
  /// - If it is far away: jump to an estimated offset, then correct using the
  ///   blocks that are actually built, until the target is built.
  Future<void> _jumpToIndex(int target, {bool animate = true, bool highlight = true}) async {
    if (book.blocks.isEmpty || !mounted) return;
    target = target.clamp(0, book.blocks.length - 1);
    _jumping = true;
    try {
      for (var attempt = 0; attempt < 30; attempt++) {
        final ctx = _keys[target]?.currentContext;
        if (ctx != null && _mounted.contains(target)) {
          await Scrollable.ensureVisible(
            ctx,
            alignment: 0.0,
            duration: animate ? const Duration(milliseconds: 280) : Duration.zero,
            curve: Curves.easeOutCubic,
          );
          break;
        }
        if (!_scroll.hasClients) {
          await WidgetsBinding.instance.endOfFrame;
          continue;
        }
        final pos = _scroll.position;
        final built = _mounted.toList()..sort();
        double next;
        if (attempt == 0 || built.isEmpty) {
          next = _estimate(target);
        } else if (target < built.first) {
          next = pos.pixels - (_estimate(built.first) - _estimate(target)) - 40;
        } else {
          next = pos.pixels + (_estimate(target) - _estimate(built.last)) + 40;
        }
        next = next.clamp(pos.minScrollExtent, pos.maxScrollExtent).toDouble();
        if ((next - pos.pixels).abs() < 1) {
          // At the current scroll extent: move a screen so the list builds more items.
          final step = pos.viewportDimension * (target < (built.isEmpty ? 0 : built.first) ? -1 : 1);
          next = (pos.pixels + step).clamp(pos.minScrollExtent, pos.maxScrollExtent).toDouble();
        }
        _scroll.jumpTo(next);
        await WidgetsBinding.instance.endOfFrame;
      }
    } finally {
      _jumping = false;
    }
    if (!mounted) return;
    _setActive(target);
    if (highlight) {
      setState(() => _highlightIndex = target);
      _highlightTimer?.cancel();
      _highlightTimer = Timer(const Duration(milliseconds: 1400), () {
        if (mounted) setState(() => _highlightIndex = null);
      });
    }
  }

  Future<void> _openJumpDialog() async {
    final page = await showJumpToPageDialog(_ctx, currentPage: _currentPage.value, minPage: 1, maxPage: book.totalPages);
    if (page == null) return;
    final idx = _index.indexForPage(page);
    if (idx == null) return;
    if (book.blocks[idx].page != page) {
      _toast('الصفحة $page بلا نص (فارغة أو صورة) — انتقلنا إلى صفحة ${book.blocks[idx].page}');
    }
    await _jumpToIndex(idx);
  }

  // ------------------------------------------------------------------ checkpoints
  Future<void> _addCheckpoint({int? atIndex}) async {
    if (book.blocks.isEmpty) return;
    final i = atIndex ?? _activeIndex;
    final block = book.blocks[i];
    final input = await showAddCheckpointDialog(_ctx, page: block.page);
    if (input == null) return;
    final cp = ReadingCheckpoint(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      bookId: book.bookId,
      blockId: block.id,
      page: block.page,
      label: input.label,
      note: input.note,
      createdAt: DateTime.now(),
    );
    setState(() => _checkpoints.add(cp));
    await widget.storage.saveCheckpoints(book.bookId, _checkpoints);
    _toast('تم حفظ العلامة – صفحة ${block.page}');
  }

  String _snippetFor(ReadingCheckpoint c) {
    final i = _index.indexByBlockId[c.blockId];
    if (i == null) return 'صفحة ${c.page}';
    final t = book.blocks[i].text;
    return t.length > 70 ? '${t.substring(0, 70)}…' : t;
  }

  Future<void> _openCheckpoints() async {
    final chosen = await showCheckpointsSheet(
      _ctx,
      checkpoints: _checkpoints,
      snippetFor: _snippetFor,
      onDelete: (c) async {
        setState(() => _checkpoints.removeWhere((x) => x.id == c.id));
        await widget.storage.saveCheckpoints(book.bookId, _checkpoints);
      },
    );
    if (chosen == null) return;
    final idx = _index.indexByBlockId[chosen.blockId] ?? _index.indexForPage(chosen.page);
    if (idx != null) await _jumpToIndex(idx);
  }

  // ------------------------------------------------------------------ other actions
  Future<void> _openSearch() async {
    final hit = await showSearchSheet(_ctx, book: book);
    if (hit == null) return;
    await _jumpToIndex(hit.blockIndex);
  }

  void _openOriginalPage([int? page]) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: OriginalPageViewer(book: book, initialPage: page ?? _currentPage.value),
      ),
    ));
  }

  /// Long-press on a block (optionally at a character): verify / correct it.
  Future<void> _blockActions(int i, [int? offset]) async {
    final b = book.blocks[i];
    if (b.type == BookBlockType.pageMarker) return;
    final r = await showVerifySheet(_ctx,
        block: b, charOffset: offset, source: _pageSource, checker: _checker, ocrLang: book.ocrLang ?? 'ara+eng');
    if (r == null || !mounted) return;
    switch (r.kind) {
      case VerifyKind.updateBlock:
        book.blocks[i] = r.block!;
        if (r.confirmWord != null && r.confirmWord!.isNotEmpty) book.confirmedWords.add(r.confirmWord!);
        await _afterEdit(r.message ?? 'تم ✓');
      case VerifyKind.replace:
        book.blocks[i] = b.copyWith(text: r.text, edited: true, lowConfidence: false);
        await _afterEdit('تم حفظ التصحيح ✓');
        setState(() => _highlightIndex = i);
        _highlightTimer?.cancel();
        _highlightTimer = Timer(const Duration(milliseconds: 1400), () {
          if (mounted) setState(() => _highlightIndex = null);
        });
      case VerifyKind.changeType:
        book.blocks[i] = b.copyWith(type: r.type, edited: true);
        await _afterEdit(r.type == BookBlockType.heading ? 'صارت عنواناً' : 'صارت فقرة عادية ✓');
      case VerifyKind.recheckPage:
        await _recheckPage(b.page);
      case VerifyKind.original:
        _openOriginalPage(b.page);
      case VerifyKind.copy:
        await Clipboard.setData(ClipboardData(text: b.text));
        _toast('تم نسخ النص');
      case VerifyKind.bookmark:
        await _addCheckpoint(atIndex: i);
    }
  }

  Future<void> _afterEdit(String? message) async {
    setState(() {
      _index = PageIndex(book);
      _computeFootnoteFlags();
      _suspCache.clear();
      _activeIndex = _activeIndex.clamp(0, book.blocks.length - 1);
    });
    try {
      await widget.onSave?.call(book);
      if (message != null) _toast(message);
    } catch (e) {
      _toast('تعذر حفظ التصحيح: $e');
    }
  }

  /// Re-reads a page at higher resolution and, following the rules, proposes
  /// changes for suspicious words only. Nothing changes without approval.
  Future<void> _recheckPage(int page) async {
    final src = _pageSource;
    if (src == null) return;
    if (book.blocks.any((b) => b.page == page && b.source != null)) {
      await _runDeepCheck([page]);
      return;
    }
    final nav = Navigator.of(_ctx, rootNavigator: true);
    showDialog<void>(
      context: _ctx,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(children: [
            const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
            const SizedBox(width: 16),
            Expanded(child: Text('أدقّق الصفحة $page بدقة أعلى…')),
          ]),
        ),
      ),
    );
    final lang = book.ocrLang ?? 'ara+eng';
    final hasPositions = book.blocks.any((b) => b.page == page && b.source != null);
    List<WordChange>? changes;
    List<BookBlock>? fullPage;
    try {
      final checker = _checker ?? WordChecker(await ArabicDictionary.load(), book);
      _checker ??= checker;
      final fresh = await Rereader.rereadPage(src, page, lang: lang);
      if (hasPositions) {
        changes = planPageMerge(book, page, fresh, checker);
      } else {
        fullPage = await Rereader.blocksForPage(book, fresh);
      }
    } catch (e) {
      nav.pop();
      _toast('تعذر التدقيق: $e');
      return;
    }
    nav.pop();
    if (!mounted) return;

    if (changes != null) {
      if (changes.isEmpty) {
        _toast('دققت الصفحة $page: لا توجد كلمات تحتاج تغيير ✓');
        return;
      }
      final apply = await showDialog<bool>(
        context: _ctx,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: Text('تصحيحات مقترحة – صفحة $page'),
            content: SizedBox(
              width: double.maxFinite,
              child: ListView(
                shrinkWrap: true,
                children: [
                  const Text('تتغير الكلمات المشكوك فيها فقط. أزل العلامة عن أي كلمة لا تريد تغييرها.',
                      style: TextStyle(fontSize: 13)),
                  const SizedBox(height: 8),
                  for (final c in changes!)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: c.accepted,
                      onChanged: (v) => setLocal(() => c.accepted = v ?? false),
                      title: Text('${c.token.text}  ←  ${c.newWord}', style: const TextStyle(fontSize: 18)),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('طبّق المختار')),
            ],
          ),
        ),
      );
      if (apply != true || !mounted) return;
      final n = changes.where((c) => c.accepted).length;
      applyChanges(book, changes);
      await _afterEdit('تم تصحيح $n كلمة في الصفحة $page ✓');
      return;
    }

    // Pages without word positions (text taken from the PDF itself): whole-page
    // replacement, clearly asked first.
    final fresh = fullPage!;
    if (fresh.isEmpty) {
      _toast('لم يُقرأ أي نص من الصفحة $page');
      return;
    }
    final ok = await showDialog<bool>(
      context: _ctx,
      builder: (ctx) => AlertDialog(
        title: Text('القراءة الجديدة للصفحة $page'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Text(
              'هذه الصفحة بلا مواقع كلمات، فلا يمكن تغيير المشكوك فيه فقط. هذه القراءة الجديدة كاملة:\n\n'
              '${fresh.map((b) => b.text).join('\n\n')}',
              style: const TextStyle(height: 1.7),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إبقاء القديمة')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('استبدال الصفحة')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final blocks = book.blocks;
    blocks.removeWhere((b) => b.page == page && b.type != BookBlockType.pageMarker);
    var at = blocks.indexWhere((b) => b.page == page && b.type == BookBlockType.pageMarker);
    if (at >= 0) {
      at += 1;
    } else {
      at = blocks.indexWhere((b) => b.page > page);
      if (at < 0) at = blocks.length;
    }
    blocks.insertAll(at, fresh);
    await _afterEdit('تم تحديث الصفحة $page ✓');
    final idx = _index.indexForPage(page);
    if (idx != null) await _jumpToIndex(idx);
  }

  /// Rule 8: reads each page several times, votes on every word, saves the
  /// confidences, then proposes the corrections (nothing changes unapproved).
  Future<void> _runDeepCheck(List<int> pages) async {
    final src = _pageSource;
    if (src == null || pages.isEmpty) return;
    final lang = book.ocrLang ?? 'ara+eng';
    final msg = ValueNotifier<String>('أبدأ…');
    var cancelled = false;
    final nav = Navigator.of(_ctx, rootNavigator: true);
    showDialog<void>(
      context: _ctx,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text('فحص عميق – مقارنة ${deepPasses.length} قراءات'),
          content: ValueListenableBuilder<String>(
            valueListenable: msg,
            builder: (_, m, __) => Row(children: [
              const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
              const SizedBox(width: 16),
              Expanded(child: Text(m)),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () {
                cancelled = true;
                msg.value = 'أوقف بعد الصفحة الحالية…';
              },
              child: const Text('إيقاف'),
            ),
          ],
        ),
      ),
    );
    final all = <WordChange>[];
    var uncertain = 0, solid = 0, done = 0;
    final started = DateTime.now();
    String? error;
    try {
      final checker = _checker ?? WordChecker(await ArabicDictionary.load(), book);
      _checker ??= checker;
      for (final p in pages) {
        if (cancelled) break;
        final r = await deepCheckPage(book, p, src, checker, lang: lang, onPass: (k, n) {
          if (cancelled) return;
          var eta = '';
          if (done > 0) {
            final per = DateTime.now().difference(started).inSeconds / done;
            final left = (per * (pages.length - done)).round();
            eta = '\nالمتبقي تقريباً: ${left ~/ 60} د ${left % 60} ث';
          }
          msg.value = 'صفحة $p (${done + 1} من ${pages.length})\nالقراءة $k من $n$eta';
        });
        all.addAll(r.changes);
        uncertain += r.uncertain;
        solid += r.solid;
        done++;
      }
    } catch (e) {
      error = '$e';
    }
    nav.pop();
    msg.dispose();
    if (!mounted) return;
    await _afterEdit(null); // saves the new confidences (text unchanged)
    final summary = 'فحصت $done صفحة: $solid كلمة مؤكدة، ${all.length} تصحيح مقترح، $uncertain تحتاج مراجعتك (تحتها خط).'
        '${error != null ? '\nتوقف بسبب: $error' : ''}';
    if (all.isEmpty) {
      await showDialog<void>(
        context: _ctx,
        builder: (ctx) => AlertDialog(
          title: const Text('نتيجة الفحص العميق'),
          content: Text(summary),
          actions: [
            if (uncertain > 0)
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  _openReview();
                },
                child: const Text('راجع المشكوك فيه'),
              ),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('حسناً')),
          ],
        ),
      );
      return;
    }
    final apply = await showDialog<bool>(
      context: _ctx,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('تصحيحات اتفقت عليها أغلب القراءات'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                Text(summary, style: const TextStyle(fontSize: 13)),
                const SizedBox(height: 8),
                for (final c in all)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: c.accepted,
                    onChanged: (v) => setLocal(() => c.accepted = v ?? false),
                    title: Text('${c.token.text}  ←  ${c.newWord}', style: const TextStyle(fontSize: 18)),
                    subtitle: Text('صفحة ${book.blocks[c.blockIndex].page}'),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('طبّق المختار')),
          ],
        ),
      ),
    );
    if (apply != true || !mounted) return;
    final n = all.where((c) => c.accepted).length;
    applyChanges(book, all);
    await _afterEdit('تم تصحيح $n كلمة ✓');
  }

  /// Asks which pages to deep-check.
  Future<void> _askDeepCheck() async {
    if (_pageSource == null) {
      _toast('الفحص العميق يحتاج الكتاب الأصلي (الكتب المحوّلة داخل التطبيق)');
      return;
    }
    final from = TextEditingController(text: '${_currentPage.value}');
    final to = TextEditingController(text: '${math.min(_currentPage.value + 9, book.totalPages)}');
    final ok = await showDialog<bool>(
      context: _ctx,
      builder: (ctx) => AlertDialog(
        title: const Text('فحص عميق'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('تُقرأ كل صفحة ${deepPasses.length} مرات بطرق مختلفة وتُقارن الكلمات بينها. '
                'يستغرق تقريباً ١٠–٢٠ ثانية للصفحة.'),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: from,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'من صفحة', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: to,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'إلى صفحة', border: OutlineInputBorder()),
                ),
              ),
            ]),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ابدأ')),
        ],
      ),
    );
    final a = int.tryParse(toWesternDigits(from.text.trim())) ?? 1;
    final b = int.tryParse(toWesternDigits(to.text.trim())) ?? a;
    from.dispose();
    to.dispose();
    if (ok != true) return;
    final pages = [
      for (final p in _index.availablePages)
        if (p >= math.min(a, b) && p <= math.max(a, b) && book.blocks.any((x) => x.page == p && x.source != null)) p,
    ];
    if (pages.isEmpty) {
      _toast('لا توجد صفحات قابلة للفحص في هذا النطاق');
      return;
    }
    await _runDeepCheck(pages);
  }

  /// List of all suspicious words; tapping one opens it for checking.
  Future<void> _openReview() async {
    final checker = _checker;
    if (checker == null) {
      _toast('القاموس يُحمَّل… حاول بعد ثوانٍ');
      return;
    }
    final items = <(int, WordToken)>[];
    for (var i = 0; i < book.blocks.length && items.length < 500; i++) {
      final b = book.blocks[i];
      if (b.type == BookBlockType.pageMarker || (b.edited && b.lineRanges() == null)) continue;
      for (final t in tokenize(b)) {
        if (checker.isSuspicious(t.text, t.conf)) items.add((i, t));
      }
    }
    if (!mounted) return;
    final chosen = await showModalBottomSheet<(int, WordToken)>(
      context: _ctx,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.sizeOf(ctx).height * 0.75,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                items.isEmpty ? 'لا توجد كلمات مشكوك فيها ✓' : 'كلمات مشكوك فيها: ${items.length}${items.length >= 500 ? '+' : ''}',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                itemCount: items.length,
                itemBuilder: (ctx, k) {
                  final (i, t) = items[k];
                  final sug = checker.suggestions(t.text, max: 2);
                  return ListTile(
                    leading: CircleAvatar(child: Text('${book.blocks[i].page}', style: const TextStyle(fontSize: 12))),
                    title: Text(t.text, style: const TextStyle(fontSize: 18)),
                    subtitle: Text(sug.isEmpty ? 'ثقة القراءة: ${t.conf}%' : 'ربما: ${sug.join(' أو ')}'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => Navigator.pop(ctx, (i, t)),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    final (i, t) = chosen;
    await _jumpToIndex(i);
    if (mounted) await _blockActions(i, t.start);
  }

  /// Rules 6-7: compare Quran passages with the authenticated text and check
  /// the names of Allah. Shows everything first; applies only what is ticked.
  Future<void> _openQuranCheck() async {
    final nav = Navigator.of(_ctx, rootNavigator: true);
    showDialog<void>(
      context: _ctx,
      barrierDismissible: false,
      builder: (ctx) => const PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(children: [
            SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
            SizedBox(width: 16),
            Expanded(child: Text('أقارن الآيات بنص المصحف الموثّق…')),
          ]),
        ),
      ),
    );
    List<VerseMatch> verses;
    List<NameFix> names;
    try {
      final q = await QuranIndex.load();
      final checker = _checker ?? WordChecker(await ArabicDictionary.load(), book);
      _checker ??= checker;
      verses = findVerses(book, q);
      names = findNameFixes(book, checker);
    } catch (e) {
      nav.pop();
      _toast('تعذر التدقيق: $e');
      return;
    }
    nav.pop();
    if (!mounted) return;
    final withErrors = verses.where((v) => v.fixes.isNotEmpty).length;
    if (withErrors == 0 && names.isEmpty && verses.isEmpty) {
      _toast('لم أجد آيات أو أسماء تحتاج تصحيح ✓');
      return;
    }
    var withTashkeel = false;
    final apply = await showModalBottomSheet<bool>(
      context: _ctx,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) {
        final shown = verses.where((v) => v.fixes.isNotEmpty || (withTashkeel && v.tokens.length >= 5)).toList();
        String pageOf(int bi) => 'صفحة ${book.blocks[bi].page}';
        return SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.85,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Text(
                  'وجدت ${verses.length} مقطعاً قرآنياً، فيها أخطاء: $withErrors · أسماء الله تحتاج تصحيح: ${names.length}',
                  style: Theme.of(ctx).textTheme.titleSmall,
                ),
              ),
              SwitchListTile(
                value: withTashkeel,
                onChanged: (v) => setLocal(() => withTashkeel = v),
                title: const Text('اكتب الآيات بالتشكيل الكامل كما في المصحف'),
                subtitle: const Text('بدونه: تُصحَّح الحروف الخطأ فقط.'),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  children: [
                    for (final v in shown)
                      CheckboxListTile(
                        value: v.accepted,
                        onChanged: (x) => setLocal(() => v.accepted = x ?? false),
                        title: Text('${v.label} – ${pageOf(v.blockIndex)}'),
                        subtitle: Text(
                          v.fixes.isEmpty
                              ? 'الحروف سليمة – ستُكتب بالتشكيل'
                              : v.fixes.take(8).map((k) => '${v.tokens[k].text} ← ${v.quranPlain[k]}').join('،  '),
                          style: const TextStyle(fontSize: 16),
                        ),
                      ),
                    if (names.isNotEmpty)
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: Text('أسماء الله', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    for (final n in names)
                      CheckboxListTile(
                        value: n.accepted,
                        onChanged: (x) => setLocal(() => n.accepted = x ?? false),
                        title: Text('${n.token.text} ← ${n.fixed}', style: const TextStyle(fontSize: 18)),
                        subtitle: Text(pageOf(n.blockIndex)),
                      ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    Expanded(
                      child: OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: shown.isEmpty && names.isEmpty
                            ? null
                            : () {
                                for (final v in verses) {
                                  if (!shown.contains(v)) v.accepted = false;
                                }
                                Navigator.pop(ctx, true);
                              },
                        child: const Text('طبّق المختار'),
                      ),
                    ),
                  ]),
                ),
              ),
            ],
          ),
        );
      }),
    );
    if (apply != true || !mounted) return;
    final n = applyQuranFixes(book, verses, names, withTashkeel: withTashkeel);
    await _afterEdit('تم: $n كلمة طابقت نص المصحف ✓');
  }

  void _showRules() {
    showDialog<void>(
      context: _ctx,
      builder: (ctx) => AlertDialog(
        title: const Text('قواعد التدقيق'),
        content: SingleChildScrollView(child: Text(checkingRulesText, style: const TextStyle(height: 1.7))),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('حسناً'))],
      ),
    );
  }

  void _updatePrefs(ReaderPreferences p, {String? message}) {
    final anchor = _activeIndex;
    setState(() => _prefs = p);
    widget.storage.savePreferences(book.bookId, p);
    if (message != null) _toast(message);
    // Keep the same paragraph at the top after the text re-flows.
    WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToIndex(anchor, animate: false, highlight: false));
  }

  void _toast(String msg) {
    if (!mounted) return;
    final m = ScaffoldMessenger.maybeOf(context);
    m?.hideCurrentSnackBar();
    m?.showSnackBar(SnackBar(content: Text(msg), duration: const Duration(milliseconds: 1600)));
  }

  // ------------------------------------------------------------------ UI
  @override
  Widget build(BuildContext context) {
    final palette = ReaderPalette.of(_prefs.themeMode);
    return Theme(
      data: palette.toThemeData(),
      child: Builder(builder: (themed) {
        _themedContext = themed;
        return Scaffold(
          backgroundColor: palette.background,
          appBar: _appBar(palette),
          body: book.blocks.isEmpty
              ? const Center(child: Text('هذا الكتاب لا يحتوي على نصوص'))
              : LayoutBuilder(builder: (ctx, constraints) {
                  _contentWidth = constraints.maxWidth - _hPad * 2;
                  return NotificationListener<ScrollEndNotification>(
                    onNotification: (_) {
                      if (!_jumping) _updateActiveFromViewport();
                      return false;
                    },
                    child: Scrollbar(
                      controller: _scroll,
                      interactive: true,
                      thickness: 6,
                      radius: const Radius.circular(3),
                      child: ListView.builder(
                        key: _viewportKey,
                        controller: _scroll,
                        // Vertical only: text wraps to the width, never scrolls sideways.
                        scrollDirection: Axis.vertical,
                        padding: const EdgeInsets.fromLTRB(_hPad, 12, _hPad, 160),
                        itemCount: book.blocks.length,
                        itemBuilder: (ctx, i) => _TrackedBlock(
                          key: _keyFor(i),
                          index: i,
                          onMount: _mounted.add,
                          onUnmount: _mounted.remove,
                          child: BlockView(
                            block: book.blocks[i],
                            prefs: _prefs,
                            palette: palette,
                            bookRtl: book.isRtl,
                            highlighted: _highlightIndex == i,
                            isFirstFootnote: _isFirstFootnote[i],
                            suspicious: (_checker != null && _prefs.markSuspicious)
                                ? _suspCache.putIfAbsent(i, () => _checker!.suspiciousRanges(book.blocks[i]))
                                : null,
                            onLongPressAt: (offset) => _blockActions(i, offset),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
          bottomNavigationBar: _bottomBar(palette),
        );
      }),
    );
  }

  PreferredSizeWidget _appBar(ReaderPalette palette) {
    return AppBar(
      backgroundColor: palette.bar,
      foregroundColor: palette.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleSpacing: 0,
      title: Text(
        book.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: palette.text),
      ),
      actions: [
        ValueListenableBuilder<int>(
          valueListenable: _currentPage,
          builder: (ctx, page, _) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Tooltip(
              message: 'الانتقال إلى صفحة',
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: _openJumpDialog,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: palette.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text('صـ $page',
                      style: TextStyle(color: palette.accent, fontWeight: FontWeight.bold, fontSize: 14)),
                ),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: 'حفظ علامة',
          icon: const Icon(Icons.bookmark_add_outlined),
          onPressed: () => _addCheckpoint(),
        ),
        IconButton(
          tooltip: 'العلامات المحفوظة',
          icon: Badge(
            isLabelVisible: _checkpoints.isNotEmpty,
            label: Text('${_checkpoints.length}'),
            child: const Icon(Icons.bookmarks_outlined),
          ),
          onPressed: _openCheckpoints,
        ),
        PopupMenuButton<String>(
          tooltip: 'المزيد',
          onSelected: (v) {
            switch (v) {
              case 'orig':
                _openOriginalPage();
                break;
              case 'font':
                final next = _prefs.copyWith(fontIndex: _prefs.fontIndex + 1);
                _updatePrefs(next, message: 'الخط: ${ReaderPreferences.fontLabels[next.fontIndex]}');
                break;
              case 'jump':
                _openJumpDialog();
                break;
              case 'review':
                _openReview();
                break;
              case 'rules':
                _showRules();
                break;
              case 'quran':
                _openQuranCheck();
                break;
              case 'deep':
                _askDeepCheck();
                break;
              case 'mark':
                final next = _prefs.copyWith(markSuspicious: !_prefs.markSuspicious);
                setState(() => _prefs = next);
                widget.storage.savePreferences(book.bookId, next);
                break;
            }
          },
          itemBuilder: (ctx) => [
            const PopupMenuItem(
              value: 'deep',
              child: ListTile(leading: Icon(Icons.fact_check_outlined), title: Text('فحص عميق (مقارنة ٣ قراءات)')),
            ),
            const PopupMenuItem(
              value: 'quran',
              child: ListTile(leading: Icon(Icons.menu_book), title: Text('تدقيق الآيات وأسماء الله')),
            ),
            const PopupMenuItem(
              value: 'review',
              child: ListTile(leading: Icon(Icons.spellcheck), title: Text('مراجعة الكلمات المشكوك فيها')),
            ),
            PopupMenuItem(
              value: 'mark',
              child: ListTile(
                leading: Icon(_prefs.markSuspicious ? Icons.check_box_outlined : Icons.check_box_outline_blank),
                title: const Text('تمييز المشكوك فيه بخط'),
              ),
            ),
            const PopupMenuItem(
              value: 'rules',
              child: ListTile(leading: Icon(Icons.rule), title: Text('قواعد التدقيق')),
            ),
            const PopupMenuItem(
              value: 'orig',
              child: ListTile(leading: Icon(Icons.image_search_outlined), title: Text('الصفحة الأصلية (المسح)')),
            ),
            PopupMenuItem(
              value: 'font',
              child: ListTile(
                leading: const Icon(Icons.font_download_outlined),
                title: Text('الخط: ${ReaderPreferences.fontLabels[_prefs.fontIndex]}'),
              ),
            ),
            const PopupMenuItem(
              value: 'jump',
              child: ListTile(leading: Icon(Icons.numbers), title: Text('الانتقال إلى صفحة')),
            ),
          ],
        ),
      ],
    );
  }

  Widget _bottomBar(ReaderPalette palette) {
    final canSmaller = _prefs.fontSize > ReaderPreferences.minFontSize;
    final canBigger = _prefs.fontSize < ReaderPreferences.maxFontSize;
    final themeIcon = switch (_prefs.themeMode) {
      ReaderThemeMode.light => Icons.light_mode_outlined,
      ReaderThemeMode.sepia => Icons.menu_book_outlined,
      ReaderThemeMode.dark => Icons.dark_mode_outlined,
    };
    TextStyle aStyle(double size, bool enabled) => TextStyle(
          fontSize: size,
          fontWeight: FontWeight.bold,
          color: enabled ? palette.text : palette.secondary.withValues(alpha: 0.4),
        );

    return Material(
      color: palette.bar,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 56,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              IconButton(
                tooltip: 'تصغير الخط',
                onPressed: canSmaller ? () => _updatePrefs(_prefs.copyWith(fontSize: _prefs.fontSize - 2)) : null,
                icon: Text('A-', style: aStyle(15, canSmaller)),
              ),
              Text('${_prefs.fontSize.round()}', style: TextStyle(color: palette.secondary, fontSize: 14)),
              IconButton(
                tooltip: 'تكبير الخط',
                onPressed: canBigger ? () => _updatePrefs(_prefs.copyWith(fontSize: _prefs.fontSize + 2)) : null,
                icon: Text('A+', style: aStyle(20, canBigger)),
              ),
              IconButton(
                tooltip: 'تباعد الأسطر',
                icon: Icon(Icons.format_line_spacing, color: palette.text),
                onPressed: () {
                  const hs = ReaderPreferences.lineHeights;
                  final cur = hs.indexWhere((h) => (h - _prefs.lineHeight).abs() < 0.01);
                  final next = hs[(cur + 1) % hs.length];
                  _updatePrefs(_prefs.copyWith(lineHeight: next), message: 'تباعد الأسطر: $next');
                },
              ),
              IconButton(
                tooltip: 'السمة',
                icon: Icon(themeIcon, color: palette.text),
                onPressed: () {
                  final next = _prefs.copyWith(themeIndex: _prefs.themeIndex + 1);
                  setState(() => _prefs = next);
                  widget.storage.savePreferences(book.bookId, next);
                  _toast('السمة: ${ReaderPalette.label(next.themeMode)}');
                },
              ),
              IconButton(
                tooltip: 'بحث',
                icon: Icon(Icons.search, color: palette.text),
                onPressed: _openSearch,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Registers itself while built so the reader knows which blocks exist in
/// the tree (for page tracking and for jump corrections).
class _TrackedBlock extends StatefulWidget {
  final int index;
  final void Function(int) onMount;
  final void Function(int) onUnmount;
  final Widget child;

  const _TrackedBlock({
    super.key,
    required this.index,
    required this.onMount,
    required this.onUnmount,
    required this.child,
  });

  @override
  State<_TrackedBlock> createState() => _TrackedBlockState();
}

class _TrackedBlockState extends State<_TrackedBlock> {
  @override
  void initState() {
    super.initState();
    widget.onMount(widget.index);
  }

  @override
  void didUpdateWidget(covariant _TrackedBlock old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      old.onUnmount(old.index);
      widget.onMount(widget.index);
    }
  }

  @override
  void dispose() {
    widget.onUnmount(widget.index);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
