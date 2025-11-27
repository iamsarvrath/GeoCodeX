import 'dart:async';

import 'package:flutter/material.dart';
import 'package:location/location.dart';
import '../models/bot_message.dart';
import '../services/auth_database.dart';
import '../services/auth_service.dart';
import '../services/chatbot_service.dart';
import '../services/geocode_service.dart';
import '../services/peer_sync_service.dart';
import '../utils/color_extensions.dart';

/// Chat screen showing conversations and messages.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with TickerProviderStateMixin {
  final AuthDatabase _authDb = AuthDatabase();
  final AuthService _authService = AuthService();
  final PeerSyncService _peerSync = PeerSyncService();
  final ChatbotService _chatbotService = ChatbotService();
  final TextEditingController _messageController = TextEditingController();
  final Location _location = Location();
  final ScrollController _scrollController = ScrollController();

  static const String _botUsername = 'geocodex_bot';

  String? _currentUsername;
  String? _currentRole;
  List<String> _conversations = [];
  List<Map<String, dynamic>> _messages = [];
  List<BotMessage> _botMessages = [];
  String? _selectedConversation;
  bool _isBotChat = false;
  int _unreadCount = 0;
  Timer? _refreshTimer;
  GeoCodeService? _geoService;
  LocationData? _currentLocation;

  late AnimationController _fadeController;
  late AnimationController _slideController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();

    // Initialize animations
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _slideController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );

    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOut,
    );
    _slideAnimation =
        Tween<Offset>(begin: const Offset(0, 0.1), end: Offset.zero).animate(
          CurvedAnimation(parent: _slideController, curve: Curves.easeOutCubic),
        );

    _fadeController.forward();
    _slideController.forward();

    _loadData();
    _refreshUnreadCount();
    _initializeBotChat();
    
    // Periodically refresh conversations and messages
    _refreshTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      _loadData();
      _refreshUnreadCount();
      if (_selectedConversation != null && !_isBotChat) {
        _loadMessages(_selectedConversation!);
      }
      _updateLocation();
    });
  }

  Future<void> _initializeBotChat() async {
    _currentUsername = await _authService.getSavedUsername();
    _currentRole = await _authService.getSavedRole();
    await _updateLocation();

    if (mounted) {
      setState(() {
        _botMessages = [
          BotMessage.bot(
            content: _chatbotService.getWelcomeMessage(_currentRole),
          ),
        ];
      });
    }
  }

  Future<void> _updateLocation() async {
    try {
      final locationData = await _location.getLocation();
      setState(() {
        _currentLocation = locationData;
      });

      if (_currentLocation != null && _geoService == null) {
        _geoService = GeoCodeService(
          centerLat: _currentLocation!.latitude!,
          centerLon: _currentLocation!.longitude!,
        );
      }
    } catch (e) {
      // Location not available
    }
  }

  String? _getCurrentGeocode() {
    if (_currentLocation == null || _geoService == null) return null;
    try {
      return _geoService!.latLonToCode(
        _currentLocation!.latitude!,
        _currentLocation!.longitude!,
      );
    } catch (e) {
      return null;
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _messageController.dispose();
    _scrollController.dispose();
    _fadeController.dispose();
    _slideController.dispose();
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

    if (partner == _botUsername) {
      setState(() {
        _isBotChat = true;
        _selectedConversation = partner;
        _messages = [];
      });
    } else {
    final messages = await _authDb.getMessages(
      user1: _currentUsername!,
      user2: partner,
    );

    await _authDb.markMessagesAsRead(
      sender: partner,
      receiver: _currentUsername!,
    );

    setState(() {
        _isBotChat = false;
      _selectedConversation = partner;
      _messages = messages;
    });

      // Scroll to bottom
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      });
    }

    _refreshUnreadCount();
  }

  Future<void> _sendBotMessage(String message) async {
    if (_currentUsername == null || message.trim().isEmpty) return;

    setState(() {
      _botMessages.add(
        BotMessage.user(content: message, senderId: _currentUsername!),
      );
    });

    _messageController.clear();

    final geocode = _getCurrentGeocode();
    final response = _chatbotService.processMessage(
      message,
      userRole: _currentRole,
      currentGeocode: geocode,
    );

    await Future.delayed(const Duration(milliseconds: 500));

    if (mounted) {
      setState(() {
        _botMessages.add(
          BotMessage.bot(
            content: response,
            quickActions: _chatbotService.getQuickActions(_currentRole),
          ),
        );
      });

      // Scroll to bottom
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      });
    }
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

    await _authDb.saveMessage(
      sender: _currentUsername!,
      receiver: partner,
      message: message,
    );

    try {
      _peerSync.sendMessage(
        from: _currentUsername!,
        to: partner,
        message: message,
      );
    } catch (e) {
      // ignore: avoid_print
      debugPrint('Failed to send message via peer sync: $e');
    }

    await _loadMessages(partner);
  }

  void _extractAndLocateCode(String message) {
    final codeMatch = RegExp(
      r'code is:\s*([A-Z0-9]{5})',
      caseSensitive: false,
    ).firstMatch(message);
    if (codeMatch != null) {
      final code = codeMatch.group(1)!.toUpperCase();
      Navigator.of(context).pop(code);
    }
  }

  Widget _buildBotMessageBubble(BotMessage botMsg, bool isMe, int index) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 300 + (index * 50)),
      curve: Curves.easeOut,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 20 * (1 - value)),
            child: child,
          ),
        );
      },
      child: Align(
        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: EdgeInsets.only(
            bottom: 12,
            left: isMe ? 40 : 8,
            right: isMe ? 8 : 40,
          ),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.7,
          ),
          child: Container(
            decoration: BoxDecoration(
              gradient: isMe
                  ? LinearGradient(
                      colors: [
                        const Color(0xFF6366F1),
                        const Color(0xFF8B5CF6),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : null,
              color: isMe ? null : Colors.white,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(20),
                topRight: const Radius.circular(20),
                bottomLeft: Radius.circular(isMe ? 20 : 6),
                bottomRight: Radius.circular(isMe ? 6 : 20),
              ),
              boxShadow: [
                BoxShadow(
                  color: (isMe ? const Color(0xFF6366F1) : Colors.black)
                      .withOpacitySafe(0.15),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                  spreadRadius: 0,
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    botMsg.content,
                    style: TextStyle(
                      fontSize: 15.5,
                      color: isMe ? Colors.white : const Color(0xFF1A1A1A),
                      height: 1.5,
                      fontWeight: isMe ? FontWeight.w500 : FontWeight.w400,
                    ),
                  ),
                  if (botMsg.quickActions != null &&
                      botMsg.quickActions!.isNotEmpty &&
                      !isMe) ...[
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: botMsg.quickActions!.take(3).map((action) {
                        return Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: () => _sendBotMessage(action),
                            borderRadius: BorderRadius.circular(20),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF6366F1).withOpacitySafe(0.1),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: const Color(
                                    0xFF2196F3,
                                  ).withOpacitySafe(0.3),
                                  width: 1,
                                ),
                              ),
                              child: Text(
                                action,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFF2196F3),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    _formatTimestamp(botMsg.timestamp.toIso8601String()),
                    style: TextStyle(
                      fontSize: 10.5,
                      color: isMe
                          ? Colors.white.withOpacitySafe(0.8)
                          : Colors.grey.shade600,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMessageBubble(Map<String, dynamic> msg, bool isMe, int index) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 300 + (index * 50)),
      curve: Curves.easeOut,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 20 * (1 - value)),
            child: child,
          ),
        );
      },
      child: Align(
        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: EdgeInsets.only(
            bottom: 12,
            left: isMe ? 40 : 8,
            right: isMe ? 8 : 40,
          ),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.7,
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => _extractAndLocateCode(msg['message'] as String),
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(20),
                topRight: const Radius.circular(20),
                bottomLeft: Radius.circular(isMe ? 20 : 6),
                bottomRight: Radius.circular(isMe ? 6 : 20),
              ),
              child: Container(
                decoration: BoxDecoration(
                  gradient: isMe
                      ? LinearGradient(
                          colors: [
                            const Color(0xFF6366F1),
                            const Color(0xFF8B5CF6),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        )
                      : null,
                  color: isMe ? null : Colors.white,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(20),
                    topRight: const Radius.circular(20),
                    bottomLeft: Radius.circular(isMe ? 20 : 6),
                    bottomRight: Radius.circular(isMe ? 6 : 20),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: (isMe ? const Color(0xFF6366F1) : Colors.black)
                          .withOpacitySafe(0.15),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                      spreadRadius: 0,
                    ),
                  ],
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      msg['message'] as String,
                      style: TextStyle(
                        fontSize: 15.5,
                        color: isMe ? Colors.white : const Color(0xFF1A1A1A),
                        height: 1.5,
                        fontWeight: isMe ? FontWeight.w500 : FontWeight.w400,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _formatTimestamp(msg['timestamp'] as String),
                      style: TextStyle(
                        fontSize: 10.5,
                        color: isMe
                            ? Colors.white.withOpacitySafe(0.8)
                            : Colors.grey.shade600,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: FadeTransition(
        opacity: _fadeAnimation,
        child: SlideTransition(
          position: _slideAnimation,
          child: Column(
            children: [
              // Custom App Bar
              Container(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF6366F1), // Indigo
                      Color(0xFF8B5CF6), // Purple
                      Color(0xFF14B8A6), // Teal
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF6366F1).withOpacitySafe(0.4),
                      blurRadius: 25,
                      spreadRadius: 2,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacitySafe(0.2),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.chat_bubble_rounded,
                            color: Colors.white,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 16),
                        const Expanded(
                          child: Text(
                            'Messages',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ),
          if (_unreadCount > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.red,
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.red.withOpacitySafe(0.4),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.circle,
                                  color: Colors.white,
                                  size: 8,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '$_unreadCount',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
              ),
            ),
        ],
      ),
                  ),
                ],
              ),
                  ),
                ),
              ),
              // Main Content
              Expanded(
                child: _conversations.isEmpty && !_isBotChat
                    ? _buildEmptyState()
          : Row(
              children: [
                          // Conversation Sidebar
                          Container(
                            width: 280,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacitySafe(0.05),
                                  blurRadius: 10,
                                  offset: const Offset(2, 0),
                                ),
                              ],
                            ),
                            child: Column(
                              children: [
                Container(
                                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    border: Border(
                                      bottom: BorderSide(
                                        color: Colors.grey.shade200,
                                        width: 1,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          gradient: const LinearGradient(
                                            colors: [
                                              Color(0xFF2196F3),
                                              Color(0xFF8B5CF6),
                                            ],
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                    ),
                                        child: const Icon(
                                          Icons.people_rounded,
                                          color: Colors.white,
                                          size: 20,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      const Text(
                                        'Chats',
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF1A1A1A),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Expanded(
                  child: ListView.builder(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    itemCount: _conversations.length + 1,
                    itemBuilder: (context, index) {
                                      if (index == 0) {
                                        return _buildBotConversationCard();
                                      }
                                      return _buildConversationCard(
                                        _conversations[index - 1],
                                        index - 1,
                      );
                    },
                  ),
                ),
                              ],
                            ),
                          ),
                          // Messages Area
                Expanded(
                  child: _selectedConversation == null
                                ? _buildSelectConversationState()
                                : _buildChatArea(),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF6366F1).withOpacitySafe(0.08),
            const Color(0xFF14B8A6).withOpacitySafe(0.04),
            Colors.white,
          ],
        ),
      ),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
            Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    const Color(0xFF6366F1).withOpacitySafe(0.15),
                    const Color(0xFF14B8A6).withOpacitySafe(0.1),
                  ],
                ),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF6366F1).withOpacitySafe(0.2),
                    blurRadius: 30,
                    spreadRadius: 5,
                  ),
                ],
              ),
              child: const Icon(
                Icons.chat_bubble_outline_rounded,
                size: 80,
                color: Color(0xFF2196F3),
              ),
            ),
            const SizedBox(height: 32),
            const Text(
              'No conversations yet',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: Color(0xFF1A1A1A),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Tap a peer marker on the map\nto start chatting',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                color: Colors.grey.shade600,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBotConversationCard() {
    final isSelected = _isBotChat && _selectedConversation == _botUsername;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _loadMessages(_botUsername),
          borderRadius: BorderRadius.circular(16),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
                                padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: isSelected
                  ? LinearGradient(
                      colors: [
                        const Color(0xFF6366F1).withOpacitySafe(0.15),
                        const Color(0xFF14B8A6).withOpacitySafe(0.1),
                      ],
                    )
                  : null,
              color: isSelected ? null : Colors.transparent,
              borderRadius: BorderRadius.circular(16),
              border: isSelected
                  ? Border.all(
                      color: const Color(0xFF6366F1).withOpacitySafe(0.3),
                      width: 2,
                    )
                  : null,
            ),
            child: Row(
              children: [
                Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF2196F3), Color(0xFF14B8A6)],
                    ),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF6366F1).withOpacitySafe(0.3),
                        blurRadius: 8,
                        offset: const Offset(0, 4),
                      ),
                    ],
                                      ),
                  child: const Icon(
                    Icons.support_agent_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                                        child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                      const Text(
                        'GeoCodeX Support',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF1A1A1A),
                        ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                        'Get help anytime',
                                              style: TextStyle(
                          fontSize: 13,
                                                color: Colors.grey.shade600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildConversationCard(String partner, int index) {
    final isSelected = !_isBotChat && partner == _selectedConversation;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 200 + (index * 30)),
      curve: Curves.easeOut,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(20 * (1 - value), 0),
            child: child,
                                    ),
                                  );
                                },
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _loadMessages(partner),
            borderRadius: BorderRadius.circular(16),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: isSelected
                    ? LinearGradient(
                        colors: [
                          const Color(0xFF6366F1).withOpacitySafe(0.15),
                          const Color(0xFF14B8A6).withOpacitySafe(0.1),
                        ],
                      )
                    : null,
                color: isSelected ? null : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
                border: isSelected
                    ? Border.all(
                        color: const Color(0xFF6366F1).withOpacitySafe(0.3),
                        width: 2,
                      )
                    : null,
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFF6366F1)
                          : Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: isSelected
                          ? [
                              BoxShadow(
                                color: const Color(0xFF6366F1).withOpacitySafe(0.3),
                                blurRadius: 8,
                                offset: const Offset(0, 4),
                              ),
                            ]
                          : null,
                    ),
                    child: Icon(
                      Icons.person_rounded,
                      color: isSelected ? Colors.white : Colors.grey.shade600,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      partner,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: isSelected
                            ? FontWeight.bold
                            : FontWeight.w500,
                        color: const Color(0xFF1A1A1A),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSelectConversationState() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [const Color(0xFF6366F1).withOpacitySafe(0.05), Colors.white],
        ),
      ),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
                            Container(
              padding: const EdgeInsets.all(24),
                              decoration: BoxDecoration(
                color: const Color(0xFF6366F1).withOpacitySafe(0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.chat_bubble_outline_rounded,
                size: 64,
                color: Color(0xFF2196F3),
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              'Select a conversation',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Color(0xFF1A1A1A),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Choose someone to chat with',
              style: TextStyle(fontSize: 15, color: Colors.grey.shade600),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChatArea() {
    return Column(
      children: [
        // Chat Header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border(
              bottom: BorderSide(color: Colors.grey.shade200, width: 1),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacitySafe(0.03),
                blurRadius: 10,
                offset: const Offset(0, 2),
                                ),
            ],
                              ),
                              child: Row(
                                children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  gradient: _isBotChat
                      ? const LinearGradient(
                          colors: [Color(0xFF2196F3), Color(0xFF14B8A6)],
                        )
                      : null,
                  color: _isBotChat ? null : const Color(0xFF6366F1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  _isBotChat
                      ? Icons.support_agent_rounded
                      : Icons.person_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
                                  Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isBotChat ? 'GeoCodeX Support' : _selectedConversation!,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1A1A1A),
                      ),
                    ),
                    if (_isBotChat)
                      Text(
                        'Always here to help',
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.grey.shade600,
                        ),
                                  ),
                                ],
                              ),
                            ),
                          ],
          ),
        ),
        // Messages List
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.grey.shade50, Colors.white],
              ),
            ),
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
              itemCount: _isBotChat ? _botMessages.length : _messages.length,
              itemBuilder: (context, index) {
                if (_isBotChat) {
                  final botMsg = _botMessages[index];
                  return _buildBotMessageBubble(botMsg, botMsg.isUser, index);
                }
                final msg = _messages[index];
                return _buildMessageBubble(
                  msg,
                  msg['sender'] == _currentUsername,
                  index,
                );
              },
            ),
          ),
        ),
        // Message Input
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border(
              top: BorderSide(color: Colors.grey.shade200, width: 1),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacitySafe(0.05),
                blurRadius: 10,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: Colors.grey.shade300, width: 1),
                  ),
                  child: TextField(
                    controller: _messageController,
                    decoration: InputDecoration(
                      hintText: 'Type a message...',
                      hintStyle: TextStyle(
                        color: Colors.grey.shade500,
                        fontSize: 15,
                      ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 14,
                      ),
                    ),
                    maxLines: null,
                    textCapitalization: TextCapitalization.sentences,
                    style: const TextStyle(
                      fontSize: 15,
                      color: Color(0xFF1A1A1A),
                    ),
                    onSubmitted: (_) {
                      if (_isBotChat) {
                        _sendBotMessage(_messageController.text.trim());
                      } else {
                        _sendMessage(_selectedConversation!);
                      }
                    },
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () {
                    if (_isBotChat) {
                      _sendBotMessage(_messageController.text.trim());
                    } else {
                      _sendMessage(_selectedConversation!);
                    }
                  },
                  borderRadius: BorderRadius.circular(28),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF2196F3), Color(0xFF8B5CF6)],
                      ),
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF6366F1).withOpacitySafe(0.4),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.send_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                        ),
                ),
              ],
            ),
        ),
      ],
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
