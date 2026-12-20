import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/used_marketplace_models.dart';
import '../services/auth_service.dart';
import '../services/push_notification_service.dart';
import '../services/used_marketplace_service.dart';
import '../widgets/torqx_muscle_car_loader.dart';
import 'used_chat_thread_screen.dart';

class _UnifiedThreadEntry {
  final UsedChatThread thread;
  final bool isSeller;

  const _UnifiedThreadEntry({required this.thread, required this.isSeller});
}

class UsedChatsInboxScreen extends StatefulWidget {
  const UsedChatsInboxScreen({super.key});

  @override
  State<UsedChatsInboxScreen> createState() => _UsedChatsInboxScreenState();
}

class _UsedChatsInboxScreenState extends State<UsedChatsInboxScreen> {
  bool _loading = true;
  String? _error;
  List<_UnifiedThreadEntry> _threads = [];
  List<DealerBranch> _branches = [];
  int? _selectedBranchId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  List<_UnifiedThreadEntry> _mergeAndSortChats(
    ({List<UsedChatThread> buying, List<UsedChatThread> selling}) res,
  ) {
    final byId = <int, _UnifiedThreadEntry>{};
    for (final c in res.buying) {
      byId[c.id] = _UnifiedThreadEntry(thread: c, isSeller: false);
    }
    for (final c in res.selling) {
      byId[c.id] = _UnifiedThreadEntry(thread: c, isSeller: true);
    }

    return byId.values.toList()
      ..sort((a, b) {
        final da = DateTime.tryParse(a.thread.lastMessageAt ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final db = DateTime.tryParse(b.thread.lastMessageAt ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0);
        return db.compareTo(da);
      });
  }

  Future<void> _load() async {
    final hasThreads = _threads.isNotEmpty;
    if (!hasThreads && _selectedBranchId == null) {
      final cached =
          await UsedMarketplaceService.instance.getCachedChatsFromDisk();
      final cachedDealer =
          UsedMarketplaceService.instantMyDealership ??
              await UsedMarketplaceService.instance
                  .getCachedMyDealershipFromDisk();
      if (cached != null && mounted) {
        setState(() {
          _threads = _mergeAndSortChats(cached);
          if (cachedDealer != null) {
            _branches = [
              ...cachedDealer.branches,
              ...cachedDealer.managedBranches,
            ];
          }
          _loading = false;
          _error = null;
        });
      } else if (mounted) {
        setState(() {
          _loading = true;
          _error = null;
        });
      }
    } else if (!hasThreads && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final res = await UsedMarketplaceService.instance.fetchChats(
        branchId: _selectedBranchId,
      );
      List<DealerBranch> branches = _branches;
      if (branches.isEmpty) {
        try {
          final d = await UsedMarketplaceService.instance.fetchMyDealership();
          branches = [...d.branches, ...d.managedBranches];
        } catch (_) {}
      }

      final merged = _mergeAndSortChats(res);

      if (mounted) {
        setState(() {
          _threads = merged;
          _branches = branches;
          _loading = false;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          if (_threads.isEmpty) {
            _error = e.toString().replaceFirst('Exception: ', '');
          }
          _loading = false;
        });
      }
    }
  }

  Future<void> _triggerDelayedTestPush() async {
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'Close app or lock screen now — test alert arrives in 5s',
          ),
          duration: Duration(seconds: 4),
        ),
      );

    try {
      await PushNotificationService.syncTokenWithBackend();
      final res = await http
          .post(
            Uri.parse('${ApiConfig.baseUrl}/users/test-push'),
            headers: await AuthService.instance.authHeaders(),
            body: jsonEncode({'delaySeconds': 5}),
          )
          .timeout(const Duration(seconds: 20));
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
        if (!mounted) return;
        final diag =
            'hasToken=${data['hasToken']}, firebaseReady=${data['firebaseReady']}, error=${data['error'] ?? res.body}';
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Test push failed: $diag'),
              duration: const Duration(seconds: 6),
            ),
          );
      }
    } catch (e) {
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Test push error: $e')),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F3F5),
      appBar: AppBar(
        title: const Text(
          'Marketplace Inbox',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'test_push') {
                _triggerDelayedTestPush();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem<String>(
                value: 'test_push',
                child: Text('Test Push Notification (5s)'),
              ),
            ],
          ),
        ],
      ),
      body: _loading
          ? const Center(
              child: TorqxMuscleCarLoader(message: 'Loading messages...'),
            )
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!),
                      const SizedBox(height: 10),
                      FilledButton(onPressed: _load, child: const Text('Retry')),
                    ],
                  ),
                )
              : Column(
                  children: [
                    if (_branches.length > 1)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                        child: DropdownButtonFormField<int?>(
                          initialValue: _selectedBranchId,
                          decoration: const InputDecoration(
                            labelText: 'Filter by Branch',
                            isDense: true,
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.all(Radius.circular(14)),
                            ),
                          ),
                          items: [
                            const DropdownMenuItem<int?>(
                              value: null,
                              child: Text('All Branches'),
                            ),
                            ..._branches.map(
                              (b) => DropdownMenuItem<int?>(
                                value: b.id,
                                child: Text('${b.branchName} (${b.city})'),
                              ),
                            ),
                          ],
                          onChanged: (v) {
                            setState(() => _selectedBranchId = v);
                            _load();
                          },
                        ),
                      ),
                    Expanded(child: _buildThreadList()),
                  ],
                ),
    );
  }

  Widget _buildThreadList() {
    if (_threads.isEmpty) {
      return const Center(
        child: Text(
          'No conversations yet.',
          style: TextStyle(color: Color(0xFF6B7280)),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: _threads.length,
        itemBuilder: (_, i) {
          final entry = _threads[i];
          final t = entry.thread;
          final isSeller = entry.isSeller;
          final unread = isSeller ? t.sellerUnreadCount : t.buyerUnreadCount;
          final otherName = isSeller
              ? (t.buyerName ?? 'Buyer')
              : (t.dealershipName ?? t.sellerName ?? 'Seller');

          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            color: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ListTile(
              onTap: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => UsedChatThreadScreen(
                      chatId: t.id,
                      title: '${t.mfgYear} ${t.brand} ${t.modelName}',
                      isSeller: isSeller,
                      isDealer: t.dealershipName != null,
                    ),
                  ),
                );
                _load();
              },
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: t.photoUrls.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: t.photoUrls.first,
                        width: 56,
                        height: 56,
                        fit: BoxFit.cover,
                      )
                    : Container(
                        width: 56,
                        height: 56,
                        color: const Color(0xFFE5E7EB),
                        child: const Icon(Icons.directions_car, color: Color(0xFF9CA3AF)),
                      ),
              ),
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${t.mfgYear} ${t.brand} ${t.modelName}',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    formatUsedRupees(t.askingPrice),
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0038A8),
                    ),
                  ),
                ],
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: isSeller
                              ? const Color(0xFFEFF6FF)
                              : const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          isSeller ? 'Selling' : 'Buying',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: isSeller
                                ? const Color(0xFF0038A8)
                                : const Color(0xFF15803D),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          t.branchName != null ? '$otherName • ${t.branchName}' : otherName,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  if (t.lastMessageText != null && t.lastMessageText!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      t.lastMessageText!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
                    ),
                  ],
                ],
              ),
              trailing: unread > 0
                  ? CircleAvatar(
                      radius: 11,
                      backgroundColor: const Color(0xFF0038A8),
                      child: Text(
                        '$unread',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  : null,
            ),
          );
        },
      ),
    );
  }
}
