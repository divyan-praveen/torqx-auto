import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class TorqXBrandHeader extends StatelessWidget implements PreferredSizeWidget {
  final bool showBrandLogo;
  final bool showDrawerButton;
  final String? title;
  final bool showBackButton;
  final VoidCallback? onBack;
  final Widget? trailing;

  const TorqXBrandHeader({
    super.key,
    this.showBrandLogo = false,
    this.showDrawerButton = false,
    this.title,
    this.showBackButton = false,
    this.onBack,
    this.trailing,
  });

  static const Color brandNavy = Color(0xFFF5F6F8);
  static const double barHeight = 56.0;

  @override
  Size get preferredSize => const Size.fromHeight(barHeight);

  @override
  Widget build(BuildContext context) {
    final canBack = showBackButton;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Material(
        color: brandNavy,
        child: SafeArea(
          bottom: false,
          child: Container(
            height: barHeight,
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                if (canBack) ...[
                  IconButton(
                    onPressed: onBack ?? () => Navigator.of(context).maybePop(),
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      color: Color(0xFF111827),
                      size: 22,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 36,
                    ),
                    tooltip: 'Back',
                  ),
                  const SizedBox(width: 6),
                ],
                if (showDrawerButton) ...[
                  Builder(
                    builder: (btnCtx) => IconButton(
                      onPressed: () => Scaffold.of(btnCtx).openDrawer(),
                      icon: const Icon(
                        Icons.menu_rounded,
                        color: Color(0xFF111827),
                        size: 26,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 36,
                      ),
                      tooltip: 'Menu',
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                if (showBrandLogo) ...[
                  if (!showDrawerButton) ...[
                    Container(
                      width: 36,
                      height: 36,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.directions_car_filled_rounded,
                        color: Color(0xFF111827),
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      RichText(
                        text: const TextSpan(
                          children: [
                            TextSpan(
                              text: 'Tor',
                              style: TextStyle(
                                color: Color(0xFF111827),
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                                height: 1.05,
                              ),
                            ),
                            TextSpan(
                              text: 'Q',
                              style: TextStyle(
                                color: Color(0xFFEF4444),
                                fontSize: 19,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.4,
                                height: 1.05,
                              ),
                            ),
                            TextSpan(
                              text: 'x',
                              style: TextStyle(
                                color: Color(0xFF111827),
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                                height: 1.05,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Text(
                        'auto',
                        style: TextStyle(
                          color: Color(0xFF6B7280),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.2,
                          height: 1.0,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                ] else ...[
                  Expanded(
                    child: Text(
                      title ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF111827),
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (trailing != null) const SizedBox(width: 8),
                ],
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
