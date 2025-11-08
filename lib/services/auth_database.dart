import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Database layer for authentication using SQLite.
/// Manages user registration, login, and session tracking.
class AuthDatabase {
  AuthDatabase._internal();

  /// Singleton instance accessor.
  factory AuthDatabase() => _instance;

  static final AuthDatabase _instance = AuthDatabase._internal();

  static Database? _cachedDatabase;

  /// Lazily opens (or creates) the `auth.db` database and caches the handle.
  Future<Database> get database async {
    if (_cachedDatabase != null) {
      return _cachedDatabase!;
    }
    _cachedDatabase = await _initDatabase();
    return _cachedDatabase!;
  }

  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final fullPath = p.join(dbPath, 'auth.db');

    return openDatabase(
      fullPath,
      version: 1,
      onConfigure: _onConfigure,
      onCreate: _onCreate,
    );
  }

  Future<void> _onConfigure(Database db) async {
    // Enable foreign key constraints
    await db.execute('PRAGMA foreign_keys = ON');
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE users(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        username TEXT UNIQUE NOT NULL,
        passwordHash TEXT NOT NULL,
        role TEXT NOT NULL,
        createdAt TEXT NOT NULL,
        lastLogin TEXT
      );
    ''');
  }

  /// Registers a new user with the provided credentials and role.
  /// Returns the user ID on success.
  /// Throws an exception if username already exists.
  Future<int> registerUser(
    String username,
    String password,
    String role,
  ) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();

    try {
      final id = await db.insert(
        'users',
        {
          'username': username,
          'passwordHash': password, // Should be pre-hashed by caller
          'role': role,
          'createdAt': now,
          'lastLogin': null,
        },
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
      return id;
    } catch (e) {
      if (e.toString().contains('UNIQUE constraint')) {
        throw Exception('Username already exists');
      }
      rethrow;
    }
  }

  /// Attempts to login a user by verifying username and password hash.
  /// Returns user data map on success, null on failure.
  Future<Map<String, dynamic>?> loginUser(
    String username,
    String passwordHash,
  ) async {
    final db = await database;
    final rows = await db.query(
      'users',
      where: 'username = ? AND passwordHash = ?',
      whereArgs: [username, passwordHash],
      limit: 1,
    );

    if (rows.isEmpty) {
      return null;
    }

    return rows.first;
  }

  /// Updates the lastLogin timestamp for a user.
  Future<void> updateLastLogin(String username) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    await db.update(
      'users',
      {'lastLogin': now},
      where: 'username = ?',
      whereArgs: [username],
    );
  }

  /// Closes the database connection (useful for testing).
  Future<void> close() async {
    if (_cachedDatabase != null) {
      await _cachedDatabase!.close();
      _cachedDatabase = null;
    }
  }
}

