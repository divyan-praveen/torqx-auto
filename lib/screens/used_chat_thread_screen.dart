import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/used_marketplace_models.dart';
import '../services/auth_service.dart';
import '../services/push_notification_service.dart';
import '../services/used_marketplace_service.dart';
import '../widgets/torqx_muscle_car_loader.dart';

class UsedChatThreadScreen extends StatefulWidget {
  final int chatId;
  final String title;
  final bool isSeller;
  final bool isDealer;

  const UsedChatThreadScreen({
    super.key,
    required this.chatId,
    required this.title,
    required this.isSeller,
    this.isDealer = false,
  });

  @override
  State<UsedChatThreadScreen> createState() => _UsedChatThreadScreenState();
}

class _UsedChatThreadScreenState extends State<UsedChatThreadScreen> {
  final _msgCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  Timer? _pollTimer;

  final Map<int, UsedChatMessage> _messagesById = {};
  List<UsedChatMessage> _messages = [];
  int? _myUserId;
  bool _loading = true;
  bool _sending = false;
  DateTime? _lastSendAt;

  static const _buyerChips = [
    'Is it still available?',
    'Is the price negotiable?',
    'When can I inspect / test drive?',
  ];

  static const _dealerChips = [
    'Yes, it\'s still available',
    'Slightly negotiable after inspection',
    'You can inspect / test drive today',
    'Service records are available',
  ];

  @override
  void initState() {
    super.initState();
    PushNotificationService.activeChatId = widget.chatId;
    _init();
  }

