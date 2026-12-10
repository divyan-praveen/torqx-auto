import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/used_marketplace_models.dart';
import '../services/used_marketplace_service.dart';
import 'used_chat_thread_screen.dart';

class UsedChatsInboxScreen extends StatefulWidget {
  const UsedChatsInboxScreen({super.key});

  @override
  State<UsedChatsInboxScreen> createState() => _UsedChatsInboxScreenState();
}

class _UsedChatsInboxScreenState extends State<UsedChatsInboxScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  bool _loading = true;
  String? _error;
  List<UsedChatThread> _buying = [];
  List<UsedChatThread> _selling = [];
  List<DealerBranch> _branches = [];
  int? _selectedBranchId;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await UsedMarketplaceService.instance.fetchChats(branchId: _selectedBranchId);
      List<DealerBranch> branches = _branches;
      if (branches.isEmpty) {
        try {
          final d = await UsedMarketplaceService.instance.fetchMyDealership();
          branches = [...d.branches, ...d.managedBranches];
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _buying = res.buying;
          _selling = res.selling;
          _branches = branches;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Marketplace Inbox', style: TextStyle(fontWeight: FontWeight.w800)),
        bottom: TabBar(
          controller: _tabs,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.white,
          tabs: [
            Tab(text: 'Buying (${_buying.length})'),
            Tab(text: 'Selling (${_selling.length})'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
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
              : TabBarView(
                  controller: _tabs,
                  children: [
                    _buildThreadList(_buying, isSeller: false),
                    Column(
                      children: [
                        if (_branches.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                            child: DropdownButtonFormField<int?>(
                              initialValue: _selectedBranchId,
                              decoration: const InputDecoration(
                                labelText: 'Filter by Branch',
                                isDense: true,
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
                        Expanded(child: _buildThreadList(_selling, isSeller: true)),
                      ],
                    ),
                  ],
                ),
    );
  }

  Widget _buildThreadList(List<UsedChatThread> threads, {required bool isSeller}) {
    if (threads.isEmpty) {
      return const Center(
        child: Text('No conversations yet.', style: TextStyle(color: Color(0xFF6B7280))),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: threads.length,
        itemBuilder: (_, i) {
          final t = threads[i];
          final unread = isSeller ? t.sellerUnreadCount : t.buyerUnreadCount;
          final otherName = isSeller
              ? (t.buyerName ?? 'Buyer')
              : (t.dealershipName ?? t.sellerName ?? 'Seller');

          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            color: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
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
                borderRadius: BorderRadius.circular(8),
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
                  Text(
                    formatUsedRupees(t.askingPrice),
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0038A8)),
                  ),
                ],
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.branchName != null ? '$otherName • ${t.branchName}' : otherName,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  if (t.lastMessageText != null && t.lastMessageText!.isNotEmpty)
                    Text(
                      t.lastMessageText!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
                    ),
                ],
              ),
              trailing: unread > 0
                  ? CircleAvatar(
                      radius: 11,
                      backgroundColor: const Color(0xFF0038A8),
                      child: Text(
                        '$unread',
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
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
