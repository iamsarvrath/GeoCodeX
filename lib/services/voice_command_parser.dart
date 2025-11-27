/// Command result containing intent and parameters.
class VoiceCommand {
  final String intent;
  final Map<String, dynamic> parameters;
  final String? originalText;

  VoiceCommand({
    required this.intent,
    this.parameters = const {},
    this.originalText,
  });

  @override
  String toString() {
    return 'VoiceCommand(intent: $intent, parameters: $parameters)';
  }
}

/// Parser for natural language voice commands.
class VoiceCommandParser {
  static final VoiceCommandParser _instance = VoiceCommandParser._internal();
  factory VoiceCommandParser() => _instance;
  VoiceCommandParser._internal();

  /// Parses natural language text into a VoiceCommand.
  VoiceCommand? parse(String text) {
    if (text.isEmpty) return null;

    final lowerText = text.toLowerCase().trim();

    // Map Navigation Commands
    if (_matchesPattern(lowerText, ['zoom in', 'zoom closer', 'zoom up'])) {
      return VoiceCommand(
        intent: 'zoom_in',
        originalText: text,
      );
    }

    if (_matchesPattern(lowerText, ['zoom out', 'zoom further', 'zoom down'])) {
      return VoiceCommand(
        intent: 'zoom_out',
        originalText: text,
      );
    }

    if (_matchesPattern(lowerText, ['move left', 'pan left', 'go left'])) {
      return VoiceCommand(
        intent: 'pan_left',
        originalText: text,
      );
    }

    if (_matchesPattern(lowerText, ['move right', 'pan right', 'go right'])) {
      return VoiceCommand(
        intent: 'pan_right',
        originalText: text,
      );
    }

    if (_matchesPattern(lowerText, ['move up', 'pan up', 'go up', 'move north'])) {
      return VoiceCommand(
        intent: 'pan_up',
        originalText: text,
      );
    }

    if (_matchesPattern(lowerText, ['move down', 'pan down', 'go down', 'move south'])) {
      return VoiceCommand(
        intent: 'pan_down',
        originalText: text,
      );
    }

    if (_matchesPattern(lowerText, ['center on my location', 'center me', 'my location', 'where am i', 'locate me'])) {
      return VoiceCommand(
        intent: 'center_my_location',
        originalText: text,
      );
    }

    // Rescue Commands - Locate victim by geocode
    final locatePattern = RegExp(r'locate\s+(?:victim\s+)?(?:code\s+)?([a-z0-9]{5})', caseSensitive: false);
    final locateMatch = locatePattern.firstMatch(lowerText);
    if (locateMatch != null) {
      final geocode = locateMatch.group(1)!.toUpperCase();
      return VoiceCommand(
        intent: 'locate_geocode',
        parameters: {'geocode': geocode},
        originalText: text,
      );
    }

    // Rescue Commands - Show nearby rescuers
    if (_matchesPattern(lowerText, [
      'show all nearby rescuers',
      'show rescuers',
      'list rescuers',
      'who is nearby',
      'nearby rescuers',
    ])) {
      return VoiceCommand(
        intent: 'show_rescuers',
        originalText: text,
      );
    }

    // Rescue Commands - Send location to nearest rescuer
    if (_matchesPattern(lowerText, [
      'send my location to nearest rescuer',
      'send location to rescuer',
      'notify nearest rescuer',
      'alert nearest rescuer',
    ])) {
      return VoiceCommand(
        intent: 'send_location_to_rescuer',
        originalText: text,
      );
    }

    // Rescue Commands - Who needs help
    if (_matchesPattern(lowerText, [
      'who needs help',
      'who needs assistance',
      'show sos alerts',
      'show emergencies',
      'list victims',
      'who is in trouble',
    ])) {
      return VoiceCommand(
        intent: 'show_sos_alerts',
        originalText: text,
      );
    }

    // Rescue Commands - Mark victim rescued
    final rescuePattern = RegExp(r'mark\s+(?:victim\s+)?(\w+)\s+rescued', caseSensitive: false);
    final rescueMatch = rescuePattern.firstMatch(lowerText);
    if (rescueMatch != null) {
      final username = rescueMatch.group(1);
      return VoiceCommand(
        intent: 'mark_rescued',
        parameters: {'username': username},
        originalText: text,
      );
    }

    // SOS Commands
    if (_matchesPattern(lowerText, [
      'sos',
      'send sos',
      'help',
      'emergency',
      'i need help',
      'send help',
      'alert rescuers',
    ])) {
      return VoiceCommand(
        intent: 'send_sos',
        originalText: text,
      );
    }

    // Stop SOS
    if (_matchesPattern(lowerText, [
      'stop sos',
      'cancel sos',
      'sos resolved',
      'i am safe',
      'help resolved',
    ])) {
      return VoiceCommand(
        intent: 'stop_sos',
        originalText: text,
      );
    }

    // Grid Commands
    if (_matchesPattern(lowerText, ['show grid', 'toggle grid', 'display grid'])) {
      return VoiceCommand(
        intent: 'toggle_grid',
        originalText: text,
      );
    }

    if (_matchesPattern(lowerText, ['hide grid'])) {
      return VoiceCommand(
        intent: 'hide_grid',
        originalText: text,
      );
    }

    // General help
    if (_matchesPattern(lowerText, ['help', 'what can i say', 'voice commands', 'commands'])) {
      return VoiceCommand(
        intent: 'show_help',
        originalText: text,
      );
    }

    return null;
  }

  /// Checks if text matches any of the patterns.
  bool _matchesPattern(String text, List<String> patterns) {
    for (final pattern in patterns) {
      if (text.contains(pattern)) {
        return true;
      }
    }
    return false;
  }

  /// Gets a list of available voice commands for help display.
  List<String> getAvailableCommands() {
    return [
      'Map Controls:',
      '  • "Zoom in" / "Zoom out"',
      '  • "Move left/right/up/down"',
      '  • "Center on my location"',
      '',
      'Rescue Commands:',
      '  • "Locate victim code [GEOCODE]"',
      '  • "Show all nearby rescuers"',
      '  • "Send my location to nearest rescuer"',
      '  • "Who needs help?"',
      '  • "Mark [username] rescued"',
      '',
      'Emergency:',
      '  • "SOS" / "Help" / "Emergency"',
      '  • "Stop SOS"',
      '',
      'Other:',
      '  • "Show grid" / "Hide grid"',
      '  • "Help" (show this list)',
    ];
  }
}

