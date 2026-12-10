import 'package:flutter/material.dart';

import '../screens/profile_screen.dart';
import '../services/auth_service.dart';

class ProfileAvatarButton extends StatelessWidget {
  final VoidCallback? onAuthChanged;

  const ProfileAvatarButton({super.key, this.onAuthChanged});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AuthUser?>(
      valueListenable: AuthService.instance.currentUserNotifier,
      builder: (context, user, _) {
        if (user == null) {
          return IconButton(
            tooltip: 'Sign in',
            onPressed: () async {
              final ok = await AuthService.instance.ensureSignedIn(context);
              if (ok) onAuthChanged?.call();
            },
            icon: const Icon(
              Icons.account_circle_outlined,
              color: Colors.white,
              size: 26,
            ),
          );
        }

        final trimmed = user.fullName.trim();
        final initial = trimmed.isNotEmpty ? trimmed[0].toUpperCase() : 'U';

        return IconButton(
          tooltip: 'My Profile',
          onPressed: () async {
            await Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ProfileScreen()),
            );
            onAuthChanged?.call();
          },
          icon: CircleAvatar(
            radius: 15,
            backgroundColor: const Color(0xFFE0E7FF),
            child: Text(
              initial,
              style: const TextStyle(
                color: Color(0xFF0038A8),
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
              ),
            ),
          ),
        );
      },
    );
  }
}
