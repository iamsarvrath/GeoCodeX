import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:latlong2/latlong.dart';

/// Service for peer-to-peer synchronization over UDP broadcast.
/// Broadcasts user location/role and listens for other peers.
class PeerSyncService {
  PeerSyncService._internal();

  /// Singleton instance accessor.
  factory PeerSyncService() => _instance;

  static final PeerSyncService _instance = PeerSyncService._internal();

  static const int _broadcastPort = 45678;
  static const String _broadcastAddress = '255.255.255.255';
  static const Duration _broadcastInterval = Duration(seconds: 3);
  static const Duration _peerTimeout = Duration(seconds: 15);

  RawDatagramSocket? _socket;
  Timer? _broadcastTimer;
  Timer? _cleanupTimer;
  bool _isRunning = false;
  String? _currentUsername;

  // Peer storage: username -> position and role
  final Map<String, LatLng> _peerPositions = {};
  final Map<String, String> _peerRoles = {};
  final Map<String, DateTime> _peerLastSeen = {};

  // Callback for peer updates
  void Function(String username, String role, LatLng position)? onPeerUpdate;
  
  // Callback for chat messages
  void Function(String from, String to, String message)? onChatReceived;

  /// Whether the service is currently running.
  bool get isRunning => _isRunning;

  /// Gets the current peer positions.
  Map<String, LatLng> get peerPositions => Map.unmodifiable(_peerPositions);

  /// Gets the current peer roles.
  Map<String, String> get peerRoles => Map.unmodifiable(_peerRoles);

  String? _currentRole;
  LatLng? _lastBroadcastPosition;

