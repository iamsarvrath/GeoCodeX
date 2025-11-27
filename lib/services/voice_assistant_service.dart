import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:permission_handler/permission_handler.dart';

/// Comprehensive Voice Assistant Service for speech-to-text and text-to-speech.
class VoiceAssistantService {
  static final VoiceAssistantService _instance =
      VoiceAssistantService._internal();
  factory VoiceAssistantService() => _instance;
  VoiceAssistantService._internal();

  bool _isListening = false;
  bool _isSpeaking = false;
  bool _isInitialized = false;
  bool _ttsAvailable = false;
  Timer? _ttsTimeoutTimer;

  // Speech-to-Text instance
  final stt.SpeechToText _speech = stt.SpeechToText();

  // Text-to-Speech instance
  final FlutterTts _tts = FlutterTts();

  // Callbacks
  void Function(String text)? onSpeechResult;
  void Function(String? error)? onError;
  void Function()? onListeningStarted;
  void Function()? onListeningStopped;

  /// Whether voice recognition is currently active.
  bool get isListening => _isListening;

  /// Whether text-to-speech is currently active.
  bool get isSpeaking => _isSpeaking;

  /// Whether the service is initialized.
  bool get isInitialized => _isInitialized;

  /// Initializes the voice assistant service.
  Future<bool> initialize() async {
    if (_isInitialized) return true;

    try {
      // Request microphone permission
      final micStatus = await Permission.microphone.status;
      if (!micStatus.isGranted) {
        final requested = await Permission.microphone.request();
        if (!requested.isGranted) {
          _isInitialized = false;
          if (onError != null) {
            onError!('Microphone permission not granted');
          }
          return false;
        }
      }

      // Initialize speech-to-text
      final sttAvailable = await _speech.initialize(
        onError: (error) {
          if (onError != null) {
            onError!('Speech recognition error: ${error.errorMsg}');
          }
        },
        onStatus: (status) {
          // Handle status changes if needed
        },
      );

      if (!sttAvailable) {
        _isInitialized = false;
        if (onError != null) {
          onError!('Speech recognition not available on this device');
        }
        return false;
      }

      // Initialize text-to-speech (skip on Windows due to build issues)
      if (!Platform.isWindows) {
        try {
          await _tts.setLanguage('en-US');
          await _tts.setSpeechRate(
            0.8,
          ); // Increased from 0.5 for more natural speech
          await _tts.setVolume(1.0);
          await _tts.setPitch(1.0);
          if (Platform.isIOS) {
            await _tts.setSharedInstance(true);
          }

          // Set TTS completion handler
          _tts.setCompletionHandler(() {
            _isSpeaking = false;
            _ttsTimeoutTimer?.cancel();
          });

          // Check TTS availability
          final languages = await _tts.getLanguages;
          _ttsAvailable = languages.isNotEmpty;
        } catch (e) {
          debugPrint('[VoiceAssistant] TTS initialization warning: $e');
          _ttsAvailable = false;
          // Continue initialization - STT can still work
        }
      }

      _isInitialized = true;
      return true;
    } catch (e) {
      _isInitialized = false;
      if (onError != null) {
        onError!('Failed to initialize voice assistant: $e');
      }
      return false;
    }
  }

