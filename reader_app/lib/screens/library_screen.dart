import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/book_models.dart';
import '../services/book_library.dart';
import '../services/learning_store.dart';
import '../services/word_check.dart';
import 'convert_screen.dart';
import '../services/reader_storage_service.dart';
import '../services/update_service.dart';
import 'reader_screen.dart';

class LibraryScreen extends StatefulWidget {
  final BookLibrary library;
  final ReaderStorageService storage;

  const LibraryScreen({super.key, required this.library, required this.storage});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  late Future<List<BookEntry>> _books = widget.library.listBooks();
  bool _busy = false;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    // Quietly look for a newer version each time the app opens.
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkForUpdate(silent: true));
  }

  Future<void> _checkForUpdate({bool silent = false}) async {
    if (_checking) return;
    setState(() => _checking = true);
    final result = await UpdateService.check();
    if (!mounted) return;
    setState(() => _checking = false);
    final u = result.update;
    if (u == null) {
      if (!silent) _snack(result.error ?? 'عندك آخر نسخة ($appBuild) ✓');
      return;
    }
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('يوجد تحديث جديد'),
        content: SingleChildScrollView(
          child: Text(
            'نسختك: $appBuild\nالنسخة الجديدة: ${u.build}'
            '${u.notes.trim().isEmpty ? '' : '\n\n${u.notes.trim()}'}'
            '\n\nبعد التحميل افتح الملف واضغط «تثبيت». كتبك وعلاماتك تبقى كما هي.',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لاحقاً')),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.system_update),
            label: const Text('تحديث'),
          ),
        ],
      ),
    );
    if (go == true) {
      var ok = false;
      try {
        ok = await launchUrl(Uri.parse(u.apkUrl), mode: LaunchMode.externalApplication);
      } catch (_) {}
      if (!ok) {
        // Fallback: copy the link so it can be pasted into the browser.
        await Clipboard.setData(ClipboardData(text: u.apkUrl));
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('افتح الرابط في المتصفح'),
            content: SelectableText('تم نسخ رابط التحديث. الصقه في المتصفح لتحميله:\n\n${u.apkUrl}'),
            actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('حسناً'))],
          ),
        );
      }
    }
  }

  void _refresh() => setState(() => _books = widget.library.listBooks());

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _open(BookEntry e) async {
    setState(() => _busy = true);
    try {
      final book = await widget.library.load(e);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ReaderScreen(
            book: book,
            storage: widget.storage,
            onSave: (b) async {
              await widget.library.saveConverted(b);
            },
          ),
        ),
      );
      if (mounted) setState(() {}); // refresh "last page" labels
    } catch (err) {
      _snack('تعذر فتح الكتاب: $err');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    setState(() => _busy = true);
    try {
      final f = await widget.library.pickFile();
      if (f == null) return;
      if (await widget.library.isPdf(f)) {
        final pdf = await widget.library.preparePdf(f);
        if (!mounted) return;
        setState(() => _busy = false);
        final book = await Navigator.of(context).push<BookDocument>(
          MaterialPageRoute(
            builder: (_) => ConvertScreen(pdfPath: pdf.path, bookId: pdf.bookId, suggestedTitle: pdf.title),
          ),
        );
        if (book == null) return;
        // Corrections you confirmed before are applied to the new book.
        final fixed = applyLearned(book, await LearningStore.load());
        final entry = await widget.library.saveConverted(book);
        _snack('تم تحويل: ${entry.title}${fixed > 0 ? ' · طبّقت $fixed تصحيحاً تعلّمته منك' : ''}');
        _refresh();
        await _open(entry);
      } else {
        final e = await widget.library.importJson(f);
        _snack('تمت إضافة: ${e.title}');
        _refresh();
      }
    } on FormatException catch (err) {
      _snack(err.message);
    } catch (err) {
      _snack('تعذر الإضافة: $err');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmRemove(BookEntry e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف الكتاب من المكتبة؟'),
        content: Text('سيُحذف «${e.title}» من التطبيق فقط، ولا يتأثر الملف الأصلي في جوالك.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok == true) {
      await widget.library.removeImported(e);
      _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // Version badge in the corner (e.g. "v5")
        leadingWidth: 64,
        leading: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              'v$appBuild',
              textDirection: TextDirection.ltr,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
        ),
        title: const Text('مكتبتي'),
        actions: [
          IconButton(
            tooltip: 'التحقق من التحديثات',
            onPressed: _checking ? null : () => _checkForUpdate(),
            icon: _checking
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.system_update_alt),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _import,
        icon: const Icon(Icons.file_open_outlined),
        label: const Text('إضافة كتاب (PDF)'),
      ),
      body: Stack(
        children: [
          FutureBuilder<List<BookEntry>>(
            future: _books,
            builder: (ctx, snap) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final books = snap.data!;
              return ListView.separated(
                padding: const EdgeInsets.only(bottom: 96, top: 8),
                itemCount: books.length + 1,
                separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
                itemBuilder: (ctx, i) {
                  if (i == books.length) {
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text('نسخة التطبيق: $appBuild',
                          textAlign: TextAlign.center, style: Theme.of(ctx).textTheme.bodySmall),
                    );
                  }
                  final e = books[i];
                  final last = widget.storage.loadLastPosition(e.bookId);
                  final source = switch (e.source) {
                    BookSource.imported => 'مضاف من الجوال',
                    BookSource.asset => 'مدمج في التطبيق',
                    BookSource.sample => 'كتاب تجريبي',
                  };
                  return ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.menu_book_outlined)),
                    title: Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text(last == null ? source : '$source · وصلت إلى صفحة ${last.page}'),
                    onTap: _busy ? null : () => _open(e),
                    onLongPress: e.source == BookSource.imported ? () => _confirmRemove(e) : null,
                  );
                },
              );
            },
          ),
          if (_busy) const LinearProgressIndicator(),
        ],
      ),
    );
  }
}
