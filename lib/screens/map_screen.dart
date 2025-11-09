import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:location/location.dart';

import '../services/auth_database.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/geocode_service.dart';
import '../services/peer_sync_service.dart';
import 'auth_setup_screen.dart';
import 'chat_screen.dart';

/// Map screen that visualises the arena, renders a dynamic grid overlay,
/// and lets rescuers locate specific geocode cells.
/// Role-based: Rescuers see all markers + grid tools, Victims have limited access.
class MapScreen extends StatefulWidget {
  final String role;
  final String? locateCode; // Optional code to locate on map load

  const MapScreen({super.key, required this.role, this.locateCode});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final MapController _mapController = MapController();
  final TextEditingController _codeController = TextEditingController();
  final Location _location = Location();
  final AuthService _authService = AuthService();
  final PeerSyncService _peerSync = PeerSyncService();
  final AuthDatabase _authDb = AuthDatabase();

  GeoCodeService? _geoService;
  LatLng? _arenaCenter;
  bool _gridVisible = true;
  bool _isLoading = true;
  double _currentZoom = 16;

  List<Polygon> _gridPolygons = [];
  Polygon? _highlightPolygon;
  List<Marker> _staticMarkers = [];
  Map<String, Marker> _peerMarkers = {};

  StreamSubscription<MapEvent>? _mapEventsSub;
  StreamSubscription<LocationData>? _locationSubscription;
  Timer? _markerCleanupTimer;

  String? _currentUsername;
  LatLng? _currentLocation;
  bool _syncActive = false;
  int _unreadChatCount = 0;

  // Random offsets for emulator testing (so markers don't overlap)
  late final double _latOffset;
  late final double _lonOffset;

  bool get _isRescuer => widget.role == 'rescuer';
  bool get _isVictim => widget.role == 'victim';
  bool get _isAdmin => widget.role == 'admin';

  @override
  void initState() {
    super.initState();
    // Generate random offsets for emulator testing
    final random = math.Random();
    _latOffset = (random.nextDouble() - 0.5) * 0.002; // ±0.001 degrees
    _lonOffset = (random.nextDouble() - 0.5) * 0.002; // ±0.001 degrees
    _initialiseData();
  }

  @override
  void dispose() {
    _mapEventsSub?.cancel();
    _locationSubscription?.cancel();
    _markerCleanupTimer?.cancel();
    _codeController.dispose();
    _location.enableBackgroundMode(enable: false);
    _peerSync.stop();
    super.dispose();
  }

  Future<void> _initialiseData() async {
    final dbService = DatabaseService();
    try {
      // Get saved username
      _currentUsername = await _authService.getSavedUsername() ?? 'unknown';

      final settings = await dbService.getSettings();
      final lat = (settings?['centerLat'] as double?) ?? 18.4636;
      final lon = (settings?['centerLon'] as double?) ?? 73.8682;

      final geoService = GeoCodeService(centerLat: lat, centerLon: lon);
      final center = LatLng(lat, lon);

      // Apply random offset for emulator testing
      final offsetCenter = LatLng(
        center.latitude + _latOffset,
        center.longitude + _lonOffset,
      );

      setState(() {
        _geoService = geoService;
        _arenaCenter = center;
        _currentLocation = offsetCenter; // Use offset center for initial position
        _isLoading = false;
      });

      // ignore: avoid_print
      print('[Map] Initialized with offset: lat=${_latOffset.toStringAsFixed(6)}, lon=${_lonOffset.toStringAsFixed(6)}');

      // Center map automatically when data is ready
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _mapController.move(center, _currentZoom);
      });

      // Listen for map camera movements
      _mapEventsSub = _mapController.mapEventStream.listen((event) {
        _currentZoom = event.camera.zoom;
        _updateGridOverlay();
      });

      WidgetsBinding.instance.addPostFrameCallback((_) => _updateGridOverlay());

      // Initialize peer sync
      await _initializePeerSync();

      // Start location tracking for broadcasting
      _startLocationTracking();

      // Load unread chat count
      if (_currentUsername != null) {
        final count = await _authDb.getUnreadCount(_currentUsername!);
        setState(() {
          _unreadChatCount = count;
        });
      }

