import 'package:flutter/material.dart';

import '../models/book_models.dart';
import '../services/pdf_converter.dart';

/// Converts a PDF on the phone. Pops with the finished [BookDocument], or null.
class ConvertScreen extends StatefulWidget {
  final String pdfPath;
  final String bookId;
  final String suggestedTitle;

  const ConvertScreen({super.key, required this.pdfPath, required this.bookId, required this.suggestedTitle});

  @override
  State<ConvertScreen> createState() => _ConvertScreenState();
}

enum _Stage { setup, running, error }

class _ConvertScreenState extends State<ConvertScreen> {
  late final TextEditingController _title = TextEditingController(text: widget.suggestedTitle);
  final _from = TextEditingController();
  final _to = TextEditingController();
  _Stage _stage = _Stage.setup;
  bool _useTextLayer = true;
  bool _arabicOnly = true;
  int? _pages;
  ConversionProgress? _progress;
  DateTime? _startedAt;
  int _doneAtStart = 0;
  String? _error;
  CancelFlag _cancel = CancelFlag();

  @override
  void initState() {
    super.initState();
    PdfConverter.pageCount(widget.pdfPath).then((n) {
      if (mounted) setState(() => _pages = n);
    }).catchError((Object e) {
      if (mounted) {
        setState(() {
          _stage = _Stage.error;
          _error = 'تعذر فتح ملف PDF: $e';
        });
      }
    });
  }

