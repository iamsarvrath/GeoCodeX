import 'package:flutter/material.dart';
import 'screens/admin_setup_screen.dart';
import 'screens/auth_setup_screen.dart';
import 'screens/map_screen.dart';
import 'services/auth_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const GeoCodeXApp());
}

class GeoCodeXApp extends StatelessWidget {
  const GeoCodeXApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: const AuthWrapper(),
    );
  }
}

/// Wrapper widget that checks for saved authentication and routes accordingly.
class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  final AuthService _authService = AuthService();
  bool _isChecking = true;
  String? _savedRole;

  @override
  void initState() {
    super.initState();
    _checkAuth();
  }

  Future<void> _checkAuth() async {
    final role = await _authService.getSavedRole();
    final username = await _authService.getSavedUsername();

    if (mounted) {
      setState(() {
        _savedRole = role;
        _isChecking = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isChecking) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    // If user is logged in, go directly to MapScreen
    if (_savedRole != null) {
      return MapScreen(role: _savedRole!);
    }

    // Otherwise, show authentication screen
    return const AuthSetupScreen();
  }
}
