import 'package:flutter/material.dart';

import '../services/used_valuation_service.dart';
import '../utils/price_formatter.dart';

class UsedValuationCard extends StatelessWidget {
  final UsedValuationResult result;
  final VoidCallback? onUseRecommendedPrice;

  const UsedValuationCard({
    super.key,
    required this.result,
    this.onUseRecommendedPrice,
  });

  @override
  Widget build(BuildContext context) {
    final rangeText =
        '${PriceFormatter.formatLakh(result.minPriceLakh)} – ${PriceFormatter.formatLakh(result.maxPriceLakh)}';
    final fairText = PriceFormatter.formatLakh(result.fairPriceLakh);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0038A8), Color(0xFF0A235C)],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0038A8).withValues(alpha: 0.22),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: const Text(
                  'ESTIMATED FAIR MARKET VALUE',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                '-${result.depreciationPct.toStringAsFixed(0)}% dep.',
                style: const TextStyle(
                  color: Color(0xFFBFDBFE),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            rangeText,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 21,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Flexible(
                  child: Text(
                    'Recommended Asking Price',
                    style: TextStyle(
                      color: Color(0xFF374151),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (onUseRecommendedPrice != null)
                  Material(
                    color: const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(99),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(99),
                      onTap: onUseRecommendedPrice,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Text(
                          'Use $fairText',
                          style: const TextStyle(
                            color: Color(0xFF0038A8),
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  Text(
                    fairText,
                    style: const TextStyle(
                      color: Color(0xFF0038A8),
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _ImpactStat(
                label: 'Ex-Showroom',
                value: PriceFormatter.formatLakh(
                  result.originalExShowroomLakh,
                  shortLakh: true,
                ),
              ),
              _ImpactStat(
                label: 'KM Impact',
                value: _pctString(result.kmAdjustment),
              ),
              _ImpactStat(
                label: 'Owner Impact',
                value: _pctString(result.ownerAdjustment),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            result.summaryNote,
            style: const TextStyle(
              color: Color(0xFFBFDBFE),
              fontSize: 11.5,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 10),
          const Divider(height: 1, thickness: 1, color: Colors.white24),
          const SizedBox(height: 8),
          const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 14,
                color: Color(0xFF93C5FD),
              ),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Indicative market estimate only — not set by TorqX Auto. Actual value fluctuates daily and depends on body, engine condition, service history & features.',
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.35,
                    color: Color(0xFFDBEAFE),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _pctString(double val) {
    final pct = (val * 100).round();
    if (pct == 0) return '0%';
    return pct > 0 ? '+$pct%' : '$pct%';
  }
}

class _ImpactStat extends StatelessWidget {
  final String label;
  final String value;

  const _ImpactStat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFF93C5FD),
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
