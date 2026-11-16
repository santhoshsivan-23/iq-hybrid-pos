import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_constants.dart';
import '../services/customer_service.dart';

/// Result returned from [showAddCustomerDialog].
class CustomerDialogResult {
  final String? name;
  final String? phone;
  final bool isRemoved;

  const CustomerDialogResult({
    this.name,
    this.phone,
    this.isRemoved = false,
  });
}

/// Opens the Add Customer / Customer Details popup.
Future<CustomerDialogResult?> showAddCustomerDialog(
  BuildContext context, {
  String? currentName,
  String? currentPhone,
}) {
  return showDialog<CustomerDialogResult>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => AddCustomerDialog(
      currentName: currentName,
      currentPhone: currentPhone,
    ),
  );
}

class AddCustomerDialog extends StatefulWidget {
  final String? currentName;
  final String? currentPhone;

  const AddCustomerDialog({
    super.key,
    this.currentName,
    this.currentPhone,
  });

  @override
  State<AddCustomerDialog> createState() => _AddCustomerDialogState();
}

class _AddCustomerDialogState extends State<AddCustomerDialog> {
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final FocusNode _phoneFocusNode = FocusNode();
  final FocusNode _nameFocusNode = FocusNode();

  bool _isSearching = false;
  bool _isSaving = false;
  String? _errorMessage;

  // Search result state
  bool _hasSearched = false;
  bool _customerFound = false;
  Map<String, dynamic>? _foundCustomer;

  @override
  void initState() {
    super.initState();
    if (widget.currentPhone != null && widget.currentPhone!.isNotEmpty) {
      _phoneController.text = widget.currentPhone!;
    }
    if (widget.currentName != null && widget.currentName!.isNotEmpty) {
      _nameController.text = widget.currentName!;
    }
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _nameController.dispose();
    _phoneFocusNode.dispose();
    _nameFocusNode.dispose();
    super.dispose();
  }

