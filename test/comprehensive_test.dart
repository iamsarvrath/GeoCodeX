import 'package:flutter_test/flutter_test.dart';
import 'package:resqmap_app/services/auth_service.dart';
import 'package:resqmap_app/services/geocode_service.dart';
import 'package:resqmap_app/services/voice_command_parser.dart';

/// Comprehensive test suite for GeoCodeX application
/// Tests 60+ scenarios across all major features
void main() {
  group('Authentication Service Tests', () {
    late AuthService authService;

    setUp(() {
      authService = AuthService();
    });

    test('Test 1: Password hashing is consistent', () {
      final hash1 = authService.hashPassword('testPassword123');
      final hash2 = authService.hashPassword('testPassword123');
      expect(hash1, equals(hash2));
    });

    test('Test 2: Different passwords produce different hashes', () {
      final hash1 = authService.hashPassword('password1');
      final hash2 = authService.hashPassword('password2');
      expect(hash1, isNot(equals(hash2)));
    });

    test('Test 3: Empty password handling', () {
      final hash = authService.hashPassword('');
      expect(hash, isNotEmpty);
    });

    test('Test 4: Special characters in password', () {
      final hash = authService.hashPassword('P@ssw0rd!#\$%');
      expect(hash, isNotEmpty);
      expect(hash.length, equals(64)); // SHA-256 produces 64 hex characters
    });

    test('Test 5: Very long password handling', () {
      final longPassword = 'a' * 1000;
      final hash = authService.hashPassword(longPassword);
      expect(hash, isNotEmpty);
      expect(hash.length, equals(64));
    });

    test('Test 6: Unicode characters in password', () {
      final hash = authService.hashPassword('пароль密码🔐');
      expect(hash, isNotEmpty);
    });

    test('Test 7: Password with whitespace', () {
      final hash1 = authService.hashPassword('pass word');
      final hash2 = authService.hashPassword('password');
      expect(hash1, isNot(equals(hash2)));
    });

    test('Test 8: Case sensitivity in passwords', () {
      final hash1 = authService.hashPassword('Password');
      final hash2 = authService.hashPassword('password');
      expect(hash1, isNot(equals(hash2)));
    });

    test('Test 9: Numeric-only password', () {
      final hash = authService.hashPassword('12345678');
      expect(hash, isNotEmpty);
    });

    test('Test 10: SQL injection attempt in password', () {
      final hash = authService.hashPassword("'; DROP TABLE users; --");
      expect(hash, isNotEmpty);
    });
  });

  group('Geocode Service Tests', () {
    late GeoCodeService geoService;

    setUp(() {
      geoService = GeoCodeService(centerLat: 18.4636, centerLon: 73.8682);
    });

    test('Test 11: Valid coordinates to geocode conversion', () {
      final code = geoService.latLonToCode(18.4636, 73.8682);
      expect(code, isNotEmpty);
      expect(code.length, equals(5));
      expect(RegExp(r'^[A-Z0-9]{5}\$').hasMatch(code), isTrue);
    });

    test('Test 12: Geocode to coordinates conversion (round trip)', () {
      final originalLat = 18.4636;
      final originalLon = 73.8682;
      final code = geoService.latLonToCode(originalLat, originalLon);
      final (lat, lon) = geoService.codeToLatLon(code);

      // Should be within 10 meters (cell size)
      expect((lat - originalLat).abs(), lessThan(0.0001));
      expect((lon - originalLon).abs(), lessThan(0.0001));
    });

    test('Test 13: Edge coordinates (arena boundaries)', () {
      final code1 = geoService.latLonToCode(18.4636 + 0.01, 73.8682 + 0.01);
      final code2 = geoService.latLonToCode(18.4636 - 0.01, 73.8682 - 0.01);
      expect(code1, isNot(equals(code2)));
    });

    test('Test 14: Same cell produces same code', () {
      final code1 = geoService.latLonToCode(18.4636, 73.8682);
      final code2 = geoService.latLonToCode(18.46361, 73.86821);
      expect(code1, equals(code2));
    });

    test('Test 15: Different cells produce different codes', () {
      final code1 = geoService.latLonToCode(18.4636, 73.8682);
      final code2 = geoService.latLonToCode(18.4646, 73.8692);
      expect(code1, isNot(equals(code2)));
    });

    test('Test 16: XY to coordinates conversion', () {
      final (x, y) = geoService.latLonToXY(18.4636, 73.8682);
      expect(x, greaterThanOrEqualTo(0));
      expect(y, greaterThanOrEqualTo(0));
    });

    test('Test 17: Geocode format validation', () {
      final code = geoService.latLonToCode(18.4636, 73.8682);
      expect(code, matches(r'^[A-Z0-9]{5}\$'));
    });

    test('Test 18: Multiple nearby points', () {
      final codes = <String>{};
      for (var i = 0; i < 10; i++) {
        final lat = 18.4636 + (i * 0.001);
        final lon = 73.8682 + (i * 0.001);
        codes.add(geoService.latLonToCode(lat, lon));
      }
      expect(codes.length, greaterThan(1)); // Should produce different codes
    });
  });

  group('Voice Command Parser Tests', () {
    late VoiceCommandParser parser;

    setUp(() {
      parser = VoiceCommandParser();
    });

    test('Test 19: Zoom in command', () {
      final command = parser.parse('zoom in');
      expect(command, isNotNull);
      expect(command!.intent, equals('zoom_in'));
    });

    test('Test 20: Zoom out command', () {
      final command = parser.parse('zoom out');
      expect(command, isNotNull);
      expect(command!.intent, equals('zoom_out'));
    });

    test('Test 21: Pan left command', () {
      final command = parser.parse('move left');
      expect(command, isNotNull);
      expect(command!.intent, equals('pan_left'));
    });

    test('Test 22: Pan right command', () {
      final command = parser.parse('move right');
      expect(command, isNotNull);
      expect(command!.intent, equals('pan_right'));
    });

    test('Test 23: Center location command', () {
      final command = parser.parse('center on my location');
      expect(command, isNotNull);
      expect(command!.intent, equals('center_my_location'));
    });

    test('Test 24: SOS command', () {
      final command = parser.parse('send sos');
      expect(command, isNotNull);
      expect(command!.intent, equals('send_sos'));
    });

    test('Test 25: Stop SOS command', () {
      final command = parser.parse('stop sos');
      expect(command, isNotNull);
      expect(command!.intent, equals('stop_sos'));
    });

    test('Test 26: Locate geocode command', () {
      final command = parser.parse('locate victim code A1B2C');
      expect(command, isNotNull);
      expect(command!.intent, equals('locate_geocode'));
      expect(command.parameters['geocode'], equals('A1B2C'));
    });

    test('Test 27: Show rescuers command', () {
      final command = parser.parse('show all nearby rescuers');
      expect(command, isNotNull);
      expect(command!.intent, equals('show_rescuers'));
    });

    test('Test 28: Toggle grid command', () {
      final command = parser.parse('toggle grid');
      expect(command, isNotNull);
      expect(command!.intent, equals('toggle_grid'));
    });

    test('Test 29: Help command', () {
      final command = parser.parse('help');
      expect(command, isNotNull);
      expect(command!.intent, equals('show_help'));
    });

    test('Test 30: Invalid command', () {
      final command = parser.parse('invalid command xyz');
      expect(command, isNull);
    });

    test('Test 31: Empty command', () {
      final command = parser.parse('');
      expect(command, isNull);
    });

    test('Test 32: Case insensitive commands', () {
      final command1 = parser.parse('ZOOM IN');
      final command2 = parser.parse('zoom in');
      expect(command1, isNotNull);
      expect(command2, isNotNull);
      expect(command1!.intent, equals(command2!.intent));
    });

    test('Test 33: Command with extra whitespace', () {
      final command = parser.parse('  zoom   in  ');
      expect(command, isNotNull);
      expect(command!.intent, equals('zoom_in'));
    });

    test('Test 34: Partial command match', () {
      final command = parser.parse('zoom');
      expect(command, isNull); // Should not match partial commands
    });
  });

  group('Geocode Edge Cases', () {
    late GeoCodeService geoService;

    setUp(() {
      geoService = GeoCodeService(centerLat: 18.4636, centerLon: 73.8682);
    });

    test('Test 35: Coordinates at exact center', () {
      final code = geoService.latLonToCode(18.4636, 73.8682);
      expect(code, isNotEmpty);
    });

    test('Test 36: Coordinates slightly off center', () {
      final code = geoService.latLonToCode(18.46360001, 73.86820001);
      expect(code, isNotEmpty);
    });

    test('Test 37: Maximum positive offset', () {
      final code = geoService.latLonToCode(18.4636 + 0.05, 73.8682 + 0.05);
      expect(code, isNotEmpty);
    });

    test('Test 38: Maximum negative offset', () {
      final code = geoService.latLonToCode(18.4636 - 0.05, 73.8682 - 0.05);
      expect(code, isNotEmpty);
    });

    test('Test 39: Grid cell boundaries', () {
      // Test points at cell boundaries
      final codes = <String>[];
      for (var i = 0; i < 5; i++) {
        final lat = 18.4636 + (i * 0.00009); // ~10m steps
        final code = geoService.latLonToCode(lat, 73.8682);
        codes.add(code);
      }
      expect(codes.toSet().length, greaterThan(1));
    });

    test('Test 40: Precision test', () {
      final lat = 18.463612345;
      final lon = 73.868212345;
      final code = geoService.latLonToCode(lat, lon);
      final (decodedLat, decodedLon) = geoService.codeToLatLon(code);

      // Decoded coordinates should be within cell size
      expect((decodedLat - lat).abs(), lessThan(0.0001));
      expect((decodedLon - lon).abs(), lessThan(0.0001));
    });
  });

  group('Voice Command Advanced Tests', () {
    late VoiceCommandParser parser;

    setUp(() {
      parser = VoiceCommandParser();
    });

    test('Test 41: Multiple word commands', () {
      final command = parser.parse('send my location to nearest rescuer');
      expect(command, isNotNull);
      expect(command!.intent, equals('send_location_to_rescuer'));
    });

    test('Test 42: Command with numbers', () {
      final command = parser.parse('locate code 12ABC');
      expect(command, isNotNull);
      expect(command!.intent, equals('locate_geocode'));
    });

    test('Test 43: Alternative phrasings', () {
      final command1 = parser.parse('zoom closer');
      final command2 = parser.parse('zoom in');
      expect(command1, isNotNull);
      expect(command2, isNotNull);
      expect(command1!.intent, equals(command2!.intent));
    });

    test('Test 44: Emergency variations', () {
      final commands = ['sos', 'help', 'emergency', 'send sos'];
      for (final text in commands) {
        final command = parser.parse(text);
        expect(command, isNotNull);
        expect(command!.intent, equals('send_sos'));
      }
    });

    test('Test 45: Direction commands', () {
      final directions = ['left', 'right', 'up', 'down'];
      for (final dir in directions) {
        final command = parser.parse('move \$dir');
        expect(command, isNotNull);
      }
    });

    test('Test 46: Mark rescued command', () {
      final command = parser.parse('mark john rescued');
      expect(command, isNotNull);
      expect(command!.intent, equals('mark_rescued'));
      expect(command.parameters['username'], equals('john'));
    });
  });

  group('Integration Tests', () {
    test('Test 47: Geocode service initialization', () {
      final service = GeoCodeService(centerLat: 0, centerLon: 0);
      expect(service, isNotNull);
    });

    test('Test 48: Multiple geocode services', () {
      final service1 = GeoCodeService(centerLat: 18.4636, centerLon: 73.8682);
      final service2 = GeoCodeService(centerLat: 19.0, centerLon: 74.0);

      final code1 = service1.latLonToCode(18.4636, 73.8682);
      final code2 = service2.latLonToCode(19.0, 74.0);

      expect(code1, isNot(equals(code2)));
    });

    test('Test 49: Voice parser singleton', () {
      final parser1 = VoiceCommandParser();
      final parser2 = VoiceCommandParser();
      expect(identical(parser1, parser2), isTrue);
    });

    test('Test 50: Auth service singleton', () {
      final auth1 = AuthService();
      final auth2 = AuthService();
      expect(identical(auth1, auth2), isTrue);
    });
  });

  group('Boundary and Error Tests', () {
    test('Test 51: Null safety - empty string password', () {
      final authService = AuthService();
      expect(() => authService.hashPassword(''), returnsNormally);
    });

    test('Test 52: Geocode with extreme coordinates', () {
      final geoService = GeoCodeService(centerLat: 18.4636, centerLon: 73.8682);
      expect(() => geoService.latLonToCode(90, 180), returnsNormally);
    });

    test('Test 53: Voice command with special characters', () {
      final parser = VoiceCommandParser();
      final command = parser.parse('zoom in!!!');
      expect(command, isNotNull);
    });

    test('Test 54: Very long voice command', () {
      final parser = VoiceCommandParser();
      final longCommand = 'zoom in ' * 100;
      expect(() => parser.parse(longCommand), returnsNormally);
    });

    test('Test 55: Geocode consistency test', () {
      final geoService = GeoCodeService(centerLat: 18.4636, centerLon: 73.8682);
      final code1 = geoService.latLonToCode(18.4636, 73.8682);
      final code2 = geoService.latLonToCode(18.4636, 73.8682);
      expect(code1, equals(code2));
    });

    test('Test 56: Password hash determinism', () {
      final authService = AuthService();
      final hashes = List.generate(10, (_) => authService.hashPassword('test'));
      expect(hashes.toSet().length, equals(1));
    });

    test('Test 57: Geocode uniqueness in grid', () {
      final geoService = GeoCodeService(centerLat: 18.4636, centerLon: 73.8682);
      final codes = <String>{};

      for (var i = 0; i < 100; i++) {
        final lat = 18.4636 + (i * 0.0001);
        final lon = 73.8682 + (i * 0.0001);
        codes.add(geoService.latLonToCode(lat, lon));
      }

      expect(codes.length, greaterThan(10)); // Should have many unique codes
    });

    test('Test 58: Voice command parser available commands', () {
      final parser = VoiceCommandParser();
      final commands = parser.getAvailableCommands();
      expect(commands, isNotEmpty);
      expect(commands.length, greaterThan(10));
    });

    test('Test 59: Geocode XY conversion bounds', () {
      final geoService = GeoCodeService(centerLat: 18.4636, centerLon: 73.8682);
      final (x, y) = geoService.latLonToXY(18.4636, 73.8682);
      expect(x, greaterThanOrEqualTo(0));
      expect(y, greaterThanOrEqualTo(0));
      expect(x, lessThan(geoService.gridCellsPerSide));
      expect(y, lessThan(geoService.gridCellsPerSide));
    });

    test('Test 60: Password hash length consistency', () {
      final authService = AuthService();
      final passwords = ['a', 'ab', 'abc', 'abcd', 'abcde' * 100];

      for (final password in passwords) {
        final hash = authService.hashPassword(password);
        expect(hash.length, equals(64)); // SHA-256 always produces 64 hex chars
      }
    });
  });
}
