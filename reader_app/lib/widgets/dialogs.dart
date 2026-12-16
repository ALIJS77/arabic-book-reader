import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

String toWesternDigits(String s) {
  const eastern = '٠١٢٣٤٥٦٧٨٩';
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = eastern.indexOf(ch);
    final j = persian.indexOf(ch);
    b.write(i >= 0 ? i : (j >= 0 ? j : ch));
  }
  return b.toString();
}

/// Returns the chosen page number, or null when cancelled.
Future<int?> showJumpToPageDialog(
  BuildContext context, {
  required int currentPage,
  required int minPage,
  required int maxPage,
}) {
  return showDialog<int>(
    context: context,
    builder: (ctx) => _JumpToPageDialog(currentPage: currentPage, minPage: minPage, maxPage: maxPage),
  );
}

class _JumpToPageDialog extends StatefulWidget {
  final int currentPage;
  final int minPage;
  final int maxPage;
  const _JumpToPageDialog({required this.currentPage, required this.minPage, required this.maxPage});

  @override
  State<_JumpToPageDialog> createState() => _JumpToPageDialogState();
}

class _JumpToPageDialogState extends State<_JumpToPageDialog> {
  late final TextEditingController _c = TextEditingController(text: '${widget.currentPage}');
  String? _error;

  @override
  void initState() {
    super.initState();
    _c.selection = TextSelection(baseOffset: 0, extentOffset: _c.text.length);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    final n = int.tryParse(toWesternDigits(_c.text.trim()));
    if (n == null || n < widget.minPage || n > widget.maxPage) {
      setState(() => _error = 'أدخل رقماً من ${widget.minPage} إلى ${widget.maxPage}');
      return;
    }
    Navigator.of(context).pop(n);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('الانتقال إلى صفحة'),
      content: TextField(
        controller: _c,
        autofocus: true,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.go,
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9٠-٩۰-۹]'))],
        decoration: InputDecoration(
          hintText: '${widget.minPage} – ${widget.maxPage}',
          errorText: _error,
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('إلغاء')),
        FilledButton(onPressed: _submit, child: const Text('انتقال')),
      ],
    );
  }
}

class CheckpointInput {
  final String? label;
  final String? note;
  const CheckpointInput(this.label, this.note);
}

Future<CheckpointInput?> showAddCheckpointDialog(BuildContext context, {required int page}) {
  return showDialog<CheckpointInput>(
    context: context,
    builder: (ctx) => _AddCheckpointDialog(page: page),
  );
}

class _AddCheckpointDialog extends StatefulWidget {
  final int page;
  const _AddCheckpointDialog({required this.page});

  @override
  State<_AddCheckpointDialog> createState() => _AddCheckpointDialogState();
}

class _AddCheckpointDialogState extends State<_AddCheckpointDialog> {
  final _label = TextEditingController();
  final _note = TextEditingController();

  @override
  void dispose() {
    _label.dispose();
    _note.dispose();
    super.dispose();
  }

  String? _clean(String s) => s.trim().isEmpty ? null : s.trim();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('حفظ علامة – صفحة ${widget.page}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _label,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'اسم العلامة (اختياري)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              minLines: 1,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)', border: OutlineInputBorder()),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(CheckpointInput(_clean(_label.text), _clean(_note.text))),
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}
