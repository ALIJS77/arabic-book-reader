import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/book_models.dart';
import '../services/page_index.dart';
import '../services/page_source.dart';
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
        block: b, charOffset: offset, source: _pageSource, ocrLang: book.ocrLang ?? 'ara+eng');
    if (r == null || !mounted) return;
    switch (r.kind) {
      case VerifyKind.replace:
        book.blocks[i] = b.copyWith(text: r.text, source: r.source, edited: true, lowConfidence: false);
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

  Future<void> _afterEdit(String message) async {
    setState(() {
      _index = PageIndex(book);
      _computeFootnoteFlags();
      _activeIndex = _activeIndex.clamp(0, book.blocks.length - 1);
    });
    try {
      await widget.onSave?.call(book);
      _toast(message);
    } catch (e) {
      _toast('تعذر حفظ التصحيح: $e');
    }
  }

  /// Re-reads a whole page at higher resolution, previews it, then replaces it.
  Future<void> _recheckPage(int page) async {
    final src = _pageSource;
    if (src == null) return;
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
            Expanded(child: Text('جارٍ إعادة قراءة الصفحة $page بدقة أعلى…')),
          ]),
        ),
      ),
    );
    List<BookBlock> fresh;
    try {
      final ocr = await Rereader.rereadPage(src, page, lang: book.ocrLang ?? 'ara+eng');
      fresh = await Rereader.blocksForPage(book, ocr);
    } catch (e) {
      nav.pop();
      _toast('تعذرت إعادة القراءة: $e');
      return;
    }
    nav.pop();
    if (!mounted) return;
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
            child: Text(fresh.map((b) => b.text).join('\n\n'), style: const TextStyle(height: 1.7)),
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
    blocks.insertAll(at, fresh.map((b) => b.copyWith(edited: true)));
    await _afterEdit('تم تحديث الصفحة $page ✓');
    final idx = _index.indexForPage(page);
    if (idx != null) await _jumpToIndex(idx);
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
            }
          },
          itemBuilder: (ctx) => [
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
