/// Model for bot messages in chat.
class BotMessage {
  final String content;
  final DateTime timestamp;
  final bool isUser;
  final String? senderId;
  final List<String>? quickActions;

  BotMessage({
    required this.content,
    required this.timestamp,
    this.isUser = false,
    this.senderId,
    this.quickActions,
  });

  /// Creates a bot response message.
  factory BotMessage.bot({
    required String content,
    List<String>? quickActions,
  }) {
    return BotMessage(
      content: content,
      timestamp: DateTime.now(),
      isUser: false,
      senderId: 'geocodex_bot',
      quickActions: quickActions,
    );
  }

  /// Creates a user message.
  factory BotMessage.user({
    required String content,
    required String senderId,
  }) {
    return BotMessage(
      content: content,
      timestamp: DateTime.now(),
      isUser: true,
      senderId: senderId,
    );
  }

  @override
  String toString() {
    return 'BotMessage(isUser: $isUser, content: ${content.substring(0, content.length > 20 ? 20 : content.length)}...)';
  }
}

