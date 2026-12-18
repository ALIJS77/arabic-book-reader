import 'package:flutter/material.dart';

/// The marks offered, with their names.
const _vowels = <(String, String)>[
  ('\u064E', 'فتحة'),
  ('\u064F', 'ضمة'),
  ('\u0650', 'كسرة'),
  ('\u0652', 'سكون'),
  ('\u064B', 'تنوين فتح'),
  ('\u064C', 'تنوين ضم'),
  ('\u064D', 'تنوين كسر'),
];
const _shadda = '\u0651';
final _vowelSet = {for (final v in _vowels) v.$1};
final _markRe = RegExp('[\u064B-\u0652\u0670]');

class _Letter {
  final String ch;
  final List<String> marks;
  _Letter(this.ch, this.marks);
  String get text => ch + marks.join();
}

/// Edit the tashkeel of [word] letter by letter. [reference] (e.g. the word as
/// written in the Mushaf) is offered as a one-tap choice. Returns the new word.
Future<String?> showTashkeelEditor(BuildContext context, String word, {String? reference}) {
  final letters = <_Letter>[];
  for (final ch in word.split('')) {
    if (_markRe.hasMatch(ch) && letters.isNotEmpty) {
      letters.last.marks.add(ch);
    } else if (!_markRe.hasMatch(ch)) {
      letters.add(_Letter(ch, []));
    }
  }
  var selected = 0;
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) {
      final result = letters.map((l) => l.text).join();
      void setMark(String m) => setLocal(() {
            final l = letters[selected];
            if (m == _shadda) {
              l.marks.contains(_shadda) ? l.marks.remove(_shadda) : l.marks.insert(0, _shadda);
            } else {
              final had = l.marks.contains(m);
              l.marks.removeWhere(_vowelSet.contains);
              if (!had) l.marks.add(m);
            }
          });
      return AlertDialog(
        title: const Text('تعديل الحركات'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(result, style: const TextStyle(fontSize: 44, fontFamily: 'Amiri', height: 1.6)),
                const SizedBox(height: 8),
                const Text('اختر الحرف ثم الحركة:', style: TextStyle(fontSize: 13)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    for (var i = 0; i < letters.length; i++)
                      ChoiceChip(
                        label: Text(letters[i].text, style: const TextStyle(fontSize: 28, fontFamily: 'Amiri')),
                        selected: i == selected,
                        onSelected: (_) => setLocal(() => selected = i),
                      ),
                  ],
                ),
                const Divider(height: 24),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final (m, name) in _vowels)
                      ActionChip(
                        label: Text('ـ$m  $name', style: const TextStyle(fontSize: 16)),
                        backgroundColor: letters.isNotEmpty && letters[selected].marks.contains(m)
                            ? Theme.of(ctx).colorScheme.primaryContainer
                            : null,
                        onPressed: letters.isEmpty ? null : () => setMark(m),
                      ),
                    ActionChip(
                      label: const Text('ـّ  شدة', style: TextStyle(fontSize: 16)),
                      backgroundColor: letters.isNotEmpty && letters[selected].marks.contains(_shadda)
                          ? Theme.of(ctx).colorScheme.primaryContainer
                          : null,
                      onPressed: letters.isEmpty ? null : () => setMark(_shadda),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.backspace_outlined, size: 18),
                      label: const Text('بلا حركة'),
                      onPressed: letters.isEmpty ? null : () => setLocal(() => letters[selected].marks.clear()),
                    ),
                  ],
                ),
                if (reference != null && reference != result) ...[
                  const Divider(height: 24),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.pop(ctx, reference),
                    icon: const Icon(Icons.menu_book),
                    label: Text('كما في المصحف: $reference', style: const TextStyle(fontSize: 20, fontFamily: 'Amiri')),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: result == word ? null : () => Navigator.pop(ctx, result), child: const Text('حفظ')),
        ],
      );
    }),
  );
}
