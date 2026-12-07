import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/models/book.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';
import '../../providers.dart';

/// Bottom-sheet editor for creating/updating a shelf volume.
Future<void> showBookEditorSheet(BuildContext context, {Book? book}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => BookEditorSheet(book: book),
  );
}

class BookEditorSheet extends ConsumerStatefulWidget {
  const BookEditorSheet({super.key, this.book});

  final Book? book;

  @override
  ConsumerState<BookEditorSheet> createState() => _BookEditorSheetState();
}

class _BookEditorSheetState extends ConsumerState<BookEditorSheet> {
  late final TextEditingController _title;
  late final TextEditingController _author;
  late final TextEditingController _shelf;
  late final TextEditingController _pages;
  late final TextEditingController _current;
  late final TextEditingController _notes;
  late BookStatus _status;
  late CoverTheme _cover;
  String _imagePath = '';
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final book = widget.book;
    _title = TextEditingController(text: book?.title ?? '');
    _author = TextEditingController(text: book?.author ?? '');
    _shelf = TextEditingController(text: book?.shelfTag ?? 'Classics');
    _pages = TextEditingController(text: (book?.totalPages ?? 0) == 0 ? '' : '${book!.totalPages}');
    _current = TextEditingController(text: '${book?.currentPage ?? 0}');
    _notes = TextEditingController(text: book?.notes ?? '');
    _status = book?.status ?? BookStatus.reading;
    _cover = book?.coverTheme ?? CoverTheme.classical;
    _imagePath = book?.coverImagePath ?? '';
  }

  @override
  void dispose() {
    for (final controller in <TextEditingController>[_title, _author, _shelf, _pages, _current, _notes]) {
      controller.dispose();
    }
    super.dispose();
  }

  int get _totalPages => int.tryParse(_pages.text.trim()) ?? 0;

  void _bump(int delta) {
    final total = _totalPages;
    final next = (int.tryParse(_current.text.trim()) ?? 0) + delta;
    _current.text = '${next.clamp(0, total <= 0 ? 0 : total)}';
    setState(() {});
  }

  Future<void> _pickCover() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 640,
        maxHeight: 640,
        imageQuality: 86,
      );
      if (picked == null) return;
      setState(() => _imagePath = picked.path);
    } catch (_) {
      setState(() => _error = 'Could not read that image. Try another one.');
    }
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'A title is required.');
      return;
    }
    if (_totalPages <= 0) {
      setState(() => _error = 'Total pages must be greater than zero.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final book = Book(
      id: widget.book?.id,
      title: title,
      author: _author.text.trim(),
      totalPages: _totalPages,
      currentPage: (int.tryParse(_current.text.trim()) ?? 0).clamp(0, _totalPages),
      status: _status,
      shelfTag: _shelf.text.trim(),
      notes: _notes.text.trim(),
      coverTheme: _cover,
      coverImagePath: _imagePath,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    await ref.read(libraryControllerProvider.notifier).save(book);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final id = widget.book?.id;
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this book?'),
        content: const Text('The volume and its notes are removed from this device.'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(libraryControllerProvider.notifier).remove(id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    widget.book == null ? 'Add a volume' : 'Edit volume',
                    style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: palette.ink),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(controller: _title, decoration: const InputDecoration(hintText: 'Title')),
            const SizedBox(height: 12),
            TextField(controller: _author, decoration: const InputDecoration(hintText: 'Author')),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _shelf,
                    decoration: const InputDecoration(hintText: 'Shelf tag'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _pages,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(hintText: 'Total pages'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            MonoLabel('Current page'),
            const SizedBox(height: 8),
            Slider(
              value: (int.tryParse(_current.text.trim()) ?? 0).clamp(0, _totalPages <= 0 ? 0 : _totalPages).toDouble(),
              max: (_totalPages <= 0 ? 1 : _totalPages).toDouble(),
              onChanged: (value) => setState(() => _current.text = '${value.round()}'),
            ),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _current,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(hintText: 'Page'),
                  ),
                ),
                const SizedBox(width: 8),
                for (final delta in const <int>[-10, -1, 1, 10])
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: OutlinedButton(
                      onPressed: () => _bump(delta),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: EdgeInsets.zero,
                      ),
                      child: Text(delta > 0 ? '+$delta' : '$delta'),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            MonoLabel('Status'),
            const SizedBox(height: 8),
            SegmentedButton<BookStatus>(
              segments: <ButtonSegment<BookStatus>>[
                for (final status in BookStatus.values)
                  ButtonSegment<BookStatus>(value: status, label: Text(status.label)),
              ],
              selected: <BookStatus>{_status},
              onSelectionChanged: (value) => setState(() => _status = value.first),
            ),
            const SizedBox(height: 18),
            MonoLabel('Cover theme'),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: <Widget>[
                for (final theme in CoverTheme.values)
                  GestureDetector(
                    onTap: () => setState(() {
                      _cover = theme;
                      _imagePath = '';
                    }),
                    child: Column(
                      children: <Widget>[
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(palette.isBrutalist ? 0 : 12),
                            border: Border.all(
                              color: _cover == theme ? palette.accent : palette.hairline,
                              width: _cover == theme ? 2 : 1,
                            ),
                          ),
                          child: BookCover(
                            spineColor: theme.spineColor,
                            accentColor: theme.accentColor,
                            title: theme.label,
                            width: 44,
                            height: 60,
                          ),
                        ),
                        const SizedBox(height: 4),
                        SizedBox(
                          width: 62,
                          child: Text(
                            theme.label,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 9.5, color: palette.inkSoft),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _pickCover,
              icon: const Icon(Icons.image_outlined, size: 18),
              label: Text(_imagePath.isEmpty ? 'Pick a cover from gallery' : 'Cover image selected'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _notes,
              maxLines: 4,
              decoration: const InputDecoration(hintText: 'Notes (optional)'),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: palette.negative, fontSize: 12.5)),
            ],
            const SizedBox(height: 20),
            PrimaryButton(label: 'Save volume', busy: _busy, onPressed: _save),
            if (widget.book != null) ...<Widget>[
              const SizedBox(height: 10),
              PrimaryButton(label: 'Delete', danger: true, onPressed: _delete),
            ],
          ],
        ),
      ),
    );
  }
}
