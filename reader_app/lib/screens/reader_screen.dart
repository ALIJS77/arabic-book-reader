import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../core/library.dart';
import '../core/models.dart';
import '../core/scan.dart';
import '../core/search.dart';
import '../core/settings.dart';
import '../widgets/page_image.dart';
import '../widgets/paragraph_text.dart';
import '../widgets/scan_view.dart';
import '../widgets/sheets.dart';

const _ar = TextStyle(fontFamily: 'Amiri');

class ReaderScreen extends StatefulWidget {
  final Book book;
  const ReaderScreen({super.key, required this.book});

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  List<PageResult>? _pages;
  Progress? _progress;
  String? _error;
  late Settings _settings;
  Library? _library;
  double _fontSize = 22;
  double _lineHeight = 2.0;
  ReaderTheme _theme = ReaderTheme.light;
  final _scroll = ItemScrollController();
  final _positions = ItemPositionsListener.create();
  int _currentPage = 0;
  Timer? _saveTimer;
  SearchHit? _highlight;
  ScanStore? _scan;
  bool _ocrMode = false;
  bool _ocrAllRunning = false;

  // pinch-to-zoom of the text size (two fingers)
  final Map<int, Offset> _pointers = {};
  double? _pinchStartDistance;
  double _pinchStartSize = 22;

  @override
  void initState() {
    super.initState();
    _positions.itemPositions.addListener(_onScroll);
    _init();
  }

