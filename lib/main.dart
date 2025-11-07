import 'package:flutter/material.dart';
import 'screens/admin_setup_screen.dart';
import 'screens/map_screen.dart';  // 👈 add this line


void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const GeoCodeXApp());
}

class GeoCodeXApp extends StatelessWidget {
  const GeoCodeXApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
     home: MapScreen(),

    );
  }
}
