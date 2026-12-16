import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../utils/price_formatter.dart';

class EmiCalculatorScreen extends StatefulWidget {
  const EmiCalculatorScreen({super.key});

  @override
  State<EmiCalculatorScreen> createState() => _EmiCalculatorScreenState();
}

class _EmiCalculatorScreenState extends State<EmiCalculatorScreen> {
  double _vehiclePriceLakh = 8.5;
  double _downPaymentPct = 20;
  double _interestRate = 9.5;
  int _tenureMonths = 60;

  Future<void> _openEditVehiclePriceDialog() async {
    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => _EditVehiclePriceDialog(
        initialPriceRupees: (_vehiclePriceLakh * 100000).round(),
      ),
    );
    if (result != null && result > 0 && mounted) {
      setState(() {
        _vehiclePriceLakh = result.clamp(0.5, 60.0);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalRupees = _vehiclePriceLakh * 100000;
    final downRupees = (totalRupees * _downPaymentPct / 100).clamp(0.0, totalRupees);
    final downPaymentLakh = (downRupees / 100000).clamp(0.0, _vehiclePriceLakh);
    final loanAmount = totalRupees - downRupees;
    final principalLakh = loanAmount / 100000;
    final r = _interestRate / 12 / 100;
    final n = _tenureMonths;
    final emi = r > 0
        ? (loanAmount * r * math.pow(1 + r, n)) / (math.pow(1 + r, n) - 1)
        : loanAmount / n;
    final totalInterestLakh = math.max(0.0, (emi * n) - loanAmount) / 100000;
    final totalPayableLakh = (emi * n) / 100000;

    return Scaffold(
      backgroundColor: const Color(0xFFE4E4E4),
      appBar: AppBar(
        backgroundColor: const Color(0xFFE4E4E4),
        foregroundColor: const Color(0xFF111827),
        title: const Text('EMI Calculator'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          // Highlight EMI Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF1F2937), Color(0xFF111827)],
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF111827).withValues(alpha: 0.22),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: const Text(
                    'ESTIMATED MONTHLY EMI',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '₹${_formatIndianInt(emi.round())}/mo',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'for ${_tenureMonths ~/ 12} years at ${_interestRate.toStringAsFixed(1)}% p.a.',
                  style: const TextStyle(
                    color: Color(0xFFE5E7EB),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          _BreakdownCell(
                            label: 'Down Payment',
                            value: PriceFormatter.formatLakh(downPaymentLakh),
                          ),
                          _BreakdownCell(
                            label: 'Loan Principal',
                            value: PriceFormatter.formatLakh(principalLakh),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          _BreakdownCell(
                            label: 'Total Interest',
                            value: PriceFormatter.formatLakh(totalInterestLakh),
                          ),
                          _BreakdownCell(
                            label: 'Total Payable',
                            value: PriceFormatter.formatLakh(totalPayableLakh),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Controls Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'LOAN DETAILS',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: Color(0xFF6B7280),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Vehicle Price',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: Color(0xFF374151),
                      ),
                    ),
                    Material(
                      color: const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: _openEditVehiclePriceDialog,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                PriceFormatter.formatLakh(_vehiclePriceLakh),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                  color: Color(0xFF111827),
                                ),
                              ),
                              const SizedBox(width: 5),
                              const Icon(
                                Icons.edit_outlined,
                                size: 14,
                                color: Color(0xFF111827),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _vehiclePriceLakh.clamp(0.5, 60.0),
                  min: 0.5,
                  max: 60.0,
                  divisions: 119,
                  activeColor: const Color(0xFF111827),
                  onChanged: (v) => setState(() => _vehiclePriceLakh = v),
                ),
                const SizedBox(height: 6),
                _SliderHeader(
                  label: 'Down Payment (${_downPaymentPct.round()}%)',
                  value: '₹${(downRupees / 100000).toStringAsFixed(2)} Lakh',
                ),
                Slider(
                  value: _downPaymentPct,
                  min: 10,
                  max: 80,
                  divisions: 14,
                  activeColor: const Color(0xFF111827),
                  onChanged: (v) => setState(() => _downPaymentPct = v),
                ),
                const SizedBox(height: 6),
                _SliderHeader(
                  label: 'Interest Rate',
                  value: '${_interestRate.toStringAsFixed(1)}% p.a.',
                ),
                Slider(
                  value: _interestRate,
                  min: 6.5,
                  max: 16.0,
                  divisions: 19,
                  activeColor: const Color(0xFF111827),
                  onChanged: (v) => setState(() => _interestRate = v),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Loan Tenure',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: Color(0xFF374151),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [24, 36, 48, 60, 72, 84].map((m) {
                    final selected = _tenureMonths == m;
                    return ChoiceChip(
                      label: Text('${m ~/ 12} yr'),
                      selected: selected,
                      selectedColor: const Color(0xFFEEF2FF),
                      backgroundColor: const Color(0xFFF8FAFC),
                      labelStyle: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: selected
                            ? const Color(0xFF111827)
                            : const Color(0xFF374151),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                        side: BorderSide(
                          color: selected
                              ? const Color(0xFF111827)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                      onSelected: (_) => setState(() => _tenureMonths = m),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _formatIndianInt(int n) {
    final s = n.abs().toString();
    if (s.length <= 3) return '$n';
    final last3 = s.substring(s.length - 3);
    var rest = s.substring(0, s.length - 3);
    final groups = <String>[];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    return '${groups.join(',')},$last3';
  }
}

class _SliderHeader extends StatelessWidget {
  final String label;
  final String value;

  const _SliderHeader({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13,
            color: Color(0xFF374151),
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 13.5,
            color: Color(0xFF111827),
          ),
        ),
      ],
    );
  }
}

class _BreakdownCell extends StatelessWidget {
  final String label;
  final String value;

  const _BreakdownCell({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFFD1D5DB),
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

class _EditVehiclePriceDialog extends StatefulWidget {
  final int initialPriceRupees;

  const _EditVehiclePriceDialog({required this.initialPriceRupees});

  @override
  State<_EditVehiclePriceDialog> createState() =>
      _EditVehiclePriceDialogState();
}

class _EditVehiclePriceDialogState extends State<_EditVehiclePriceDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialPriceRupees.toString());
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _apply() {
    final rupees = int.tryParse(_ctrl.text.trim()) ?? 0;
    if (rupees > 0) {
      Navigator.of(context).pop(rupees / 100000.0);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter Vehicle Price',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Color(0xFF111827),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Type exact on-road or ex-showroom price in ₹ Rupees.',
              style: TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _ctrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onSubmitted: (_) => _apply(),
              decoration: InputDecoration(
                labelText: 'Price (₹ Rupees)',
                prefixText: '₹ ',
                hintText: 'e.g. 1250000',
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(
                    color: Color(0xFF111827),
                    width: 1.5,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: const [
                ('₹1L', 100000),
                ('₹5L', 500000),
                ('₹10L', 1000000),
                ('₹25L', 2500000),
                ('₹60L', 6000000),
              ].map((preset) {
                return ActionChip(
                  label: Text(
                    preset.$1,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF111827),
                    ),
                  ),
                  backgroundColor: const Color(0xFFEEF2FF),
                  side: BorderSide.none,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  onPressed: () {
                    _ctrl.text = '${preset.$2}';
                    _ctrl.selection = TextSelection.fromPosition(
                      TextPosition(offset: _ctrl.text.length),
                    );
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: _apply,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF111827),
                      minimumSize: const Size.fromHeight(44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text('Apply'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