  Future<void> _init() async {
    try {
      _settings = await Settings.load();
      _library = await Library.open();
      setState(() {
        _fontSize = _settings.fontSize(widget.book.id);
        _lineHeight = _settings.lineHeight;
        _theme = _settings.theme;
        _currentPage = _settings.lastPage(widget.book.id);
      });
      _scan = ScanStore.of(_library!.dir.path, widget.book.id, _library!.pdfPath(widget.book.id));
      final pages = await _library!.load(widget.book, (p) => mounted ? setState(() => _progress = p) : null);
      if (!mounted) return;
      setState(() => _pages = pages);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _positions.itemPositions.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    final vis = _positions.itemPositions.value.where((p) => p.itemTrailingEdge > 0.05);
    if (vis.isEmpty) return;
    final top = vis.map((p) => p.index).reduce((a, b) => a < b ? a : b);
    if (top != _currentPage) {
      setState(() => _currentPage = top);
      _saveTimer?.cancel();
      _saveTimer = Timer(const Duration(milliseconds: 600), () => _settings.setLastPage(widget.book.id, top));
    }
  }

  void _setFontSize(double v, {bool save = true}) {
    setState(() => _fontSize = v.clamp(Settings.minFont, Settings.maxFont).roundToDouble());
    if (save) _settings.setFontSize(widget.book.id, _fontSize);
  }

  void _jumpTo(int index) {
    final pages = _pages;
    if (pages == null || pages.isEmpty) return;
    _scroll.jumpTo(index: index.clamp(0, pages.length - 1));
  }

  // ---------------------------------------------------------------- pinch
  void _down(PointerDownEvent e) {
    _pointers[e.pointer] = e.position;
    if (_pointers.length == 2) {
      final p = _pointers.values.toList();
      _pinchStartDistance = (p[0] - p[1]).distance;
      _pinchStartSize = _fontSize;
    }
  }

  void _move(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.position;
    if (_pointers.length == 2 && _pinchStartDistance != null && _pinchStartDistance! > 20) {
      final p = _pointers.values.toList();
      final ratio = (p[0] - p[1]).distance / _pinchStartDistance!;
      _setFontSize(_pinchStartSize * ratio, save: false);
    }
  }

  void _up(PointerEvent e) {
    _pointers.remove(e.pointer);
    if (_pointers.length < 2 && _pinchStartDistance != null) {
      _pinchStartDistance = null;
      _settings.setFontSize(widget.book.id, _fontSize);
    }
  }

  // ---------------------------------------------------------------- UI
  @override
  Widget build(BuildContext context) {
    final c = ReaderColors.of(_theme);
    final pages = _pages;
    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.card,
        foregroundColor: c.text,
        title: Text(widget.book.title, style: _ar.copyWith(fontSize: 18), overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(tooltip: 'تصغير الخط', icon: const Icon(Icons.text_decrease), onPressed: () => _setFontSize(_fontSize - 2)),
          IconButton(tooltip: 'تكبير الخط', icon: const Icon(Icons.text_increase), onPressed: () => _setFontSize(_fontSize + 2)),
          IconButton(tooltip: 'بحث', icon: const Icon(Icons.search), onPressed: pages == null ? null : _openSearch),
          if (pages != null && pages.any((p) => p.state == PageState.originalImage))
            IconButton(
              tooltip: _ocrMode ? 'عرض القصاصات (مطابقة للأصل)' : 'عرض نص OCR (غير موثّق)',
              icon: Icon(_ocrMode ? Icons.content_cut : Icons.document_scanner_outlined),
              onPressed: () => setState(() => _ocrMode = !_ocrMode),
            ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'text') _openTextSettings();
              if (v == 'jump') _openJump();
              if (v == 'original') _openOriginal(_currentPage + 1);
              if (v == 'ocrAll') _ocrAll();
            },
            itemBuilder: (_) => [
              if (pages != null && pages.any((p) => p.state == PageState.originalImage))
                const PopupMenuItem(value: 'ocrAll', child: Text('قراءة كل الصفحات المصوّرة بـ OCR', style: _ar)),
              const PopupMenuItem(value: 'text', child: Text('حجم الخط والمظهر', style: _ar)),
              const PopupMenuItem(value: 'jump', child: Text('انتقال إلى صفحة', style: _ar)),
              const PopupMenuItem(value: 'original', child: Text('الصفحة الأصلية', style: _ar)),
            ],
          ),
        ],
      ),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: _ar.copyWith(color: c.text))))
          : pages == null
              ? _loading(c)
              : Listener(
                  onPointerDown: _down,
                  onPointerMove: _move,
                  onPointerUp: _up,
                  onPointerCancel: _up,
                  child: SelectionArea(
                    child: ScrollablePositionedList.builder(
                      itemCount: pages.length,
                      initialScrollIndex: _currentPage.clamp(0, pages.length - 1),
                      itemScrollController: _scroll,
                      itemPositionsListener: _positions,
                      padding: const EdgeInsets.only(bottom: 48),
                      itemBuilder: (context, i) => _page(pages[i], c),
                    ),
                  ),
                ),
      bottomNavigationBar: pages == null
          ? null
          : Container(
              color: c.card,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: SafeArea(
                top: false,
                child: Text(
                  'صفحة ${_currentPage + 1} من ${pages.length}   •   حجم الخط ${_fontSize.round()}',
                  textAlign: TextAlign.center,
                  style: _ar.copyWith(color: c.muted, fontSize: 14),
                ),
              ),
            ),
    );
  }

  Widget _loading(ReaderColors c) {
    final p = _progress;
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        CircularProgressIndicator(value: p == null || p.total == 0 ? null : p.done / p.total),
        const SizedBox(height: 16),
        Text(p == null ? 'جارٍ الفتح…' : 'قراءة الصفحات ${p.done} / ${p.total}', style: _ar.copyWith(color: c.text)),
      ]),
    );
  }

  Widget _page(PageResult p, ReaderColors c) {
    final pdfPath = _library!.pdfPath(widget.book.id);
    final (icon, color) = switch (p.state) {
      PageState.exact => (Icons.verified_outlined, Colors.green),
      PageState.exactWithNotes => (Icons.verified_outlined, Colors.teal),
      PageState.originalImage => (Icons.image_outlined, Colors.orange),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SelectionContainer.disabled(
            child: Row(children: [
              Expanded(child: Divider(color: c.muted.withValues(alpha: 0.4))),
              const SizedBox(width: 8),
              Text('صفحة ${p.page}', style: _ar.copyWith(color: c.muted, fontSize: 14)),
              const SizedBox(width: 4),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: stateTitle(p.state),
                icon: Icon(icon, color: color, size: 20),
                onPressed: () => showPageStateSheet(context, p),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'الصفحة الأصلية',
                icon: Icon(Icons.picture_as_pdf_outlined, color: c.muted, size: 20),
                onPressed: () => _openOriginal(p.page),
              ),
              const SizedBox(width: 8),
              Expanded(child: Divider(color: c.muted.withValues(alpha: 0.4))),
            ]),
          ),
          if (p.state == PageState.originalImage) ...[
            SelectionContainer.disabled(
              child: Text(
                _ocrMode
                    ? 'صفحة مصوّرة، معروضة بنص OCR غير موثّق.'
                    : 'صفحة مصوّرة: الكلمات مقصوصة من صورة الصفحة نفسها، فهي مطابقة للأصل وتتكبّر مع الخط.',
                style: _ar.copyWith(color: _ocrMode ? Colors.orange.shade800 : c.muted, fontSize: 13),
              ),
            ),
            const SizedBox(height: 8),
            SelectionContainer.disabled(
              child: ScanPageView(
                store: _scan!,
                pdfPath: pdfPath,
                pageNumber: p.page,
                fontSize: _fontSize,
                lineHeight: _lineHeight,
                colors: c,
                ocrMode: _ocrMode,
              ),
            ),
          ] else
            for (var k = 0; k < p.paragraphs.length; k++)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: ParagraphText(
                  paragraph: p.paragraphs[k],
                  fontSize: _fontSize,
                  lineHeight: _lineHeight,
                  colors: c,
                  highlight: (_highlight != null && _highlight!.pageIndex == p.page - 1 && _highlight!.paragraphIndex == k)
                      ? (_highlight!.wordStart, _highlight!.wordEnd)
                      : null,
                  onVerseTap: (v) => showVerseSheet(context, v),
                ),
              ),
        ],
      ),
    );
  }

  Future<void> _ocrAll() async {
    final pages = _pages;
    final scan = _scan;
    if (pages == null || scan == null || _ocrAllRunning) return;
    final todo = [for (final p in pages) if (p.state == PageState.originalImage && !scan.hasOcr(p.page)) p.page];
    if (todo.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('كل الصفحات المصوّرة مقروءة بـ OCR', style: _ar)));
      return;
    }
    final progress = ValueNotifier<int>(0);
    var cancelled = false;
    _ocrAllRunning = true;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('قراءة OCR', style: _ar),
        content: ValueListenableBuilder<int>(
          valueListenable: progress,
          builder: (_, d, _) => Column(mainAxisSize: MainAxisSize.min, children: [
            LinearProgressIndicator(value: d / todo.length),
            const SizedBox(height: 12),
            Text('صفحة $d من ${todo.length}\nتقدر توقفها وتكمل بعدين من نفس المكان.', style: _ar),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () {
              cancelled = true;
              Navigator.pop(ctx);
            },
            child: const Text('إيقاف', style: _ar),
          ),
        ],
      ),
    );
    String? error;
    for (final n in todo) {
      if (cancelled || !mounted) break;
      try {
        await scan.ocr(n);
      } catch (e) {
        error = '$e';
        break;
      }
      progress.value++;
    }
    _ocrAllRunning = false;
    if (!mounted) return;
    if (!cancelled) Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(error ?? 'انتهت قراءة ${progress.value} صفحة. اضغط زر OCR في الأعلى لعرض النص.', style: _ar)));
  }

  void _openOriginal(int page) {
    final pages = _pages;
    if (pages == null) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => OriginalPageScreen(pdfPath: _library!.pdfPath(widget.book.id), pageNumber: page, pageCount: pages.length),
    ));
  }

  void _openTextSettings() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(builder: (context, setSheet) {
        void update(VoidCallback f) {
          setState(f);
          setSheet(() {});
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('حجم الخط: ${_fontSize.round()}', style: _ar.copyWith(fontSize: 16)),
            Slider(
              min: Settings.minFont,
              max: Settings.maxFont,
              divisions: (Settings.maxFont - Settings.minFont).round(),
              value: _fontSize,
              onChanged: (v) => update(() => _setFontSize(v, save: false)),
              onChangeEnd: (v) => _settings.setFontSize(widget.book.id, _fontSize),
            ),
            Text('تباعد الأسطر: ${_lineHeight.toStringAsFixed(1)}', style: _ar.copyWith(fontSize: 16)),
            Slider(
              min: 1.4,
              max: 2.8,
              divisions: 14,
              value: _lineHeight,
              onChanged: (v) => update(() => _lineHeight = v),
              onChangeEnd: (v) => _settings.lineHeight = v,
            ),
            const SizedBox(height: 8),
            SegmentedButton<ReaderTheme>(
              segments: const [
                ButtonSegment(value: ReaderTheme.light, label: Text('فاتح', style: _ar)),
                ButtonSegment(value: ReaderTheme.sepia, label: Text('ورقي', style: _ar)),
                ButtonSegment(value: ReaderTheme.dark, label: Text('داكن', style: _ar)),
              ],
              selected: {_theme},
              onSelectionChanged: (s) => update(() {
                _theme = s.first;
                _settings.theme = _theme;
              }),
            ),
            const SizedBox(height: 8),
            Text('تلميح: كبّر الخط أو صغّره بإصبعين على النص.', style: _ar.copyWith(color: Colors.grey)),
          ]),
        );
      }),
    );
  }

  void _openJump() {
    final pages = _pages;
    if (pages == null) return;
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('انتقال إلى صفحة', style: _ar),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(hintText: '1 – ${pages.length}'),
          onSubmitted: (_) => Navigator.pop(context, true),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء', style: _ar)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('انتقال', style: _ar)),
        ],
      ),
    ).then((ok) {
      final n = int.tryParse(ctrl.text);
      if (ok == true && n != null) _jumpTo(n - 1);
    });
  }

  Future<void> _openSearch() async {
    final hit = await Navigator.of(context).push<SearchHit>(MaterialPageRoute(builder: (_) => _SearchScreen(pages: _pages!)));
    if (hit == null) return;
    setState(() => _highlight = hit);
    _jumpTo(hit.pageIndex);
  }
}

class _SearchScreen extends StatefulWidget {
  final List<PageResult> pages;
  const _SearchScreen({required this.pages});

  @override
  State<_SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<_SearchScreen> {
  List<SearchHit> _hits = const [];
  String _query = '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true,
          style: _ar.copyWith(fontSize: 18),
          decoration: const InputDecoration(hintText: 'ابحث في الكتاب…', border: InputBorder.none),
          onSubmitted: (q) => setState(() {
            _query = q;
            _hits = search(widget.pages, q);
          }),
        ),
      ),
      body: _query.isEmpty
          ? const Center(child: Text('اكتب كلمة واضغط بحث. البحث يتجاهل الحركات والتطويل.', style: _ar))
          : _hits.isEmpty
              ? const Center(child: Text('لا نتائج', style: _ar))
              : ListView.separated(
                  itemCount: _hits.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final h = _hits[i];
                    return ListTile(
                      title: Text(h.snippet, style: _ar.copyWith(fontSize: 17)),
                      subtitle: Text('صفحة ${h.pageIndex + 1}', style: _ar),
                      onTap: () => Navigator.pop(context, h),
                    );
                  },
                ),
    );
  }
}
