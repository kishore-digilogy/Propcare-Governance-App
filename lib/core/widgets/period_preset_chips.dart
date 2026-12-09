import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/dashboard_period_store.dart';
import '../theme/app_theme.dart';

/// This Month / Next Month / Overall period chips (page-local — does not write store).
class PeriodPresetChips extends StatelessWidget {
  final String? dueFrom;
  final String? dueTo;
  final void Function(String? from, String? to) onPeriodSelected;

  const PeriodPresetChips({
    super.key,
    required this.dueFrom,
    required this.dueTo,
    required this.onPeriodSelected,
  });

  static String keyFor(String? from, String? to) =>
      DashboardPeriodStore.periodKey(from, to);

  @override
  Widget build(BuildContext context) {
    final selected = DashboardPeriodStore.periodKey(dueFrom, dueTo);

    Widget chip(String key, String label) {
      final isOn = selected == key;
      return ChoiceChip(
        label: Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        selected: isOn,
        onSelected: (_) {
          if (key == 'overall') {
            onPeriodSelected(null, null);
            return;
          }
          if (key == 'this_month') {
            final r = DashboardPeriodStore.thisMonthRange();
            onPeriodSelected(r.$1, r.$2);
            return;
          }
          if (key == 'next_month') {
            final r = DashboardPeriodStore.nextMonthRange();
            onPeriodSelected(r.$1, r.$2);
          }
        },
        selectedColor: const Color(0xFFFFEDD5),
        backgroundColor: Colors.white,
        side: BorderSide(
          color: isOn ? const Color(0xFFFDBA74) : const Color(0xFFE2E8F0),
        ),
        labelStyle: TextStyle(
          color: isOn ? const Color(0xFFC2410C) : const Color(0xFF475569),
        ),
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Period',
          style: GoogleFonts.outfit(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            chip('this_month', 'This Month'),
            chip('next_month', 'Next Month'),
            chip('overall', 'Overall'),
          ],
        ),
        if (selected == 'overall') ...[
          const SizedBox(height: 4),
          Text(
            'Showing all activities (no date filter)',
            style: GoogleFonts.outfit(
              fontSize: 11,
              color: AppColors.primary.withValues(alpha: 0.85),
            ),
          ),
        ],
      ],
    );
  }
}
