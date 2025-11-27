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
      version: 2,
      onConfigure: _onConfigure,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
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

    await db.execute('''
      CREATE TABLE messages(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sender TEXT NOT NULL,
        receiver TEXT NOT NULL,
        message TEXT NOT NULL,
        timestamp TEXT NOT NULL,
        read INTEGER DEFAULT 0
      );
    ''');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      // Add messages table for existing databases
      await db.execute('''
        CREATE TABLE IF NOT EXISTS messages(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          sender TEXT NOT NULL,
          receiver TEXT NOT NULL,
          message TEXT NOT NULL,
          timestamp TEXT NOT NULL,
          read INTEGER DEFAULT 0
        );
      ''');
    }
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

  /// Gets a user by username.
  /// Returns user data as a map, or null if not found.
  Future<Map<String, dynamic>?> getUserByUsername(String username) async {
    final db = await database;
    final result = await db.query(
      'users',
      where: 'username = ?',
      whereArgs: [username],
      limit: 1,
    );

    if (result.isEmpty) {
      return null;
    }

    return {
      'id': result[0]['id'],
      'username': result[0]['username'] as String,
      'role': result[0]['role'] as String,
      'createdAt': result[0]['createdAt'] as String,
      'lastLogin': result[0]['lastLogin'] as String?,
    };
  }

  /// Saves a chat message to the database.
  Future<int> saveMessage({
    required String sender,
    required String receiver,
    required String message,
  }) async {
    final db = await database;
    final timestamp = DateTime.now().toIso8601String();
    return await db.insert(
      'messages',
      {
        'sender': sender,
        'receiver': receiver,
        'message': message,
        'timestamp': timestamp,
        'read': 0,
      },
    );
  }

  /// Gets all messages for a conversation between two users.
  Future<List<Map<String, dynamic>>> getMessages({
    required String user1,
    required String user2,
  }) async {
    final db = await database;
    return await db.query(
      'messages',
      where: '(sender = ? AND receiver = ?) OR (sender = ? AND receiver = ?)',
      whereArgs: [user1, user2, user2, user1],
      orderBy: 'timestamp ASC',
    );
  }

  /// Gets all unique conversation partners for a user.
  Future<List<String>> getConversationPartners(String username) async {
    final db = await database;
    final senders = await db.query(
      'messages',
      columns: ['DISTINCT sender'],
      where: 'receiver = ?',
      whereArgs: [username],
    );
    final receivers = await db.query(
      'messages',
      columns: ['DISTINCT receiver'],
      where: 'sender = ?',
      whereArgs: [username],
    );

    final partners = <String>{};
    for (final row in senders) {
      partners.add(row['sender'] as String);
    }
    for (final row in receivers) {
      partners.add(row['receiver'] as String);
    }
    partners.remove(username); // Remove self
    return partners.toList();
  }

  /// Marks messages as read.
  Future<void> markMessagesAsRead({
    required String sender,
    required String receiver,
  }) async {
    final db = await database;
    await db.update(
      'messages',
      {'read': 1},
      where: 'sender = ? AND receiver = ?',
      whereArgs: [sender, receiver],
    );
  }

  /// Gets unread message count for a user.
  Future<int> getUnreadCount(String username) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM messages WHERE receiver = ? AND read = 0',
      [username],
    );
    return (result.first['count'] as int?) ?? 0;
  }

  /// Closes the database connection (useful for testing).
  Future<void> close() async {
    if (_cachedDatabase != null) {
      await _cachedDatabase!.close();
      _cachedDatabase = null;
    }
  }
}

