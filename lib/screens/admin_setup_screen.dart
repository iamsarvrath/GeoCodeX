import 'package:flutter/material.dart';

import '../services/database_service.dart';

/// Admin interface for configuring the arena center coordinates.
class AdminSetupScreen extends StatefulWidget {
  const AdminSetupScreen({super.key});

  @override
  State<AdminSetupScreen> createState() => _AdminSetupScreenState();
}

class _AdminSetupScreenState extends State<AdminSetupScreen> {
  final _latController = TextEditingController();
  final _lonController = TextEditingController();
  final _dbService = DatabaseService();

  String? _currentLat;
  String? _currentLon;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadCurrentSettings();
  }

  @override
  void dispose() {
    _latController.dispose();
    _lonController.dispose();
    super.dispose();
  }

  /// Loads the persisted center coordinates from the database and updates the UI.
  Future<void> _loadCurrentSettings() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final settings = await _dbService.getSettings();
      if (settings != null) {
        final lat = settings['centerLat']?.toString();
        final lon = settings['centerLon']?.toString();

        setState(() {
          _currentLat = lat;
          _currentLon = lon;
          _latController.text = lat ?? '';
          _lonController.text = lon ?? '';
        });
      } else {
        setState(() {
          _currentLat = null;
          _currentLon = null;
          _latController.clear();
          _lonController.clear();
        });
      }
    } catch (error) {
      _showMessage('Failed to load settings: $error', isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  /// Attempts to save the center coordinates provided by the admin.
  Future<void> _saveCenter() async {
    final latText = _latController.text.trim();
    final lonText = _lonController.text.trim();

    if (latText.isEmpty || lonText.isEmpty) {
      _showMessage('Please enter both latitude and longitude.', isError: true);
      return;
    }

    final lat = double.tryParse(latText);
    final lon = double.tryParse(lonText);

    if (lat == null || lon == null) {
      _showMessage('Coordinates must be valid numbers.', isError: true);
      return;
    }

    try {
      await _dbService.saveSettings(lat, lon);
      setState(() {
        _currentLat = lat.toString();
        _currentLon = lon.toString();
      });
      _showMessage('Center coordinates saved successfully.');
    } catch (error) {
      _showMessage('Failed to save settings: $error', isError: true);
    }
  }

  /// Displays a SnackBar message. Errors use the theme’s error color.
  void _showMessage(String message, {bool isError = false}) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Arena Setup'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Display the currently saved center coordinates.
            Text(
              'Current Center: ${_currentLat ?? '--'}, ${_currentLon ?? '--'}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 16),

            // Allow the admin to enter latitude manually.
            TextField(
              controller: _latController,
              keyboardType: const TextInputType.numberWithOptions(
                signed: true,
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Latitude',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),

            // Allow the admin to enter longitude manually.
            TextField(
              controller: _lonController,
              keyboardType: const TextInputType.numberWithOptions(
                signed: true,
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Longitude',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 20),

            // Action buttons for saving or reloading the settings.
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _saveCenter,
                    child: const Text('Save Center'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _loadCurrentSettings,
                    child: const Text('Load Current Settings'),
                  ),
                ),
              ],
            ),

            if (_isLoading) ...[
              const SizedBox(height: 20),
              const Center(child: CircularProgressIndicator()),
            ],
          ],
        ),
      ),
    );
  }
}

