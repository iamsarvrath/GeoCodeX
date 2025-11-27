/// Network configuration for WebSocket server connection.
///
/// IMPORTANT SETUP INSTRUCTIONS:
/// ================================
///
/// 1. FIND YOUR COMPUTER'S IP ADDRESS:
///    - Windows: Open Command Prompt and run: ipconfig
///      Look for "IPv4 Address" under your active network adapter
///      Example: 192.168.1.114
///
///    - Mac/Linux: Open Terminal and run: ifconfig
///      Look for "inet" under your active network adapter (en0 or wlan0)
///      Example: 192.168.1.114
///
/// 2. UPDATE THE IP ADDRESS BELOW:
///    - Replace '192.168.1.114' with YOUR computer's IP address
///    - Make sure your phone/device is on the SAME WiFi network
///
/// 3. START THE SERVER:
///    - Navigate to relay_server folder
///    - Run: node server.js
///    - Server should start on port 8080
///
/// 4. TROUBLESHOOTING:
///    - If peer sync fails, check:
///      ✓ Server is running (node server.js)
///      ✓ IP address matches your computer's IP
///      ✓ Phone and computer are on same WiFi network
///      ✓ Firewall allows port 8080
///      ✓ No VPN is active
///
class NetworkConfig {
  /// IP Address of the computer running the relay server.
  /// IMPORTANT: Change this to your computer's local IP address (e.g., 192.168.1.X)
  /// when running on a physical device.
  /// Use '10.0.2.2' for Android Emulator.
  /// Use 'localhost' or '127.0.0.1' ONLY for Windows desktop testing.
  static const String serverIp = '192.168.1.114';

  /// Port of the relay server (default 8080)
  static const int serverPort = 8080;

  /// WebSocket URL constructed from IP and Port
  static String get websocketUrl => 'ws://$serverIp:$serverPort/ws';

  /// Timeout for connection attempts
  static const Duration connectTimeout = Duration(seconds: 5);

  /// Validates if the IP address format is correct
  static bool isValidIpAddress(String ip) {
    if (ip == 'localhost' || ip == '127.0.0.1') return true;
    if (ip == '10.0.2.2') return true; // Android emulator

    final parts = ip.split('.');
    if (parts.length != 4) return false;

    for (final part in parts) {
      final num = int.tryParse(part);
      if (num == null || num < 0 || num > 255) return false;
    }

    return true;
  }

  /// Returns helpful error message for connection issues
  static String getConnectionErrorHelp() {
    return '''
Connection Failed - Troubleshooting Steps:

1. Check Server Status:
   • Is the server running? (node relay_server/server.js)
   • Look for "WebSocket server running on port 8080" message

2. Verify Network Settings:
   • Current IP: $serverIp
   • Is this your computer's IP? (Run 'ipconfig' on Windows or 'ifconfig' on Mac/Linux)
   • Are phone and computer on the SAME WiFi network?

3. Check Firewall:
   • Allow port $serverPort in your firewall
   • Temporarily disable firewall to test

4. Other Issues:
   • Disable VPN if active
   • Restart the server
   • Update lib/config/network_config.dart with correct IP
''';
  }
}
