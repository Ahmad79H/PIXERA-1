import 'dart:convert';

/// Reading status of a shelf volume.
enum BookStatus {
  reading('Reading'),
  queued('Queued'),
  completed('Completed');

  const BookStatus(this.label);

  final String label;

  String get wire => name;

  static BookStatus fromWire(String? raw) {
    return BookStatus.values.firstWhere(
      (status) => status.name == raw,
      orElse: () => BookStatus.reading,
    );
  }
}

/// Cover gradient presets. No external images are required.
enum CoverTheme {
  classical('Oxblood Foil', 0xFF4A1F24, 0xFF7C3A3F),
  architecture('Forest Edition', 0xFF1E3229, 0xFF446B57),
  astronomy('Midnight Atlas', 0xFF1A2238, 0xFF3A4A78),
  parchment('Vellum Gold', 0xFF5A462C, 0xFFA98B54);

  const CoverTheme(this.label, this.spineColor, this.accentColor);

  final String label;
  final int spineColor;
  final int accentColor;

  static CoverTheme fromWire(String? raw) {
    return CoverTheme.values.firstWhere(
      (theme) => theme.name == raw,
      orElse: () => CoverTheme.classical,
    );
  }
}

/// A single book on the local reading shelf. Mirrors the existing entity the
/// Kotlin client used, stored in SQLite via sqflite.
class Book {
  const Book({
    this.id,
    required this.title,
    required this.author,
    this.totalPages = 0,
    this.currentPage = 0,
    this.status = BookStatus.reading,
    this.shelfTag = 'Classics',
    this.notes = '',
    this.coverTheme = CoverTheme.classical,
    this.coverImagePath = '',
    required this.updatedAtMs,
  });

  final int? id;
  final String title;
  final String author;
  final int totalPages;
  final int currentPage;
  final BookStatus status;
  final String shelfTag;
  final String notes;
  final CoverTheme coverTheme;
  final String coverImagePath;
  final int updatedAtMs;

  double get progressFraction {
    if (totalPages <= 0) return 0;
    return (currentPage / totalPages).clamp(0.0, 1.0);
  }

  int get progressPercent => (progressFraction * 100).round().clamp(0, 100);

  bool get hasCoverImage => coverImagePath.trim().isNotEmpty;

  Book copyWith({
    int? id,
    String? title,
    String? author,
    int? totalPages,
    int? currentPage,
    BookStatus? status,
    String? shelfTag,
    String? notes,
    CoverTheme? coverTheme,
    String? coverImagePath,
    int? updatedAtMs,
  }) {
    return Book(
      id: id ?? this.id,
      title: title ?? this.title,
      author: author ?? this.author,
      totalPages: totalPages ?? this.totalPages,
      currentPage: currentPage ?? this.currentPage,
      status: status ?? this.status,
      shelfTag: shelfTag ?? this.shelfTag,
      notes: notes ?? this.notes,
      coverTheme: coverTheme ?? this.coverTheme,
      coverImagePath: coverImagePath ?? this.coverImagePath,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'title': title,
      'author': author,
      'totalPages': totalPages,
      'currentPage': currentPage,
      'status': status.wire,
      'shelfTag': shelfTag,
      'notes': notes,
      'coverTheme': coverTheme.name,
      'coverImageUri': coverImagePath,
      'updatedAtMs': updatedAtMs,
    };
  }

  factory Book.fromMap(Map<String, Object?> map) {
    return Book(
      id: (map['id'] as num?)?.toInt(),
      title: (map['title'] as String?) ?? '',
      author: (map['author'] as String?) ?? '',
      totalPages: (map['totalPages'] as num?)?.toInt() ?? 0,
      currentPage: (map['currentPage'] as num?)?.toInt() ?? 0,
      status: BookStatus.fromWire(map['status'] as String?),
      shelfTag: (map['shelfTag'] as String?) ?? 'Classics',
      notes: (map['notes'] as String?) ?? '',
      coverTheme: CoverTheme.fromWire(map['coverTheme'] as String?),
      coverImagePath: (map['coverImageUri'] as String?) ?? '',
      updatedAtMs: (map['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  String toString() => jsonEncode(toMap());
}

/// Aggregate shelf statistics rendered in the library stats card.
class ShelfStats {
  const ShelfStats({
    required this.totalBooks,
    required this.pagesRead,
    required this.finished,
    required this.percentComplete,
  });

  static const ShelfStats empty =
      ShelfStats(totalBooks: 0, pagesRead: 0, finished: 0, percentComplete: 0);

  final int totalBooks;
  final int pagesRead;
  final int finished;
  final int percentComplete;

  factory ShelfStats.fromBooks(List<Book> books) {
    if (books.isEmpty) return empty;
    var pagesRead = 0;
    var finished = 0;
    var totalPages = 0;
    var pagesDone = 0;
    for (final book in books) {
      pagesRead += book.currentPage;
      if (book.status == BookStatus.completed) finished++;
      totalPages += book.totalPages;
      pagesDone += book.currentPage;
    }
    final percent = totalPages <= 0 ? 0 : ((pagesDone / totalPages) * 100).round();
    return ShelfStats(
      totalBooks: books.length,
      pagesRead: pagesRead,
      finished: finished,
      percentComplete: percent.clamp(0, 100),
    );
  }
}
