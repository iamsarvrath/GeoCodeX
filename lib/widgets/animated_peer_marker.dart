import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import '../models/active_peer.dart';
import '../utils/color_extensions.dart';

/// Animated marker widget for displaying active peers on the map.
class AnimatedPeerMarker extends StatefulWidget {
  final ActivePeer peer;
  final VoidCallback? onTap;

  const AnimatedPeerMarker({
    super.key,
    required this.peer,
    this.onTap,
  });

  @override
  State<AnimatedPeerMarker> createState() => _AnimatedPeerMarkerState();
}

class _AnimatedPeerMarkerState extends State<AnimatedPeerMarker>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.8, end: 1.2).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Color(widget.peer.markerColor);
    final isSOS = widget.peer.isSOSActive;

    return GestureDetector(
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: _pulseAnimation,
        builder: (context, child) {
          return Transform.scale(
            scale: isSOS ? _pulseAnimation.value : 1.0,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                // Pulsing outer ring for SOS
                if (isSOS)
                  Container(
                    width: 70 * _pulseAnimation.value,
                    height: 70 * _pulseAnimation.value,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.red.withOpacitySafe(0.15),
                      border: Border.all(
                        color: Colors.red.withOpacitySafe(0.4),
                        width: 2,
                      ),
                    ),
                  ),
                // Google Maps-style shadow
                Positioned(
                  bottom: -2,
                  child: Container(
                    width: 40,
                    height: 20,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.black.withOpacitySafe(0.2),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacitySafe(0.3),
                          blurRadius: 8,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                  ),
                ),
                // Main pin/droplet shape (Google Maps style)
                CustomPaint(
                  size: const Size(40, 50),
                  painter: _PinShapePainter(color: color),
                  child: Container(
                    width: 40,
                    height: 50,
                    padding: const EdgeInsets.only(top: 4),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        // Inner white circle
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: color.withOpacitySafe(0.3),
                              width: 1,
                            ),
                          ),
                          child: Icon(
                            _getIconForRole(widget.peer.role),
                            color: color,
                            size: 18,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // SOS indicator badge
                if (isSOS)
                  Positioned(
                    top: -4,
                    right: -4,
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.red,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white,
                          width: 2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacitySafe(0.3),
                            blurRadius: 4,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.emergency,
                        color: Colors.white,
                        size: 14,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  IconData _getIconForRole(String role) {
    switch (role.toLowerCase()) {
      case 'rescuer':
        return Icons.local_fire_department;
      case 'victim':
        return Icons.person;
      case 'admin':
        return Icons.admin_panel_settings;
      default:
        return Icons.location_on;
    }
  }
}

/// Custom painter for the Google Maps-style pin shape (droplet/pin)
class _PinShapePainter extends CustomPainter {
  final Color color;

  _PinShapePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final shadowPaint = Paint()
      ..color = Colors.black.withOpacitySafe(0.2)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);

    // Create droplet/pin shape
    final path = Path();
    final centerX = size.width / 2;
    final topRadius = size.width / 2 - 2;
    final bottomY = size.height - 6;

    // Top circle part
    path.addOval(Rect.fromCircle(
      center: Offset(centerX, topRadius + 2),
      radius: topRadius,
    ));

    // Bottom pointed triangle
    path.moveTo(centerX - 4, topRadius * 2 + 2);
    path.lineTo(centerX, bottomY);
    path.lineTo(centerX + 4, topRadius * 2 + 2);
    path.close();

    // Draw shadow first
    canvas.save();
    canvas.translate(1, 2);
    canvas.drawPath(path, shadowPaint);
    canvas.restore();

    // Draw main pin
    canvas.drawPath(path, paint);

    // Add highlight
    final highlightPaint = Paint()
      ..color = Colors.white.withOpacitySafe(0.3)
      ..style = PaintingStyle.fill;

    final highlightPath = Path();
    highlightPath.addOval(Rect.fromCircle(
      center: Offset(centerX - 2, topRadius + 1),
      radius: topRadius * 0.5,
    ));
    canvas.drawPath(highlightPath, highlightPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Creates a Marker from an ActivePeer.
Marker createPeerMarker({
  required ActivePeer peer,
  VoidCallback? onTap,
}) {
  return Marker(
    point: peer.position,
    width: 50,
    height: 60,
    alignment: Alignment.topCenter,
    child: AnimatedPeerMarker(
      peer: peer,
      onTap: onTap,
    ),
  );
}

