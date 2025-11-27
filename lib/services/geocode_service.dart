import 'dart:math' as math;

import 'package:flutter/foundation.dart';

class GeoCodeService {
  GeoCodeService({
    required this.centerLat,
    required this.centerLon,
    this.arenaSizeM = 23323, // 23 km → ~544 km²
    this.cellSizeM = 3,
  })  : metersPerDegLat = _metersPerDegreeLat,
        metersPerDegLon = _metersPerDegreeLon(centerLat),
        halfSideM = arenaSizeM / 2,
        gridCellsPerSide = (arenaSizeM / cellSizeM).round(),
        topLat = centerLat + (arenaSizeM / 2) / _metersPerDegreeLat,
        leftLon = centerLon - (arenaSizeM / 2) / _metersPerDegreeLon(centerLat);

  final double centerLat;
  final double centerLon;
  final double arenaSizeM;
  final double cellSizeM;
  final double halfSideM;
  final int gridCellsPerSide;
  final double metersPerDegLat;
  final double metersPerDegLon;
  final double topLat;
  final double leftLon;

  static const String _alphabet = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  static const int _codeLength = 5;
  static const double _metersPerDegreeLat = 111320.0;
  static double _metersPerDegreeLon(double lat) =>
      _metersPerDegreeLat * math.cos(lat * math.pi / 180);

  // === GRID MAPPINGS ===
  (int, int) latLonToXY(double lat, double lon) {
    final dx = (lon - leftLon) * metersPerDegLon;
    final dy = (topLat - lat) * metersPerDegLat;
    final x = (dx / cellSizeM).floor();
    final y = (dy / cellSizeM).floor();
    return (x, y);
  }

  (double, double) xyToLatLon(int x, int y) {
    final lon = leftLon + (x + 0.5) * cellSizeM / metersPerDegLon;
    final lat = topLat - (y + 0.5) * cellSizeM / metersPerDegLat;
    return (lat, lon);
  }

  // === BASE36 ===
  String _base36Encode(int number, int length) {
    if (number < 0) throw ArgumentError("Negative numbers not supported");
    final buffer = StringBuffer();
    var n = number;
    if (n == 0) buffer.write('0');
    while (n > 0) {
      final r = n % 36;
      buffer.write(_alphabet[r]);
      n ~/= 36;
    }
    while (buffer.length < length) {
      buffer.write('0');
    }
    final result = buffer.toString().split('').reversed.join();
    return result.substring(0, length);
  }

  int _base36Decode(String s) {
    var v = 0;
    for (final ch in s.toUpperCase().split('')) {
      v = v * 36 + _alphabet.indexOf(ch);
    }
    return v;
  }

  int _interleaveBits(int x, int y) {
    var result = 0;
    final maxBits = math.max(x.bitLength, y.bitLength);
    for (var i = 0; i < maxBits; i++) {
      result |= ((y >> i) & 1) << (2 * i);
      result |= ((x >> i) & 1) << (2 * i + 1);
    }
    return result;
  }

  (int, int) _deinterleaveBits(int z) {
    var x = 0, y = 0, i = 0, val = z;
    while (val > 0) {
      y |= (val & 1) << i;
      val >>= 1;
      x |= (val & 1) << i;
      val >>= 1;
      i++;
    }
    return (x, y);
  }

  // === ENCODE / DECODE ===
  String latLonToCode(double lat, double lon) {
    final (x, y) = latLonToXY(lat, lon);
    final morton = _interleaveBits(x, y);
    return _base36Encode(morton, _codeLength);
  }

  (double, double) codeToLatLon(String code) {
    final morton = _base36Decode(code);
    final (x, y) = _deinterleaveBits(morton);
    return xyToLatLon(x, y);
  }

  // === DEBUG TEST ===
  void testExample() {
    final code = latLonToCode(centerLat, centerLon);
    final (lat, lon) = codeToLatLon(code);
    debugPrint('Center: $centerLat,$centerLon → Code: $code');
    debugPrint('Decoded → $lat,$lon');
  }
}
