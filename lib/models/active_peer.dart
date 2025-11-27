import 'package:latlong2/latlong.dart';

/// Model representing an active peer on the rescue map with real-time tracking.
class ActivePeer {
  final String username;
  final String role;
  final double latitude;
  final double longitude;
  final DateTime lastUpdated;
  final bool isSOSActive;

  ActivePeer({
    required this.username,
    required this.role,
    required this.latitude,
    required this.longitude,
    required this.lastUpdated,
    this.isSOSActive = false,
  });

  /// Creates an ActivePeer from a LatLng position.
  factory ActivePeer.fromPosition({
    required String username,
    required String role,
    required LatLng position,
    bool isSOSActive = false,
  }) {
    return ActivePeer(
      username: username,
      role: role,
      latitude: position.latitude,
      longitude: position.longitude,
      lastUpdated: DateTime.now(),
      isSOSActive: isSOSActive,
    );
  }

  /// Creates an ActivePeer from JSON data.
  factory ActivePeer.fromJson(Map<String, dynamic> json) {
    return ActivePeer(
      username: json['username'] as String,
      role: json['role'] as String,
      latitude: (json['lat'] as num).toDouble(),
      longitude: (json['lon'] as num).toDouble(),
      lastUpdated: DateTime.fromMillisecondsSinceEpoch(
        (json['timestamp'] as int) * 1000,
      ),
      isSOSActive: json['sos'] as bool? ?? false,
    );
  }

  /// Updates the peer's position and timestamp.
  ActivePeer updatePosition({
    required double latitude,
    required double longitude,
    bool? isSOSActive,
  }) {
    return ActivePeer(
      username: username,
      role: role,
      latitude: latitude,
      longitude: longitude,
      lastUpdated: DateTime.now(),
      isSOSActive: isSOSActive ?? this.isSOSActive,
    );
  }

  /// Gets the LatLng position.
  LatLng get position => LatLng(latitude, longitude);

  /// Gets the age of the last update.
  Duration get age => DateTime.now().difference(lastUpdated);

  /// Checks if the peer is stale (hasn't updated in specified timeout).
  bool isStale({Duration timeout = const Duration(seconds: 10)}) {
    return age > timeout;
  }

  /// Gets the marker color based on role and SOS status.
  int get markerColor {
    if (isSOSActive) return 0xFFEA4335; // Google Red for SOS
    switch (role.toLowerCase()) {
      case 'rescuer':
        return 0xFF34A853; // Google Green (like Google Maps green pin)
      case 'victim':
        return 0xFFEA4335; // Google Red (like Google Maps red pin)
      case 'admin':
        return 0xFF4285F4; // Google Blue
      default:
        return 0xFF9AA0A6; // Google Grey
    }
  }

  @override
  String toString() {
    return 'ActivePeer($username, $role, $latitude, $longitude, ${age.inSeconds}s, SOS: $isSOSActive)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ActivePeer && other.username == username;
  }

  @override
  int get hashCode => username.hashCode;
}

