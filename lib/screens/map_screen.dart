import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:location/location.dart';

import '../models/active_peer.dart';
import '../services/auth_database.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/geocode_service.dart';
import '../services/peer_sync_service.dart';
import '../services/sos_service.dart';
import '../utils/color_extensions.dart';
import '../widgets/loading_animation.dart';
import '../widgets/animated_peer_marker.dart';
import '../widgets/geocodex_logo.dart';
import '../widgets/google_maps_location_marker.dart';
import '../services/voice_command_service.dart';
import '../services/voice_command_parser.dart';
import '../widgets/voice_listening_dialog.dart';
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
  final List<Marker> _staticMarkers = [];
  final Map<String, ActivePeer> _activePeers = {};
  final Map<String, Marker> _peerMarkers = {};
  final Map<String, Marker> _sosMarkers =
      {}; // Special markers for SOS locations

  StreamSubscription<MapEvent>? _mapEventsSub;
  StreamSubscription<LocationData>? _locationSubscription;
  Timer? _markerCleanupTimer;

  String? _currentUsername;
  LatLng? _currentLocation;
  bool _syncActive = false;
  int _unreadChatCount = 0;
  final SOSService _sosService = SOSService();
  final VoiceCommandService _voiceService = VoiceCommandService();
  bool _isVoiceListening = false;
  String? _recognizedText;
  OverlayEntry? _voiceDialogOverlay;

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
    _locationSubscription?.cancel();
    _markerCleanupTimer?.cancel();
    _codeController.dispose();
    _location.enableBackgroundMode(enable: false);
    _peerSync.stop();
    _voiceService.cancel();
    _hideVoiceDialog(); // Ensure voice dialog is cleaned up
    super.dispose();
  }

  Future<void> _initialiseData() async {
    final dbService = DatabaseService();
    try {
      _currentUsername = await _authService.getSavedUsername() ?? 'unknown';

      // Step 1: Load settings and initialize geocode service
      final settings = await dbService.getSettings();
      final lat = (settings?['centerLat'] as double?) ?? 18.4636;
      final lon = (settings?['centerLon'] as double?) ?? 73.8682;

      // Validate coordinates
      if (lat < -90 || lat > 90 || lon < -180 || lon > 180) {
        throw Exception('Invalid arena center coordinates: ($lat, $lon)');
      }

      final geoService = GeoCodeService(centerLat: lat, centerLon: lon);
      final center = LatLng(lat, lon);

      setState(() {
        _geoService = geoService;
        _arenaCenter = center;
        _isLoading = false;
      });

      // Step 2: Initialize map controller and events
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _mapController.move(center, _currentZoom);
        _updateGridOverlay();
      });

      _mapEventsSub = _mapController.mapEventStream.listen((event) {
        _currentZoom = event.camera.zoom;
        _updateGridOverlay();
      });

      // Step 3: Initialize voice assistant (non-blocking)
      _initializeVoiceAssistant();

      // Step 4: Start location tracking (will trigger peer sync when ready)
      _startLocationTracking();

      // Step 5: Load unread chat count
      if (_currentUsername != null) {
        final count = await _authDb.getUnreadCount(_currentUsername!);
        setState(() => _unreadChatCount = count);
      }

      // Step 6: Handle locate code if provided
      if (widget.locateCode != null && _geoService != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _codeController.text = widget.locateCode!;
          _handleLocateCode();
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showSnackBar('Failed to initialize map: $error', isError: true);
    }
  }

  Future<void> _initializePeerSync() async {
    if (_currentLocation == null || _currentUsername == null) return;
    try {
      // Real-time peer update handler
      _peerSync.onPeerUpdate = (username, role, position) {
        if (!mounted) return;
        setState(() {
          final isSOS = _peerSync.isPeerSOSActive(username);
          final peer = ActivePeer.fromPosition(
            username: username,
            role: role,
            position: position,
            isSOSActive: isSOS,
          );
          _activePeers[username] = peer;
          _updatePeerMarker(peer);
          // Keep sync active status based on peer sync service, not peer count
          _syncActive = _peerSync.isRunning;
        });
      };

      // SOS alert handler
      _peerSync.onSOSReceived = (username, role, position) {
        if (!mounted) return;
        setState(() {
          final peer = ActivePeer.fromPosition(
            username: username,
            role: role,
            position: position,
            isSOSActive: true,
          );
          _activePeers[username] = peer;
          _updatePeerMarker(peer);
        });
        _showSOSAlert(username, role, position);
      };

      // SOS resolved handler
      _peerSync.onSOSResolved = (username) {
        if (!mounted) return;
        setState(() {
          if (_activePeers.containsKey(username)) {
            final peer = _activePeers[username]!;
            final updatedPeer = peer.updatePosition(
              latitude: peer.latitude,
              longitude: peer.longitude,
              isSOSActive: false,
            );
            _activePeers[username] = updatedPeer;
            _updatePeerMarker(updatedPeer);
          }
          // Remove SOS marker if exists
          _sosMarkers.remove(username);
        });
      };

      // HELP message handler (with geocode)
      _peerSync.onHELPReceived = (username, role, geocode, position) {
        if (!mounted || !_isRescuer) return;
        _handleHELPReceived(username, role, geocode, position);
      };

      _peerSync.onChatReceived = (from, to, message) async {
        if (!mounted) return;
        await _authDb.saveMessage(sender: from, receiver: to, message: message);
        if (_currentUsername != null) {
          final count = await _authDb.getUnreadCount(_currentUsername!);
          setState(() => _unreadChatCount = count);
        }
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

      // Listen to error stream and show user-friendly messages
      _peerSync.errorStream.listen((errorMsg) {
        if (!mounted) return;
        // Show critical errors including Firebase permission errors
        if (errorMsg.contains('Peer sync unavailable') ||
            errorMsg.contains('transport failed') ||
            errorMsg.contains('connection timeout') ||
            errorMsg.contains('permission denied') ||
            errorMsg.contains('PERMISSION_DENIED') ||
            errorMsg.contains('Firebase permission') ||
            errorMsg.contains('Firestore security rules')) {
          _showSnackBar(errorMsg, isError: true);
        }
      });

      // Enhanced stale peer cleanup - removes peers not updated in 10+ seconds
      _markerCleanupTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        final toRemove = <String>[];

        for (final entry in _activePeers.entries) {
          if (entry.value.isStale(timeout: const Duration(seconds: 10))) {
            toRemove.add(entry.key);
          }
        }

        if (toRemove.isNotEmpty) {
          setState(() {
            for (final key in toRemove) {
              _activePeers.remove(key);
              _peerMarkers.remove(key);
              _sosMarkers.remove(
                key,
              ); // Also remove SOS markers for stale peers
            }
            // Keep sync active status based on peer sync service, not peer count
            _syncActive = _peerSync.isRunning;
          });
        }
      });

      await _peerSync.start(
        username: _currentUsername!,
        role: widget.role,
        currentPosition: _currentLocation!,
      );

      // Update sync active status based on whether peer sync is actually running
      setState(() {
        _syncActive = _peerSync.isRunning;
      });

      if (!_syncActive) {
        _showSnackBar(
          'Peer sync started but not active. Check network connection.',
          isError: true,
        );
      }
    } catch (e) {
      if (!mounted) return;
      _showSnackBar('Failed to start peer sync: $e', isError: true);
    }
  }

  Future<void> _initializeVoiceAssistant() async {
    try {
      await _voiceService.initialize();

      _voiceService.onCommandRecognized = (command) {
        if (!mounted) return;
        _executeVoiceCommand(command);
      };
    } catch (e) {
      debugPrint('Failed to initialize voice assistant: $e');
    }
  }

  Future<void> _executeVoiceCommand(VoiceCommand command) async {
    if (!mounted) return;

    _hideVoiceDialog();
    await _voiceService.stopListening();

    setState(() {
      _isVoiceListening = false;
      _recognizedText = null;
    });

    switch (command.intent) {
      case 'zoom_in':
        _currentZoom = math.min(_currentZoom + 1, 20);
        _mapController.move(_mapController.camera.center, _currentZoom);
        _voiceService.speak('Zoomed in');
        break;

      case 'zoom_out':
        _currentZoom = math.max(_currentZoom - 1, 3);
        _mapController.move(_mapController.camera.center, _currentZoom);
        _voiceService.speak('Zoomed out');
        break;

      case 'pan_left':
        final currentCenter = _mapController.camera.center;
        final offset = 0.01; // degrees
        _mapController.move(
          LatLng(currentCenter.latitude, currentCenter.longitude - offset),
          _currentZoom,
        );
        _voiceService.speak('Moved left');
        break;

      case 'pan_right':
        final currentCenter = _mapController.camera.center;
        final offset = 0.01;
        _mapController.move(
          LatLng(currentCenter.latitude, currentCenter.longitude + offset),
          _currentZoom,
        );
        _voiceService.speak('Moved right');
        break;

      case 'pan_up':
        final currentCenter = _mapController.camera.center;
        final offset = 0.01;
        _mapController.move(
          LatLng(currentCenter.latitude + offset, currentCenter.longitude),
          _currentZoom,
        );
        _voiceService.speak('Moved up');
        break;

      case 'pan_down':
        final currentCenter = _mapController.camera.center;
        final offset = 0.01;
        _mapController.move(
          LatLng(currentCenter.latitude - offset, currentCenter.longitude),
          _currentZoom,
        );
        _voiceService.speak('Moved down');
        break;

      case 'center_my_location':
        await _goToMyLocation();
        _voiceService.speak('Centered on your location');
        break;

      case 'locate_geocode':
        if (_isRescuer) {
          final geocode = command.parameters['geocode'] as String?;
          if (geocode != null) {
            _codeController.text = geocode;
            await _handleLocateCode();
            _voiceService.speak('Locating geocode $geocode');
          }
        } else {
          _voiceService.speak('This command is only available for rescuers');
        }
        break;

      case 'show_rescuers':
        if (_isRescuer) {
          final rescuerCount = _activePeers.values
              .where((p) => p.role.toLowerCase() == 'rescuer')
              .length;
          _voiceService.speak('There are $rescuerCount rescuers nearby');
        } else {
          final rescuerCount = _activePeers.values
              .where((p) => p.role.toLowerCase() == 'rescuer')
              .length;
          if (rescuerCount > 0) {
            _voiceService.speak(
              'There are $rescuerCount rescuers nearby. Tap a rescuer marker to send SOS.',
            );
          } else {
            _voiceService.speak('No rescuers are currently nearby');
          }
        }
        break;

      case 'send_location_to_rescuer':
        if (_isVictim && _activePeers.isNotEmpty) {
          final rescuers = _activePeers.values
              .where((p) => p.role.toLowerCase() == 'rescuer')
              .toList();
          if (rescuers.isNotEmpty) {
            await _sendSOSWithGeocode(rescuers.first.username);
          } else {
            _voiceService.speak('No rescuers available');
          }
        } else {
          _voiceService.speak('No rescuers available');
        }
        break;

      case 'show_sos_alerts':
        if (_isRescuer) {
          final sosCount = _activePeers.values
              .where((p) => p.isSOSActive)
              .length;
          if (sosCount > 0) {
            _voiceService.speak(
              'There are $sosCount active SOS alerts. Check the map for locations.',
            );
          } else {
            _voiceService.speak('No active SOS alerts');
          }
        } else {
          _voiceService.speak('This command is only available for rescuers');
        }
        break;

      case 'mark_rescued':
        if (_isRescuer) {
          final username = command.parameters['username'] as String?;
          if (username != null && _activePeers.containsKey(username)) {
            // Remove peer from map (simulating rescue)
            setState(() {
              _activePeers.remove(username);
              _peerMarkers.remove(username);
              _sosMarkers.remove(username);
            });
            _voiceService.speak('Marked $username as rescued');
          } else {
            _voiceService.speak('User not found');
          }
        } else {
          _voiceService.speak('This command is only available for rescuers');
        }
        break;

      case 'send_sos':
        if (_isVictim) {
          if (_activePeers.isNotEmpty) {
            final rescuers = _activePeers.values
                .where((p) => p.role.toLowerCase() == 'rescuer')
                .toList();
            if (rescuers.isNotEmpty) {
              await _sendSOSWithGeocode(rescuers.first.username);
            } else {
              _voiceService.speak('No rescuers available to send SOS');
            }
          } else {
            _voiceService.speak('No rescuers available to send SOS');
          }
        } else {
          _voiceService.speak('SOS is only available for victims');
        }
        break;

      case 'stop_sos':
        if (_isVictim && _sosService.isSOSActive) {
          _handleStopSOS();
          _voiceService.speak('SOS deactivated');
        } else {
          _voiceService.speak('No active SOS to stop');
        }
        break;

      case 'toggle_grid':
        if (_isRescuer) {
          _toggleGrid();
          _voiceService.speak(_gridVisible ? 'Grid shown' : 'Grid hidden');
        } else {
          _voiceService.speak('Grid controls are only available for rescuers');
        }
        break;

      case 'hide_grid':
        if (_isRescuer) {
          if (_gridVisible) {
            _toggleGrid();
            _voiceService.speak('Grid hidden');
          } else {
            _voiceService.speak('Grid is already hidden');
          }
        } else {
          _voiceService.speak('Grid controls are only available for rescuers');
        }
        break;

      case 'show_help':
        _showVoiceCommandsHelp();
        break;

      default:
        _voiceService.speak(
          'Command not recognized. Say help for available commands',
        );
    }
  }

  void _showVoiceCommandsHelp() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.mic, color: Colors.blue),
            SizedBox(width: 12),
            Text('Voice Commands'),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: _voiceService.getAvailableCommands().map((line) {
              if (line.isEmpty) {
                return const SizedBox(height: 8);
              }
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  line,
                  style: line.startsWith('  •')
                      ? Theme.of(context).textTheme.bodyMedium
                      : Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                ),
              );
            }).toList(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleVoiceListening({bool continuous = false}) async {
    if (_isVoiceListening) {
      await _voiceService.stopListening();
      _hideVoiceDialog();
      setState(() {
        _isVoiceListening = false;
        _recognizedText = null;
      });
    } else {
      final started = await _voiceService.startListening(
        continuous: continuous,
      );
      if (started) {
        _showVoiceDialog();
        setState(() {
          _isVoiceListening = true;
        });
      } else {
        _showSnackBar(
          'Failed to start voice recognition. Please check microphone permissions.',
          isError: true,
        );
      }
    }
  }

  void _showVoiceDialog() {
    _hideVoiceDialog();

    _voiceDialogOverlay = OverlayEntry(
      builder: (context) => VoiceListeningDialog(
        isListening: _isVoiceListening,
        recognizedText: _recognizedText,
        onCancel: () async {
          await _voiceService.stopListening();
          _hideVoiceDialog();
          setState(() {
            _isVoiceListening = false;
            _recognizedText = null;
          });
        },
      ),
    );

    Overlay.of(context).insert(_voiceDialogOverlay!);
  }

  void _hideVoiceDialog() {
    if (_voiceDialogOverlay != null) {
      try {
        _voiceDialogOverlay?.remove();
      } catch (e) {
        debugPrint('Error removing voice dialog overlay: $e');
      }
      _voiceDialogOverlay = null;
    }
  }

  void _updatePeerMarker(ActivePeer peer) {
    _peerMarkers[peer.username] = createPeerMarker(
      peer: peer,
      onTap: () => _showPeerBottomSheet(
        peer.username,
        peer.role,
        peer.position,
        isSOS: peer.isSOSActive,
      ),
    );
  }

  void _showPeerBottomSheet(
    String username,
    String role,
    LatLng position, {
    bool isSOS = false,
  }) {
    showModalBottomSheet(
      context: context,
      builder: (context) => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: isSOS ? Colors.red.shade50 : null,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        username,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: isSOS ? Colors.red : null,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: isSOS
                                  ? Colors.red
                                  : Theme.of(context).colorScheme.primary,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              role.toUpperCase(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          if (isSOS) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.red,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.emergency,
                                    color: Colors.white,
                                    size: 16,
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'SOS',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Location: ${position.latitude.toStringAsFixed(6)}, ${position.longitude.toStringAsFixed(6)}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            // Show geocode for the peer's location (for rescuers) or current user's location (for victims)
            if (_geoService != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.primary.withOpacitySafe(0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Theme.of(
                      context,
                    ).colorScheme.primary.withOpacitySafe(0.3),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.location_on,
                      color: Theme.of(context).colorScheme.primary,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isRescuer
                                ? '$username\'s GeoCode'
                                : 'Your GeoCode',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Colors.grey[600],
                                  fontSize: 11,
                                ),
                          ),
                          Text(
                            _geoService!.latLonToCode(
                              position.latitude,
                              position.longitude,
                            ),
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  fontFamily: 'monospace',
                                  letterSpacing: 2,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            // Victim-specific actions (send SOS to rescuer)
            if (_isVictim && role == 'rescuer') ...[
              // Send SOS with Geocode button
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Colors.red, Colors.red.shade700],
                  ),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.red.withOpacitySafe(0.4),
                      blurRadius: 8,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    _sendSOSWithGeocode(username);
                  },
                  icon: const Icon(Icons.emergency, size: 24),
                  label: const Text(
                    'Send SOS with GeoCode',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  _sendMyCodeToPeer(username);
                },
                icon: const Icon(Icons.send),
                label: const Text('Send My Code (Chat Only)'),
              ),
              const SizedBox(height: 8),
            ],
            // Rescuer-specific actions
            if (_isRescuer) ...[
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  // Navigate to peer location
                  _mapController.move(position, math.max(_currentZoom, 18));
                },
                icon: const Icon(Icons.navigation),
                label: const Text('Navigate to Location'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
              ),
              const SizedBox(height: 8),
              if (role == 'victim' && isSOS) ...[
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    // Mark as rescued (remove from map)
                    setState(() {
                      _activePeers.remove(username);
                      _peerMarkers.remove(username);
                      _sosMarkers.remove(username);
                    });
                    _showSnackBar(
                      'Marked $username as rescued',
                      isError: false,
                    );
                  },
                  icon: const Icon(Icons.check_circle),
                  label: const Text('Mark as Rescued'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ],
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ChatScreen()),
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

  void _showSOSAlert(String username, String role, LatLng position) {
    if (!mounted) return;

    // Create special SOS marker
    setState(() {
      _sosMarkers[username] = Marker(
        point: position,
        width: 80,
        height: 80,
        child: Container(
          decoration: BoxDecoration(
            color: Colors.red.withOpacitySafe(0.2),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.red, width: 4),
            boxShadow: [
              BoxShadow(
                color: Colors.red.withOpacitySafe(0.5),
                blurRadius: 15,
                spreadRadius: 5,
              ),
            ],
          ),
          child: const Icon(Icons.emergency, color: Colors.red, size: 50),
        ),
      );
    });

    // Center map on SOS location
    _mapController.move(position, math.max(_currentZoom, 18));

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.red.shade50,
        title: Row(
          children: [
            const Icon(Icons.emergency, color: Colors.red, size: 32),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'SOS ALERT!',
                style: TextStyle(
                  color: Colors.red,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$username ($role) needs immediate assistance!',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 12),
            Text(
              'Location: ${position.latitude.toStringAsFixed(6)}, ${position.longitude.toStringAsFixed(6)}',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _mapController.move(position, math.max(_currentZoom, 18));
            },
            child: const Text('Navigate to Location'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: const Text('Acknowledged'),
          ),
        ],
      ),
    );

    // Announce via voice service
    _voiceService.speak(
      'SOS alert received from $username. Immediate assistance needed at location ${position.latitude.toStringAsFixed(4)}, ${position.longitude.toStringAsFixed(4)}',
    );
  }

  Future<void> _sendMyCodeToPeer(String peerUsername) async {
    if (_currentLocation == null ||
        _geoService == null ||
        _currentUsername == null) {
      _showSnackBar('Location not available', isError: true);
      return;
    }
    try {
      final code = _geoService!.latLonToCode(
        _currentLocation!.latitude,
        _currentLocation!.longitude,
      );
      final message = 'Help! My code is: $code';
      await _authDb.saveMessage(
        sender: _currentUsername!,
        receiver: peerUsername,
        message: message,
      );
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

  Future<void> _sendSOSWithGeocode(String rescuerUsername) async {
    if (_currentLocation == null ||
        _geoService == null ||
        _currentUsername == null) {
      _showSnackBar('Location not available', isError: true);
      return;
    }

    try {
      // Convert location to geocode
      final geocode = _geoService!.latLonToCode(
        _currentLocation!.latitude,
        _currentLocation!.longitude,
      );

      // Show confirmation dialog
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Row(
            children: const [
              Icon(Icons.emergency, color: Colors.red, size: 28),
              SizedBox(width: 12),
              Text('Send SOS Alert?'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'This will send an emergency SOS alert to all rescuers with your location geocode.',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.primary.withOpacitySafe(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Your GeoCode:',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      geocode,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'monospace',
                        letterSpacing: 3,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Target: $rescuerUsername (Rescuer)',
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
              ),
              child: const Text('Send SOS'),
            ),
          ],
        ),
      );

      if (confirm != true) return;

      // Broadcast HELP message with geocode
      _peerSync.broadcastHELP(
        username: _currentUsername!,
        role: widget.role,
        geocode: geocode,
        position: _currentLocation!,
      );

      // Also activate SOS service
      await _sosService.activateSOS(
        username: _currentUsername!,
        role: widget.role,
        position: _currentLocation!,
      );

      setState(() {});

      _showSnackBar(
        'SOS ALERT SENT! GeoCode: $geocode - Rescuers have been notified.',
        isError: false,
      );
    } catch (e) {
      _showSnackBar('Failed to send SOS: $e', isError: true);
    }
  }

  void _handleHELPReceived(
    String username,
    String role,
    String geocode,
    LatLng? providedPosition,
  ) {
    if (!mounted) return;

    LatLng? sosPosition = providedPosition;

    // Decode geocode to get location if position not provided
    if (sosPosition == null && _geoService != null) {
      try {
        final (lat, lon) = _geoService!.codeToLatLon(geocode);
        sosPosition = LatLng(lat, lon);
      } catch (e) {
        _showSnackBar('Failed to decode geocode: $e', isError: true);
        return;
      }
    }

    if (sosPosition == null) {
      _showSnackBar('Unable to determine SOS location', isError: true);
      return;
    }

    // Create special SOS marker
    _sosMarkers[username] = Marker(
      point: sosPosition,
      width: 80,
      height: 80,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.red.withOpacitySafe(0.2),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.red, width: 4),
          boxShadow: [
            BoxShadow(
              color: Colors.red.withOpacitySafe(0.5),
              blurRadius: 15,
              spreadRadius: 5,
            ),
          ],
        ),
        child: const Icon(Icons.emergency, color: Colors.red, size: 50),
      ),
    );

    setState(() {});

    // Center map on SOS location
    _mapController.move(sosPosition, math.max(_currentZoom, 18));

    // Show popup notification
    _showHELPAlert(username, role, geocode, sosPosition);

    // Announce via voice service
    final voiceService = VoiceCommandService();
    voiceService.speak(
      'HELP received from $username. GeoCode is $geocode. Immediate assistance needed!',
    );
  }

  void _showHELPAlert(
    String username,
    String role,
    String geocode,
    LatLng position,
  ) {
    if (!mounted) return;

    // Create timed visual indicator
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.red.shade50,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Colors.red, width: 3),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(
                color: Colors.red,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.emergency, color: Colors.white, size: 32),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'HELP RECEIVED!',
                style: TextStyle(
                  color: Colors.red,
                  fontWeight: FontWeight.bold,
                  fontSize: 20,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$username ($role) needs immediate assistance!',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.red, width: 2),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'GeoCode:',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    geocode,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'monospace',
                      letterSpacing: 3,
                      color: Colors.red,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Location: ${position.latitude.toStringAsFixed(6)}, ${position.longitude.toStringAsFixed(6)}',
              style: TextStyle(fontSize: 12, color: Colors.grey[700]),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              // Highlight the geocode cell
              if (_geoService != null) {
                try {
                  final (x, y) = _geoService!.latLonToXY(
                    position.latitude,
                    position.longitude,
                  );
                  setState(() {
                    _highlightPolygon = _buildCellPolygon(
                      _geoService!,
                      x,
                      x + 1,
                      y,
                      y + 1,
                      borderColor: Colors.red,
                      fillColor: Colors.red.withOpacitySafe(0.3),
                    );
                  });
                } catch (e) {
                  // ignore
                }
              }
            },
            child: const Text('Highlight Location'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
            child: const Text('Acknowledged'),
          ),
        ],
      ),
    );

    // Auto-remove marker after 30 seconds
    Timer(const Duration(seconds: 30), () {
      if (mounted && _sosMarkers.containsKey(username)) {
        setState(() {
          _sosMarkers.remove(username);
        });
      }
    });
  }

  Future<void> _handleLocateCode() async {
    if (_isVictim) {
      _showSnackBar(
        'Code location is only available for Rescuers',
        isError: true,
      );
      return;
    }

    final code = _codeController.text.trim().toUpperCase();
    if (code.length != 5) {
      _showSnackBar('Please enter a 5-character Base-36 code.', isError: true);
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
          fillColor: Colors.yellow.withOpacitySafe(0.3),
        );
      });

      _showSnackBar('Highlighted cell for $code.');
    } catch (error) {
      _showSnackBar('Unable to locate code: $error', isError: true);
    }
  }

  void _startLocationTracking() async {
    if (Platform.isWindows) {
      // Mock location for Windows testing
      if (mounted) {
        setState(() {
          _currentLocation = _arenaCenter ?? const LatLng(18.4636, 73.8682);
        });
        _mapController.move(_currentLocation!, _currentZoom);
      }
      return;
    }

    try {
      // Check if location service is enabled
      var serviceEnabled = await _location.serviceEnabled();
      if (!serviceEnabled) {
        serviceEnabled = await _location.requestService();
        if (!serviceEnabled) {
          if (mounted) {
            _showSnackBar(
              'Location services are disabled. Please enable them in settings.',
              isError: true,
            );
          }
          return;
        }
      }

      // Check and request location permission
      var permission = await _location.hasPermission();
      if (permission == PermissionStatus.denied) {
        permission = await _location.requestPermission();
        if (permission != PermissionStatus.granted) {
          if (mounted) {
            _showSnackBar(
              'Location permission is required for accurate positioning.',
              isError: true,
            );
          }
          return;
        }
      }

      if (permission == PermissionStatus.deniedForever) {
        if (mounted) {
          _showSnackBar(
            'Location permission permanently denied. Please enable it in app settings.',
            isError: true,
          );
        }
        return;
      }

      // Configure location settings for high accuracy
      await _location.changeSettings(
        accuracy: LocationAccuracy.high,
        interval: 1000, // Update every second
        distanceFilter: 5, // Update when moved 5 meters
      );

      // Get initial location
      final locationData = await _location.getLocation();
      if (locationData.latitude != null && locationData.longitude != null) {
        final accuracy = locationData.accuracy ?? 0.0;
        if (mounted) {
          setState(() {
            _currentLocation = LatLng(
              locationData.latitude!,
              locationData.longitude!,
            );
          });

          // Center map on current location
          _mapController.move(_currentLocation!, _currentZoom);

          // Start peer sync if not already running (retry if it failed earlier)
          if (!_peerSync.isRunning &&
              _currentUsername != null &&
              _currentLocation != null) {
            try {
              await _initializePeerSync();
              // Update sync active status after initialization
              if (mounted) {
                setState(() {
                  _syncActive = _peerSync.isRunning;
                });
              }
            } catch (e) {
              debugPrint('Failed to start peer sync after location: $e');
              if (mounted) {
                _showSnackBar('Failed to start peer sync: $e', isError: true);
              }
            }
          }

          // Update peer sync if running
          if (_peerSync.isRunning &&
              _currentUsername != null &&
              _currentLocation != null) {
            _peerSync.updateLocation(
              username: _currentUsername!,
              role: widget.role,
              position: _currentLocation!,
            );
          }

          // Show accuracy info if low
          if (accuracy > 50) {
            _showSnackBar(
              'Location accuracy: ${accuracy.toStringAsFixed(0)}m. Move to an open area for better accuracy.',
              isError: false,
            );
          }
        }
      } else {
        if (mounted) {
          _showSnackBar(
            'Unable to get location. Please check GPS settings.',
            isError: true,
          );
        }
      }

      // Listen for location updates
      _locationSubscription = _location.onLocationChanged.listen(
        (data) {
          if (data.latitude != null && data.longitude != null) {
            if (mounted) {
              setState(() {
                _currentLocation = LatLng(data.latitude!, data.longitude!);
              });

              // Update peer sync if running
              if (_peerSync.isRunning &&
                  _currentUsername != null &&
                  _currentLocation != null) {
                _peerSync.updateLocation(
                  username: _currentUsername!,
                  role: widget.role,
                  position: _currentLocation!,
                );
              }
            }
          }
        },
        onError: (error) {
          debugPrint('Location stream error: $error');
          if (mounted) {
            _showSnackBar(
              'Location update error: ${error.toString()}',
              isError: true,
            );
          }
        },
      );
    } catch (e) {
      debugPrint('Location tracking error: $e');
      if (mounted) {
        _showSnackBar('Failed to start location tracking: $e', isError: true);
      }
    }
  }

  void _toggleGrid() {
    if (!_isRescuer) {
      _showSnackBar(
        'Grid tools are only available for Rescuers',
        isError: true,
      );
      return;
    }
    setState(() => _gridVisible = !_gridVisible);
    _updateGridOverlay();
  }

  void _updateGridOverlay() {
    if (!mounted) return;
    if (!_isRescuer || !_gridVisible || _geoService == null) {
      setState(() => _gridPolygons = []);
      return;
    }

    final camera = _mapController.camera;
    final bounds = camera.visibleBounds;

    final service = _geoService!;
    final zoom = camera.zoom;

    if (zoom < 15) {
      setState(() => _gridPolygons = []);
      return;
    }

    final stepCells = zoom < 18 ? 10 : 1;
    final maxIndex = service.gridCellsPerSide - 1;

    // Add bounds checking to prevent invalid calculations
    int clampIndex(num value) {
      if (value.isNaN || value.isInfinite) return 0;
      return value.clamp(0, maxIndex).toInt();
    }

    int lonToIndex(double lon) {
      if (lon.isNaN || lon.isInfinite) return 0;
      return clampIndex(
        ((lon - service.leftLon) * service.metersPerDegLon) / service.cellSizeM,
      );
    }

    int latToIndex(double lat) {
      if (lat.isNaN || lat.isInfinite) return 0;
      return clampIndex(
        ((service.topLat - lat) * service.metersPerDegLat) / service.cellSizeM,
      );
    }

    final startX = lonToIndex(bounds.west);
    final endX = lonToIndex(bounds.east);
    final startY = latToIndex(bounds.north);
    final endY = latToIndex(bounds.south);

    final newPolygons = <Polygon>[];
    for (var y = startY; y <= endY; y += stepCells) {
      for (var x = startX; x <= endX; x += stepCells) {
        newPolygons.add(
          _buildCellPolygon(
            service,
            x,
            math.min(x + stepCells, endX + 1),
            y,
            math.min(y + stepCells, endY + 1),
            borderColor: zoom >= 18
                ? Colors.white.withOpacitySafe(0.4)
                : Colors.white.withOpacitySafe(0.2),
          ),
        );
      }
    }

    setState(() => _gridPolygons = newPolygons);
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
    final west =
        service.leftLon +
        (startX * service.cellSizeM) / service.metersPerDegLon;
    final east =
        service.leftLon + (endX * service.cellSizeM) / service.metersPerDegLon;
    final north =
        service.topLat - (startY * service.cellSizeM) / service.metersPerDegLat;
    final south =
        service.topLat - (endY * service.cellSizeM) / service.metersPerDegLat;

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
      return Scaffold(
        body: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Theme.of(context).colorScheme.primary.withOpacitySafe(0.1),
                Theme.of(context).colorScheme.secondary.withOpacitySafe(0.05),
                Colors.white,
              ],
            ),
          ),
          child: const Center(
            child: GeoCodeXLoadingAnimation(
              message: 'Loading map and location data...',
              size: 80,
            ),
          ),
        ),
      );
    }

    final highlightPolygons = <Polygon>[];
    if (_highlightPolygon != null) {
      highlightPolygons.add(_highlightPolygon!);
    }

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: Theme.of(
          context,
        ).colorScheme.primary.withOpacitySafe(0.95),
        elevation: 0,
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Theme.of(context).colorScheme.primary,
                Theme.of(context).colorScheme.primary.withOpacitySafe(0.8),
              ],
            ),
          ),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: Colors.white.withOpacitySafe(0.25),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Colors.white.withOpacitySafe(0.3),
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacitySafe(0.1),
                    blurRadius: 6,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: const GeoCodeXLogo(
                size: 28,
                showText: false,
                animated: false,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'GeoCodeX',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: 1,
                      fontSize: 16,
                      shadows: [
                        Shadow(
                          color: Colors.black.withOpacitySafe(0.2),
                          blurRadius: 3,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 1),
                  Text(
                    '${widget.role.toUpperCase()} Mode',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.white.withOpacitySafe(0.95),
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.3,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          // Sync Status Badge
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 4),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: _syncActive
                  ? Colors.green.withOpacitySafe(0.25)
                  : Colors.white.withOpacitySafe(0.15),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _syncActive
                    ? Colors.green.shade300
                    : Colors.white.withOpacitySafe(0.3),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacitySafe(0.1),
                  blurRadius: 3,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.sync,
                  color: _syncActive ? Colors.green.shade300 : Colors.white70,
                  size: 14,
                ),
                const SizedBox(width: 4),
                Text(
                  '${_peerMarkers.length}',
                  style: TextStyle(
                    color: _syncActive ? Colors.green.shade300 : Colors.white70,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          // Voice Assistant Button
          Container(
            margin: const EdgeInsets.only(right: 4),
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: _isVoiceListening
                  ? Colors.red.withOpacitySafe(0.2)
                  : Colors.white.withOpacitySafe(0.15),
              shape: BoxShape.circle,
              border: Border.all(
                color: _isVoiceListening
                    ? Colors.red.withOpacitySafe(0.5)
                    : Colors.white.withOpacitySafe(0.3),
                width: 1.0,
              ),
            ),
            child: IconButton(
              icon: Icon(
                _isVoiceListening ? Icons.mic : Icons.mic_none,
                color: _isVoiceListening ? Colors.red.shade300 : Colors.white,
                size: 18,
              ),
              tooltip: _isVoiceListening ? 'Stop Listening' : 'Voice Commands',
              onPressed: () => _toggleVoiceListening(continuous: true),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
            ),
          ),
          // Chat Button with Badge
          Container(
            margin: const EdgeInsets.only(right: 4),
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: Colors.white.withOpacitySafe(0.15),
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withOpacitySafe(0.3),
                width: 1.0,
              ),
            ),
            child: Stack(
              children: [
                IconButton(
                  icon: const Icon(Icons.chat_bubble_outline),
                  color: Colors.white,
                  iconSize: 18,
                  tooltip: 'Chat',
                  onPressed: () async {
                    final result = await Navigator.push<String>(
                      context,
                      MaterialPageRoute(builder: (_) => const ChatScreen()),
                    );
                    if (_currentUsername != null) {
                      final count = await _authDb.getUnreadCount(
                        _currentUsername!,
                      );
                      setState(() => _unreadChatCount = count);
                    }
                    if (result != null && _geoService != null) {
                      _codeController.text = result;
                      _handleLocateCode();
                    }
                  },
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
                if (_unreadChatCount > 0)
                  Positioned(
                    right: 4,
                    top: 4,
                    child: Container(
                      padding: const EdgeInsets.all(2.5),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.error,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacitySafe(0.2),
                            blurRadius: 2,
                          ),
                        ],
                      ),
                      constraints: const BoxConstraints(
                        minWidth: 14,
                        minHeight: 14,
                      ),
                      child: Text(
                        _unreadChatCount > 99 ? '99+' : '$_unreadChatCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 8,
                          fontWeight: FontWeight.bold,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // Menu Button
          Container(
            margin: const EdgeInsets.only(right: 8),
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: Colors.white.withOpacitySafe(0.15),
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withOpacitySafe(0.3),
                width: 1.0,
              ),
            ),
            child: PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, color: Colors.white, size: 18),
              iconSize: 18,
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              onSelected: (value) {
                if (value == 'logout') {
                  _handleLogout();
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'logout',
                  child: Row(
                    children: const [
                      Icon(Icons.logout, size: 20),
                      SizedBox(width: 12),
                      Text('Logout'),
                    ],
                  ),
                ),
              ],
            ),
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
                flags: InteractiveFlag.all,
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
              MarkerLayer(
                markers: [
                  ..._staticMarkers,
                  ..._peerMarkers.values,
                  ..._sosMarkers.values, // SOS markers on top
                  // Google Maps-style current location marker
                  if (_currentLocation != null)
                    createGoogleMapsLocationMarker(
                      position: _currentLocation!,
                      isCurrentLocation: true,
                      size: 18.0,
                    ),
                ],
              ),
            ],
          ),
          if (_isRescuer)
            Positioned(
              top: 16,
              left: 16,
              right: 16,
              child: Card(
                elevation: 8,
                margin: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.search,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Locate GeoCode',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _codeController,
                        textCapitalization: TextCapitalization.characters,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 16,
                          letterSpacing: 2,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Enter 5-character Base-36 code',
                          hintText: 'e.g., A1B2C',
                          prefixIcon: const Icon(Icons.location_searching),
                          suffixIcon: _codeController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear),
                                  onPressed: () {
                                    _codeController.clear();
                                    setState(() {});
                                  },
                                )
                              : null,
                          filled: true,
                        ),
                        maxLength: 5,
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 8),
                      ElevatedButton.icon(
                        onPressed: _handleLocateCode,
                        icon: const Icon(Icons.location_on),
                        label: const Text('Locate Code'),
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (_isRescuer)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: FloatingActionButton.extended(
                heroTag: 'toggle_grid',
                onPressed: _toggleGrid,
                backgroundColor: _gridVisible
                    ? Theme.of(context).colorScheme.primary
                    : Colors.grey,
                icon: Icon(_gridVisible ? Icons.grid_on : Icons.grid_off),
                label: Text(_gridVisible ? 'Hide Grid' : 'Show Grid'),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: FloatingActionButton.extended(
              heroTag: 'my_location',
              onPressed: _goToMyLocation,
              icon: const Icon(Icons.my_location),
              label: const Text('My Location'),
            ),
          ),
          if (_isVictim) ...[
            FloatingActionButton.extended(
              heroTag: 'share_location',
              onPressed: _handleSendHelp,
              backgroundColor: _sosService.isSOSActive
                  ? Colors.green
                  : Theme.of(context).colorScheme.error,
              icon: Icon(
                _sosService.isSOSActive ? Icons.check : Icons.emergency,
              ),
              label: Text(_sosService.isSOSActive ? 'Stop SOS' : 'Send SOS'),
            ),
            if (_sosService.isSOSActive)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: FloatingActionButton.extended(
                  heroTag: 'stop_sos',
                  onPressed: _handleStopSOS,
                  backgroundColor: Colors.green,
                  icon: const Icon(Icons.stop),
                  label: const Text('Resolve SOS'),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _handleSendHelp() async {
    if (_currentLocation == null || _currentUsername == null) {
      _showSnackBar('Location not available', isError: true);
      return;
    }

    if (_sosService.isSOSActive) {
      _handleStopSOS();
      return;
    }

    if (_peerSync.isRunning) {
      await _sosService.activateSOS(
        username: _currentUsername!,
        role: widget.role,
        position: _currentLocation!,
      );
      setState(() {});
      _showSnackBar(
        'SOS ALERT ACTIVATED! Rescuers have been notified.',
        isError: false,
      );
    } else {
      _showSnackBar('Peer sync not active', isError: true);
    }
  }

  void _handleStopSOS() {
    _sosService.deactivateSOS();
    setState(() {});
    _showSnackBar('SOS resolved. Thank you for updating!');
  }

  Future<void> _goToMyLocation() async {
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
      final data = await _location.getLocation();
      if (data.latitude == null || data.longitude == null) {
        _showSnackBar('Unable to get location', isError: true);
        return;
      }
      final destination = LatLng(data.latitude!, data.longitude!);

      // Update current location state so marker appears
      setState(() {
        _currentLocation = destination;
      });

      // Center map on location
      _mapController.move(destination, math.max(_currentZoom, 16));

      // Update peer sync if running
      if (_peerSync.isRunning &&
          _currentUsername != null &&
          _currentLocation != null) {
        _peerSync.updateLocation(
          username: _currentUsername!,
          role: widget.role,
          position: _currentLocation!,
        );
      }

      _showSnackBar('Centered on your current location.');
    } catch (e) {
      _showSnackBar('Failed to locate: $e', isError: true);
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
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Logout'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      _peerSync.stop();
      await _authService.logout();
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const AuthSetupScreen()),
      );
    }
  }
}
