import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:location/location.dart';

import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/geocode_service.dart';
import 'auth_setup_screen.dart';

/// Map screen that visualises the arena, renders a dynamic grid overlay,
/// and lets rescuers locate specific geocode cells.
/// Role-based: Rescuers see all markers + grid tools, Victims have limited access.
class MapScreen extends StatefulWidget {
  final String role;

  const MapScreen({super.key, required this.role});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final MapController _mapController = MapController();
  final TextEditingController _codeController = TextEditingController();
  final Location _location = Location();
  final AuthService _authService = AuthService();

  GeoCodeService? _geoService;
  LatLng? _arenaCenter;
  bool _gridVisible = true;
  bool _isLoading = true;
  double _currentZoom = 16;

  List<Polygon> _gridPolygons = [];
  Polygon? _highlightPolygon;
  List<Marker> _staticMarkers = [];

  StreamSubscription<MapEvent>? _mapEventsSub;

  bool get _isRescuer => widget.role == 'rescuer';
  bool get _isVictim => widget.role == 'victim';

  @override
  void initState() {
    super.initState();
    _initialiseData();
  }

  @override
  void dispose() {
    _mapEventsSub?.cancel();
    _codeController.dispose();
    _location.enableBackgroundMode(enable: false);
    super.dispose();
  }

  Future<void> _initialiseData() async {
    final dbService = DatabaseService();
    try {
      final settings = await dbService.getSettings();
      final lat = (settings?['centerLat'] as double?) ?? 18.4636;
      final lon = (settings?['centerLon'] as double?) ?? 73.8682;

      final geoService = GeoCodeService(centerLat: lat, centerLon: lon);
      final center = LatLng(lat, lon);

      setState(() {
        _geoService = geoService;
        _arenaCenter = center;
        _staticMarkers = _buildMockMarkers(center);
        _isLoading = false;
      });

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
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
      _showSnackBar('Failed to load arena center: $error', isError: true);
    }
  }

  List<Marker> _buildMockMarkers(LatLng center) {
    // Only show markers if user is a rescuer
    if (!_isRescuer) {
      return [];
    }

    const offset = 0.0008;
    return [
      Marker(
        point: LatLng(center.latitude + offset, center.longitude + offset),
        width: 40,
        height: 40,
        child:
            const Icon(Icons.person_pin_circle, color: Colors.blue, size: 32),
      ),
      Marker(
        point: LatLng(center.latitude - offset, center.longitude - offset),
        width: 40,
        height: 40,
        child: const Icon(Icons.person_pin_circle, color: Colors.red, size: 32),
      ),
      Marker(
        point: LatLng(center.latitude + offset, center.longitude - offset),
        width: 40,
        height: 40,
        child:
            const Icon(Icons.person_pin_circle, color: Colors.blue, size: 32),
      ),
      Marker(
        point: LatLng(center.latitude - offset, center.longitude + offset),
        width: 40,
        height: 40,
        child: const Icon(Icons.person_pin_circle, color: Colors.red, size: 32),
      ),
    ];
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
              if (_gridPolygons.isNotEmpty)
                PolygonLayer(polygons: _gridPolygons),
              if (highlightPolygons.isNotEmpty)
                PolygonLayer(polygons: highlightPolygons),
              if (_staticMarkers.isNotEmpty)
                MarkerLayer(markers: _staticMarkers),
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
                onPressed: () {
                  _showSnackBar('Location sharing feature coming in Phase 5B');
                },
                icon: const Icon(Icons.share_location),
                label: const Text('Share Location'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
