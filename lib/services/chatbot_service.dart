/// Service for rule-based chatbot responses.
/// Provides offline assistance for rescue-related queries.
class ChatbotService {
  static final ChatbotService _instance = ChatbotService._internal();
  factory ChatbotService() => _instance;
  ChatbotService._internal();

  /// Processes user message and returns bot response.
  String processMessage(String userMessage, {String? userRole, String? currentGeocode}) {
    final lowerMessage = userMessage.toLowerCase().trim();

    // Greetings
    if (_matches(lowerMessage, ['hi', 'hello', 'hey', 'greetings'])) {
      return 'Hello! I\'m GeoCodeX Assistant. I can help you with:\n'
          '• Sending SOS alerts\n'
          '• Finding your geocode\n'
          '• Understanding the app features\n'
          '• Emergency procedures\n\n'
          'How can I help you today?';
    }

    // SOS Help
    if (_matches(lowerMessage, ['sos', 'help', 'emergency', 'send sos', 'i need help'])) {
      if (userRole == 'victim') {
        return '🚨 To send an SOS alert:\n\n'
            '1. Tap the red "Send SOS" button on the map\n'
            '2. Or tap any rescuer marker and select "Send SOS with GeoCode"\n'
            '3. Confirm the alert\n\n'
            'This will notify all nearby rescuers with your location geocode.\n\n'
            'Your current geocode: ${currentGeocode ?? "Calculating..."}';
      } else {
        return 'Rescuers receive SOS alerts automatically. When a victim sends an SOS:\n'
            '• You\'ll see a red pulsing marker on the map\n'
            '• An alert popup will appear\n'
            '• The map will center on the victim\'s location\n\n'
            'You can then navigate to the location using the geocode provided.';
      }
    }

    // Geocode queries
    if (_matches(lowerMessage, ['geocode', 'my code', 'what is my geocode', 'location code'])) {
      if (currentGeocode != null) {
        return '📍 Your current geocode is: **$currentGeocode**\n\n'
            'This 5-character code represents your exact location on the grid. '
            'Share it with rescuers if you need help!';
      } else {
        return '📍 I need your current location to calculate your geocode. '
            'Please make sure location services are enabled.';
      }
    }

    // Location queries
    if (_matches(lowerMessage, ['where am i', 'my location', 'locate me'])) {
      return '📍 To see your location:\n\n'
          '1. Tap the "My Location" button on the map\n'
          '2. The map will center on your current position\n'
          '3. Your geocode will be shown if available\n\n'
          'Your geocode: ${currentGeocode ?? "Not available"}';
    }

    // Rescuer queries
    if (_matches(lowerMessage, ['find victim', 'locate victim', 'search victim'])) {
      if (userRole == 'rescuer') {
        return '🔍 To locate a victim:\n\n'
            '1. Use the geocode search box at the top of the map\n'
            '2. Enter the 5-character geocode provided by the victim\n'
            '3. Tap "Locate Code"\n\n'
            'The map will highlight the exact cell and show you the location.\n\n'
            'Or use voice command: "Locate victim code [GEOCODE]"';
      } else {
        return 'Only rescuers can search for victims by geocode. '
            'If you need help, send an SOS alert!';
      }
    }

    // Grid queries
    if (_matches(lowerMessage, ['grid', 'show grid', 'hide grid', 'grid overlay'])) {
      if (userRole == 'rescuer') {
        return '🗺️ Grid controls:\n\n'
            '• Toggle grid visibility with the grid button\n'
            '• Grid helps visualize geocode cells\n'
            '• Each cell represents a unique geocode\n\n'
            'Use voice command: "Show grid" or "Hide grid"';
      } else {
        return 'Grid overlay is only available for rescuers. '
            'Victims can see their own geocode when needed.';
      }
    }

    // Chat help
    if (_matches(lowerMessage, ['chat', 'message', 'send message', 'contact'])) {
      return '💬 To chat with peers:\n\n'
          '1. Tap the chat icon in the app bar\n'
          '2. Select a conversation or start a new one\n'
          '3. Type your message and send\n\n'
          'You can also tap on peer markers to open a chat with that person.';
    }

    // Voice commands
    if (_matches(lowerMessage, ['voice', 'voice commands', 'voice assistant', 'mic'])) {
      return '🎤 Voice commands available:\n\n'
          '**Map Controls:**\n'
          '• "Zoom in/out"\n'
          '• "Move left/right/up/down"\n'
          '• "Center on my location"\n\n'
          '**Rescue Commands:**\n'
          '• "Locate victim code [GEOCODE]"\n'
          '• "Show all nearby rescuers"\n'
          '• "Send SOS" or "Help"\n\n'
          'Tap the microphone icon in the app bar to activate voice commands!';
    }

    // App info
    if (_matches(lowerMessage, ['what is geocodex', 'app info', 'about', 'features'])) {
      return '🌍 **GeoCodeX** is a location-based rescue platform:\n\n'
          '**For Victims:**\n'
          '• Send SOS alerts with geocode\n'
          '• Get help from nearby rescuers\n'
          '• Share your location safely\n\n'
          '**For Rescuers:**\n'
          '• Receive SOS alerts in real-time\n'
          '• Locate victims by geocode\n'
          '• Track active rescues\n\n'
          'All features work offline using peer-to-peer communication!';
    }

    // Safety tips
    if (_matches(lowerMessage, ['safety', 'tips', 'what to do', 'emergency procedures'])) {
      return '🛡️ **Emergency Safety Tips:**\n\n'
          '1. **Stay calm** - Help is on the way\n'
          '2. **Share your geocode** - It helps rescuers find you\n'
          '3. **Keep device charged** - Battery is crucial\n'
          '4. **Stay visible** - If possible, stay in open areas\n'
          '5. **Follow rescuer instructions** - They can guide you\n\n'
          'Remember: Your safety is the priority!';
    }

    // Default/Unknown queries
    if (_matches(lowerMessage, ['thanks', 'thank you', 'bye', 'goodbye'])) {
      return 'You\'re welcome! Stay safe! 🛡️\n\n'
          'If you need help, just type "SOS" or "help".';
    }

    // Fallback response
    return 'I\'m not sure how to help with that. 😕\n\n'
        'Here are some things I can help with:\n'
        '• Type "SOS" to learn about emergency alerts\n'
        '• Type "geocode" to find your location code\n'
        '• Type "help" for voice commands\n'
        '• Type "features" to learn about the app\n\n'
        'Try asking me something else!';
  }

