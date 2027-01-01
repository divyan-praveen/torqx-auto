import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';

final RegExp kStandardIndianPlateRe =
    RegExp(r'^[A-Z]{2}[0-9]{1,2}[A-Z]{1,3}[0-9]{1,4}$');
final RegExp kBhIndianPlateRe = RegExp(r'^[0-9]{2}BH[0-9]{4}[A-Z]{1,2}$');

bool isValidIndianPlate(String raw) {
  final clean = raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  return kStandardIndianPlateRe.hasMatch(clean) ||
      kBhIndianPlateRe.hasMatch(clean);
}

enum _PlateMode { neutral, standard, bh }

class HsrpPlateInput extends StatefulWidget {
  const HsrpPlateInput({
    super.key,
    required this.controller,
    this.accentColor = const Color(0xFF0038A8),
    this.isSearching = false,
    this.showSearchButton = true,
    this.searchButtonLabel = 'Search',
    this.onSearch,
    this.onChanged,
    this.onManualEntry,
    this.manualEntryLabel = 'Enter vehicle details manually',
  });

  final TextEditingController controller;
  final Color accentColor;
  final bool isSearching;
  final bool showSearchButton;
  final String searchButtonLabel;
  final ValueChanged<String>? onSearch;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onManualEntry;
  final String manualEntryLabel;

  @override
  State<HsrpPlateInput> createState() => HsrpPlateInputState();
}

class HsrpPlateInputState extends State<HsrpPlateInput> {
  final _seg1Ctrl = TextEditingController();
  final _seg2Ctrl = TextEditingController();
  final _seg3Ctrl = TextEditingController();
  final _seg4Ctrl = TextEditingController();

  final _seg1Focus = FocusNode();
  final _seg2Focus = FocusNode();
  final _seg3Focus = FocusNode();
  final _seg4Focus = FocusNode();

  _PlateMode _mode = _PlateMode.neutral;
  bool _isInternalSync = false;
  bool _isFetchingSuggestions = false;
  String? _incompleteWarning;
  List<Map<String, dynamic>> _suggestions = const [];

  @override
  void initState() {
    super.initState();
    for (final f in [_seg1Focus, _seg2Focus, _seg3Focus, _seg4Focus]) {
      f.addListener(() {
        if (mounted) setState(() {});
      });
    }
    widget.controller.addListener(_onExternalControllerChanged);
    if (widget.controller.text.trim().isNotEmpty) {
      _applyFullPlate(widget.controller.text, notifyParent: false);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onExternalControllerChanged);
    _seg1Ctrl.dispose();
    _seg2Ctrl.dispose();
    _seg3Ctrl.dispose();
    _seg4Ctrl.dispose();
    _seg1Focus.dispose();
    _seg2Focus.dispose();
    _seg3Focus.dispose();
    _seg4Focus.dispose();
    super.dispose();
  }

