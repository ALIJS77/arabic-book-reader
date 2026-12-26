import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/library.dart';
import '../services/update_service.dart';
import 'reader_screen.dart';

const _ar = TextStyle(fontFamily: 'Amiri');

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  Library? _library;
  List<Book> _books = const [];
  final _progress = ValueNotifier<Progress?>(null);

  @override
  void initState() {
    super.initState();
    _refresh();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkForUpdate(silent: true));
  }

  Future<void> _refresh() async {
    _library ??= await Library.open();
    final b = await _library!.books();
    if (mounted) setState(() => _books = b);
  }

  Future<void> _add() async {
    final file = await openFile(acceptedTypeGroups: const [
      XTypeGroup(label: 'PDF', extensions: ['pdf'], mimeTypes: ['application/pdf'], uniformTypeIdentifiers: ['com.adobe.pdf']),
    ]);
    if (file == null || !mounted) return;
    final title = file.name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '').replaceAll(RegExp(r'[-_]+'), ' ').trim();
    _progress.value = null;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: ValueListenableBuilder<Progress?>(
            valueListenable: _progress,
            builder: (_, p, _) => Column(mainAxisSize: MainAxisSize.min, children: [
              LinearProgressIndicator(value: p == null || p.total == 0 ? null : p.done / p.total),
              const SizedBox(height: 16),
              Text(p == null ? 'جارٍ نسخ الملف…' : 'قراءة الصفحات ${p.done} / ${p.total}', style: _ar),
            ]),
          ),
        ),
      ),
    );
    try {
      final book = await _library!.add(file.path, title.isEmpty ? 'كتاب' : title, (p) => _progress.value = p);
      if (!mounted) return;
      Navigator.of(context).pop();
      await _refresh();
      if (!mounted) return;
      _open(book);
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('تعذّر إضافة الكتاب', style: _ar),
          content: Text('$e', style: _ar),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('حسناً', style: _ar))],
        ),
      );
    }
  }

  void _open(Book b) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReaderScreen(book: b))).then((_) => _refresh());

  Future<void> _delete(Book b) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف الكتاب؟', style: _ar),
        content: Text('سيُحذف «${b.title}» من التطبيق (الملف الأصلي في جهازك لا يتأثر).', style: _ar),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء', style: _ar)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حذف', style: _ar)),
        ],
      ),
    );
    if (ok == true) {
      await _library!.remove(b);
      await _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('مكتبتي', style: _ar),
        actions: [
          IconButton(
            tooltip: 'البحث عن تحديث',
            icon: _checking
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.system_update),
            onPressed: _checking ? null : () => _checkForUpdate(),
          ),
          IconButton(tooltip: 'عن التطبيق', icon: const Icon(Icons.info_outline), onPressed: _about),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('إضافة كتاب PDF', style: _ar),
      ),
      body: _books.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'لا توجد كتب بعد.\nاضغط «إضافة كتاب PDF» واختر ملفاً من جوالك.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontFamily: 'Amiri', fontSize: 18),
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.only(bottom: 96),
              itemCount: _books.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final b = _books[i];
                return ListTile(
                  leading: const Icon(Icons.menu_book, size: 32),
                  title: Text(b.title, style: _ar.copyWith(fontSize: 18)),
                  subtitle: Text(
                    '${b.pageCount} صفحة • نص مطابق: ${b.exactPages}${b.imagePages > 0 ? ' • صورة الأصل: ${b.imagePages}' : ''}',
                    style: _ar,
                  ),
                  onTap: () => _open(b),
                  onLongPress: () => _delete(b),
                  trailing: IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'حذف', onPressed: () => _delete(b)),
                );
              },
            ),
    );
  }

  bool _checking = false;

  Future<void> _checkForUpdate({bool silent = false}) async {
    if (_checking) return;
    setState(() => _checking = true);
    final result = await UpdateService.check();
    if (!mounted) return;
    setState(() => _checking = false);
    final u = result.update;
    if (u == null) {
      if (!silent) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(result.error ?? 'عندك آخر نسخة ($appBuild) ✓', style: _ar)));
      }
      return;
    }
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('يوجد تحديث جديد', style: _ar),
        content: SingleChildScrollView(
          child: Text(
            'نسختك: $appBuild\nالنسخة الجديدة: ${u.build}'
            '${u.notes.trim().isEmpty ? '' : '\n\n${u.notes.trim()}'}'
            '\n\nبعد التحميل افتح الملف واضغط «تثبيت». كتبك تبقى كما هي.',
            style: _ar,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لاحقاً', style: _ar)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تحديث', style: _ar)),
        ],
      ),
    );
    if (go != true) return;
    var ok = false;
    try {
      ok = await launchUrl(Uri.parse(u.apkUrl), mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok) {
      await Clipboard.setData(ClipboardData(text: u.apkUrl));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('ما انفتح المتصفح؛ نسخت رابط التحديث، الصقه في المتصفح.', style: _ar)));
    }
  }

  void _about() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('عن التطبيق', style: _ar),
        content: const SingleChildScrollView(
          child: Text(
            'يعرض التطبيق نص الكتاب كما هو مرسوم في ملف PDF نفسه، حرفاً بحرف وحركة بحركة، بلا تصحيح ولا تخمين.\n\n'
            '• علامة خضراء: الصفحة مطابقة للأصل.\n'
            '• علامة برتقالية: لم يمكن إثبات المطابقة 100%، فتُعرض صورة الصفحة الأصلية بدل النص.\n\n'
            'الآيات تُعرض كما كُتبت في الكتاب، ويمكنك الضغط عليها لمقارنتها بنص المصحف (تنزيل).\n\n'
            'الملفات الممسوحة ضوئياً (صور بلا نص) تُعرض كصور.\n\n'
            'خط أميري: رخصة OFL. نص المصحف: Tanzil Project (tanzil.net) – CC BY 3.0.',
            style: _ar,
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('حسناً', style: _ar))],
      ),
    );
  }
}
