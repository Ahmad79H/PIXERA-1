import 'dart:async';

import 'package:sqflite/sqflite.dart';

import '../../core/models/book.dart';

/// SQLite persistence for the reading shelf: `pixora_library.db`, table `books`.
///
/// The app starts empty by design — no seeded demo books.
class BookDatabase {
  BookDatabase({Database? database}) : _injected = database;

  static const String databaseName = 'pixora_library.db';
  static const String tableName = 'books';

  final Database? _injected;
  Database? _db;
  final StreamController<List<Book>> _controller =
      StreamController<List<Book>>.broadcast();

  Future<Database> _open() async {
    final injected = _injected;
    if (injected != null) return injected;
    final existing = _db;
    if (existing != null) return existing;
    final path = '${await getDatabasesPath()}/$databaseName';
    final Database db = await openDatabase(
      path,
      version: 2,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $tableName (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            author TEXT NOT NULL,
            totalPages INTEGER NOT NULL DEFAULT 0,
            currentPage INTEGER NOT NULL DEFAULT 0,
            status TEXT NOT NULL DEFAULT 'reading',
            shelfTag TEXT NOT NULL DEFAULT 'Classics',
            notes TEXT NOT NULL DEFAULT '',
            coverTheme TEXT NOT NULL DEFAULT 'classical',
            coverImageUri TEXT NOT NULL DEFAULT '',
            updatedAtMs INTEGER NOT NULL
          )
        ''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            "ALTER TABLE $tableName ADD COLUMN coverImageUri TEXT NOT NULL DEFAULT ''",
          );
        }
      },
    );
    _db = db;
    return db;
  }

  /// Stream of the whole shelf ordered by most recently touched.
  Stream<List<Book>> watchBooks() async* {
    yield await fetchAll();
    await for (final _ in _controller.stream) {
      yield await fetchAll();
    }
  }

  Future<List<Book>> fetchAll() async {
    try {
      final db = await _open();
      final rows = await db.query(
        tableName,
        orderBy: 'updatedAtMs DESC, id DESC',
      );
      return rows.map(Book.fromMap).toList(growable: false);
    } catch (_) {
      // The shelf is local storage, never a reason to blank the UI: surface an
      // empty shelf instead of tearing down the screen.
      return const <Book>[];
    }
  }

  Future<Book> upsert(Book book) async {
    final db = await _open();
    final map = book.toMap();
    if (book.id == null) {
      final id = await db.insert(tableName, map);
      _notify();
      return book.copyWith(id: id);
    }
    await db.update(tableName, map, where: 'id = ?', whereArgs: <Object?>[book.id]);
    _notify();
    return book;
  }

  Future<void> delete(int id) async {
    final db = await _open();
    await db.delete(tableName, where: 'id = ?', whereArgs: <Object?>[id]);
    _notify();
  }

  Future<int> count() async {
    final db = await _open();
    final result = await db.rawQuery('SELECT COUNT(*) AS c FROM $tableName');
    return (result.first['c'] as num?)?.toInt() ?? 0;
  }

  void _notify() {
    if (!_controller.isClosed) _controller.add(const <Book>[]);
  }

  Future<void> dispose() async {
    await _controller.close();
    await _db?.close();
  }
}