  @override
  void dispose() {
    if (PushNotificationService.activeChatId == widget.chatId) {
      PushNotificationService.activeChatId = null;
    }
    _pollTimer?.cancel();
    _msgCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final user = await AuthService.instance.getUser();
    _myUserId = user?.id;
    final cached = await UsedMarketplaceService.instance
        .getCachedChatMessagesFromDisk(widget.chatId);
    if (cached != null && cached.isNotEmpty && mounted) {
      setState(() {
        _upsertMessages(cached);
        _loading = false;
      });
      _scrollToBottom();
    }
    await _fetchMessages(initial: true);
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) => _fetchMessages());
  }

  void _upsertMessages(List<UsedChatMessage> incoming, {int? removeTempId}) {
    if (removeTempId != null) {
      _messagesById.remove(removeTempId);
    }
    for (final msg in incoming) {
      if (msg.id > 0) {
        final matchingTempKeys = _messagesById.entries
            .where((e) =>
                e.key < 0 &&
                e.value.messageType == msg.messageType &&
                e.value.content.trim() == msg.content.trim())
            .map((e) => e.key)
            .toList();
        for (final k in matchingTempKeys) {
          _messagesById.remove(k);
        }
      }
      _messagesById[msg.id] = msg;
    }
    final sorted = _messagesById.values.toList()
      ..sort((a, b) {
        if (a.id < 0 && b.id < 0) return b.id.compareTo(a.id);
        if (a.id < 0) return 1;
        if (b.id < 0) return -1;
        return a.id.compareTo(b.id);
      });
    _messages = sorted;
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _fetchMessages({bool initial = false}) async {
    try {
      final serverMsgs = await UsedMarketplaceService.instance.fetchChatMessages(
        widget.chatId,
        afterId: 0,
      );
      if (!mounted) return;
      final prevPositiveCount = _messagesById.keys.where((k) => k > 0).length;
      setState(() {
        _upsertMessages(serverMsgs);
        _loading = false;
      });
      final newPositiveCount = _messagesById.keys.where((k) => k > 0).length;
      if (initial || newPositiveCount > prevPositiveCount) {
        _scrollToBottom();
      }
    } catch (_) {
      if (initial && mounted) setState(() => _loading = false);
    }
  }

  Future<void> _send(String text, {String type = 'text'}) async {
    final clean = text.trim();
    final now = DateTime.now();
    if (clean.isEmpty || _sending) return;
    if (_lastSendAt != null &&
        now.difference(_lastSendAt!) < const Duration(milliseconds: 800)) {
      return;
    }
    _lastSendAt = now;
    final tempId = -now.millisecondsSinceEpoch;
    final tempMsg = UsedChatMessage(
      id: tempId,
      chatId: widget.chatId,
      senderUserId: _myUserId ?? 0,
      messageType: type,
      content: clean,
      createdAt: now.toIso8601String(),
      status: 'sent',
    );
    setState(() {
      _sending = true;
      _upsertMessages([tempMsg]);
    });
    _msgCtrl.clear();
    _scrollToBottom();
    try {
      final saved = await UsedMarketplaceService.instance.sendChatMessage(
        widget.chatId,
        content: clean,
        messageType: type,
      );
      if (!mounted) return;
      setState(() {
        _upsertMessages([saved], removeTempId: tempId);
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _messagesById.remove(tempId);
          _upsertMessages(const []);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sharePhone() async {
    try {
      await UsedMarketplaceService.instance.sharePhoneInChat(widget.chatId);
      await _fetchMessages();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _launchPhone(String phone) async {
    final uri = Uri.parse('tel:${phone.replaceAll(RegExp(r'[^0-9+]'), '')}');
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  Future<void> _launchWhatsApp(String phone) async {
    final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
    final withCode = digits.length == 10 ? '91$digits' : digits;
    final uri = Uri.parse('https://wa.me/$withCode');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  String _formatMsgTime(String raw) {
    final dt = DateTime.tryParse(raw)?.toLocal();
    if (dt == null) return '';
    final hour12 = dt.hour == 0 ? 12 : (dt.hour > 12 ? dt.hour - 12 : dt.hour);
    final min = dt.minute.toString().padLeft(2, '0');
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    return '$hour12:$min $period';
  }

  Widget _buildStatusIcon(String status, {bool isOffer = false}) {
    if (status == 'read') {
      return const Icon(Icons.done_all_rounded, size: 15, color: Color(0xFFD1D5DB));
    }
    final muted = isOffer ? const Color(0xFF6B7280) : Colors.white70;
    if (status == 'delivered') {
      return Icon(Icons.done_all_rounded, size: 15, color: muted);
    }
    return Icon(Icons.done_rounded, size: 15, color: muted);
  }

  @override
  Widget build(BuildContext context) {
    final chips = widget.isSeller ? _dealerChips : _buyerChips;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        actions: [
          if (widget.isSeller)
            TextButton.icon(
              onPressed: _sharePhone,
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              icon: const Icon(Icons.call_outlined, size: 18),
              label: const Text('Share My Number'),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(
                    child: TorqxMuscleCarLoader(
                      message: 'Loading conversation...',
                    ),
                  )
                : _messages.isEmpty
                    ? const Center(
                        child: Text(
                          'Start the conversation using a quick message below.',
                          style: TextStyle(color: Color(0xFF6B7280)),
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollCtrl,
                        padding: const EdgeInsets.all(14),
                        itemCount: _messages.length,
                        itemBuilder: (_, i) {
                          final m = _messages[i];
                          final isMe = _myUserId != null && m.senderUserId == _myUserId;

                          if (m.messageType == 'phone_card') {
                            return _PhoneCardBubble(
                              phone: m.content,
                              onCall: () => _launchPhone(m.content),
                              onWhatsApp: () => _launchWhatsApp(m.content),
                            );
                          }

                          return Align(
                            alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                              constraints: BoxConstraints(
                                maxWidth: MediaQuery.of(context).size.width * 0.76,
                              ),
                              decoration: BoxDecoration(
                                color: m.messageType == 'offer'
                                    ? const Color(0xFFFEF3C7)
                                    : (isMe ? const Color(0xFF0038A8) : Colors.white),
                                borderRadius: BorderRadius.circular(14),
                                border: m.messageType == 'offer'
                                    ? Border.all(color: const Color(0xFFF59E0B))
                                    : null,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (m.messageType == 'offer')
                                    const Padding(
                                      padding: EdgeInsets.only(bottom: 2),
                                      child: Text(
                                        'OFFER',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFFB45309),
                                        ),
                                      ),
                                    ),
                                  Text(
                                    m.content,
                                    style: TextStyle(
                                      color: m.messageType == 'offer'
                                          ? const Color(0xFF111827)
                                          : (isMe ? Colors.white : const Color(0xFF111827)),
                                      fontSize: 14,
                                    ),
                                  ),
                                  if (isMe) ...[
                                    const SizedBox(height: 3),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (_formatMsgTime(m.createdAt).isNotEmpty) ...[
                                            Text(
                                              _formatMsgTime(m.createdAt),
                                              style: TextStyle(
                                                fontSize: 10,
                                                color: m.messageType == 'offer'
                                                    ? const Color(0xFF6B7280)
                                                    : Colors.white70,
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                          ],
                                          _buildStatusIcon(
                                            m.status,
                                            isOffer: m.messageType == 'offer',
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            child: Row(
              children: chips
                  .map(
                    (c) => Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ActionChip(
                        label: Text(c, style: const TextStyle(fontSize: 12)),
                        onPressed: _sending ? null : () => _send(c),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          SafeArea(
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              color: Colors.white,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _msgCtrl,
                      decoration: InputDecoration(
                        hintText: 'Type a message...',
                        isDense: true,
                        filled: true,
                        fillColor: const Color(0xFFF3F4F6),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onSubmitted: (v) => _send(v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? null : () => _send(_msgCtrl.text),
                    style: IconButton.styleFrom(backgroundColor: const Color(0xFF0038A8)),
                    icon: const Icon(Icons.send_rounded, color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PhoneCardBubble extends StatelessWidget {
  final String phone;
  final VoidCallback onCall;
  final VoidCallback onWhatsApp;

  const _PhoneCardBubble({
    required this.phone,
    required this.onCall,
    required this.onWhatsApp,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFECFDF5),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFA7F3D0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.verified_user_outlined, size: 18, color: Color(0xFF047857)),
              SizedBox(width: 6),
              Text(
                'Seller Contact Shared',
                style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF047857)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(phone, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: onCall,
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF047857)),
                  icon: const Icon(Icons.call, size: 16),
                  label: const Text('Call'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onWhatsApp,
                  icon: const Icon(Icons.chat, size: 16, color: Color(0xFF047857)),
                  label: const Text('WhatsApp', style: TextStyle(color: Color(0xFF047857))),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