  /// Starts listening for voice commands.
  /// Returns true if started successfully, false otherwise.
  Future<bool> startListening({bool continuous = false}) async {
    if (!_isInitialized) {
      final initialized = await initialize();
      if (!initialized) return false;
    }

    if (_isListening) return true;

    try {
      // Check microphone permission again
      final micStatus = await Permission.microphone.status;
      if (!micStatus.isGranted) {
        final requested = await Permission.microphone.request();
        if (!requested.isGranted) {
          if (onError != null) {
            onError!('Microphone permission required');
          }
          return false;
        }
      }

      // Start speech recognition
      _isListening = true;
      if (onListeningStarted != null) {
        onListeningStarted!();
      }

      await _speech.listen(
        onResult: (result) {
          if (result.finalResult) {
            final text = result.recognizedWords.trim();
            if (text.isNotEmpty && onSpeechResult != null) {
              onSpeechResult!(text);
            }
            if (!continuous && _isListening) {
              stopListening();
            }
          }
        },
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 3),
        localeId: 'en_US',
        listenOptions: stt.SpeechListenOptions(
          partialResults: true,
          cancelOnError: false,
          listenMode: stt.ListenMode.confirmation,
        ),
      );

      return true;
    } catch (e) {
      _isListening = false;
      if (onError != null) {
        onError!('Failed to start listening: $e');
      }
      return false;
    }
  }

  /// Stops listening for voice commands.
  Future<void> stopListening() async {
    if (!_isListening) return;

    try {
      await _speech.stop();
      _isListening = false;
      if (onListeningStopped != null) {
        onListeningStopped!();
      }
    } catch (e) {
      _isListening = false;
      if (onError != null) {
        onError!('Failed to stop listening: $e');
      }
    }
  }

  /// Processes a speech result manually (for testing or manual input).
  void processSpeech(String text) {
    if (onSpeechResult != null) {
      onSpeechResult!(text);
    }
  }

  /// Speaks text using text-to-speech.
  Future<void> speak(
    String text, {
    double rate = 0.8, // Increased default from 0.5
    double pitch = 1.0,
    double volume = 1.0,
  }) async {
    if (text.isEmpty) return;

    // Skip TTS on Windows (build issues with flutter_tts)
    if (Platform.isWindows) {
      debugPrint('[VoiceAssistant] TTS not supported on Windows platform');
      return;
    }

    // Ensure service is initialized before speaking
    if (!_isInitialized) {
      final initialized = await initialize();
      if (!initialized) {
        debugPrint('[VoiceAssistant] Cannot speak - service not initialized');
        return;
      }
    }

    // Check if TTS is available (cached from initialization)
    if (!_ttsAvailable) {
      debugPrint('[VoiceAssistant] TTS not available on this device');
      return;
    }

    if (_isSpeaking) {
      await stopSpeaking();
    }

    try {
      _isSpeaking = true;

      // Set TTS parameters
      try {
        await _tts.setLanguage('en-US');
        await _tts.setSpeechRate(rate);
        await _tts.setPitch(pitch);
        await _tts.setVolume(volume);
      } catch (e) {
        debugPrint('[VoiceAssistant] Failed to set TTS settings: $e');
        // Continue anyway - attempt to speak with default settings
      }

      // Set timeout to prevent hanging (10 seconds max)
      _ttsTimeoutTimer?.cancel();
      _ttsTimeoutTimer = Timer(const Duration(seconds: 10), () {
        if (_isSpeaking) {
          debugPrint('[VoiceAssistant] TTS timeout - resetting speaking flag');
          _isSpeaking = false;
          _tts.stop();
        }
      });

      // Speak the text
      final result = await _tts.speak(text);

      if (result == 1) {
        // Success - TTS started speaking
        debugPrint('[VoiceAssistant] Speaking: $text');
      } else {
        // TTS failed to start - graceful degradation
        _isSpeaking = false;
        _ttsTimeoutTimer?.cancel();
        debugPrint('[VoiceAssistant] TTS failed to start (code: $result)');
      }
    } catch (e) {
      _isSpeaking = false;
      _ttsTimeoutTimer?.cancel();
      debugPrint('[VoiceAssistant] TTS error: $e');
      if (onError != null) {
        onError!('Voice feedback unavailable. Check device audio settings.');
      }
    }
  }

  /// Stops current speech.
  Future<void> stopSpeaking() async {
    if (!_isSpeaking) return;

    try {
      _ttsTimeoutTimer?.cancel();
      await _tts.stop();
      _isSpeaking = false;
    } catch (e) {
      _isSpeaking = false;
      _ttsTimeoutTimer?.cancel();
    }
  }

  /// Cancels listening and speaking.
  Future<void> cancel() async {
    await stopListening();
    await stopSpeaking();
  }

  /// Disposes resources.
  void dispose() {
    cancel();
    _speech.cancel();
    _tts.stop();
    _ttsTimeoutTimer?.cancel();
    onSpeechResult = null;
    onError = null;
    onListeningStarted = null;
    onListeningStopped = null;
  }
}