  /// Quick action suggestions based on user role.
  List<String> getQuickActions(String? userRole) {
    if (userRole == 'victim') {
      return [
        'How do I send SOS?',
        'What is my geocode?',
        'How to contact rescuers?',
      ];
    } else if (userRole == 'rescuer') {
      return [
        'How to locate a victim?',
        'Show SOS alerts',
        'Voice commands',
      ];
    }
    return [
      'What is GeoCodeX?',
      'How to use the app?',
      'Voice commands',
    ];
  }

  /// Checks if message matches any of the patterns.
  bool _matches(String message, List<String> patterns) {
    for (final pattern in patterns) {
      if (message.contains(pattern)) {
        return true;
      }
    }
    return false;
  }

  /// Gets welcome message for first-time bot interaction.
  String getWelcomeMessage(String? userRole) {
    final roleText = userRole == 'victim' 
        ? 'As a **victim**, I can help you send SOS alerts and get assistance.'
        : userRole == 'rescuer'
            ? 'As a **rescuer**, I can help you locate victims and manage rescues.'
            : 'I can help you use GeoCodeX and stay safe.';

    return '👋 Welcome to GeoCodeX Assistant!\n\n'
        '$roleText\n\n'
        'Ask me anything, or try these:\n'
        '• "How do I send SOS?"\n'
        '• "What is my geocode?"\n'
        '• "Voice commands"\n'
        '• "Help" for more options';
  }
}

