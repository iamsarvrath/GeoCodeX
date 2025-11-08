import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_database.dart';

/// Service layer for authentication.
/// Wraps database calls and manages user session via SharedPreferences.
class AuthService {
  AuthService._internal();

  /// Singleton instance accessor.
  factory AuthService() => _instance;

  static final AuthService _instance = AuthService._internal();

  final AuthDatabase _authDb = AuthDatabase();

  static const String _keyUsername = 'saved_username';
  static const String _keyRole = 'saved_role';

  /// Hashes a password using SHA-256.
  String _hashPassword(String password) {
    final bytes = utf8.encode(password);
    final digest = sha256.convert(bytes);
    return digest.toString();
  }

  /// Registers a new user.
  /// Returns the user ID on success.
  Future<int> registerUser(
    String username,
    String password,
    String role,
  ) async {
    if (username.trim().isEmpty || password.trim().isEmpty) {
      throw Exception('Username and password cannot be empty');
    }

    if (role != 'rescuer' && role != 'victim') {
      throw Exception('Role must be either "rescuer" or "victim"');
    }

    final passwordHash = _hashPassword(password);
    return await _authDb.registerUser(username.trim(), passwordHash, role);
  }

  /// Attempts to login a user.
  /// On success, saves user info to SharedPreferences and returns user data.
  /// Returns null on failure.
  Future<Map<String, dynamic>?> loginUser(
    String username,
    String password,
  ) async {
    if (username.trim().isEmpty || password.trim().isEmpty) {
      return null;
    }

    final passwordHash = _hashPassword(password);
    final user = await _authDb.loginUser(username.trim(), passwordHash);

    if (user != null) {
      // Save to SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyUsername, user['username'] as String);
      await prefs.setString(_keyRole, user['role'] as String);

      // Update last login timestamp
      await _authDb.updateLastLogin(user['username'] as String);
    }

    return user;
  }

  /// Retrieves the saved role from SharedPreferences.
  Future<String?> getSavedRole() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyRole);
  }

  /// Retrieves the saved username from SharedPreferences.
  Future<String?> getSavedUsername() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyUsername);
  }

  /// Logs out the current user by clearing SharedPreferences.
  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyUsername);
    await prefs.remove(_keyRole);
  }

  /// Checks if a user is currently logged in.
  Future<bool> isLoggedIn() async {
    final role = await getSavedRole();
    return role != null;
  }
}

