import 'package:flutter/material.dart';
import '../utils/sales_commission_helpers.dart';
import 'app_dropdown.dart';
import 'date_range_picker_popup.dart';

/// Design tokens matching the Sales Commission Group and Staff Details designs.
abstract final class SalesCommissionColors {
  static const Color pageBg = Color(0xFFFFFFFF);
  static const Color textPrimary = Color(0xFF172033);
  static const Color textNavy = Color(0xFF101B3C);
  static const Color textMuted = Color(0xFF64748B);
  static const Color border = Color(0xFFE2E8F0);
  static const Color borderCool = Color(0xFFDCE3ED);
  static const Color rowDivider = Color(0xFFE9EDF2);
  static const Color cellBorder = Color(0xFFE5E7EB);

  static const Color greenPrimary = Color(0xFF16A34A);
  static const Color greenValue = Color(0xFF159447);
  static const Color greenDarkText = Color(0xFF15803D);
  static const Color greenDeepText = Color(0xFF166534);
  static const Color greenBar = Color(0xFF4ADE80);
  static const Color greenBorder = Color(0xFF86EFAC);
  static const Color greenLightDot = Color(0xFFA7F3BD);
  static const Color greenSoftBg = Color(0xFFE8F9ED);
  static const Color greenMintBg = Color(0xFFECFDF1);
  static const Color greenMintBorder = Color(0xFFD1FAD9);
  static const Color greenCircleBg = Color(0xFFDCFCE7);
  static const Color greenAvatarBg = Color(0xFFE5F9EB);
  static const Color greenButtonBg = Color(0xFFF0FDF4);
  static const Color greenCardBorder = Color(0xFFBBF7D0);

  // Colored summary card accents
  static const Color blueBg = Color(0xFFEFF6FF);
  static const Color blueBorder = Color(0xFFBFDBFE);
  static const Color blueText = Color(0xFF1D4ED8);

  static const Color orangeBg = Color(0xFFFFFBEB);
  static const Color orangeBorder = Color(0xFFFDE68A);
  static const Color orangeText = Color(0xFFB45309);

  static const Color purpleBg = Color(0xFFFAF0FF);
  static const Color purpleBorder = Color(0xFFE9C5FF);
  static const Color purpleText = Color(0xFF9333EA);
}

/// Opens [CompactDateRangePickerPopup] and returns the picked [DateTimeRange].
Future<DateTimeRange?> showCommissionDateRangeDialog(
  BuildContext context, {
  required DateTimeRange? currentRange,
}) {
  final now = DateTime.now();
  final initialStart =
      currentRange?.start ?? DateTime(now.year, now.month, now.day);
  final initialEnd =
      currentRange?.end ?? DateTime(now.year, now.month, now.day);

  return showDialog<DateTimeRange>(
    context: context,
    barrierDismissible: true,
    builder: (_) => Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: CompactDateRangePickerPopup(
        initialStartDate: initialStart,
        initialEndDate: initialEnd,
      ),
    ),
  );
}

/// Shared date preset selector + Apply / Refresh action group.
class SalesCommissionFilterControls extends StatelessWidget {
  const SalesCommissionFilterControls({
    super.key,
    required this.selectedFilter,
    required this.customRange,
    required this.onFilterSelected,
    required this.onApply,
    required this.onRefresh,
    this.isLoading = false,
    this.dropdownWidth = 265,
    this.showApplyButton = true,
    this.showRefreshButton = true,
  });

