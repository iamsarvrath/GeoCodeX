import 'dart:async';

import 'package:flutter/material.dart';
import '../services/auth_database.dart';
import '../services/auth_service.dart';
import '../services/peer_sync_service.dart';

/// Chat screen showing conversations and messages.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final AuthDatabase _authDb = AuthDatabase();
  final AuthService _authService = AuthService();
  final PeerSyncService _peerSync = PeerSyncService();
  final TextEditingController _messageController = TextEditingController();

  String? _currentUsername;
  List<String> _conversations = [];
  List<Map<String, dynamic>> _messages = [];
  String? _selectedConversation;
  int _unreadCount = 0;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _loadData();
    _refreshUnreadCount();
    
    // Periodically refresh conversations and messages
    _refreshTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      _loadData();
      _refreshUnreadCount();
      if (_selectedConversation != null) {
        _loadMessages(_selectedConversation!);
      }
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    _currentUsername = await _authService.getSavedUsername();
    if (_currentUsername != null) {
      final partners = await _authDb.getConversationPartners(_currentUsername!);
      if (mounted) {
        setState(() {
          _conversations = partners;
        });
      }
    }
  }

  Future<void> _loadMessages(String partner) async {
    if (_currentUsername == null) return;

    final messages = await _authDb.getMessages(
      user1: _currentUsername!,
      user2: partner,
    );

    // Mark messages as read
    await _authDb.markMessagesAsRead(
      sender: partner,
      receiver: _currentUsername!,
    );

    setState(() {
      _selectedConversation = partner;
      _messages = messages;
    });

    _refreshUnreadCount();
  }

  Future<void> _refreshUnreadCount() async {
    if (_currentUsername == null) return;
    final count = await _authDb.getUnreadCount(_currentUsername!);
    setState(() {
      _unreadCount = count;
    });
  }

  Future<void> _sendMessage(String partner) async {
    if (_currentUsername == null || _messageController.text.trim().isEmpty) {
      return;
    }

    final message = _messageController.text.trim();
    _messageController.clear();

    // Save to database
    await _authDb.saveMessage(
      sender: _currentUsername!,
      receiver: partner,
      message: message,
    );

    // Send via peer sync
    try {
      _peerSync.sendMessage(
        from: _currentUsername!,
        to: partner,
        message: message,
      );
    } catch (e) {
      // ignore: avoid_print
      print('Failed to send message via peer sync: $e');
    }

    // Reload messages
    await _loadMessages(partner);
  }

  void _extractAndLocateCode(String message) {
    // Try to extract geocode from message (format: "Help! My code is: XXXXX")
    final codeMatch = RegExp(r'code is:\s*([A-Z]{7})', caseSensitive: false)
        .firstMatch(message);
    if (codeMatch != null) {
      final code = codeMatch.group(1)!.toUpperCase();
      // Navigate back to map screen and locate the code
      Navigator.of(context).pop(code);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chat'),
        actions: [
          if (_unreadCount > 0)
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Badge(
                label: Text('$_unreadCount'),
                child: const Icon(Icons.notifications),
              ),
            ),
        ],
      ),
      body: _conversations.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.chat_bubble_outline, size: 64, color: Colors.grey),
                  const SizedBox(height: 16),
                  Text(
                    'No conversations yet',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Tap a peer marker on the map to start chatting',
                    style: Theme.of(context).textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            )
          : Row(
              children: [
                // Conversation list
                Container(
                  width: 200,
                  decoration: BoxDecoration(
                    border: Border(
                      right: BorderSide(color: Colors.grey.shade300),
                    ),
                  ),
                  child: ListView.builder(
                    itemCount: _conversations.length,
                    itemBuilder: (context, index) {
                      final partner = _conversations[index];
                      return ListTile(
                        title: Text(partner),
                        selected: partner == _selectedConversation,
                        onTap: () => _loadMessages(partner),
                      );
                    },
                  ),
                ),
                // Messages
                Expanded(
                  child: _selectedConversation == null
                      ? const Center(child: Text('Select a conversation'))
                      : Column(
                          children: [
                            Expanded(
                              child: ListView.builder(
                                padding: const EdgeInsets.all(16),
                                itemCount: _messages.length,
                                itemBuilder: (context, index) {
                                  final msg = _messages[index];
                                  final isMe = msg['sender'] == _currentUsername;
                                  return Align(
                                    alignment: isMe
                                        ? Alignment.centerRight
                                        : Alignment.centerLeft,
                                    child: Container(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: isMe
                                            ? Colors.blue.shade100
                                            : Colors.grey.shade200,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: InkWell(
                                        onTap: () => _extractAndLocateCode(
                                            msg['message'] as String),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              msg['message'] as String,
                                              style: const TextStyle(fontSize: 16),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              _formatTimestamp(
                                                  msg['timestamp'] as String),
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: Colors.grey.shade600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                            // Message input
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                border: Border(
                                  top: BorderSide(color: Colors.grey.shade300),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _messageController,
                                      decoration: const InputDecoration(
                                        hintText: 'Type a message...',
                                        border: OutlineInputBorder(),
                                      ),
                                      onSubmitted: (_) =>
                                          _sendMessage(_selectedConversation!),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton(
                                    icon: const Icon(Icons.send),
                                    onPressed: () =>
                                        _sendMessage(_selectedConversation!),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            ),
    );
  }

  String _formatTimestamp(String timestamp) {
    try {
      final dt = DateTime.parse(timestamp);
      final now = DateTime.now();
      final diff = now.difference(dt);

      if (diff.inMinutes < 1) {
        return 'Just now';
      } else if (diff.inHours < 1) {
        return '${diff.inMinutes}m ago';
      } else if (diff.inDays < 1) {
        return '${diff.inHours}h ago';
      } else {
        return '${dt.day}/${dt.month} ${dt.hour}:${dt.minute.toString().padLeft(2, '0')}';
      }
    } catch (e) {
      return timestamp;
    }
  }
}

