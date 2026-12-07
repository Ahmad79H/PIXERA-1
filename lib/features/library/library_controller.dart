import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/book.dart';
import 'book_database.dart';

/// Filter chips on the Reading Shelf.
enum ShelfFilter {
  all('All'),
  reading('Reading'),
  queued('Queued'),
  completed('Completed');

  const ShelfFilter(this.label);

  final String label;

  bool matches(Book book) {
    switch (this) {
      case ShelfFilter.all:
        return true;
      case ShelfFilter.reading:
        return book.status == BookStatus.reading;
      case ShelfFilter.queued:
        return book.status == BookStatus.queued;
      case ShelfFilter.completed:
        return book.status == BookStatus.completed;
    }
  }
}

/// Owns the shelf list + search/filter state and all write operations.
class LibraryController extends StateNotifier<List<Book>> {
  LibraryController(this._database) : super(const <Book>[]) {
    _bind();
  }

  final BookDatabase _database;
  StreamSubscription<List<Book>>? _subscription;

  void _bind() {
    _subscription = _database.watchBooks().listen((books) {
      if (mounted) state = books;
    });
  }

  Future<Book> save(Book book) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final normalized = book.copyWith(
      title: book.title.trim(),
      author: book.author.trim(),
      totalPages: book.totalPages <= 0 ? 0 : book.totalPages,
      currentPage: book.currentPage.clamp(0, book.totalPages <= 0 ? 0 : book.totalPages),
      shelfTag: book.shelfTag.trim().isEmpty ? 'Unshelved' : book.shelfTag.trim(),
      updatedAtMs: now,
    );
    return _database.upsert(normalized);
  }

  Future<void> remove(int id) => _database.delete(id);

  List<Book> filtered({String query = '', ShelfFilter filter = ShelfFilter.all}) {
    final normalized = query.trim().toLowerCase();
    return state.where((book) {
      if (!filter.matches(book)) return false;
      if (normalized.isEmpty) return true;
      return book.title.toLowerCase().contains(normalized) ||
          book.author.toLowerCase().contains(normalized) ||
          book.shelfTag.toLowerCase().contains(normalized);
    }).toList(growable: false);
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
