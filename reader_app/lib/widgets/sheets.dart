import 'package:flutter/material.dart';

import '../core/models.dart';

const _ar = TextStyle(fontFamily: 'Amiri');

/// The verse as written in the book, next to the Mushaf (Tanzil) text, and
/// the words whose letters differ. Informational: the book is never changed.
void showVerseSheet(BuildContext context, VerseMatch v) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (context, scroll) {
        final t = Theme.of(context).textTheme;
        return ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
          children: [
            Text('سورة ${v.label}', style: _ar.merge(t.titleLarge)),
            if (v.citation != null)
              Text(
                v.citationAgrees == true
                    ? 'إحالة الكتاب «${v.citation}» مطابقة'
                    : 'إحالة الكتاب «${v.citation}» لا تطابق هذه الآية',
                style: _ar.copyWith(color: v.citationAgrees == true ? Colors.green : Colors.orange),
              ),
            if (v.alsoIn.isNotEmpty)
              Text('هذه الكلمات وردت أيضاً في: ${v.alsoIn.join('، ')}', style: _ar.copyWith(color: Colors.orange)),
            const SizedBox(height: 16),
            Text('كما في الكتاب', style: _ar.merge(t.titleSmall)),
            const SizedBox(height: 4),
            SelectableText(v.bookText, style: _ar.copyWith(fontSize: 22, height: 2.0), textDirection: TextDirection.rtl),
            const Divider(height: 32),
            Text('نص المصحف (تنزيل – الرسم الإملائي)', style: _ar.merge(t.titleSmall)),
            const SizedBox(height: 4),
            SelectableText(v.mushafText, style: _ar.copyWith(fontSize: 22, height: 2.0), textDirection: TextDirection.rtl),
            const Divider(height: 32),
            if (v.letterDiffs.isEmpty)
              Text('الحروف مطابقة لنص المصحف.${v.markDiffWords > 0 ? ' (${v.markDiffWords} كلمة تختلف في طريقة كتابة الحركات فقط)' : ''}',
                  style: _ar.copyWith(fontSize: 16))
            else ...[
              Text('كلمات تختلف حروفها (${v.letterDiffs.length})', style: _ar.merge(t.titleSmall)),
              const SizedBox(height: 8),
              Table(
                border: TableBorder.all(color: Colors.grey.shade400),
                columnWidths: const {0: FlexColumnWidth(), 1: FlexColumnWidth()},
                children: [
                  TableRow(children: [
                    _cell('في الكتاب', bold: true),
                    _cell('في المصحف', bold: true),
                  ]),
                  for (final (b, m) in v.letterDiffs)
                    TableRow(children: [_cell(b.isEmpty ? '—' : b), _cell(m.isEmpty ? '—' : m)]),
                ],
              ),
              if (v.markDiffWords > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('و${v.markDiffWords} كلمة تختلف في طريقة كتابة الحركات فقط.', style: _ar),
                ),
            ],
            const SizedBox(height: 16),
            Text(
              'المعروض في القراءة هو نص الكتاب كما هو في ملف PDF، بلا أي تغيير. هذه المقارنة للاطلاع فقط.',
              style: _ar.copyWith(color: Colors.grey.shade600),
            ),
            const SizedBox(height: 8),
            Text('نص المصحف: Tanzil Project (tanzil.net) – CC BY 3.0', style: _ar.copyWith(fontSize: 12, color: Colors.grey)),
          ],
        );
      },
    ),
  );
}

Widget _cell(String s, {bool bold = false}) => Padding(
      padding: const EdgeInsets.all(8),
      child: Text(s, style: _ar.copyWith(fontSize: 18, fontWeight: bold ? FontWeight.bold : null)),
    );

/// Why a page has its state.
void showPageStateSheet(BuildContext context, PageResult p) {
  showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (context) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
      children: [
        Text(stateTitle(p.state), style: _ar.merge(Theme.of(context).textTheme.titleLarge)),
        const SizedBox(height: 8),
        Text(stateExplanation(p.state), style: _ar.copyWith(fontSize: 16)),
        for (final r in p.reasons) ListTile(leading: const Icon(Icons.warning_amber), title: Text(r, style: _ar)),
        for (final n in p.notes) ListTile(leading: const Icon(Icons.info_outline), title: Text(n, style: _ar)),
      ],
    ),
  );
}

String stateTitle(PageState s) => switch (s) {
      PageState.exact => 'مطابق للأصل',
      PageState.exactWithNotes => 'مطابق للأصل – مع ملاحظات',
      PageState.originalImage => 'تُعرض صورة الصفحة الأصلية',
    };

String stateExplanation(PageState s) => switch (s) {
      PageState.exact => 'كل حرف وحركة في هذه الصفحة مأخوذ من الحروف المرسومة في ملف PDF نفسه، وكل الفحوص نجحت.',
      PageState.exactWithNotes =>
        'النص مطابق لما في ملف PDF حرفاً بحرف. الملاحظات للاطلاع فقط (مثل اختلاف إملاء آية عن رسم المصحف)، ولم يُغيَّر شيء.',
      PageState.originalImage =>
        'لم يمكن إثبات أن النص المستخرج مطابق 100%، لذلك لا يُعرض نص لهذه الصفحة؛ تُعرض صورتها الأصلية بدلاً منه.',
    };
