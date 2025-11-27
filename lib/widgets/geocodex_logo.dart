import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../utils/color_extensions.dart';

/// GeoCodeX logo widget with customizable size and color.
class GeoCodeXLogo extends StatelessWidget {
  final double size;
  final Color? color;
  final bool showText;
  final bool animated;

  const GeoCodeXLogo({
    super.key,
    this.size = 64,
    this.color,
    this.showText = true,
    this.animated = false,
  });

  @override
  Widget build(BuildContext context) {
    final primaryColor = color ?? Theme.of(context).colorScheme.primary;
    
    Widget logoIcon = _GeoCodeXLogoIcon(
      size: size,
      color: primaryColor,
      animated: animated,
    );

    if (!showText) {
      return logoIcon;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        logoIcon,
        const SizedBox(height: 10),
        ShaderMask(
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              primaryColor,
              Color.lerp(primaryColor, const Color(0xFF8B5CF6), 0.5)!,
              Color.lerp(primaryColor, const Color(0xFF14B8A6), 0.3)!,
            ],
          ).createShader(bounds),
          child: Text(
            'GeoCodeX',
            style: TextStyle(
              fontSize: size * 0.42,
              fontWeight: FontWeight.w800,
              letterSpacing: 3,
              color: Colors.white,
              shadows: [
                Shadow(
                  color: primaryColor.withOpacitySafe(0.3),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Animated version of the logo.
class GeoCodeXLogoAnimated extends StatefulWidget {
  final double size;
  final Color? color;
  final bool showText;

  const GeoCodeXLogoAnimated({
    super.key,
    this.size = 64,
    this.color,
    this.showText = true,
  });

  @override
  State<GeoCodeXLogoAnimated> createState() => _GeoCodeXLogoAnimatedState();
}

class _GeoCodeXLogoAnimatedState extends State<GeoCodeXLogoAnimated>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _rotationAnimation;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);

    _rotationAnimation = Tween<double>(begin: -0.1, end: 0.1).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );

    _scaleAnimation = Tween<double>(begin: 0.95, end: 1.05).animate(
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
    final primaryColor = widget.color ?? Theme.of(context).colorScheme.primary;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Transform.scale(
          scale: _scaleAnimation.value,
          child: Transform.rotate(
            angle: _rotationAnimation.value,
            child: _GeoCodeXLogoIcon(
              size: widget.size,
              color: primaryColor,
              animated: true,
            ),
          ),
        );
      },
    );
  }
}

/// The actual logo icon painter.
class _GeoCodeXLogoIcon extends StatefulWidget {
  final double size;
  final Color color;
  final bool animated;

  const _GeoCodeXLogoIcon({
    required this.size,
    required this.color,
    this.animated = false,
  });

  @override
  State<_GeoCodeXLogoIcon> createState() => _GeoCodeXLogoIconState();
}

class _GeoCodeXLogoIconState extends State<_GeoCodeXLogoIcon>
    with SingleTickerProviderStateMixin {
  AnimationController? _pulseController;
  Animation<double>? _pulseAnimation;

  @override
  void initState() {
    super.initState();
    if (widget.animated) {
      _pulseController = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 2000),
      )..repeat(reverse: true);

      _pulseAnimation = Tween<double>(begin: 0.8, end: 1.0).animate(
        CurvedAnimation(parent: _pulseController!, curve: Curves.easeInOut),
      );
    } else {
      _pulseController = null;
      _pulseAnimation = null;
    }
  }

  @override
  void dispose() {
    _pulseController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget icon = CustomPaint(
      size: Size(widget.size, widget.size),
      painter: _GeoCodeXLogoPainter(
        color: widget.color,
        size: widget.size,
      ),
    );

    if (widget.animated && _pulseAnimation != null && _pulseController != null) {
      return AnimatedBuilder(
        animation: _pulseController!,
        builder: (context, child) {
          return Opacity(
            opacity: 0.7 + (_pulseAnimation!.value * 0.3),
            child: Transform.scale(
              scale: _pulseAnimation!.value,
              child: icon,
            ),
          );
        },
      );
    }

    return icon;
  }
}

/// Custom painter for the GeoCodeX logo.
/// Simple, clean location marker design.
class _GeoCodeXLogoPainter extends CustomPainter {
  final Color color;
  final double size;

  _GeoCodeXLogoPainter({
    required this.color,
    required this.size,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    // Draw subtle background circle
    final bgPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.white,
          color.withOpacitySafe(0.1),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius * 0.9));

    canvas.drawCircle(center, radius * 0.9, bgPaint);

    // Draw location pin (simple, clean design)
    final pinPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color,
          Color.lerp(color, Colors.black, 0.2)!,
        ],
      ).createShader(Rect.fromLTWH(
        center.dx - size.width * 0.25,
        center.dy - size.height * 0.3,
        size.width * 0.5,
        size.height * 0.65,
      ))
      ..style = PaintingStyle.fill;

    final pinPath = Path();
    final pinWidth = size.width * 0.5;
    final pinHeight = size.height * 0.6;
    final pinTop = center.dy - pinHeight * 0.35;

    // Pin head (rounded top)
    pinPath.addArc(
      Rect.fromCenter(
        center: Offset(center.dx, pinTop),
        width: pinWidth,
        height: pinWidth,
      ),
      math.pi,
      math.pi,
    );

    // Pin body (pointed bottom)
    pinPath.lineTo(center.dx + pinWidth * 0.5, center.dy + pinHeight * 0.2);
    pinPath.lineTo(center.dx, center.dy + pinHeight * 0.35);
    pinPath.lineTo(center.dx - pinWidth * 0.5, center.dy + pinHeight * 0.2);
    pinPath.close();

    canvas.drawPath(pinPath, pinPaint);

    // Draw inner white circle (location dot)
    final dotPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    canvas.drawCircle(
      Offset(center.dx, pinTop),
      size.width * 0.18,
      dotPaint,
    );

    // Draw "X" in the center (for GeoCodeX)
    final xPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.04
      ..strokeCap = StrokeCap.round;

    final xSize = size.width * 0.2;
    final xOffset = center.dx - xSize / 2;
    final yOffset = pinTop - xSize / 2;

    // Draw X lines
    canvas.drawLine(
      Offset(xOffset, yOffset),
      Offset(xOffset + xSize, yOffset + xSize),
      xPaint,
    );
    canvas.drawLine(
      Offset(xOffset + xSize, yOffset),
      Offset(xOffset, yOffset + xSize),
      xPaint,
    );

    // Draw outer border
    final borderPaint = Paint()
      ..color = color.withOpacitySafe(0.3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    canvas.drawCircle(center, radius - 1, borderPaint);
  }

  @override
  bool shouldRepaint(_GeoCodeXLogoPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.size != size;
  }
}