      // If locateCode is provided, locate it on the map
      if (widget.locateCode != null && _geoService != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _codeController.text = widget.locateCode!;
          _handleLocateCode();
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
      _showSnackBar('Failed to load arena center: $error', isError: true);
    }
  }

  Future<void> _initializePeerSync() async {
    if (_currentLocation == null || _currentUsername == null) {
      return;
    }

    try {
      // Set up peer update callback
      _peerSync.onPeerUpdate = (username, role, position) {
        // ignore: avoid_print
        print('[MAP] Received update for $username ($role) at ${position.latitude}, ${position.longitude}');
        if (!mounted) return;
        setState(() {
          _updatePeerMarker(username, role, position);
          _syncActive = _peerMarkers.isNotEmpty;
          // Force rebuild to ensure markers are visible
        });
      };

      // Set up chat received callback
      _peerSync.onChatReceived = (from, to, message) async {
        if (!mounted) return;
        // Save message to database
        await _authDb.saveMessage(
          sender: from,
          receiver: to,
          message: message,
        );
        // Refresh unread count
        if (_currentUsername != null) {
          final count = await _authDb.getUnreadCount(_currentUsername!);
          setState(() {
            _unreadChatCount = count;
          });
        }
        // Show notification
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('New message from $from'),
              action: SnackBarAction(
                label: 'View',
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ChatScreen()),
                  );
                },
              ),
            ),
          );
        }
      };

      // Periodically clean up markers for peers that are no longer active
      _markerCleanupTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        final activePeers = _peerSync.peerPositions.keys.toSet();
        final toRemove = _peerMarkers.keys.where((key) => !activePeers.contains(key)).toList();
        if (toRemove.isNotEmpty) {
          setState(() {
            for (final key in toRemove) {
              _peerMarkers.remove(key);
            }
            _syncActive = _peerMarkers.isNotEmpty;
          });
          // ignore: avoid_print
          print('[Map] Removed ${toRemove.length} stale marker(s)');
        }
      });

      // Start peer sync - both rescuers and victims broadcast
      await _peerSync.start(
        username: _currentUsername!,
        role: widget.role,
        currentPosition: _currentLocation!,
      );

      setState(() {
        _syncActive = true;
      });
    } catch (e) {
      if (!mounted) return;
      _showSnackBar('Failed to start peer sync: $e', isError: true);
    }
  }

  void _updatePeerMarker(String username, String role, LatLng position) {
    // Determine marker color based on role
    final markerColor = role.toLowerCase() == 'rescuer' 
        ? Colors.blueAccent 
        : role.toLowerCase() == 'victim'
            ? Colors.redAccent
            : Colors.orangeAccent;

    // Create marker with tap handling - use larger, more visible icon
    _peerMarkers[username] = Marker(
      point: position,
      width: 50,
      height: 50,
      child: GestureDetector(
        onTap: () => _showPeerBottomSheet(username, role, position),
        child: Container(
          decoration: BoxDecoration(
            color: markerColor.withOpacity(0.2),
            shape: BoxShape.circle,
            border: Border.all(color: markerColor, width: 3),
          ),
          child: Icon(
            Icons.location_pin,
            color: markerColor,
            size: 42,
          ),
        ),
      ),
    );

    // Debug logging
    // ignore: avoid_print
    print('[MAP] Updated peer marker for $username ($role) at ${position.latitude.toStringAsFixed(6)}, ${position.longitude.toStringAsFixed(6)}');
    // ignore: avoid_print
    print('[MAP] Total peer markers: ${_peerMarkers.length}');
  }

  void _showPeerBottomSheet(String username, String role, LatLng position) {
    showModalBottomSheet(
      context: context,
      builder: (context) => Container(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              username,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text('Role: ${role.toUpperCase()}'),
            const SizedBox(height: 8),
            Text(
              'Location: ${position.latitude.toStringAsFixed(6)}, ${position.longitude.toStringAsFixed(6)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            if (_isVictim && role == 'rescuer') ...[
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  _sendMyCodeToPeer(username);
                },
                icon: const Icon(Icons.send),
                label: const Text('Send My Code'),
              ),
            ],
            const SizedBox(height: 8),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const ChatScreen(),
                  ),
                );
              },
              icon: const Icon(Icons.chat),
              label: const Text('Open Chat'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _sendMyCodeToPeer(String peerUsername) async {
    if (_currentLocation == null || _geoService == null || _currentUsername == null) {
      _showSnackBar('Location not available', isError: true);
      return;
    }

    try {
      // Generate geocode from current location
      final code = _geoService!.latLonToCode(
        _currentLocation!.latitude,
        _currentLocation!.longitude,
      );

      final message = 'Help! My code is: $code';

      // Save to database
      await _authDb.saveMessage(
        sender: _currentUsername!,
        receiver: peerUsername,
        message: message,
      );

      // Send via peer sync
      _peerSync.sendMessage(
        from: _currentUsername!,
        to: peerUsername,
        message: message,
      );

      _showSnackBar('Code sent to $peerUsername: $code');
    } catch (e) {
      _showSnackBar('Failed to send code: $e', isError: true);
    }
  }

  void _startLocationTracking() async {
    try {
      var serviceEnabled = await _location.serviceEnabled();
      if (!serviceEnabled) {
        serviceEnabled = await _location.requestService();
        if (!serviceEnabled) return;
      }

      var permission = await _location.hasPermission();
      if (permission == PermissionStatus.denied) {
        permission = await _location.requestPermission();
        if (permission != PermissionStatus.granted) return;
      }

      // Get initial location
      final locationData = await _location.getLocation();
      if (locationData.latitude != null && locationData.longitude != null) {
        setState(() {
          _currentLocation = LatLng(locationData.latitude!, locationData.longitude!);
        });

        // Update peer sync with new location
        // Only update if location is valid (not null)
        if (_peerSync.isRunning && 
            _currentUsername != null && 
            _currentLocation != null &&
            locationData.latitude != null && 
            locationData.longitude != null) {
          try {
            _peerSync.updateLocation(
              username: _currentUsername!,
              role: widget.role,
              position: _currentLocation!,
            );
          } catch (e) {
            // Silently ignore location update errors (e.g., coordinates outside arena)
            // ignore: avoid_print
            print('Location update error: $e');
          }
        }
      }

      // Listen for location updates
      _locationSubscription = _location.onLocationChanged.listen((locationData) {
        if (locationData.latitude != null && locationData.longitude != null) {
          setState(() {
            _currentLocation = LatLng(locationData.latitude!, locationData.longitude!);
          });

          // Update peer sync with new location (all roles broadcast)
          if (_peerSync.isRunning && 
              _currentUsername != null && 
              _currentLocation != null &&
              locationData.latitude != null && 
              locationData.longitude != null) {
            try {
              _peerSync.updateLocation(
                username: _currentUsername!,
                role: widget.role,
                position: _currentLocation!,
              );
            } catch (e) {
              // Silently ignore location update errors
              // ignore: avoid_print
              print('Location update error: $e');
            }
          }
        }
      });
    } catch (e) {
      print('Location tracking error: $e');
    }
  }


  void _toggleGrid() {
    // Only rescuers can toggle grid
    if (!_isRescuer) {
      _showSnackBar('Grid tools are only available for Rescuers', isError: true);
      return;
    }
    setState(() {
      _gridVisible = !_gridVisible;
    });
    _updateGridOverlay();
  }

  Future<void> _goToMyLocation() async {
    try {
      var serviceEnabled = await _location.serviceEnabled();
      if (!serviceEnabled) {
        serviceEnabled = await _location.requestService();
        if (!serviceEnabled) {
          _showSnackBar('Location services are disabled.', isError: true);
          return;
        }
      }

      var permission = await _location.hasPermission();
      if (permission == PermissionStatus.denied) {
        permission = await _location.requestPermission();
        if (permission != PermissionStatus.granted) {
          _showSnackBar('Location permission denied.', isError: true);
          return;
        }
      }

      final data = await _location.getLocation();
      if (data.latitude == null || data.longitude == null) {
        _showSnackBar('Unable to determine current location.', isError: true);
        return;
      }

      final destination = LatLng(data.latitude!, data.longitude!);
      _mapController.move(destination, math.max(_currentZoom, 16));
      _showSnackBar('Centered on your current location.');
    } catch (error) {
      _showSnackBar('Location lookup failed: $error', isError: true);
    }
  }

  Future<void> _handleLocateCode() async {
    // Victims can only share location, not locate codes
    if (_isVictim) {
      _showSnackBar('Code location is only available for Rescuers', isError: true);
      return;
    }

    final code = _codeController.text.trim().toUpperCase();
    if (code.length != 7) {
      _showSnackBar('Please enter a 7-character code.', isError: true);
      return;
    }

    if (_geoService == null) {
      _showSnackBar('GeoCode service not ready.', isError: true);
      return;
    }

    try {
      final service = _geoService!;
      final (lat, lon) = service.codeToLatLon(code);
      final center = LatLng(lat, lon);
      final (x, y) = service.latLonToXY(lat, lon);

      _mapController.move(center, math.max(_currentZoom, 19));

      setState(() {
        _highlightPolygon = _buildCellPolygon(
          service,
          x,
          x + 1,
          y,
          y + 1,
          borderColor: Colors.yellow,
          fillColor: Colors.yellow.withOpacity(0.3),
        );
      });

      _showSnackBar('Highlighted cell for $code.');
    } catch (error) {
      _showSnackBar('Unable to locate code: $error', isError: true);
    }
  }

  Future<void> _handleSendHelp() async {
    if (_currentLocation == null || _currentUsername == null) {
      _showSnackBar('Location not available', isError: true);
      return;
    }

    // Update location immediately (will trigger broadcast)
    if (_peerSync.isRunning) {
      _peerSync.updateLocation(
        username: _currentUsername!,
        role: widget.role,
        position: _currentLocation!,
      );
      _showSnackBar('Help request sent! Rescuers will see your location.');
    } else {
      _showSnackBar('Peer sync not active', isError: true);
    }
  }

  Future<void> _handleLogout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Logout'),
        content: const Text('Are you sure you want to logout?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Logout'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      _peerSync.stop();
      await _authService.logout();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (context) => const AuthSetupScreen()),
      );
    }
  }

  void _updateGridOverlay() {
    if (!mounted) return;
    // Only show grid for rescuers
    if (!_isRescuer || !_gridVisible || _geoService == null) {
      setState(() {
        _gridPolygons = [];
      });
      return;
    }

    final camera = _mapController.camera;
    final bounds = camera.visibleBounds;
    if (bounds == null) return;

    final service = _geoService!;
    final zoom = camera.zoom;

    if (zoom < 15) {
      setState(() {
        _gridPolygons = [];
      });
      return;
    }

    final stepCells = zoom < 18 ? 10 : 1;
    final maxIndex = service.gridCellsPerSide - 1;

    int clampIndex(num value) => value.clamp(0, maxIndex).toInt();

    int lonToIndexMin(double lon) {
      final raw = ((lon - service.leftLon) * service.metersPerDegLon) /
          service.cellSizeM;
      return clampIndex(raw.floor());
    }

    int lonToIndexMax(double lon) {
      final raw = ((lon - service.leftLon) * service.metersPerDegLon) /
          service.cellSizeM;
      return clampIndex(raw.ceil());
    }

    int latToIndexMin(double lat) {
      final raw = ((service.topLat - lat) * service.metersPerDegLat) /
          service.cellSizeM;
      return clampIndex(raw.floor());
    }

    int latToIndexMax(double lat) {
      final raw = ((service.topLat - lat) * service.metersPerDegLat) /
          service.cellSizeM;
      return clampIndex(raw.ceil());
    }

    var startX = lonToIndexMin(bounds.west);
    var endX = lonToIndexMax(bounds.east);
    if (startX > endX) {
      final tmp = startX;
      startX = endX;
      endX = tmp;
    }

    var startY = latToIndexMin(bounds.north);
    var endY = latToIndexMax(bounds.south);
    if (startY > endY) {
      final tmp = startY;
      startY = endY;
      endY = tmp;
    }

    final newPolygons = <Polygon>[];

    for (var y = startY; y <= endY; y += stepCells) {
      final yEnd = math.min(y + stepCells, endY + 1);
      for (var x = startX; x <= endX; x += stepCells) {
        final xEnd = math.min(x + stepCells, endX + 1);
        newPolygons.add(
          _buildCellPolygon(
            service,
            x,
            xEnd,
            y,
            yEnd,
            borderColor: zoom >= 18
                ? Colors.white.withOpacity(0.4)
                : Colors.white.withOpacity(0.2),
          ),
        );
      }
    }

    setState(() {
      _gridPolygons = newPolygons;
    });
  }

  Polygon _buildCellPolygon(
    GeoCodeService service,
    int startX,
    int endX,
    int startY,
    int endY, {
    required Color borderColor,
    Color? fillColor,
  }) {
    final effectiveEndX = math.max(startX, endX);
    final effectiveEndY = math.max(startY, endY);

    double lonFromIndex(int index) {
      return service.leftLon +
          (index * service.cellSizeM) / service.metersPerDegLon;
    }

    double latFromIndex(int index) {
      return service.topLat -
          (index * service.cellSizeM) / service.metersPerDegLat;
    }

    final west = lonFromIndex(startX);
    final east = lonFromIndex(effectiveEndX);
    final north = latFromIndex(startY);
    final south = latFromIndex(effectiveEndY);

    final points = <LatLng>[
      LatLng(north, west),
      LatLng(north, east),
      LatLng(south, east),
      LatLng(south, west),
    ];

    return Polygon(
      points: points,
      color: fillColor ?? Colors.transparent,
      borderColor: borderColor,
      borderStrokeWidth: 1,
    );
  }

  void _showSnackBar(String message, {bool isError = false}) {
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
    if (_isLoading || _arenaCenter == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final highlightPolygons = <Polygon>[];
    if (_highlightPolygon != null) {
      highlightPolygons.add(_highlightPolygon!);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('GeoCodeX – Mission Map (${widget.role.toUpperCase()})'),
        actions: [
          // Sync indicator
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8.0),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.sync,
                    color: _syncActive ? Colors.green : Colors.grey,
                    size: 20,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${_peerMarkers.length}',
                    style: TextStyle(
                      color: _syncActive ? Colors.green : Colors.grey,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Chat icon with badge
          Stack(
            children: [
              IconButton(
                icon: const Icon(Icons.chat),
                tooltip: 'Chat',
                onPressed: () async {
                  final result = await Navigator.push<String>(
                    context,
                    MaterialPageRoute(builder: (_) => const ChatScreen()),
                  );
                  // Refresh unread count when returning
                  if (_currentUsername != null) {
                    final count = await _authDb.getUnreadCount(_currentUsername!);
                    setState(() {
                      _unreadChatCount = count;
                    });
                  }
                  // If a code was returned, locate it
                  if (result != null && _geoService != null) {
                    _codeController.text = result;
                    _handleLocateCode();
                  }
                },
              ),
              if (_unreadChatCount > 0)
                Positioned(
                  right: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(
                      color: Colors.red,
                      shape: BoxShape.circle,
                    ),
                    constraints: const BoxConstraints(
                      minWidth: 16,
                      minHeight: 16,
                    ),
                    child: Text(
                      '$_unreadChatCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Logout',
            onPressed: _handleLogout,
          ),
        ],
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _arenaCenter!,
              initialZoom: _currentZoom,
              minZoom: 3,
              maxZoom: 20,
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all, // Enable all gestures
              ),
              cameraConstraint: CameraConstraint.contain(
                bounds: LatLngBounds(
                  const LatLng(-90, -180),
                  const LatLng(90, 180),
                ),
              ),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.geocodex',
              ),
              if (_gridVisible && _gridPolygons.isNotEmpty)
                PolygonLayer(polygons: _gridPolygons),
              if (highlightPolygons.isNotEmpty)
                PolygonLayer(polygons: highlightPolygons),
              // Peer markers must be last to appear above grid
              MarkerLayer(markers: [
                ..._staticMarkers,
                ..._peerMarkers.values,
              ]),
            ],
          ),
          if (_isRescuer)
          Positioned(
            top: 16,
            left: 16,
            right: 16,
            child: Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Arena center: '
                      '${_arenaCenter!.latitude.toStringAsFixed(6)}, '
                      '${_arenaCenter!.longitude.toStringAsFixed(6)}',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _codeController,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                          labelText: 'Enter 7-character grid code',
                        border: OutlineInputBorder(),
                      ),
                      maxLength: 7,
                    ),
                    ElevatedButton(
                      onPressed: _handleLocateCode,
                      child: const Text('Locate Code'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_isVictim)
            Positioned(
              top: 16,
              left: 16,
              right: 16,
              child: Card(
                margin: EdgeInsets.zero,
                color: Colors.red.withOpacity(0.1),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.info_outline, color: Colors.red.shade700),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Victim Mode: You can share your location and geocode.',
                              style: TextStyle(
                                color: Colors.red.shade700,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_isRescuer) ...[
            FloatingActionButton.extended(
              heroTag: 'toggle_grid',
              onPressed: _toggleGrid,
              icon: Icon(_gridVisible ? Icons.grid_off : Icons.grid_on),
              label: Text(_gridVisible ? 'Hide Grid' : 'Show Grid'),
            ),
            const SizedBox(height: 12),
              FloatingActionButton.extended(
                heroTag: 'locate_code',
                onPressed: _handleLocateCode,
                icon: const Icon(Icons.search),
                label: const Text('Locate Code'),
              ),
              const SizedBox(height: 12),
            ],
            FloatingActionButton.extended(
              heroTag: 'my_location',
              onPressed: _goToMyLocation,
              icon: const Icon(Icons.my_location),
              label: const Text('My Location'),
            ),
            if (_isVictim) ...[
            const SizedBox(height: 12),
            FloatingActionButton.extended(
                heroTag: 'share_location',
                onPressed: _handleSendHelp,
                icon: const Icon(Icons.share_location),
                label: const Text('Send Help'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
