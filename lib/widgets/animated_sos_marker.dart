import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import '../utils/color_extensions.dart';
import 'package:latlong2/latlong.dart';

/// Animated marker for SOS signals with pulsing effect.
/// Returns a Marker widget for use with FlutterMap.
class AnimatedSOSMarker extends StatefulWidget {
  final LatLng position;
  final String username;
  final VoidCallback? onTap;

  const AnimatedSOSMarker({
    super.key,
    required this.position,
    required this.username,
    this.onTap,
  });

  @override
  State<AnimatedSOSMarker> createState() => _AnimatedSOSMarkerState();

  /// Factory method to create a Marker directly.
  static Marker createMarker({
    required LatLng position,
    required String username,
    VoidCallback? onTap,
  }) {
    return Marker(
      point: position,
      width: 100,
      height: 100,
      child: AnimatedSOSMarker(
        position: position,
        username: username,
        onTap: onTap,
      ),
    );
  }
}

class _AnimatedSOSMarkerState extends State<AnimatedSOSMarker>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _pulseAnimation;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.3, end: 0.7).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );

    _scaleAnimation = Tween<double>(begin: 1.0, end: 1.3).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return Stack(
            alignment: Alignment.center,
            children: [
              // Outer pulsing ring
              Transform.scale(
                scale: _scaleAnimation.value,
                child: Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.red.withOpacitySafe(_pulseAnimation.value),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.red.withOpacitySafe(_pulseAnimation.value * 0.8),
                        blurRadius: 20,
                        spreadRadius: 5,
                      ),
                    ],
                  ),
                ),
              ),
              // Middle ring
              Transform.scale(
                scale: 1.0 + (_scaleAnimation.value - 1.0) * 0.6,
                child: Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.red.withOpacitySafe((_pulseAnimation.value + 0.2).clamp(0.0, 1.0)),
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                ),
              ),
              // Center icon
              Container(
                width: 50,
                height: 50,
                decoration: const BoxDecoration(
                  color: Colors.red,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.red,
                      blurRadius: 10,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.emergency,
                  color: Colors.white,
                  size: 28,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
