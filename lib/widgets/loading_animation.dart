import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../utils/color_extensions.dart';
import 'geocodex_logo.dart';

/// Custom loading animation widget for GeoCodeX
class GeoCodeXLoadingAnimation extends StatefulWidget {
  final String? message;
  final double size;

  const GeoCodeXLoadingAnimation({super.key, this.message, this.size = 80.0});

  @override
  State<GeoCodeXLoadingAnimation> createState() =>
      _GeoCodeXLoadingAnimationState();
}

class _GeoCodeXLoadingAnimationState extends State<GeoCodeXLoadingAnimation>
    with TickerProviderStateMixin {
  late AnimationController _rotationController;
  late AnimationController _pulseController;
  late Animation<double> _rotationAnimation;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _rotationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _rotationAnimation = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _rotationController, curve: Curves.linear),
    );

    _pulseAnimation = Tween<double>(begin: 0.8, end: 1.2).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _rotationController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        AnimatedBuilder(
          animation: Listenable.merge([_rotationAnimation, _pulseAnimation]),
          builder: (context, child) {
            return Transform.scale(
              scale: _pulseAnimation.value,
              child: Transform.rotate(
                angle: _rotationAnimation.value * 2 * math.pi,
                child: CustomPaint(
                  size: Size(widget.size, widget.size),
                  painter: _GeoCodeXPainter(
                    progress: _rotationAnimation.value,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            );
          },
        ),
        if (widget.message != null) ...[
          const SizedBox(height: 28),
          AnimatedBuilder(
            animation: _pulseController,
            builder: (context, child) {
              return Opacity(
                opacity: 0.6 + (_pulseAnimation.value - 0.8) * 0.5,
                child: Text(
                  widget.message!,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5,
                  ),
                  textAlign: TextAlign.center,
                ),
              );
            },
          ),
        ],
        const SizedBox(height: 16),
        SizedBox(
          width: widget.size * 1.2,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              backgroundColor: Colors.grey[200],
              valueColor: AlwaysStoppedAnimation<Color>(
                Theme.of(context).colorScheme.primary,
              ),
              minHeight: 3,
            ),
          ),
        ),
      ],
    );
  }
}

class _GeoCodeXPainter extends CustomPainter {
  final double progress;
  final Color color;

  _GeoCodeXPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 8;

    // Draw multiple rotating arcs for layered effect
    for (int i = 0; i < 3; i++) {
      final arcPaint = Paint()
        ..color = color.withOpacitySafe(0.2 - (i * 0.05))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5 - (i * 1)
        ..strokeCap = StrokeCap.round;

      final offsetProgress = (progress + (i * 0.33)) % 1.0;
      final sweepAngle = math.pi * 1.2;
      final startAngle = offsetProgress * 2 * math.pi - math.pi / 2;

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius - (i * 3)),
        startAngle,
        sweepAngle,
        false,
        arcPaint,
      );
    }

    // Draw inner pulsing circles with gradient effect
    final pulseProgress = (math.sin(progress * 2 * math.pi) + 1) / 2;
    final innerRadius1 = radius * 0.35 * (0.7 + pulseProgress * 0.3);
    final innerRadius2 = radius * 0.2 * (0.6 + (1 - pulseProgress) * 0.4);

    // Outer pulsing circle with gradient
    final gradient1 = Paint()
      ..shader = RadialGradient(
        colors: [color, color.withOpacitySafe(0.5), color.withOpacitySafe(0.0)],
      ).createShader(Rect.fromCircle(center: center, radius: innerRadius1));
    canvas.drawCircle(center, innerRadius1, gradient1);

    // Inner pulsing circle
    final innerPaint2 = Paint()
      ..color = color.withOpacitySafe(0.8)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, innerRadius2, innerPaint2);

    // Draw location pin icon with better detail
    final iconPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    final pinSize = radius * 0.45;
    _drawLocationPin(canvas, center, pinSize, iconPaint);
  }

  void _drawLocationPin(
    Canvas canvas,
    Offset center,
    double size,
    Paint paint,
  ) {
    final path = Path();
    final pinHeight = size;
    final pinWidth = size * 0.7;

    // Pin shape
    path.moveTo(center.dx, center.dy - pinHeight / 2);
    path.lineTo(center.dx - pinWidth / 2, center.dy);
    path.lineTo(center.dx, center.dy + pinHeight / 4);
    path.lineTo(center.dx + pinWidth / 2, center.dy);
    path.close();

    canvas.drawPath(path, paint);

    // Center circle
    canvas.drawCircle(center, size * 0.15, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_GeoCodeXPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.color != color;
  }
}

/// Full screen loading splash for app initialization
class GeoCodeXSplashScreen extends StatelessWidget {
  final String? message;

  const GeoCodeXSplashScreen({super.key, this.message});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF6366F1), // Indigo
              Color(0xFF8B5CF6), // Purple
              Color(0xFF14B8A6), // Teal
            ],
            stops: [0.0, 0.5, 1.0],
          ),
        ),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // App Logo/Icon with animation
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacitySafe(0.2),
                      blurRadius: 25,
                      spreadRadius: 8,
                    ),
                  ],
                ),
                child: const GeoCodeXLogoAnimated(
                  size: 120,
                  color: Color(0xFF6366F1),
                  showText: false,
                ),
              ),
              const SizedBox(height: 32),
              // App Name
              Text(
                'GeoCodeX',
                style: Theme.of(context).textTheme.displayMedium?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 3,
                  shadows: [
                    Shadow(
                      color: Colors.black.withOpacitySafe(0.3),
                      blurRadius: 10,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Location-Based Rescue Platform',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: Colors.white.withOpacitySafe(0.9),
                  fontWeight: FontWeight.w300,
                ),
              ),
              const SizedBox(height: 48),
              if (message != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Text(
                    message!,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: Colors.white.withOpacitySafe(0.9),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
