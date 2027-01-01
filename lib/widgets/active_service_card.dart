import 'package:flutter/material.dart';

import '../services/active_visits_service.dart';

class ActiveServiceCard extends StatelessWidget {
  const ActiveServiceCard({super.key, required this.visit});

  final ActiveVisit visit;

  static const List<String> _steps = [
    'Waiting for Garage',
    'In Progress',
    'Ready for Pickup',
    'Delivered',
  ];

  int _stepIndex(String status) {
    final s = status.trim().toLowerCase();
    if (s.contains('deliver') || s.contains('complet')) return 3;
    if (s.contains('ready')) return 2;
    if (s.contains('progress') || s.contains('diagnos')) return 1;
    return 0;
  }

  Color _dotBarColor(int stepIdx) {
    switch (stepIdx) {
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

  Color _textColor(int stepIdx) {
    switch (stepIdx) {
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

  @override
  Widget build(BuildContext context) {
    final currentStep = _stepIndex(visit.status);
    final activeDotBar = _dotBarColor(currentStep);
    final activeText = _textColor(currentStep);
    final showBill = (currentStep >= 2) && visit.billTotal != null;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE5E7EB)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D000000),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: activeDotBar.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.build_circle_outlined,
                  color: activeText,
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      visit.garageName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111827),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      visit.vehicleNumber,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: Color(0xFF4B5563),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: activeDotBar.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      _steps[currentStep],
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: activeText,
                      ),
                    ),
                  ),
                  if (showBill) ...[
                    const SizedBox(height: 5),
                    Text(
                      '₹${visit.billTotal!.toStringAsFixed(visit.billTotal! % 1 == 0 ? 0 : 2)}',
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0038A8),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: List.generate(_steps.length, (idx) {
              final done = idx <= currentStep;
              final isCurrent = idx == currentStep;
              final stepBarColor = done ? _dotBarColor(idx) : const Color(0xFFD1D5DB);
              final stepTextColor = done ? _textColor(idx) : const Color(0xFF9CA3AF);
              return Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: stepBarColor,
                          ),
                        ),
                        if (idx < _steps.length - 1)
                          Expanded(
                            child: Container(
                              height: 2.5,
                              color: idx < currentStep
                                  ? _dotBarColor(idx + 1)
                                  : const Color(0xFFE5E7EB),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Text(
                        _steps[idx],
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight:
                              isCurrent ? FontWeight.w800 : FontWeight.w600,
                          color: stepTextColor,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}
