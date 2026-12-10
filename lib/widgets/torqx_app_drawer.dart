import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../screens/dealer_portal_screen.dart';
import '../screens/ev_charging_screen.dart';
import '../screens/my_used_listings_screen.dart';
import '../screens/profile_screen.dart';
import '../screens/sos_garages_screen.dart';
import '../screens/used_chats_inbox_screen.dart';
import '../screens/used_valuation_screen.dart';
import '../services/auth_service.dart';

class TorqXAppDrawer extends StatelessWidget {
  final VoidCallback? onOpenSosTab;

  const TorqXAppDrawer({super.key, this.onOpenSosTab});

  Future<void> _pushAuthed(BuildContext context, Widget page) async {
    final nav = Navigator.of(context);
    nav.pop(); // Close drawer
    if (!await AuthService.instance.ensureSignedIn(nav.context)) return;
    await nav.push(MaterialPageRoute(builder: (_) => page));
  }

  void _pushPage(BuildContext context, Widget page) {
    final nav = Navigator.of(context);
    nav.pop();
    nav.push(MaterialPageRoute(builder: (_) => page));
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final nav = Navigator.of(context);
    nav.pop();
    final confirmed = await showDialog<bool>(
      context: nav.context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('Sign Out', style: TextStyle(fontWeight: FontWeight.w800)),
        content: const Text('Are you sure you want to sign out of TorqX Auto?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await AuthService.instance.signOut();
    }
  }

  void _showEmiCalculator(BuildContext context) {
    final rootCtx = Navigator.of(context).context;
    Navigator.of(context).pop();

    double vehiclePriceLakh = 10.0;
    double downPaymentPct = 20;
    double interestRate = 9.2;
    int tenureMonths = 60;

    showModalBottomSheet<void>(
      context: rootCtx,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setModalState) {
            final totalRupees = vehiclePriceLakh * 100000;
            final downRupees = totalRupees * downPaymentPct / 100;
            final loanAmount = totalRupees - downRupees;
            final r = interestRate / 12 / 100;
            final n = tenureMonths;
            final emi = r > 0
                ? (loanAmount * r * math.pow(1 + r, n)) /
                    (math.pow(1 + r, n) - 1)
                : loanAmount / n;
            final totalInterestLakh =
                math.max(0.0, (emi * n) - loanAmount) / 100000;

            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'EMI Calculator',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF111827),
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.of(sheetCtx).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Estimated Monthly EMI',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF065F46),
                            ),
                          ),
                          Text(
                            '₹${emi.round()}/mo',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF059669),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Vehicle Price: ₹${vehiclePriceLakh.toStringAsFixed(1)} Lakh',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    Slider(
                      value: vehiclePriceLakh,
                      min: 1.0,
                      max: 60.0,
                      divisions: 118,
                      activeColor: const Color(0xFF0038A8),
                      onChanged: (v) => setModalState(() => vehiclePriceLakh = v),
                    ),
                    Text(
                      'Down Payment: ${downPaymentPct.round()}% (₹${(downRupees / 100000).toStringAsFixed(2)} Lakh)',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    Slider(
                      value: downPaymentPct,
                      min: 10,
                      max: 80,
                      divisions: 14,
                      activeColor: const Color(0xFF0038A8),
                      onChanged: (v) => setModalState(() => downPaymentPct = v),
                    ),
                    Text(
                      'Interest Rate: ${interestRate.toStringAsFixed(1)}% p.a.',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    Slider(
                      value: interestRate,
                      min: 6.5,
                      max: 16.0,
                      divisions: 19,
                      activeColor: const Color(0xFF0038A8),
                      onChanged: (v) => setModalState(() => interestRate = v),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Loan Tenure',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [24, 36, 48, 60, 72, 84].map((m) {
                        final selected = tenureMonths == m;
                        return ChoiceChip(
                          label: Text('${m ~/ 12} yr'),
                          selected: selected,
                          onSelected: (_) => setModalState(() => tenureMonths = m),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Loan Principal: ₹${(loanAmount / 100000).toStringAsFixed(2)}L • Total Interest: ₹${totalInterestLakh.toStringAsFixed(2)}L',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Drawer(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(24)),
      ),
      child: ValueListenableBuilder<AuthUser?>(
        valueListenable: AuthService.instance.currentUserNotifier,
        builder: (context, user, _) {
          final initial = (user != null && user.fullName.trim().isNotEmpty)
              ? user.fullName.trim()[0].toUpperCase()
              : 'U';

          return Column(
            children: [
              Container(
                width: double.infinity,
                color: const Color(0xFF0038A8),
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
                child: SafeArea(
                  bottom: false,
                  child: user != null
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CircleAvatar(
                              radius: 26,
                              backgroundColor: const Color(0xFFE0E7FF),
                              child: Text(
                                initial,
                                style: const TextStyle(
                                  color: Color(0xFF0038A8),
                                  fontWeight: FontWeight.w800,
                                  fontSize: 21,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              user.fullName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              user.email,
                              style: const TextStyle(
                                color: Color(0xFFDBEAFE),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 10),
                            InkWell(
                              onTap: () => _pushAuthed(context, const ProfileScreen()),
                              borderRadius: BorderRadius.circular(99),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: const Text(
                                  'Edit Profile ›',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Welcome to TorqX Auto',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Sign in to manage your profile, listings & chats.',
                              style: TextStyle(
                                color: Color(0xFFDBEAFE),
                                fontSize: 12.5,
                              ),
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: () async {
                                final rootCtx = Navigator.of(context).context;
                                Navigator.of(context).pop();
                                await AuthService.instance.ensureSignedIn(rootCtx);
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: const Color(0xFF0038A8),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              child: const Text(
                                'Sign In / Create Account',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  children: [
                    _DrawerItem(
                      icon: Icons.person_outline_rounded,
                      label: 'My Profile',
                      onTap: () => _pushAuthed(context, const ProfileScreen()),
                    ),
                    _DrawerItem(
                      icon: Icons.inventory_2_outlined,
                      label: 'My Used Listings',
                      onTap: () => _pushAuthed(context, const MyUsedListingsScreen()),
                    ),
                    _DrawerItem(
                      icon: Icons.chat_bubble_outline_rounded,
                      label: 'Messages & Offers',
                      onTap: () => _pushAuthed(context, const UsedChatsInboxScreen()),
                    ),
                    _DrawerItem(
                      icon: Icons.storefront_outlined,
                      label: 'Dealer & Branch Portal',
                      onTap: () => _pushAuthed(context, const DealerPortalScreen()),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      child: Divider(height: 1),
                    ),
                    _DrawerItem(
                      icon: Icons.bolt_rounded,
                      label: 'EV Charging Stations',
                      onTap: () => _pushPage(context, const EvChargingScreen()),
                    ),
                    _DrawerItem(
                      icon: Icons.car_repair_outlined,
                      label: 'SOS Breakdown Garages',
                      onTap: () {
                        Navigator.of(context).pop();
                        if (onOpenSosTab != null) {
                          onOpenSosTab!();
                        } else {
                          Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const SosGaragesScreen()),
                          );
                        }
                      },
                    ),
                    _DrawerItem(
                      icon: Icons.calculate_outlined,
                      label: 'EMI Calculator',
                      onTap: () => _showEmiCalculator(context),
                    ),
                    _DrawerItem(
                      icon: Icons.price_check_rounded,
                      label: 'Used Vehicle Valuation',
                      onTap: () => _pushPage(context, const UsedValuationScreen()),
                    ),
                    if (user != null) ...[
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        child: Divider(height: 1),
                      ),
                      _DrawerItem(
                        icon: Icons.logout_rounded,
                        label: 'Sign Out',
                        color: const Color(0xFFDC2626),
                        onTap: () => _confirmSignOut(context),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DrawerItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;
  final VoidCallback onTap;

  const _DrawerItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? const Color(0xFF1F2937);
    return ListTile(
      leading: Icon(icon, color: color ?? const Color(0xFF0038A8), size: 22),
      title: Text(
        label,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: c,
        ),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      onTap: onTap,
    );
  }
}
