import 'dart:math' as math;

/// Service that maps latitude/longitude coordinates to 5-character
/// Base36 geocodes (and back) using a Morton (Z-order) space filling curve.
class GeoCodeService {
  GeoCodeService({
    required this.centerLat,
    required this.centerLon,
    this.areaKm = 23.328,
    this.cellSizeM = 3,
  })  : assert(areaKm > 0, 'areaKm must be positive'),
        assert(cellSizeM > 0, 'cellSizeM must be positive'),
        metersPerDegLat = _metersPerDegreeLat,
        metersPerDegLon = _metersPerDegreeLon(centerLat),
        halfSideM = (areaKm * 1000) / 2,
        gridCellsPerSide = ((areaKm * 1000) / cellSizeM).round(),
        codeLength = 5,
        alphabet = _alphabet,
        leftLon = centerLon -
            ((areaKm * 1000) / 2) / _metersPerDegreeLon(centerLat),
        topLat = centerLat +
            ((areaKm * 1000) / 2) / _metersPerDegreeLat,
        maxMortonId = math.pow(36, 5).toInt() - 1 {
    if (gridCellsPerSide <= 0) {
      throw ArgumentError('Computed gridCellsPerSide must be positive.');
    }

    final totalCells = gridCellsPerSide * gridCellsPerSide;
    if (totalCells > maxMortonId + 1) {
      throw ArgumentError(
        'The configured grid (${gridCellsPerSide}² cells) exceeds the '
        'encoding capacity of ${math.pow(36, codeLength).toInt()} codes.',
      );
    }
  }

  /// Latitude of the grid center in decimal degrees.
  final double centerLat;

  /// Longitude of the grid center in decimal degrees.
  final double centerLon;

  /// Square area side length in kilometers.
  final double areaKm;

  /// Grid cell size in meters.
  final double cellSizeM;

  /// Precomputed number of cells per grid side.
  final int gridCellsPerSide;

  /// Half of the square area side length in meters.
  final double halfSideM;

  /// Meters represented by one degree of latitude at the center.
  final double metersPerDegLat;

  /// Meters represented by one degree of longitude at the center latitude.
  final double metersPerDegLon;

  /// Latitude (degrees) of the top boundary of the grid.
  final double topLat;

  /// Longitude (degrees) of the left boundary of the grid.
  final double leftLon;

  /// Maximum supported Morton identifier given the configured code length.
  final int maxMortonId;

  /// Fixed size for generated codes.
  final int codeLength;

  /// Alphabet used for Base36 conversions.
  final String alphabet;

  static const String _alphabet = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  static const double _metersPerDegreeLat = 111320.0;

  static double _metersPerDegreeLon(double latitude) {
    return _metersPerDegreeLat * math.cos(latitude * math.pi / 180);
  }

  /// Converts a non-negative integer to a fixed-length Base36 string.
  String base36Encode(int number, int length) {
    if (number < 0) {
      throw ArgumentError('Negative numbers are not supported.');
    }
    if (length <= 0) {
      throw ArgumentError('Length must be positive.');
    }

    final buffer = StringBuffer();
    var value = number;
    if (value == 0) {
      buffer.write('0');
    }

    while (value > 0) {
      final remainder = value % 36;
      buffer.write(alphabet[remainder]);
      value ~/= 36;
    }

    while (buffer.length < length) {
      buffer.write('0');
    }

    final encoded = buffer.toString().split('').reversed.join();
    if (encoded.length > length) {
      throw ArgumentError(
        'Value $number requires more than $length characters in Base36.',
      );
    }
    return encoded;
  }

  /// Converts a Base36 string to an integer.
  int base36Decode(String code) {
    if (code.isEmpty) {
      throw ArgumentError('Code cannot be empty.');
    }

    var value = 0;
    for (final char in code.toUpperCase().split('')) {
      final index = alphabet.indexOf(char);
      if (index == -1) {
        throw FormatException('Invalid Base36 character: $char');
      }
      value = value * 36 + index;
    }
    return value;
  }

  /// Converts a latitude/longitude to integer grid coordinates.
  (int, int) latLonToXY(double lat, double lon) {
    final distXM = (lon - leftLon) * metersPerDegLon;
    final distYM = (topLat - lat) * metersPerDegLat;

    final x = (distXM / cellSizeM).floor();
    final y = (distYM / cellSizeM).floor();

    if (x < 0 || x >= gridCellsPerSide || y < 0 || y >= gridCellsPerSide) {
      throw RangeError(
        'Coordinates ($lat, $lon) are outside the configured grid.',
      );
    }

    return (x, y);
  }

  /// Converts integer grid coordinates back to the cell center latitude/longitude.
  (double, double) xyToLatLon(int x, int y) {
    if (x < 0 || x >= gridCellsPerSide || y < 0 || y >= gridCellsPerSide) {
      throw RangeError('Grid coordinates ($x, $y) are out of bounds.');
    }

    final distXM = x * cellSizeM + cellSizeM / 2;
    final distYM = y * cellSizeM + cellSizeM / 2;

    final lon = leftLon + (distXM / metersPerDegLon);
    final lat = topLat - (distYM / metersPerDegLat);
    return (lat, lon);
  }

  /// Encodes grid coordinates into a Morton (Z-order) identifier.
  int _interleaveBits(int x, int y) {
    var result = 0;
    final maxBits = math.max(
      x.bitLength,
      y.bitLength,
    );

    for (var i = 0; i < maxBits; i++) {
      result |= ((y >> i) & 1) << (2 * i);
      result |= ((x >> i) & 1) << (2 * i + 1);
    }
    return result;
  }

  /// Decodes a Morton identifier into grid coordinates.
  (int, int) _deinterleaveBits(int morton) {
    var x = 0;
    var y = 0;
    var i = 0;
    var value = morton;

    while (value > 0) {
      y |= (value & 1) << i;
      value >>= 1;
      x |= (value & 1) << i;
      value >>= 1;
      i++;
    }

    return (x, y);
  }

  /// Converts latitude/longitude directly to a geocode.
  String latLonToCode(double lat, double lon) {
    final (x, y) = latLonToXY(lat, lon);
    final mortonId = _interleaveBits(x, y);

    if (mortonId > maxMortonId) {
      throw StateError('Morton identifier exceeds the supported range.');
    }

    return base36Encode(mortonId, codeLength);
  }

  /// Converts a geocode back to the approximate cell center latitude/longitude.
  (double, double) codeToLatLon(String code) {
    if (code.length != codeLength) {
      throw FormatException(
        'Geocode must be exactly $codeLength characters long.',
      );
    }

    final mortonId = base36Decode(code);
    if (mortonId > maxMortonId) {
      throw FormatException('Geocode value exceeds supported range.');
    }

    final (x, y) = _deinterleaveBits(mortonId);
    return xyToLatLon(x, y);
  }

  /// Simple console self-test to validate the encoding/decoding pipeline.
  void testExample() {
    // Announce the start of the self-test.
    print('Testing GeoCodeService...');

    // Use the configured center point for the test run.
    final testLat = centerLat;
    final testLon = centerLon;

    // Encode the center point into a 5-character geocode.
    final code = latLonToCode(testLat, testLon);
    print('Encoded code for center ($testLat, $testLon): $code');

    // Decode the geocode back into latitude/longitude coordinates.
    final (decodedLat, decodedLon) = codeToLatLon(code);
    print('Decoded coordinates: ($decodedLat, $decodedLon)');
  }
}

