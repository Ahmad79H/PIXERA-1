import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/book.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';
import '../../providers.dart';
import '../focus/focus_screen.dart';
import '../focus/room_entry.dart';
import 'book_editor_sheet.dart';
import 'library_controller.dart';

/// Home: the Reading Shelf.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final TextEditingController _search = TextEditingController();
  ShelfFilter _filter = ShelfFilter.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _onSearchChanged(String value) async {
    setState(() {});
    // Hidden entry: typing exactly a 10-digit code opens the join dialog.
    final trimmed = value.trim();
    if (RegExp(r'^[0-9]{10}$').hasMatch(trimmed)) {
      _search.clear();
      setState(() {});
      if (!mounted) return;
      await showJoinRoomSheet(context, prefilledCode: trimmed);
    }
  }

  Future<void> _openFocus() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const FocusScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final all = ref.watch(libraryControllerProvider);
    final stats = ref.watch(shelfStatsProvider);
    final visible = ref.read(libraryControllerProvider.notifier).filtered(
          query: _search.text,
          filter: _filter,
        );

    // A NoScrollbar-less ListView wants a bounded cross axis; within the
    // AppShell Scaffold the body already is. Nothing here may throw.
    return Scaffold(
      backgroundColor: Colors.transparent,
      // The shell's bottom bar floats above this Scaffold (extendBody), so the
      // FAB needs to clear it. Without this lift the primary action is hidden
      // behind the navigation bar and effectively unreachable.
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 78),
        child: FloatingActionButton.extended(
          onPressed: () => showBookEditorSheet(context),
          backgroundColor: palette.isBrutalist ? palette.ink : palette.accent,
          foregroundColor: palette.isBrutalist ? palette.accentGradient : Colors.white,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add book'),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () async => setState(() {}),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 120),
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: GestureDetector(
                    // Hold the title for 6s to reach the Focus Room (parity).
                    onLongPress: _openFocus,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        MonoLabel('Private archive'),
                        const SizedBox(height: 4),
                        Text(
                          'Reading Shelf',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.8,
                            color: palette.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: 'Focus Room',
                  onPressed: _openFocus,
                  icon: const Icon(Icons.timer_outlined),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _search,
              onChanged: _onSearchChanged,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'Search volumes by title or author…',
                prefixIcon: Icon(Icons.search_rounded),
              ),
            ),
            const SizedBox(height: 16),
            GlassCard(
              child: Row(
                children: <Widget>[
                  CompletionRing(percent: stats.percentComplete),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        StatBlock(label: 'Volumes', value: '${stats.totalBooks}'),
                        const SizedBox(height: 10),
                        StatBlock(label: 'Pages read', value: '${stats.pagesRead}'),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        StatBlock(label: 'Finished', value: '${stats.finished}'),
                        const SizedBox(height: 10),
                        StatBlock(
                          label: 'Progress',
                          value: '${stats.percentComplete}%',
                          color: palette.positive,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: ShelfFilter.values.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final filter = ShelfFilter.values[index];
                  return ChoiceChip(
                    label: Text(filter.label),
                    selected: _filter == filter,
                    onSelected: (_) => setState(() => _filter = filter),
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            if (visible.isEmpty)
              EmptyState(
                icon: all.isEmpty ? Icons.auto_stories_outlined : Icons.search_off_rounded,
                title: all.isEmpty ? 'Your shelf is empty' : 'Nothing matches',
                message: all.isEmpty
                    ? 'Add the first volume to start your private reading ledger. Everything stays on this device.'
                    : 'Try a different title, author, or shelf filter.',
                action: all.isEmpty
                    ? PrimaryButton(
                        label: 'Add your first book',
                        icon: Icons.add_rounded,
                        expand: false,
                        onPressed: () => showBookEditorSheet(context),
                      )
                    : null,
              )
            else
              for (final book in visible) ...<Widget>[
                _BookCard(book: book),
                const SizedBox(height: 12),
              ],
          ],
        ),
      ),
    );
  }
}

class _BookCard extends StatelessWidget {
  const _BookCard({required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GlassCard(
      padding: const EdgeInsets.all(14),
      onTap: () => showBookEditorSheet(context, book: book),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          BookCover(
            spineColor: book.coverTheme.spineColor,
            accentColor: book.coverTheme.accentColor,
            title: book.title,
            imagePath: book.hasCoverImage ? book.coverImagePath : null,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  book.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: palette.ink),
                ),
                const SizedBox(height: 3),
                Text(
                  book.author.isEmpty ? 'Unknown author' : book.author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: palette.inkSoft),
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    StatusPill(label: book.status.label, color: palette.accent, dense: true),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        book.shelfTag,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: palette.inkSoft),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${book.progressPercent}%',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: palette.ink),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                ClipRRect(
                  borderRadius: BorderRadius.circular(palette.isBrutalist ? 0 : 20),
                  child: LinearProgressIndicator(
                    value: book.progressFraction,
                    minHeight: 6,
                    backgroundColor: palette.backgroundAlt,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  'Page ${book.currentPage} of ${book.totalPages}',
                  style: TextStyle(fontSize: 11, color: palette.inkSoft),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
