import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../utils/color_extensions.dart';

/// Google Maps-style location marker widget.
/// Creates a blue pulsing dot for current location, similar to Google Maps.
class GoogleMapsLocationMarker extends StatefulWidget {
  final LatLng position;
  final double size;
  final bool isCurrentLocation;

  const GoogleMapsLocationMarker({
    super.key,
    required this.position,
    this.size = 20.0,
    this.isCurrentLocation = true,
  });

  @override
  State<GoogleMapsLocationMarker> createState() =>
      _GoogleMapsLocationMarkerState();
}

class _GoogleMapsLocationMarkerState extends State<GoogleMapsLocationMarker>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    if (widget.isCurrentLocation) {
      _pulseController = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1500),
      )..repeat();

      _pulseAnimation = Tween<double>(begin: 0.8, end: 1.2).animate(
        CurvedAnimation(
          parent: _pulseController,
          curve: Curves.easeInOut,
        ),
      );
    }
  }

  @override
  void dispose() {
    if (widget.isCurrentLocation) {
      _pulseController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isCurrentLocation) {
      return AnimatedBuilder(
        animation: _pulseAnimation,
        builder: (context, child) {
          final pulseValue = _pulseAnimation.value;
          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              // Outer pulsing ring (light blue)
              Container(
                width: widget.size * 2.5 * pulseValue,
                height: widget.size * 2.5 * pulseValue,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF4285F4).withOpacitySafe(0.2),
                ),
              ),
              // Middle pulsing ring (medium blue)
              Container(
                width: widget.size * 1.8 * pulseValue,
                height: widget.size * 1.8 * pulseValue,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF4285F4).withOpacitySafe(0.3),
                ),
              ),
              // Main blue dot (Google Maps style)
              Container(
                width: widget.size * 1.2,
                height: widget.size * 1.2,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF4285F4), // Google Blue
                  border: Border.all(
                    color: Colors.white,
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacitySafe(0.2),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
              // Inner white dot
              Container(
                width: widget.size * 0.4,
                height: widget.size * 0.4,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                ),
              ),
            ],
          );
        },
      );
    } else {
      return Container(
        width: widget.size * 1.2,
        height: widget.size * 1.2,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFF4285F4), // Google Blue
          border: Border.all(
            color: Colors.white,
            width: 2,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacitySafe(0.25),
              blurRadius: 6,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Center(
          child: Container(
            width: widget.size * 0.4,
            height: widget.size * 0.4,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
            ),
          ),
        ),
      );
    }
  }
}

/// Creates a Google Maps-style Marker for current location.
Marker createGoogleMapsLocationMarker({
  required LatLng position,
  bool isCurrentLocation = true,
  double size = 20.0,
}) {
  return Marker(
    point: position,
    width: size * 3.5,
    height: size * 3.5,
    alignment: Alignment.center,
    child: GoogleMapsLocationMarker(
      position: position,
      size: size,
      isCurrentLocation: isCurrentLocation,
    ),
  );
}

