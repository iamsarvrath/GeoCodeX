import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:location/location.dart';
import 'package:permission_handler/permission_handler.dart'
    hide PermissionStatus;
import 'package:connectivity_plus/connectivity_plus.dart';

/// Service for handling all app permissions with dialogs and fallback messages.
class PermissionsService {
  static final PermissionsService _instance = PermissionsService._internal();
  factory PermissionsService() => _instance;
  PermissionsService._internal();

  final Location _location = Location();
  final Connectivity _connectivity = Connectivity();

  /// Request microphone permission with dialog.
  Future<bool> requestMicrophonePermission(BuildContext context) async {
    if (Platform.isWindows) return true;
    try {
      final status = await Permission.microphone.status;

      if (status.isGranted) return true;

      if (status.isPermanentlyDenied) {
        if (!context.mounted) return false;
        return await _showMicrophonePermissionDialog(context);
      }

      final requested = await Permission.microphone.request();
      if (requested.isGranted) return true;

      if (requested.isPermanentlyDenied) {
        if (!context.mounted) return false;
        return await _showMicrophonePermissionDialog(context);
      }

      return false;
    } catch (e) {
      if (!context.mounted) return false;
      return await _showMicrophonePermissionError(context, e.toString());
    }
  }

  /// Request location permission with dialog.
  Future<bool> requestLocationPermission(BuildContext context) async {
    if (Platform.isWindows) return true;
    try {
      bool serviceEnabled = await _location.serviceEnabled();
      if (!serviceEnabled) {
        serviceEnabled = await _location.requestService();
        if (!serviceEnabled) {
          if (!context.mounted) return false;
          return await _showLocationServiceDisabledDialog(context);
        }
      }

      PermissionStatus permissionGranted = await _location.hasPermission();
      if (permissionGranted == PermissionStatus.denied) {
        permissionGranted = await _location.requestPermission();
        if (permissionGranted != PermissionStatus.granted) {
          if (!context.mounted) return false;
          return await _showLocationPermissionDialog(context);
        }
      }

      if (permissionGranted == PermissionStatus.deniedForever) {
        if (!context.mounted) return false;
        return await _showLocationPermissionDialog(context, isPermanent: true);
      }

      return permissionGranted == PermissionStatus.granted;
    } catch (e) {
      if (!context.mounted) return false;
      return await _showLocationPermissionError(context, e.toString());
    }
  }

  /// Request background location permission.
  Future<bool> requestBackgroundLocationPermission(BuildContext context) async {
    if (Platform.isWindows) return true;
    try {
      // First ensure location permission is granted
      final hasLocation = await requestLocationPermission(context);
      if (!hasLocation) return false;

      // Request background location permission
      final status = await Permission.locationAlways.status;

      if (status.isGranted) {
        await _location.enableBackgroundMode(enable: true);
        return true;
      }

      if (status.isPermanentlyDenied) {
        if (!context.mounted) return false;
        final result = await _showBackgroundLocationDialog(context);
        if (result) {
          // Open settings for user to enable manually
          await openAppSettings();
        }
        return false;
      }

      final requested = await Permission.locationAlways.request();
      if (requested.isGranted) {
        await _location.enableBackgroundMode(enable: true);
        return true;
      }

      if (requested.isPermanentlyDenied) {
        if (!context.mounted) return false;
        return await _showBackgroundLocationDialog(context);
      }

      return false;
    } catch (e) {
      if (!context.mounted) return false;
      return await _showBackgroundLocationError(context, e.toString());
    }
  }

  /// Check network state (basic check).
  Future<bool> checkNetworkState() async {
    try {
      final connectivityResult = await _connectivity.checkConnectivity();
      return connectivityResult.contains(ConnectivityResult.mobile) ||
          connectivityResult.contains(ConnectivityResult.wifi) ||
          connectivityResult.contains(ConnectivityResult.ethernet);
    } catch (e) {
      // If check fails, assume network might be available
      return false;
    }
  }

  /// Get current network state as stream.
  Stream<List<ConnectivityResult>> get networkStateStream =>
      _connectivity.onConnectivityChanged;

  /// Show microphone permission dialog.
  // ignore: unused_element
  Future<bool> _showMicrophonePermissionDialog(BuildContext context) async {
    if (!context.mounted) return false;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.mic, color: Colors.orange),
            SizedBox(width: 12),
            Text('Microphone Permission Required'),
          ],
        ),
        content: const Text(
          'GeoCodeX needs microphone access to enable voice commands. '
          'Please enable it in your device settings.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context, true);
              await openAppSettings();
            },
            child: const Text('Open Settings'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  /// Show microphone permission error dialog.
  Future<bool> _showMicrophonePermissionError(
    BuildContext context,
    String error,
  ) async {
    if (!context.mounted) return false;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.error, color: Colors.red),
            SizedBox(width: 12),
            Text('Microphone Error'),
          ],
        ),
        content: Text('Failed to request microphone permission: $error'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  /// Show location service disabled dialog.
  Future<bool> _showLocationServiceDisabledDialog(BuildContext context) async {
    if (!context.mounted) return false;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.location_off, color: Colors.orange),
            SizedBox(width: 12),
            Text('Location Service Disabled'),
          ],
        ),
        content: const Text(
          'Location services are disabled. Please enable them to use GeoCodeX.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context, true);
              // Location service will be requested automatically
            },
            child: const Text('Enable'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  /// Show location permission dialog.
  Future<bool> _showLocationPermissionDialog(
    BuildContext context, {
    bool isPermanent = false,
  }) async {
    if (!context.mounted) return false;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(
              Icons.location_off,
              color: isPermanent ? Colors.red : Colors.orange,
            ),
            const SizedBox(width: 12),
            Text(
              isPermanent
                  ? 'Location Permission Denied'
                  : 'Location Permission Required',
            ),
          ],
        ),
        content: Text(
          isPermanent
              ? 'Location permission has been permanently denied. '
                    'Please enable it in your device settings to use GeoCodeX.'
              : 'GeoCodeX needs location access to show your position on the map '
                    'and enable rescue features.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context, true);
              if (isPermanent) {
                await openAppSettings();
              }
            },
            child: Text(isPermanent ? 'Open Settings' : 'Grant Permission'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  /// Show location permission error dialog.
  Future<bool> _showLocationPermissionError(
    BuildContext context,
    String error,
  ) async {
    if (!context.mounted) return false;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.error, color: Colors.red),
            SizedBox(width: 12),
            Text('Location Error'),
          ],
        ),
        content: Text('Failed to request location permission: $error'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  /// Show background location dialog.
  // ignore: unused_element
  Future<bool> _showBackgroundLocationDialog(BuildContext context) async {
    if (!context.mounted) return false;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.my_location, color: Colors.blue),
            SizedBox(width: 12),
            Text('Background Location'),
          ],
        ),
        content: const Text(
          'For SOS alerts to work reliably, GeoCodeX needs background location access. '
          'This allows the app to send your location even when the app is in the background.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Skip'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context, true);
              await openAppSettings();
            },
            child: const Text('Open Settings'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  /// Show background location error dialog.
  Future<bool> _showBackgroundLocationError(
    BuildContext context,
    String error,
  ) async {
    if (!context.mounted) return false;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.error, color: Colors.red),
            SizedBox(width: 12),
            Text('Background Location Error'),
          ],
        ),
        content: Text('Failed to enable background location: $error'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return result ?? false;
  }
}
