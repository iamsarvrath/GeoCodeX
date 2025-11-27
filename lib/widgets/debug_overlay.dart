import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../utils/color_extensions.dart';

/// Development-only debug overlay showing peer stats, broadcast frequency, and logs.
/// Only visible in debug mode.
class DebugOverlay extends StatefulWidget {
  final Stream<int>? activePeersStream;
  final Stream<DateTime>? broadcastStream;
  final Stream<String>? logStream;
  final Stream<String>? errorStream;

  const DebugOverlay({
    super.key,
    this.activePeersStream,
    this.broadcastStream,
    this.logStream,
    this.errorStream,
  });

  @override
  State<DebugOverlay> createState() => _DebugOverlayState();
}

class _DebugOverlayState extends State<DebugOverlay> {
  bool _isVisible = kDebugMode;
  bool _logsEnabled = false;
  int _activePeersCount = 0;
  DateTime? _lastBroadcast;
  final List<String> _logs = [];
  final List<String> _errors = [];
  Timer? _broadcastTimer;
  StreamSubscription<int>? _peersSubscription;
  StreamSubscription<DateTime>? _broadcastSubscription;
  StreamSubscription<String>? _logSubscription;
  StreamSubscription<String>? _errorSubscription;

  @override
  void initState() {
    super.initState();
    if (kDebugMode) {
      _setupStreams();
    }
  }

  void _setupStreams() {
    _peersSubscription = widget.activePeersStream?.listen((count) {
      if (mounted) {
        setState(() => _activePeersCount = count);
      }
    });

    _broadcastSubscription = widget.broadcastStream?.listen((time) {
      if (mounted) {
        setState(() => _lastBroadcast = time);
        _broadcastTimer?.cancel();
        _broadcastTimer = Timer(const Duration(seconds: 1), () {
          if (mounted) {
            setState(() => _lastBroadcast = null);
          }
        });
      }
    });

    _logSubscription = widget.logStream?.listen((log) {
      if (_logsEnabled && mounted) {
        setState(() {
          _logs.add('[${DateTime.now().toString().substring(11, 19)}] $log');
          if (_logs.length > 50) {
            _logs.removeAt(0);
          }
        });
      }
    });

    _errorSubscription = widget.errorStream?.listen((error) {
      if (mounted) {
        setState(() {
          _errors.add('[${DateTime.now().toString().substring(11, 19)}] $error');
          if (_errors.length > 20) {
            _errors.removeAt(0);
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _peersSubscription?.cancel();
    _broadcastSubscription?.cancel();
    _logSubscription?.cancel();
    _errorSubscription?.cancel();
    _broadcastTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!kDebugMode || !_isVisible) return const SizedBox.shrink();

    return Positioned(
      top: 100,
      right: 8,
      child: Material(
        elevation: 4,
        borderRadius: BorderRadius.circular(8),
        color: Colors.black87,
        child: InkWell(
          onTap: () {
            setState(() => _isVisible = false);
          },
          child: Container(
            width: 200,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'DEBUG',
                      style: TextStyle(
                        color: Colors.orange,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 16, color: Colors.white),
                      onPressed: () {
                        setState(() => _isVisible = false);
                      },
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ],
                ),
                const Divider(color: Colors.grey, height: 16),
                _buildStatRow('Active Peers', '$_activePeersCount'),
                const SizedBox(height: 8),
                _buildBroadcastStatus(),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () {
                          setState(() => _logsEnabled = !_logsEnabled);
                        },
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          _logsEnabled ? 'Logs: ON' : 'Logs: OFF',
                          style: TextStyle(
                            color: _logsEnabled ? Colors.green : Colors.grey,
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (_errors.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _buildErrorSection(),
                ],
                if (_logsEnabled && _logs.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _buildLogsSection(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(color: Colors.grey, fontSize: 10),
        ),
        Text(
          value,
          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  Widget _buildBroadcastStatus() {
    if (_lastBroadcast == null) {
      return _buildStatRow('Broadcast', 'Idle');
    }
    final elapsed = DateTime.now().difference(_lastBroadcast!);
    return _buildStatRow(
      'Last Broadcast',
      '${elapsed.inMilliseconds}ms ago',
    );
  }

  Widget _buildErrorSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Errors:',
          style: TextStyle(color: Colors.red, fontSize: 10, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Container(
          height: 60,
          decoration: BoxDecoration(
            color: Colors.red.withOpacitySafe(0.2),
            borderRadius: BorderRadius.circular(4),
          ),
          padding: const EdgeInsets.all(4),
          child: ListView.builder(
            itemCount: _errors.length > 3 ? 3 : _errors.length,
            itemBuilder: (context, index) {
              return Text(
                _errors[_errors.length - 1 - index],
                style: const TextStyle(color: Colors.red, fontSize: 9),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildLogsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Logs:',
          style: TextStyle(color: Colors.green, fontSize: 10, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Container(
          height: 100,
          decoration: BoxDecoration(
            color: Colors.green.withOpacitySafe(0.1),
            borderRadius: BorderRadius.circular(4),
          ),
          padding: const EdgeInsets.all(4),
          child: ListView.builder(
            itemCount: _logs.length > 10 ? 10 : _logs.length,
            itemBuilder: (context, index) {
              return Text(
                _logs[_logs.length - 1 - index],
                style: const TextStyle(color: Colors.white70, fontSize: 9),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              );
            },
          ),
        ),
      ],
    );
  }

  /// Static method to show debug overlay button (for development).
  // ignore: unused_element
  static Widget buildDebugButton({
    required VoidCallback onTap,
  }) {
    if (!kDebugMode) return const SizedBox.shrink();

    return Positioned(
      top: 8,
      right: 8,
      child: FloatingActionButton.small(
        onPressed: onTap,
        backgroundColor: Colors.black87,
        child: const Icon(Icons.bug_report, color: Colors.orange, size: 20),
      ),
    );
  }
}

