import 'dart:async';
import 'package:latlong2/latlong.dart';
import 'peer_sync_service.dart';

/// Service for handling SOS emergency alerts and workflows.
class SOSService {
  static final SOSService _instance = SOSService._internal();
  factory SOSService() => _instance;
  SOSService._internal();

  final PeerSyncService _peerSync = PeerSyncService();
  Timer? _sosBroadcastTimer;

  // Callbacks
  void Function(String username, String role, LatLng position)? onSOSReceived;
  void Function(String username)? onSOSResolved;

  bool _isSOSActive = false;
  DateTime? _sosActivatedAt;
  String? _sosActivatedBy;
  String? _sosRole;
  LatLng? _sosPosition;

  /// Whether an SOS is currently active for the current user.
  bool get isSOSActive => _isSOSActive;

  /// Gets the timestamp when SOS was activated.
  DateTime? get sosActivatedAt => _sosActivatedAt;

  /// Activates SOS alert for the current user.
  Future<void> activateSOS({
    required String username,
    required String role,
    required LatLng position,
  }) async {
    if (_isSOSActive) return;

    _isSOSActive = true;
    _sosActivatedAt = DateTime.now();
    _sosActivatedBy = username;
    _sosRole = role;
    _sosPosition = position;

    // Broadcast SOS immediately
    _peerSync.broadcastSOS(
      username: username,
      role: role,
      position: position,
    );

    // Continue broadcasting SOS every 2 seconds while active
    _sosBroadcastTimer?.cancel();
    _sosBroadcastTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      // Check if peer sync is still running before broadcasting
      if (!_isSOSActive || !_peerSync.isRunning || _sosPosition == null) {
        // Stop timer if conditions not met
        timer.cancel();
        _sosBroadcastTimer = null;
        if (!_peerSync.isRunning) {
          _isSOSActive = false;
          _sosActivatedAt = null;
          _sosActivatedBy = null;
          _sosRole = null;
          _sosPosition = null;
        }
        return;
      }
      // Broadcast SOS only if peer sync is active
      _peerSync.broadcastSOS(
        username: _sosActivatedBy!,
        role: _sosRole!,
        position: _sosPosition!,
      );
    });
  }

  /// Deactivates SOS alert.
  void deactivateSOS() {
    if (!_isSOSActive) return;

    final username = _sosActivatedBy;
    _sosBroadcastTimer?.cancel();
    _sosBroadcastTimer = null;

    _isSOSActive = false;
    _sosActivatedAt = null;
    _sosActivatedBy = null;
    _sosRole = null;
    _sosPosition = null;

    if (username != null) {
      _peerSync.broadcastSOSResolved(username: username);
    }
  }

  /// Handles incoming SOS alert.
  void handleSOSReceived({
    required String username,
    required String role,
    required LatLng position,
  }) {
    if (onSOSReceived != null) {
      onSOSReceived!(username, role, position);
    }
  }

  /// Handles SOS resolution.
  void handleSOSResolved(String username) {
    if (onSOSResolved != null) {
      onSOSResolved!(username);
    }
  }
}

