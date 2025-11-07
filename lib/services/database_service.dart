import 'dart:async';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Provides a lightweight SQLite wrapper for ResQMap.
///
/// Handles creation of the local database, user storage, and
/// persistence of the configured arena center coordinates.
class DatabaseService {
  DatabaseService._internal();

  /// Singleton instance accessor.
  factory DatabaseService() => _instance;

  static final DatabaseService _instance = DatabaseService._internal();

  static Database? _cachedDatabase;

  /// Lazily opens (or creates) the `resqmap.db` database and caches the handle.
  Future<Database> get database async {
    if (_cachedDatabase != null) {
      return _cachedDatabase!;
    }
    _cachedDatabase = await _initDatabase();
    return _cachedDatabase!;
  }

  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final fullPath = p.join(dbPath, 'resqmap.db');

    return openDatabase(
      fullPath,
      version: 1,
      onConfigure: _onConfigure,
      onCreate: _onCreate,
    );
  }

  Future<void> _onConfigure(Database db) async {
    // Enable foreign key constraints so future tables can safely reference each other.
    await db.execute('PRAGMA foreign_keys = ON');
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE users(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        username TEXT UNIQUE,
        passwordHash TEXT,
        role TEXT
      );
    ''');

    await db.execute('''
      CREATE TABLE settings(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        centerLat REAL,
        centerLon REAL
      );
    ''');
  }

  /// Inserts a new user row using the provided credentials and role.
  Future<void> insertUser(
    String username,
    String passwordHash,
    String role,
  ) async {
    final db = await database;
    await db.insert(
      'users',
      {
        'username': username,
        'passwordHash': passwordHash,
        'role': role,
      },
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
  }

  /// Fetches a user row by username. Returns null when no matching user exists.
  Future<Map<String, dynamic>?> getUser(String username) async {
    final db = await database;
    final rows = await db.query(
      'users',
      where: 'username = ?',
      whereArgs: [username],
      limit: 1,
    );
    return rows.isNotEmpty ? rows.first : null;
  }

  /// Saves the arena center coordinates. Only a single row is maintained.
  Future<void> saveSettings(double lat, double lon) async {
    final db = await database;
    await db.insert(
      'settings',
      {
        'id': 1,
        'centerLat': lat,
        'centerLon': lon,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Retrieves the stored arena center coordinates, if available.
  Future<Map<String, dynamic>?> getSettings() async {
    final db = await database;
    final rows = await db.query(
      'settings',
      orderBy: 'id ASC',
      limit: 1,
    );
    return rows.isNotEmpty ? rows.first : null;
  }
}

/// Example usage:
///
/// ```dart
/// final dbService = DatabaseService();
/// await dbService.insertUser('alex', 'plain-text-hash', 'responder');
/// final user = await dbService.getUser('alex');
/// await dbService.saveSettings(18.4636, 73.8682);
/// final settings = await dbService.getSettings();
/// ```

