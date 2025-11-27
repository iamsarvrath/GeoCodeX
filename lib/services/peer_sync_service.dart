import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:web_socket_channel/status.dart' as status;
import '../config/network_config.dart';

/// Service for peer-to-peer synchronization via a custom WebSocket relay.
class PeerSyncService {
  PeerSyncService._internal();

  /// Singleton instance accessor.
  factory PeerSyncService() => _instance;

  static final PeerSyncService _instance = PeerSyncService._internal();

  WebSocketChannel? _channel;
  Timer? _broadcastTimer;
  bool _isRunning = false;
  String? _currentUsername;
  String? _currentRole;
  LatLng? _lastPosition;

  // Peer storage: username -> position and role
  final Map<String, LatLng> _peerPositions = {};
  final Map<String, String> _peerRoles = {};
  final Map<String, DateTime> _peerLastSeen = {};
  final Map<String, bool> _peerSOSStatus = {};

  // Callbacks
  void Function(String username, String role, LatLng position)? onPeerUpdate;
  void Function(String from, String to, String message)? onChatReceived;
  void Function(String username, String role, LatLng position)? onSOSReceived;
  void Function(String username, String role, String geocode, LatLng? position)?
  onHELPReceived;
  void Function(String username)? onSOSResolved;

  // Stream controllers for debug overlay
  final _activePeersController = StreamController<int>.broadcast();
  final _logController = StreamController<String>.broadcast();
  final _errorController = StreamController<String>.broadcast();
  final _connectionStatusController = StreamController<bool>.broadcast();

  Stream<int> get activePeersStream => _activePeersController.stream;
  Stream<String> get logStream => _logController.stream;
  Stream<String> get errorStream => _errorController.stream;
  Stream<bool> get connectionStatusStream => _connectionStatusController.stream;

  bool get isRunning => _isRunning;
  Map<String, LatLng> get peerPositions => Map.unmodifiable(_peerPositions);
  Map<String, String> get peerRoles => Map.unmodifiable(_peerRoles);

  /// Starts the peer sync service.
  Future<void> start({
    required String username,
    required String role,
    required LatLng currentPosition,
  }) async {
    if (_isRunning) return;

    _currentUsername = username;
    _currentRole = role;
    _lastPosition = currentPosition;
    _isRunning = true;

    _connect();

    // Periodic position updates (every 2 seconds)
    _broadcastTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_lastPosition != null) {
        _sendPacket({
          'type': 'position',
          'username': _currentUsername,
          'role': _currentRole,
          'lat': _lastPosition!.latitude,
          'lon': _lastPosition!.longitude,
        });
      }
    });
  }

  /// Stops the service.
  void stop() {
    _isRunning = false;
    _broadcastTimer?.cancel();
    _channel?.sink.close(status.goingAway);
    _channel = null;
    _peerPositions.clear();
    _peerRoles.clear();
    _peerSOSStatus.clear();
    _activePeersController.add(0);
    _connectionStatusController.add(false);
  }

  /// Updates the current location.
  void updateLocation({
    required String username,
    required String role,
    required LatLng position,
  }) {
    _lastPosition = position;
    // Immediate update is handled by the periodic timer to avoid flooding,
    // but we could send one here if movement is significant.
  }

  bool isPeerSOSActive(String username) {
    return _peerSOSStatus[username] ?? false;
  }

  void _connect() {
    if (!_isRunning) return;

    try {
      final url = NetworkConfig.websocketUrl;
      _log('Connecting to $url...');

      _channel = WebSocketChannel.connect(Uri.parse(url));
      _connectionStatusController.add(true);

      // Register immediately
      _sendPacket({
        'type': 'register',
        'username': _currentUsername,
        'role': _currentRole,
      });

      _channel!.stream.listen(
        (message) {
          _handleMessage(message);
        },
        onDone: () {
          _connectionStatusController.add(false);
          _log('Disconnected. Reconnecting in 3s...');
          _reconnect();
        },
        onError: (error) {
          _connectionStatusController.add(false);
          _error('Connection error: $error');
          _reconnect();
        },
      );
    } catch (e) {
      _error('Failed to connect: $e');
      _reconnect();
    }
  }

  void _reconnect() {
    if (!_isRunning) return;
    Future.delayed(const Duration(seconds: 3), _connect);
  }

  void _handleMessage(dynamic message) {
    try {
      final data = jsonDecode(message);
      final type = data['type'];

      if (type == 'position') {
        final username = data['username'];
        final role = data['role'];
        final lat = data['lat'];
        final lon = data['lon'];

        if (username != _currentUsername && lat != null && lon != null) {
          final position = LatLng(lat, lon);
          _peerPositions[username] = position;
          _peerRoles[username] = role;
          _peerLastSeen[username] = DateTime.now();

          onPeerUpdate?.call(username, role, position);
          _activePeersController.add(_peerPositions.length);
        }
      } else if (type == 'chat') {
        final from = data['from'];
        final to = data['to'];
        final msg = data['message'];
        if (to == _currentUsername || to == 'all') {
          onChatReceived?.call(from, to, msg);
        }
      } else if (type == 'sos') {
        final username = data['username'];
        final role = data['role'];
        final lat = data['lat'];
        final lon = data['lon'];
        if (lat != null && lon != null) {
          _peerSOSStatus[username] = true;
          onSOSReceived?.call(username, role, LatLng(lat, lon));
        }
      } else if (type == 'sos_resolved') {
        final username = data['username'];
        _peerSOSStatus[username] = false;
        onSOSResolved?.call(username);
      } else if (type == 'help') {
        final username = data['username'];
        final role = data['role'];
        final geocode = data['geocode'];
        final lat = data['lat'];
        final lon = data['lon'];
        LatLng? pos;
        if (lat != null && lon != null) pos = LatLng(lat, lon);

        _peerSOSStatus[username] = true;
        onHELPReceived?.call(username, role, geocode, pos);
      }
    } catch (e) {
      _error('Error parsing message: $e');
    }
  }

  void _sendPacket(Map<String, dynamic> packet) {
    if (_channel != null) {
      try {
        _channel!.sink.add(jsonEncode(packet));
      } catch (e) {
        _error('Send failed: $e');
      }
    }
  }

  void sendMessage({
    required String from,
    required String to,
    required String message,
  }) {
    _sendPacket({'type': 'chat', 'from': from, 'to': to, 'message': message});
  }

  void broadcastSOS({
    required String username,
    required String role,
    required LatLng position,
  }) {
    _sendPacket({
      'type': 'sos',
      'username': username,
      'role': role,
      'lat': position.latitude,
      'lon': position.longitude,
    });
  }

  void broadcastSOSResolved({required String username}) {
    _sendPacket({'type': 'sos_resolved', 'username': username});
    _peerSOSStatus[username] = false;
    onSOSResolved?.call(username);
  }

  void broadcastHELP({
    required String username,
    required String role,
    required String geocode,
    required LatLng position,
  }) {
    _sendPacket({
      'type': 'help',
      'username': username,
      'role': role,
      'geocode': geocode,
      'lat': position.latitude,
      'lon': position.longitude,
    });
  }

  void _log(String msg) {
    debugPrint('[PeerSync] $msg');
    _logController.add(msg);
  }

  void _error(String msg) {
    debugPrint('[PeerSync] Error: $msg');
    _errorController.add(msg);
  }
}
