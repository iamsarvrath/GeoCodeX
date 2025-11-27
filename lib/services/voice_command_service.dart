import 'dart:async';
import 'package:flutter/foundation.dart';
import 'voice_assistant_service.dart';
import 'voice_command_parser.dart';

/// Service for handling voice commands with speech-to-text and text-to-speech.
/// This wraps VoiceAssistantService and VoiceCommandParser for easy integration.
class VoiceCommandService {
  static final VoiceCommandService _instance = VoiceCommandService._internal();
  factory VoiceCommandService() => _instance;
  VoiceCommandService._internal();

  final VoiceAssistantService _assistant = VoiceAssistantService();
  final VoiceCommandParser _parser = VoiceCommandParser();

  // Callbacks
  void Function(VoiceCommand command)? onCommandRecognized;

  /// Whether voice recognition is currently active.
  bool get isListening => _assistant.isListening;

  /// Whether text-to-speech is currently active.
  bool get isSpeaking => _assistant.isSpeaking;

  /// Initializes the voice command service.
  Future<bool> initialize() async {
    _assistant.onSpeechResult = (text) {
      final command = _parser.parse(text);
      if (command != null && onCommandRecognized != null) {
        onCommandRecognized!(command);
      }
    };

    _assistant.onError = (error) {
      debugPrint('[VoiceCommand] Error: $error');
    };

    return await _assistant.initialize();
  }

  /// Starts listening for voice commands.
  Future<bool> startListening({bool continuous = false}) async {
    return await _assistant.startListening(continuous: continuous);
  }

  /// Stops listening for voice commands.
  Future<void> stopListening() async {
    await _assistant.stopListening();
  }

  /// Processes recognized speech and triggers command callbacks.
  void processSpeech(String text) {
    final command = _parser.parse(text);
    if (command != null && onCommandRecognized != null) {
      onCommandRecognized!(command);
    }
  }

  /// Speaks text using text-to-speech.
  Future<void> speak(String text, {double rate = 0.5, double pitch = 1.0, double volume = 1.0}) async {
    await _assistant.speak(text, rate: rate, pitch: pitch, volume: volume);
  }

  /// Stops current speech.
  Future<void> stopSpeaking() async {
    await _assistant.stopSpeaking();
  }

  /// Cancels listening and speaking.
  Future<void> cancel() async {
    await _assistant.cancel();
  }

  /// Gets available commands for help.
  List<String> getAvailableCommands() {
    return _parser.getAvailableCommands();
  }

  /// Disposes resources.
  void dispose() {
    _assistant.dispose();
    onCommandRecognized = null;
  }
}