  String get currentPlate {
    if (_mode == _PlateMode.bh) {
      return '${_seg1Ctrl.text}BH${_seg3Ctrl.text}${_seg4Ctrl.text}'
          .toUpperCase()
          .replaceAll(RegExp(r'[^A-Z0-9]'), '');
    }
    return '${_seg1Ctrl.text}${_seg2Ctrl.text}${_seg3Ctrl.text}${_seg4Ctrl.text}'
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]'), '');
  }

  void _onExternalControllerChanged() {
    if (_isInternalSync) return;
    final ext = widget.controller.text
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (ext != currentPlate) {
      if (ext.isEmpty) {
        _clearAll(notifyParent: false);
      } else {
        _applyFullPlate(ext, notifyParent: false);
      }
    }
  }

  void _clearAll({bool notifyParent = true}) {
    _isInternalSync = true;
    _seg1Ctrl.clear();
    _seg2Ctrl.clear();
    _seg3Ctrl.clear();
    _seg4Ctrl.clear();
    setState(() {
      _mode = _PlateMode.neutral;
      _incompleteWarning = null;
      _suggestions = const [];
    });
    if (notifyParent) {
      widget.controller.clear();
      widget.onChanged?.call('');
    }
    _isInternalSync = false;
  }

  void _syncToParent() {
    final plate = currentPlate;
    _isInternalSync = true;
    if (widget.controller.text != plate) {
      widget.controller.value = TextEditingValue(
        text: plate,
        selection: TextSelection.collapsed(offset: plate.length),
      );
    }
    _isInternalSync = false;
    if (_incompleteWarning != null || _suggestions.isNotEmpty) {
      setState(() {
        _incompleteWarning = null;
        _suggestions = const [];
      });
    }
    widget.onChanged?.call(plate);
  }

  void _applyFullPlate(String raw, {bool notifyParent = true}) {
    final clean = raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (clean.isEmpty) {
      _clearAll(notifyParent: notifyParent);
      return;
    }

    _isInternalSync = true;
    final bhMatch =
        RegExp(r'^([0-9]{1,2})(?:BH)?([0-9]{0,4})([A-Z]{0,2})$').firstMatch(clean);
    if (RegExp(r'^[0-9]').hasMatch(clean) && bhMatch != null) {
      _mode = _PlateMode.bh;
      _seg1Ctrl.text = bhMatch.group(1) ?? '';
      _seg2Ctrl.text = 'BH';
      _seg3Ctrl.text = bhMatch.group(2) ?? '';
      _seg4Ctrl.text = bhMatch.group(3) ?? '';
    } else {
      _mode = _PlateMode.standard;
      final stdMatch = RegExp(
        r'^([A-Z]{1,2})([0-9]{0,2})([A-Z]{0,3})([0-9]{0,4})$',
      ).firstMatch(clean);
      if (stdMatch != null) {
        _seg1Ctrl.text = stdMatch.group(1) ?? '';
        _seg2Ctrl.text = stdMatch.group(2) ?? '';
        _seg3Ctrl.text = stdMatch.group(3) ?? '';
        _seg4Ctrl.text = stdMatch.group(4) ?? '';
      } else {
        _seg1Ctrl.text = clean.substring(0, clean.length.clamp(0, 2));
        _seg2Ctrl.text = '';
        _seg3Ctrl.text = '';
        _seg4Ctrl.text = '';
      }
    }
    _isInternalSync = false;

    if (mounted) {
      setState(() {
        _incompleteWarning = null;
        _suggestions = const [];
      });
    }
    if (notifyParent) {
      _syncToParent();
    }
  }

  void _handleSeg1Changed(String val) {
    final clean = val.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (clean.length >= 6) {
      _applyFullPlate(clean);
      _seg4Focus.requestFocus();
      return;
    }
    if (clean.isEmpty) {
      setState(() => _mode = _PlateMode.neutral);
      _seg1Ctrl.clear();
      _syncToParent();
      return;
    }

    final firstChar = clean[0];
    if (RegExp(r'[0-9]').hasMatch(firstChar)) {
      final digits = clean.replaceAll(RegExp(r'[^0-9]'), '');
      final clipped = digits.length > 2 ? digits.substring(0, 2) : digits;
      setState(() => _mode = _PlateMode.bh);
      if (_seg1Ctrl.text != clipped) {
        _seg1Ctrl.value = TextEditingValue(
          text: clipped,
          selection: TextSelection.collapsed(offset: clipped.length),
        );
      }
      _syncToParent();
      if (clipped.length == 2) {
        _seg3Focus.requestFocus();
      }
    } else {
      final letters = clean.replaceAll(RegExp(r'[^A-Z]'), '');
      final clipped = letters.length > 2 ? letters.substring(0, 2) : letters;
      setState(() => _mode = _PlateMode.standard);
      if (_seg1Ctrl.text != clipped) {
        _seg1Ctrl.value = TextEditingValue(
          text: clipped,
          selection: TextSelection.collapsed(offset: clipped.length),
        );
      }
      _syncToParent();
      if (clipped.length == 2) {
        _seg2Focus.requestFocus();
      }
    }
  }

  void _handleSeg2Changed(String val) {
    final clean = val.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (clean.length >= 6) {
      _applyFullPlate(clean);
      _seg4Focus.requestFocus();
      return;
    }
    final digits = clean.replaceAll(RegExp(r'[^0-9]'), '');
    final clipped = digits.length > 2 ? digits.substring(0, 2) : digits;
    if (_seg2Ctrl.text != clipped) {
      _seg2Ctrl.value = TextEditingValue(
        text: clipped,
        selection: TextSelection.collapsed(offset: clipped.length),
      );
    }
    _syncToParent();
    if (clipped.length == 2) {
      _seg3Focus.requestFocus();
    }
  }

  void _handleSeg3Changed(String val) {
    final clean = val.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (clean.length >= 6) {
      _applyFullPlate(clean);
      _seg4Focus.requestFocus();
      return;
    }

    if (_mode == _PlateMode.bh) {
      final digits = clean.replaceAll(RegExp(r'[^0-9]'), '');
      final clipped = digits.length > 4 ? digits.substring(0, 4) : digits;
      if (_seg3Ctrl.text != clipped) {
        _seg3Ctrl.value = TextEditingValue(
          text: clipped,
          selection: TextSelection.collapsed(offset: clipped.length),
        );
      }
      _syncToParent();
      if (clipped.length == 4) {
        _seg4Focus.requestFocus();
      }
      return;
    }

    // Standard mode Segment 3 (Series): allow 1-3 letters; auto-jump on digit
    final digitMatch = RegExp(r'[0-9]').firstMatch(clean);
    if (digitMatch != null) {
      final lettersOnly = clean.replaceAll(RegExp(r'[^A-Z]'), '');
      final clippedLetters =
          lettersOnly.length > 3 ? lettersOnly.substring(0, 3) : lettersOnly;
      final typedDigits = clean.replaceAll(RegExp(r'[^0-9]'), '');
      _seg3Ctrl.value = TextEditingValue(
        text: clippedLetters,
        selection: TextSelection.collapsed(offset: clippedLetters.length),
      );
      if (typedDigits.isNotEmpty) {
        final nextSeg4 = '${_seg4Ctrl.text}$typedDigits';
        final clippedSeg4 =
            nextSeg4.length > 4 ? nextSeg4.substring(0, 4) : nextSeg4;
        _seg4Ctrl.value = TextEditingValue(
          text: clippedSeg4,
          selection: TextSelection.collapsed(offset: clippedSeg4.length),
        );
      }
      _syncToParent();
      _seg4Focus.requestFocus();
      return;
    }

    final clipped = clean.length > 3 ? clean.substring(0, 3) : clean;
    if (_seg3Ctrl.text != clipped) {
      _seg3Ctrl.value = TextEditingValue(
        text: clipped,
        selection: TextSelection.collapsed(offset: clipped.length),
      );
    }
    _syncToParent();
    if (clipped.length == 3) {
      _seg4Focus.requestFocus();
    }
  }

  void _handleSeg4Changed(String val) {
    final clean = val.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (clean.length >= 6) {
      _applyFullPlate(clean);
      _seg4Focus.requestFocus();
      return;
    }
    if (_mode == _PlateMode.bh) {
      final letters = clean.replaceAll(RegExp(r'[^A-Z]'), '');
      final clipped = letters.length > 2 ? letters.substring(0, 2) : letters;
      if (_seg4Ctrl.text != clipped) {
        _seg4Ctrl.value = TextEditingValue(
          text: clipped,
          selection: TextSelection.collapsed(offset: clipped.length),
        );
      }
    } else {
      final digits = clean.replaceAll(RegExp(r'[^0-9]'), '');
      final clipped = digits.length > 4 ? digits.substring(0, 4) : digits;
      if (_seg4Ctrl.text != clipped) {
        _seg4Ctrl.value = TextEditingValue(
          text: clipped,
          selection: TextSelection.collapsed(offset: clipped.length),
        );
      }
    }
    _syncToParent();
  }

  Future<void> triggerSearch() async {
    final plate = currentPlate;
    if (plate.isEmpty) {
      widget.onSearch?.call('');
      return;
    }

    if (isValidIndianPlate(plate)) {
      if (mounted) {
        setState(() {
          _incompleteWarning = null;
          _suggestions = const [];
        });
      }
      widget.onSearch?.call(plate);
      return;
    }

    setState(() {
      _incompleteWarning =
          'Looks incomplete — include the middle letters (e.g. KA04AB1234).';
      _isFetchingSuggestions = true;
      _suggestions = const [];
    });

    try {
      final res = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/vehicle/$plate'))
          .timeout(const Duration(seconds: 6));
      if (!mounted) return;
      final decoded = jsonDecode(res.body);
      if (decoded is Map && decoded['suggestions'] is List) {
        final rows = (decoded['suggestions'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        setState(() {
          _suggestions = rows;
          _isFetchingSuggestions = false;
        });
        return;
      }
    } catch (_) {}

    if (mounted) {
      setState(() => _isFetchingSuggestions = false);
    }
  }

  Widget _buildSegmentField({
    required TextEditingController controller,
    required FocusNode focusNode,
    FocusNode? prevFocus,
    required String hint,
    required int maxLength,
    required TextInputType keyboardType,
    required ValueChanged<String> onChanged,
    int flex = 2,
    bool isLast = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final hintColor = isDark ? Colors.white38 : const Color(0xFF94A3B8);

    return Expanded(
      flex: flex,
      child: Focus(
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.backspace &&
              controller.text.isEmpty &&
              prevFocus != null) {
            prevFocus.requestFocus();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          textAlign: TextAlign.center,
          textCapitalization: TextCapitalization.characters,
          keyboardType: keyboardType,
          textInputAction: isLast ? TextInputAction.search : TextInputAction.next,
          maxLength: maxLength,
          onChanged: onChanged,
          onSubmitted: isLast ? (_) => triggerSearch() : null,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
            color: textColor,
          ),
          decoration: InputDecoration(
            counterText: '',
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
            hintText: hint,
            hintStyle: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.0,
              color: hintColor,
            ),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final plateBg = isDark ? const Color(0xFF1E1E1E) : Colors.white;
    final hasFocus = _seg1Focus.hasFocus ||
        _seg2Focus.hasFocus ||
        _seg3Focus.hasFocus ||
        _seg4Focus.hasFocus;
    final borderColor = hasFocus
        ? widget.accentColor
        : (isDark ? const Color(0xFF334155) : const Color(0xFFE5E7EB));
    final dividerColor = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final busy = widget.isSearching || _isFetchingSuggestions;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                height: 50,
                decoration: BoxDecoration(
                  color: plateBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: borderColor,
                    width: hasFocus ? 1.8 : 1.2,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x0A000000),
                      blurRadius: 6,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: double.infinity,
                      decoration: const BoxDecoration(
                        color: Color(0xFF0038A8),
                        borderRadius: BorderRadius.only(
                          topLeft: Radius.circular(10),
                          bottomLeft: Radius.circular(10),
                        ),
                      ),
                      child: const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.album_outlined,
                            color: Colors.white,
                            size: 13,
                          ),
                          SizedBox(height: 1),
                          Text(
                            'IND',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 8.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _buildSegmentField(
                      controller: _seg1Ctrl,
                      focusNode: _seg1Focus,
                      hint: _mode == _PlateMode.bh ? '22' : 'KA',
                      maxLength: 2,
                      keyboardType: _mode == _PlateMode.bh
                          ? TextInputType.number
                          : TextInputType.text,
                      onChanged: _handleSeg1Changed,
                      flex: 2,
                    ),
                    Container(width: 1, height: 24, color: dividerColor),
                    if (_mode == _PlateMode.bh)
                      const Expanded(
                        flex: 2,
                        child: Center(
                          child: Text(
                            'BH',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.2,
                              color: Color(0xFF0038A8),
                            ),
                          ),
                        ),
                      )
                    else
                      _buildSegmentField(
                        controller: _seg2Ctrl,
                        focusNode: _seg2Focus,
                        prevFocus: _seg1Focus,
                        hint: '04',
                        maxLength: 2,
                        keyboardType: TextInputType.number,
                        onChanged: _handleSeg2Changed,
                        flex: 2,
                      ),
                    Container(width: 1, height: 24, color: dividerColor),
                    _buildSegmentField(
                      controller: _seg3Ctrl,
                      focusNode: _seg3Focus,
                      prevFocus: _mode == _PlateMode.bh ? _seg1Focus : _seg2Focus,
                      hint: _mode == _PlateMode.bh ? '1234' : 'AB',
                      maxLength: _mode == _PlateMode.bh ? 4 : 3,
                      keyboardType: _mode == _PlateMode.bh
                          ? TextInputType.number
                          : TextInputType.text,
                      onChanged: _handleSeg3Changed,
                      flex: _mode == _PlateMode.bh ? 3 : 2,
                    ),
                    Container(width: 1, height: 24, color: dividerColor),
                    _buildSegmentField(
                      controller: _seg4Ctrl,
                      focusNode: _seg4Focus,
                      prevFocus: _seg3Focus,
                      hint: _mode == _PlateMode.bh ? 'AA' : '1234',
                      maxLength: _mode == _PlateMode.bh ? 2 : 4,
                      keyboardType: _mode == _PlateMode.bh
                          ? TextInputType.text
                          : TextInputType.number,
                      onChanged: _handleSeg4Changed,
                      flex: _mode == _PlateMode.bh ? 2 : 3,
                      isLast: true,
                    ),
                  ],
                ),
              ),
            ),
            if (widget.showSearchButton) ...[
              const SizedBox(width: 8),
              SizedBox(
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: widget.accentColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: busy ? null : triggerSearch,
                  child: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          widget.searchButtonLabel,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                ),
              ),
            ],
          ],
        ),
        if (_incompleteWarning != null) ...[
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Text(
              _incompleteWarning!,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFFB45309),
              ),
            ),
          ),
        ],
        if (_suggestions.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: dividerColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Did you mean?',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 6),
                for (final s in _suggestions)
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      final num = (s['vehicle_number'] ?? '').toString();
                      if (num.isNotEmpty) {
                        _applyFullPlate(num);
                        widget.onSearch?.call(num);
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 5,
                        horizontal: 4,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.directions_car_outlined,
                            size: 15,
                            color: widget.accentColor,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${s['vehicle_number'] ?? ''} — ${[s['make'] ?? '', s['model'] ?? ''].where((e) => e.toString().trim().isNotEmpty).join(' ')}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (widget.onManualEntry != null) ...[
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: widget.onManualEntry,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                widget.manualEntryLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: widget.accentColor,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
