/// Model representing a discovered peer on the network.
class Peer {
  final String username;
  final String role;
  final double lat;
  final double lon;
  final String code;
  final DateTime lastSeen;

  Peer({
    required this.username,
    required this.role,
    required this.lat,
    required this.lon,
    required this.code,
    required this.lastSeen,
  });

  /// Creates a Peer from JSON data.
  factory Peer.fromJson(Map<String, dynamic> json) {
    return Peer(
      username: json['username'] as String,
      role: json['role'] as String,
      lat: (json['lat'] as num).toDouble(),
      lon: (json['lon'] as num).toDouble(),
      code: json['code'] as String,
      lastSeen: DateTime.fromMillisecondsSinceEpoch(
        (json['timestamp'] as int) * 1000,
      ),
    );
  }

  /// Converts Peer to JSON for broadcasting.
  Map<String, dynamic> toJson() {
    return {
      'username': username,
      'role': role,
      'lat': lat,
      'lon': lon,
      'code': code,
      'timestamp': lastSeen.millisecondsSinceEpoch ~/ 1000,
    };
  }

  /// Checks if this peer is still active (seen within timeout period).
  bool isActive({Duration timeout = const Duration(seconds: 30)}) {
    return DateTime.now().difference(lastSeen) < timeout;
  }

  /// Gets the age of the last update.
  Duration get age => DateTime.now().difference(lastSeen);

  @override
  String toString() {
    return 'Peer($username, $role, $code, ${age.inSeconds}s ago)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Peer && other.username == username;
  }

  @override
  int get hashCode => username.hashCode;
}