  /// Starts the peer sync service.
  /// Begins broadcasting and listening for peers.
  Future<void> start({
    required String username,
    required String role,
    required LatLng currentPosition,
  }) async {
    if (_isRunning) {
      return;
    }

    try {
      _socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0, // Let system assign port
      );

      _socket!.broadcastEnabled = true;
      _socket!.listen(_handleSocketEvent);

      _isRunning = true;
      _currentUsername = username;
      _currentRole = role;
      _lastBroadcastPosition = currentPosition;

      // Start periodic broadcasting with dynamic position
      _broadcastTimer = Timer.periodic(_broadcastInterval, (_) {
        // Use last known position (updated via updateLocation)
        final position = _lastBroadcastPosition ?? currentPosition;
        _broadcastLocation(
          username: username,
          role: role,
          position: position,
          packetType: 'position',
        );
      });

      // Send initial broadcast
      _broadcastLocation(
        username: username,
        role: role,
        position: currentPosition,
        packetType: 'position',
      );

      // Start periodic cleanup of stale peers
      _cleanupTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        _cleanupStalePeers();
      });
    } catch (e) {
      _isRunning = false;
      throw Exception('Failed to start peer sync: $e');
    }
  }

  /// Stops the peer sync service.
  void stop() {
    if (!_isRunning) {
      return;
    }

    _broadcastTimer?.cancel();
    _broadcastTimer = null;

    _cleanupTimer?.cancel();
    _cleanupTimer = null;

    _socket?.close();
    _socket = null;

    _peerPositions.clear();
    _peerRoles.clear();
    _peerLastSeen.clear();
    _currentUsername = null;
    _currentRole = null;
    _lastBroadcastPosition = null;
    _isRunning = false;
  }

  /// Updates the current location for broadcasting.
  void updateLocation({
    required String username,
    required String role,
    required LatLng position,
  }) {
    if (!_isRunning) return;

    // Update last known position for periodic broadcasts
    _lastBroadcastPosition = position;

    // Immediately broadcast the new location
    _broadcastLocation(
      username: username,
      role: role,
      position: position,
      packetType: 'position',
    );
  }

  /// Sends a chat message to a specific peer.
  void sendMessage({
    required String from,
    required String to,
    required String message,
  }) {
    if (_socket == null || !_isRunning) {
      throw Exception('Peer sync not started');
    }

    try {
      final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;

      final packet = {
        'type': 'chat',
        'from': from,
        'to': to,
        'message': message,
        'timestamp': timestamp,
      };

      final jsonString = jsonEncode(packet);
      final data = utf8.encode(jsonString);

      _socket!.send(
        data,
        InternetAddress(_broadcastAddress),
        _broadcastPort,
      );

      // ignore: avoid_print
      print('[PeerSync] Sent chat message from $from to $to');
    } catch (e) {
      // ignore: avoid_print
      print('Failed to send chat message: $e');
      rethrow;
    }
  }

  /// Broadcasts current location and role.
  void _broadcastLocation({
    required String username,
    required String role,
    required LatLng position,
    String packetType = 'position',
  }) {
    if (_socket == null || !_isRunning) return;

    try {
      final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;

      final message = {
        'type': packetType,
        'username': username,
        'role': role,
        'lat': position.latitude,
        'lon': position.longitude,
        'timestamp': timestamp,
      };

      final jsonString = jsonEncode(message);
      final data = utf8.encode(jsonString);

      _socket!.send(
        data,
        InternetAddress(_broadcastAddress),
        _broadcastPort,
      );
    } catch (e) {
      // Silently fail - network issues shouldn't crash the app
      // ignore: avoid_print
      print('Failed to broadcast: $e');
    }
  }

  /// Handles incoming socket events.
  void _handleSocketEvent(RawSocketEvent event) {
    if (_socket == null || !_isRunning) {
      return;
    }

    // Process all available datagrams
    while (true) {
      final datagram = _socket!.receive();
      if (datagram == null) {
        break;
      }

      try {
        final jsonString = utf8.decode(datagram.data);
        final packet = jsonDecode(jsonString) as Map<String, dynamic>;

        final packetType = packet['type'] as String? ?? 'position';

        if (packetType == 'position') {
          // Handle position update
          final username = packet['username'] as String?;
          final role = packet['role'] as String?;
          final lat = (packet['lat'] as num?)?.toDouble();
          final lon = (packet['lon'] as num?)?.toDouble();

          // Validate message
          if (username == null || role == null || lat == null || lon == null) {
            continue;
          }

          // Don't process our own broadcasts
          if (_currentUsername != null && username == _currentUsername) {
            continue;
          }

          final position = LatLng(lat, lon);
          
          // Debug logging
          // ignore: avoid_print
          print('[PeerSync] Received position from $username ($role) @ ${lat.toStringAsFixed(6)}, ${lon.toStringAsFixed(6)}');
          
          // Call callback immediately before updating internal state
          if (onPeerUpdate != null) {
            // ignore: avoid_print
            print('[PeerSync] Calling onPeerUpdate for $username');
            onPeerUpdate!(username, role, position);
          } else {
            // ignore: avoid_print
            print('[PeerSync] WARNING: onPeerUpdate callback is null!');
          }
          
          _updatePeer(username, role, position);
        } else if (packetType == 'chat') {
          // Handle chat message
          final from = packet['from'] as String?;
          final to = packet['to'] as String?;
          final message = packet['message'] as String?;

          if (from == null || to == null || message == null) {
            continue;
          }

          // Only process messages intended for us
          if (_currentUsername != null && to == _currentUsername) {
            // ignore: avoid_print
            print('[PeerSync] Received chat message from $from: $message');
            
            if (onChatReceived != null) {
              onChatReceived!(from, to, message);
            }
          }
        }
      } catch (e) {
        // Invalid message, ignore
        // ignore: avoid_print
        print('Invalid peer message: $e');
      }
    }
  }

  /// Updates peer information and notifies listeners.
  void _updatePeer(String username, String role, LatLng position) {
    final isNewPeer = !_peerPositions.containsKey(username);

    _peerPositions[username] = position;
    _peerRoles[username] = role;
    _peerLastSeen[username] = DateTime.now();

    // Debug logging
    // ignore: avoid_print
    print('[PeerSync] ${isNewPeer ? "New" : "Updated"} peer: $username ($role) - Total peers: ${_peerPositions.length}');
  }

  /// Removes peers that haven't been seen recently.
  void _cleanupStalePeers() {
    final now = DateTime.now();
    final toRemove = <String>[];

    for (final entry in _peerLastSeen.entries) {
      if (now.difference(entry.value) > _peerTimeout) {
        toRemove.add(entry.key);
      }
    }

    for (final username in toRemove) {
      _peerPositions.remove(username);
      _peerRoles.remove(username);
      _peerLastSeen.remove(username);
      
      // Notify callback that peer was removed (pass null position to indicate removal)
      if (onPeerUpdate != null) {
        // We'll handle removal in the map screen by checking if peer exists
        // For now, we'll just let the map screen handle it via the peer count
      }
    }

    if (toRemove.isNotEmpty) {
      // ignore: avoid_print
      print('[PeerSync] Removed ${toRemove.length} stale peer(s): ${toRemove.join(", ")}');
    }
  }

  /// Disposes resources.
  void dispose() {
    stop();
  }
}
