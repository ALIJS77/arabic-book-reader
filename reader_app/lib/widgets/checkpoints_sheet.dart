import 'package:flutter/material.dart';

import '../models/book_models.dart';

String formatTimestamp(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  final l = t.toLocal();
  return '${l.year}/${two(l.month)}/${two(l.day)}  ${two(l.hour)}:${two(l.minute)}';
}

/// Shows saved checkpoints. Returns the checkpoint the user tapped (to jump to),
/// or null. Deleting calls [onDelete] and updates the list in place.
Future<ReadingCheckpoint?> showCheckpointsSheet(
  BuildContext context, {
  required List<ReadingCheckpoint> checkpoints,
  required String Function(ReadingCheckpoint) snippetFor,
  required Future<void> Function(ReadingCheckpoint) onDelete,
}) {
  return showModalBottomSheet<ReadingCheckpoint>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _CheckpointsSheet(
      initial: checkpoints,
      snippetFor: snippetFor,
      onDelete: onDelete,
    ),
  );
}

class _CheckpointsSheet extends StatefulWidget {
  final List<ReadingCheckpoint> initial;
  final String Function(ReadingCheckpoint) snippetFor;
  final Future<void> Function(ReadingCheckpoint) onDelete;

  const _CheckpointsSheet({required this.initial, required this.snippetFor, required this.onDelete});

  @override
  State<_CheckpointsSheet> createState() => _CheckpointsSheetState();
}

class _CheckpointsSheetState extends State<_CheckpointsSheet> {
  late List<ReadingCheckpoint> _items = List.of(widget.initial);
  bool _byPage = false;

  List<ReadingCheckpoint> get _sorted {
    final l = List.of(_items);
    if (_byPage) {
      l.sort((a, b) => a.page != b.page ? a.page.compareTo(b.page) : a.createdAt.compareTo(b.createdAt));
    } else {
      l.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    return l;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxH = MediaQuery.sizeOf(context).height * 0.75;
    final sorted = _sorted;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text('العلامات المحفوظة (${_items.length})', style: theme.textTheme.titleMedium),
                ),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: false, label: Text('الأحدث')),
                    ButtonSegment(value: true, label: Text('بالصفحة')),
                  ],
                  selected: {_byPage},
                  onSelectionChanged: (s) => setState(() => _byPage = s.first),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (_items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Text('لا توجد علامات بعد.\nاضغط زر العلامة في الأعلى لحفظ موضعك.', textAlign: TextAlign.center),
            )
          else
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: sorted.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (ctx, i) {
                  final c = sorted[i];
                  final title = c.label ?? widget.snippetFor(c);
                  return ListTile(
                    leading: CircleAvatar(child: Text('${c.page}', style: const TextStyle(fontSize: 13))),
                    title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                      [if (c.note != null) c.note!, 'صفحة ${c.page} · ${formatTimestamp(c.createdAt)}'].join('\n'),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    isThreeLine: c.note != null,
                    onTap: () => Navigator.of(context).pop(c),
                    trailing: IconButton(
                      tooltip: 'حذف',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        await widget.onDelete(c);
                        setState(() => _items.removeWhere((x) => x.id == c.id));
                      },
                    ),
                  );
                },
              ),
            ),
          SizedBox(height: MediaQuery.paddingOf(context).bottom + 8),
        ],
      ),
    );
  }
}