  final CommissionDateFilter selectedFilter;
  final DateTimeRange? customRange;
  final ValueChanged<CommissionDateFilter> onFilterSelected;
  final VoidCallback onApply;
  final VoidCallback onRefresh;
  final bool isLoading;
  final double dropdownWidth;
  final bool showApplyButton;
  final bool showRefreshButton;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Wrap(
      spacing: 12,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        AppDropdown<CommissionDateFilter>(
          value: selectedFilter,
          hint: 'Select Date Range',
          icon: Icons.calendar_today_outlined,
          width: dropdownWidth,
          height: 48,
          items: CommissionDateFilter.values
              .map(
                (filter) => AppDropdownItem<CommissionDateFilter>(
                  value: filter,
                  label: formatCommissionDropdownOptionLabel(
                    filter,
                    now: now,
                    customRange: customRange,
                  ),
                ),
              )
              .toList(growable: false),
          onChanged: onFilterSelected,
        ),
        if (showApplyButton)
          ElevatedButton.icon(
            onPressed: isLoading ? null : onApply,
            style: ElevatedButton.styleFrom(
              backgroundColor: SalesCommissionColors.greenPrimary,
              foregroundColor: Colors.white,
              disabledBackgroundColor:
                  SalesCommissionColors.greenPrimary.withValues(alpha: 0.6),
              disabledForegroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
              minimumSize: const Size(0, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(
                  color: SalesCommissionColors.greenPrimary,
                ),
              ),
              textStyle: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            icon: const Icon(Icons.check_rounded, size: 18),
            label: const Text('Apply'),
          ),
        if (showRefreshButton)
          SalesCommissionSecondaryButton(
            label: 'Refresh',
            icon: Icons.refresh_rounded,
            onPressed: isLoading ? null : onRefresh,
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
            borderRadius: 14,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
      ],
    );
  }
}

/// Outlined soft-green button matching `.refresh-btn`, `.sales-commission-view-btn`,
/// and `.view-btn`.
class SalesCommissionSecondaryButton extends StatelessWidget {
  const SalesCommissionSecondaryButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.borderColor = SalesCommissionColors.greenBorder,
    this.padding = const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
    this.borderRadius = 12,
    this.fontSize = 14,
    this.fontWeight = FontWeight.w600,
    this.height,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final Color borderColor;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final double fontSize;
  final FontWeight fontWeight;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: SalesCommissionColors.greenButtonBg,
        foregroundColor: SalesCommissionColors.greenDarkText,
        elevation: 0,
        padding: padding,
        minimumSize: height != null ? Size(0, height!) : Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        side: BorderSide(color: borderColor, width: 1),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(borderRadius),
        ),
        textStyle: TextStyle(
          fontSize: fontSize,
          fontWeight: fontWeight,
        ),
      ),
      icon: Icon(icon, size: fontSize + 3),
      label: Text(label),
    );
  }
}

/// Green pill role badge used on both Sales Commission screens.
class SalesCommissionRoleBadge extends StatelessWidget {
  const SalesCommissionRoleBadge({
    super.key,
    required this.role,
    this.showBorder = false,
    this.fontSize = 14,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
  });

  final String role;
  final bool showBorder;
  final double fontSize;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final trimmed = role.trim();
    final label = trimmed.isEmpty
        ? 'Staff'
        : '${trimmed[0].toUpperCase()}${trimmed.substring(1)}';
    return Container(
      constraints: const BoxConstraints(minWidth: 90),
      padding: padding,
      decoration: BoxDecoration(
        color: SalesCommissionColors.greenSoftBg,
        borderRadius: BorderRadius.circular(25),
        border: showBorder
            ? Border.all(color: SalesCommissionColors.greenBorder)
            : null,
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: SalesCommissionColors.greenDarkText,
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Two-dot chart legend row (`Commission Amount` + `Commission %`).
class SalesCommissionChartLegend extends StatelessWidget {
  const SalesCommissionChartLegend({
    super.key,
    this.primaryLabel = 'Commission Amount',
    this.secondaryLabel = 'Commission %',
  });

  final String primaryLabel;
  final String secondaryLabel;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 18,
      runSpacing: 6,
      children: [
        _LegendDotItem(
          color: SalesCommissionColors.greenPrimary,
          label: primaryLabel,
        ),
        _LegendDotItem(
          color: SalesCommissionColors.greenLightDot,
          label: secondaryLabel,
        ),
      ],
    );
  }
}

class _LegendDotItem extends StatelessWidget {
  const _LegendDotItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: SalesCommissionColors.textPrimary,
          ),
        ),
      ],
    );
  }
}

/// Inline retryable error banner for Sales Commission screens.
class SalesCommissionErrorBanner extends StatelessWidget {
  const SalesCommissionErrorBanner({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: Color(0xFFDC2626),
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Color(0xFF991B1B),
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 12),
          TextButton(
            onPressed: onRetry,
            child: const Text(
              'Retry',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
