import 'package:flutter/material.dart';

class ActiveServiceStepper extends StatelessWidget {
  const ActiveServiceStepper({
    super.key,
    required this.status,
    this.vehicleType,
  });

  final String status;
  final String? vehicleType;

  static const List<String> _labels = [
    'Waiting\nfor Garage',
    'In Progress',
    'Ready for\nPickup',
    'Delivered',
  ];

  int _resolveStageIndex(String raw) {
    final s = raw.trim().toLowerCase();
    if (s.contains('deliver') || s.contains('complet')) return 3;
    if (s.contains('ready')) return 2;
    if (s.contains('progress') || s.contains('diagnos')) return 1;
    return 0;
  }

  Color _activeColorForStage(int idx) {
    switch (idx) {
      case 1:
        return const Color(0xFFF59E0B);
      case 2:
        return const Color(0xFF059669);
      case 3:
        return const Color(0xFF0D9488);
      default:
        return const Color(0xFF0038A8);
    }
  }

  Color _activeTextColorForStage(int idx) {
    switch (idx) {
      case 1:
        return const Color(0xFFD97706);
      case 2:
        return const Color(0xFF059669);
      case 3:
        return const Color(0xFF0D9488);
      default:
        return const Color(0xFF0038A8);
    }
  }

  IconData _vehicleIconForType(String? rawType) {
    final t = (rawType ?? '').trim().toLowerCase();
    if (t.contains('2') ||
        t.contains('two') ||
        t.contains('bike') ||
        t.contains('scooter') ||
        t.contains('motorcycle')) {
      return Icons.two_wheeler_rounded;
    }
    if (t.contains('3') || t.contains('three') || t.contains('auto')) {
      return Icons.electric_rickshaw_rounded;
    }
    if (t.contains('commercial') ||
        t.contains('truck') ||
        t.contains('bus') ||
        t.contains('6')) {
      return Icons.local_shipping_rounded;
    }
    return Icons.directions_car_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final stageIndex = _resolveStageIndex(status);
    final progress = stageIndex / 3.0;
    final activeColor = _activeColorForStage(stageIndex);
    final activeTextColor = _activeTextColorForStage(stageIndex);
    final vehicleIcon = _vehicleIconForType(vehicleType);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 30,
          child: LayoutBuilder(
            builder: (context, constraints) {
              const double horizontalInset = 12.0;
              final double usableWidth =
                  (constraints.maxWidth - (horizontalInset * 2))
                      .clamp(0.0, double.infinity);

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: horizontalInset,
                    top: 13,
                    width: usableWidth,
                    height: 4,
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFE5E7EB),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  Positioned(
                    left: horizontalInset,
                    top: 13,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 500),
                      curve: Curves.easeOutCubic,
                      width: usableWidth * progress,
                      height: 4,
                      decoration: BoxDecoration(
                        color: activeColor,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  for (int idx = 0; idx < 4; idx++)
                    Positioned(
                      left: horizontalInset + usableWidth * (idx / 3.0) - 4,
                      top: 11,
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: idx <= stageIndex
                              ? activeColor
                              : const Color(0xFFD1D5DB),
                        ),
                      ),
                    ),
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 550),
                    curve: Curves.easeOutCubic,
                    left: horizontalInset + (usableWidth * progress) - 13,
                    top: 2,
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: activeColor, width: 2),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x22000000),
                            blurRadius: 6,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Icon(
                        vehicleIcon,
                        size: 16,
                        color: activeColor,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: List.generate(_labels.length, (idx) {
            final isActive = idx == stageIndex;
            final align = idx == 0
                ? TextAlign.start
                : (idx == _labels.length - 1
                    ? TextAlign.end
                    : TextAlign.center);
            return Expanded(
              child: Text(
                _labels[idx],
                maxLines: 2,
                textAlign: align,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.15,
                  fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                  color: isActive ? activeTextColor : const Color(0xFF9CA3AF),
                ),
              ),
            );
          }),
        ),
      ],
    );
  }
}