  Future<void> _handleSearchOrAdd() async {
    final phone = _phoneController.text.trim();
    if (phone.isEmpty) {
      setState(() {
        _errorMessage = 'Please enter a phone number.';
      });
      return;
    }

    setState(() {
      _isSearching = true;
      _errorMessage = null;
      _hasSearched = false;
      _customerFound = false;
      _foundCustomer = null;
    });

    try {
      final res = await CustomerService.instance.lookupCustomer(phone);
      if (!mounted) return;

      if (res['success'] == true && res['found'] == true && res['customer'] != null) {
        final cust = res['customer'] as Map<String, dynamic>;
        setState(() {
          _isSearching = false;
          _hasSearched = true;
          _customerFound = true;
          _foundCustomer = cust;
          _nameController.text = cust['name']?.toString() ?? '';
        });
      } else {
        setState(() {
          _isSearching = false;
          _hasSearched = true;
          _customerFound = false;
          _foundCustomer = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSearching = false;
        _errorMessage = 'Error looking up customer: $e';
      });
    }
  }

  void _applyFoundCustomer() {
    if (_foundCustomer == null) return;
    final name = _nameController.text.trim().isNotEmpty
        ? _nameController.text.trim()
        : (_foundCustomer!['name']?.toString() ?? 'Customer');
    final phone = _foundCustomer!['phone']?.toString() ?? _phoneController.text.trim();

    Navigator.of(context).pop(
      CustomerDialogResult(
        name: name,
        phone: phone,
      ),
    );
  }

  Future<void> _registerAndApplyCustomer() async {
    final phone = _phoneController.text.trim();
    final name = _nameController.text.trim();

    if (phone.isEmpty) {
      setState(() => _errorMessage = 'Please enter a phone number.');
      return;
    }

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final res = await CustomerService.instance.addCustomer(
        name: name.isNotEmpty ? name : 'Customer',
        phone: phone,
      );

      if (!mounted) return;
      setState(() => _isSaving = false);

      if (res['success'] == true && res['customer'] != null) {
        final cust = res['customer'] as Map<String, dynamic>;
        Navigator.of(context).pop(
          CustomerDialogResult(
            name: cust['name']?.toString() ?? (name.isNotEmpty ? name : 'Customer'),
            phone: cust['phone']?.toString() ?? phone,
          ),
        );
      } else {
        // Fallback even if DB add had an issue: attach locally to current order
        Navigator.of(context).pop(
          CustomerDialogResult(
            name: name.isNotEmpty ? name : 'Customer',
            phone: phone,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      // Fallback: attach locally to order
      Navigator.of(context).pop(
        CustomerDialogResult(
          name: name.isNotEmpty ? name : 'Customer',
          phone: phone,
        ),
      );
    }
  }

  void _insertKeypadDigit(String digit) {
    final current = _phoneController.text;
    final sel = _phoneController.selection;
    int start = sel.start;
    int end = sel.end;
    if (start < 0 || end < 0 || start > current.length || end > current.length) {
      start = current.length;
      end = current.length;
    }
    final nextText = current.replaceRange(start, end, digit);
    _phoneController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + digit.length),
    );
    setState(() {
      _hasSearched = false;
      _errorMessage = null;
    });
  }

  void _deleteKeypadDigit() {
    final current = _phoneController.text;
    final sel = _phoneController.selection;
    int start = sel.start;
    int end = sel.end;
    if (start < 0 || end < 0 || start > current.length || end > current.length) {
      start = current.length;
      end = current.length;
    }
    if (start == end) {
      if (start == 0) return;
      final nextText = current.replaceRange(start - 1, start, '');
      _phoneController.value = TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(offset: start - 1),
      );
    } else {
      final nextText = current.replaceRange(start, end, '');
      _phoneController.value = TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(offset: start),
      );
    }
    setState(() {
      _hasSearched = false;
      _errorMessage = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool hasExistingCustomer =
        widget.currentPhone != null && widget.currentPhone!.isNotEmpty;

    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Theme(
        data: Theme.of(context).copyWith(
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: Colors.white,
            hintStyle: GoogleFonts.inter(
              fontSize: 14,
              fontWeight: FontWeight.w400,
              color: AppConstants.posTextLight,
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppConstants.posGreen, width: 2),
            ),
          ),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
              // ── Header ──
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppConstants.posGreenLight,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.person_search_rounded,
                      color: AppConstants.posGreen,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          hasExistingCustomer ? 'Customer Details' : 'Add Customer',
                          style: GoogleFonts.inter(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppConstants.posTextDark,
                          ),
                        ),
                        Text(
                          'Lookup customer by phone number and attach to order',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: AppConstants.posTextMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: AppConstants.posTextLight),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // ── Existing Customer Banner (if attached) ──
              if (hasExistingCustomer && !_hasSearched) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFBBF7D0)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.check_circle_rounded, color: AppConstants.posGreen, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.currentName?.isNotEmpty == true
                                  ? widget.currentName!
                                  : 'Attached Customer',
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppConstants.posGreenDark,
                              ),
                            ),
                            Text(
                              widget.currentPhone ?? '',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: AppConstants.posTextMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFBBF7D0)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.check_rounded, size: 14, color: AppConstants.posGreen),
                            const SizedBox(width: 4),
                            Text(
                              'Attached',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: AppConstants.posGreenDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // ── Phone Number Input Field ──
              Text(
                'Customer Phone Number',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppConstants.posTextDark,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _phoneController,
                      focusNode: _phoneFocusNode,
                      keyboardType: TextInputType.phone,
                      cursorColor: AppConstants.posGreen,
                      onSubmitted: (_) => _handleSearchOrAdd(),
                      style: GoogleFonts.inter(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppConstants.posTextDark,
                        letterSpacing: 1.0,
                      ),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: Colors.white,
                        hintText: 'Enter phone number',
                        hintStyle: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w400,
                          color: AppConstants.posTextLight,
                        ),
                        prefixIcon: const Icon(Icons.phone_rounded, color: AppConstants.posGreen, size: 20),
                        suffixIcon: _phoneController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear_rounded, size: 18),
                                onPressed: () {
                                  _phoneController.clear();
                                  setState(() {
                                    _hasSearched = false;
                                    _customerFound = false;
                                    _foundCustomer = null;
                                    _errorMessage = null;
                                  });
                                },
                              )
                            : null,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: AppConstants.posGreen, width: 2),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: _isSearching ? null : _handleSearchOrAdd,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppConstants.posGreen,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: _isSearching
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                          )
                        : Text(
                            'Add',
                            style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700),
                          ),
                  ),
                ],
              ),

              if (_errorMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  _errorMessage!,
                  style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: AppConstants.posRed),
                ),
              ],

              // ── Search Results Display ──
              if (_hasSearched) ...[
                const SizedBox(height: 16),
                if (_customerFound && _foundCustomer != null) ...[
                  // Found Customer Card
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF86EFAC)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: const BoxDecoration(
                                color: AppConstants.posGreen,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.check, color: Colors.white, size: 16),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Customer Found',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppConstants.posGreenDark,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: const Color(0xFFBBF7D0)),
                              ),
                              child: Text(
                                'Existing Customer',
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppConstants.posGreenDark,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Customer Name',
                          style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600, color: AppConstants.posTextMedium),
                        ),
                        const SizedBox(height: 4),
                        TextField(
                          controller: _nameController,
                          focusNode: _nameFocusNode,
                          style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700, color: AppConstants.posTextDark),
                          decoration: InputDecoration(
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Icon(Icons.phone_outlined, size: 14, color: AppConstants.posTextMedium),
                            const SizedBox(width: 4),
                            Text(
                              _foundCustomer!['phone']?.toString() ?? _phoneController.text,
                              style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: AppConstants.posTextDark),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: _applyFoundCustomer,
                            icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
                            label: Text(
                              'Add to Order',
                              style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppConstants.posGreen,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  // Not Found -> Quick Register & Add
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF9FAFB),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.info_outline_rounded, color: Color(0xFFF59E0B), size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'No matching customer found in list',
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppConstants.posTextDark,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Enter customer name to save and add to order:',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: AppConstants.posTextMedium,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _nameController,
                          focusNode: _nameFocusNode,
                          cursorColor: AppConstants.posGreen,
                          style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600, color: AppConstants.posTextDark),
                          decoration: InputDecoration(
                            hintText: 'Customer Name (e.g. John Doe)',
                            hintStyle: GoogleFonts.inter(fontSize: 13, color: AppConstants.posTextLight),
                            prefixIcon: const Icon(Icons.person_outline_rounded, color: AppConstants.posTextMedium, size: 18),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(color: AppConstants.posGreen, width: 1.5),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed: _isSaving ? null : _registerAndApplyCustomer,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppConstants.posGreen,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            child: _isSaving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                  )
                                : Text(
                                    'Save & Add to Order',
                                    style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w700),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],

              const SizedBox(height: 16),

              // ── Touchscreen Numeric Keypad (for fast tablet entry) ──
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF9FAFB),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFF3F4F6)),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        _buildKeypadButton('1'),
                        const SizedBox(width: 8),
                        _buildKeypadButton('2'),
                        const SizedBox(width: 8),
                        _buildKeypadButton('3'),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _buildKeypadButton('4'),
                        const SizedBox(width: 8),
                        _buildKeypadButton('5'),
                        const SizedBox(width: 8),
                        _buildKeypadButton('6'),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _buildKeypadButton('7'),
                        const SizedBox(width: 8),
                        _buildKeypadButton('8'),
                        const SizedBox(width: 8),
                        _buildKeypadButton('9'),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _buildKeypadAction('Clear', () {
                          _phoneController.clear();
                          setState(() {
                            _hasSearched = false;
                            _customerFound = false;
                            _errorMessage = null;
                          });
                        }),
                        const SizedBox(width: 8),
                        _buildKeypadButton('0'),
                        const SizedBox(width: 8),
                        _buildKeypadAction('⌫', _deleteKeypadDigit),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildKeypadButton(String digit) {
    return Expanded(
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        elevation: 0.5,
        child: InkWell(
          onTap: () => _insertKeypadDigit(digit),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFFE5E7EB)),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              digit,
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppConstants.posTextDark,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildKeypadAction(String label, VoidCallback onTap) {
    return Expanded(
      child: Material(
        color: const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFFE5E7EB)),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppConstants.posTextDark,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
