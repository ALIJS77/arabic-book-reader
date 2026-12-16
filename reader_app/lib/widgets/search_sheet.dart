import 'dart:async';

import 'package:flutter/material.dart';

import '../models/book_models.dart';
import '../services/book_search.dart';

/// Search inside the book. Returns the chosen hit (to jump to), or null.
Future<SearchHit?> showSearchSheet(BuildContext context, {required BookDocument book, String initialQuery = ''}) {
  return showModalBottomSheet<SearchHit>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _SearchSheet(book: book, initialQuery: initialQuery),
  );
}

class _SearchSheet extends StatefulWidget {
  final BookDocument book;
  final String initialQuery;
  const _SearchSheet({required this.book, required this.initialQuery});

  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  late final TextEditingController _c = TextEditingController(text: widget.initialQuery);
  Timer? _debounce;
  List<SearchHit> _hits = const [];
  bool _busy = false;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initialQuery.isNotEmpty) _run(widget.initialQuery);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _run(q));
  }

  Future<void> _run(String q) async {
    final token = ++_token;
    if (q.trim().length < 2) {
      setState(() {
        _hits = const [];
        _busy = false;
      });
      return;
    }
    setState(() => _busy = true);
    final hits = await searchBook(widget.book, q);
    if (!mounted || token != _token) return;
    setState(() {
      _hits = hits;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final h = MediaQuery.sizeOf(context).height * 0.85;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: h,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                controller: _c,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: _onChanged,
                onSubmitted: _run,
                decoration: InputDecoration(
                  hintText: 'ابحث في الكتاب…',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _busy
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                        )
                      : null,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            if (_c.text.trim().length >= 2 && !_busy)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    _hits.isEmpty ? 'لا توجد نتائج' : '${_hits.length}${_hits.length >= 300 ? '+' : ''} نتيجة',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ),
            const Divider(height: 1),
            Expanded(
              child: ListView.separated(
                itemCount: _hits.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (ctx, i) {
                  final hit = _hits[i];
                  return ListTile(
                    leading: CircleAvatar(child: Text('${hit.page}', style: const TextStyle(fontSize: 12))),
                    title: Text(hit.snippet, maxLines: 3, overflow: TextOverflow.ellipsis),
                    subtitle: Text('صفحة ${hit.page}'),
                    onTap: () => Navigator.of(context).pop(hit),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