  @override
  void dispose() {
    _cancel.cancelled = true;
    _title.dispose();
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    _cancel = CancelFlag();
    setState(() {
      _stage = _Stage.running;
      _progress = null;
      _startedAt = DateTime.now();
      _doneAtStart = 0;
    });
    try {
      final book = await PdfConverter.convert(
        pdfPath: widget.pdfPath,
        bookId: widget.bookId,
        title: _title.text.trim().isEmpty ? widget.suggestedTitle : _title.text.trim(),
        useTextLayer: _useTextLayer,
        language: _arabicOnly ? 'ara' : 'ara+eng',
        firstPage: int.tryParse(_from.text.trim()),
        lastPage: int.tryParse(_to.text.trim()),
        cancel: _cancel,
        onProgress: (p) {
          if (!mounted) return;
          setState(() {
            if (p.fromCache == p.done) {
              _doneAtStart = p.done; // pages restored from an earlier run
              _startedAt = DateTime.now();
            }
            _progress = p;
          });
        },
      );
      if (!mounted) return;
      if (book == null) {
        setState(() => _stage = _Stage.setup);
        return;
      }
      if (book.blocks.isEmpty) {
        setState(() {
          _stage = _Stage.error;
          _error = 'لم يُعثر على نص في هذه الصفحات. تأكد أن الملف كتاب ممسوح بوضوح.';
        });
        return;
      }
      Navigator.of(context).pop(book);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.error;
        _error = 'حدث خطأ أثناء التحويل:\n$e';
      });
    }
  }

  String _eta() {
    final p = _progress;
    final started = _startedAt;
    if (p == null || started == null) return '';
    final doneHere = p.done - _doneAtStart;
    if (doneHere < 2) return 'جارٍ حساب الوقت المتبقي…';
    final perPage = DateTime.now().difference(started).inMilliseconds / doneHere;
    final left = Duration(milliseconds: (perPage * (p.total - p.done)).round());
    final m = left.inMinutes, s = left.inSeconds % 60;
    final secs = (perPage / 1000).toStringAsFixed(1);
    return 'الوقت المتبقي تقريباً: ${m > 0 ? '$m دقيقة ' : ''}$s ثانية  ·  $secs ث/صفحة';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: _stage != _Stage.running,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _stage == _Stage.running) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('اضغط «إيقاف» أولاً. الصفحات المنجزة تُحفظ وتكمل لاحقاً.')),
          );
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('تحويل كتاب PDF إلى نص')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: switch (_stage) {
              _Stage.setup => _setup(theme),
              _Stage.running => _running(theme),
              _Stage.error => _errorView(theme),
            },
          ),
        ),
      ),
    );
  }

  List<Widget> _setup(ThemeData theme) => [
        Text(
          _pages == null ? 'جارٍ فتح الملف…' : 'عدد الصفحات: $_pages',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _title,
          decoration: const InputDecoration(labelText: 'اسم الكتاب', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 16),
        Text('للتجربة أولاً يمكنك تحويل جزء من الكتاب (اختياري):', style: theme.textTheme.bodyMedium),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _from,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'من صفحة', border: OutlineInputBorder()),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _to,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'إلى صفحة', border: OutlineInputBorder()),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _arabicOnly,
          onChanged: (v) => setState(() => _arabicOnly = v),
          title: const Text('الكتاب عربي فقط'),
          subtitle: const Text('يمنع تحويل الرموز (مثل ﷺ ﴿ ﴾) إلى حروف إنجليزية. أطفئه إذا كان في الكتاب نصوص إنجليزية.'),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _useTextLayer,
          onChanged: (v) => setState(() => _useTextLayer = v),
          title: const Text('استعمل النص الموجود في الملف إن وُجد'),
          subtitle: const Text('أسرع. والصفحات التي نصها الداخلي تالف تُكتشف تلقائياً وتُقرأ من الصورة.'),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _pages == null ? null : _start,
          icon: const Icon(Icons.auto_fix_high),
          label: const Text('ابدأ التحويل'),
        ),
        const SizedBox(height: 16),
        Text(
          '• يستغرق التحويل تقريباً ٢–٥ ثوانٍ لكل صفحة.\n'
          '• اترك التطبيق مفتوحاً والشاشة تعمل أثناء التحويل.\n'
          '• إذا توقف لأي سبب، أضف نفس الملف مرة أخرى وسيكمل من حيث وقف.',
          style: theme.textTheme.bodySmall?.copyWith(height: 1.7),
        ),
      ];

  List<Widget> _running(ThemeData theme) {
    final p = _progress;
    final value = p == null ? null : p.done / p.total;
    return [
      const SizedBox(height: 24),
      Center(
        child: SizedBox(
          width: 140,
          height: 140,
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(width: 140, height: 140, child: CircularProgressIndicator(value: value, strokeWidth: 8)),
              Text(value == null ? '…' : '${(value * 100).floor()}%', style: theme.textTheme.headlineSmall),
            ],
          ),
        ),
      ),
      const SizedBox(height: 24),
      Center(
        child: Text(
          p == null ? 'جارٍ التحضير…' : 'صفحة ${p.done} من ${p.total}',
          style: theme.textTheme.titleMedium,
        ),
      ),
      const SizedBox(height: 8),
      Center(child: Text(_eta(), style: theme.textTheme.bodySmall)),
      if ((p?.brokenTextPages ?? 0) > 0)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Center(
            child: Text(
              'صفحات نصها الداخلي تالف فقرأتها من الصورة: ${p!.brokenTextPages}',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ),
        ),
      const SizedBox(height: 32),
      OutlinedButton.icon(
        onPressed: () => setState(() => _cancel.cancelled = true),
        icon: const Icon(Icons.pause),
        label: Text(_cancel.cancelled ? 'جارٍ الإيقاف…' : 'إيقاف (يكمل لاحقاً)'),
      ),
      const SizedBox(height: 16),
      Text('لا تغلق التطبيق. يمكنك إطفاء الشاشة لكن قد يوقف الجوال التحويل لتوفير البطارية.',
          textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
    ];
  }

  List<Widget> _errorView(ThemeData theme) => [
        Icon(Icons.error_outline, size: 56, color: theme.colorScheme.error),
        const SizedBox(height: 16),
        Text(_error ?? 'خطأ غير معروف', textAlign: TextAlign.center),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _pages == null ? () => Navigator.pop(context) : () => setState(() => _stage = _Stage.setup),
          child: Text(_pages == null ? 'رجوع' : 'حاول مرة أخرى'),
        ),
      ];
}
