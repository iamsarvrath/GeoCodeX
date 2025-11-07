import 'dart:math' as math;

/// GeoCodeX encoding service
/// Converts latitude/longitude to 7-character GeoCodes (and back)
/// over a ~544 km² (≈23 km × 23 km) arena centered at a chosen coordinate.
class GeoCodeService {
  GeoCodeService({
    required this.centerLat,
    required this.centerLon,
    this.arenaSizeM = 23323, // ≈23 km side → ~544 km²
    this.cellSizeM = 3, // 3 m × 3 m cells
  })  : metersPerDegLat = _metersPerDegreeLat,
        metersPerDegLon = _metersPerDegreeLon(centerLat),
        halfSideM = arenaSizeM / 2,
        gridCellsPerSide = (arenaSizeM / cellSizeM).round(),
        topLat = centerLat + (arenaSizeM / 2) / _metersPerDegreeLat,
        leftLon = centerLon - (arenaSizeM / 2) / _metersPerDegreeLon(centerLat);

  /// Center of the arena
  final double centerLat;
  final double centerLon;

  /// Arena dimensions and cell parameters
  final double arenaSizeM;
  final double cellSizeM;
  final double halfSideM;
  final int gridCellsPerSide;

  /// Geographic conversion factors
  final double metersPerDegLat;
  final double metersPerDegLon;
  final double topLat;
  final double leftLon;

  static const String _alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  static const double _metersPerDegreeLat = 111320.0;
  static double _metersPerDegreeLon(double latitude) =>
      _metersPerDegreeLat * math.cos(latitude * math.pi / 180);

  // === GRID COORDINATE CONVERSIONS ===

  (int, int) latLonToXY(double lat, double lon) {
    final dx = (lon - leftLon) * metersPerDegLon;
    final dy = (topLat - lat) * metersPerDegLat;
    final x = (dx / cellSizeM).floor();
    final y = (dy / cellSizeM).floor();
    if (x < 0 || x >= gridCellsPerSide || y < 0 || y >= gridCellsPerSide) {
      throw RangeError(
          'Coordinates ($lat, $lon) are outside the configured arena.');
    }
    return (x, y);
  }

  (double, double) xyToLatLon(int x, int y) {
    if (x < 0 || x >= gridCellsPerSide || y < 0 || y >= gridCellsPerSide) {
      throw RangeError('Grid coordinates ($x, $y) are out of bounds.');
    }
    final lon = leftLon + (x + 0.5) * cellSizeM / metersPerDegLon;
    final lat = topLat - (y + 0.5) * cellSizeM / metersPerDegLat;
    return (lat, lon);
  }

  // === ENCODING / DECODING ===

  String xyToCode(int x, int y) {
    final maxVal = math.pow(26, 3).toInt() - 1;
    x = x.clamp(0, maxVal);
    y = y.clamp(0, maxVal);

    int x1 = x ~/ (26 * 26);
    int remx = x % (26 * 26);
    int x2 = remx ~/ 26;
    int x3 = remx % 26;

    int y1 = y ~/ (26 * 26);
    int remy = y % (26 * 26);
    int y2 = remy ~/ 26;
    int y3 = remy % 26;

    int check = (x + y) % 26;

    return _alphabet[x1] +
        _alphabet[x2] +
        _alphabet[x3] +
        _alphabet[y1] +
        _alphabet[y2] +
        _alphabet[y3] +
        _alphabet[check];
  }

  (int, int) codeToXY(String code) {
    if (code.length < 6) {
      throw FormatException('Code must have at least 6 letters.');
    }
    final x = _alphabet.indexOf(code[0]) * 26 * 26 +
        _alphabet.indexOf(code[1]) * 26 +
        _alphabet.indexOf(code[2]);
    final y = _alphabet.indexOf(code[3]) * 26 * 26 +
        _alphabet.indexOf(code[4]) * 26 +
        _alphabet.indexOf(code[5]);
    return (x, y);
  }

  String latLonToCode(double lat, double lon) {
    final (x, y) = latLonToXY(lat, lon);
    return xyToCode(x, y);
  }

  (double, double) codeToLatLon(String code) {
    final (x, y) = codeToXY(code);
    return xyToLatLon(x, y);
  }

  // === SELF-TEST ===
  void testExample() {
    print('Testing GeoCodeService...');
    final code = latLonToCode(centerLat, centerLon);
    final (lat, lon) = codeToLatLon(code);
    print('Center: $centerLat, $centerLon → Code: $code');
    print('Decoded back → ($lat, $lon)');
  }
}
