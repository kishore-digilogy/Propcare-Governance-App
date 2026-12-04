import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../activities/presentation/pages/activities_page.dart';
import '../../../activities/presentation/pages/activity_execution_page.dart';
import '../../data/models/dashboard_model.dart';

/// Shared card widget representing a single upcoming governance activity.
class UpcomingActivityItemCard extends StatelessWidget {
  final UpcomingActivityModel activity;

  const UpcomingActivityItemCard({super.key, required this.activity});

  static const _monthNames = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  static const _weekdayNames = [
    'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN',
  ];

  @override
  Widget build(BuildContext context) {
    final dt = DateTime.tryParse(activity.dueDate);
    var monthStr = 'DATE';
    var dayStr = '--';
    var weekdayStr = 'VISIT';
    var formattedDate = activity.dueDate;

    if (dt != null) {
      final mIdx = dt.month - 1;
      monthStr = mIdx >= 0 && mIdx < 12 ? _monthNames[mIdx] : 'NOV';
      dayStr = '${dt.day}';
      final wIdx = dt.weekday - 1;
      weekdayStr = wIdx >= 0 && wIdx < 7 ? _weekdayNames[wIdx] : 'DAY';
      formattedDate = '${dt.day} $monthStr ${dt.year}';
    }

    final String relativeText;
    if (activity.daysUntil == 0) {
      relativeText = 'Today';
    } else if (activity.daysUntil == 1) {
      relativeText = 'Tomorrow';
    } else if (activity.daysUntil > 1) {
      relativeText = 'In ${activity.daysUntil} Days';
    } else if (activity.daysUntil < 0) {
      relativeText = '${-activity.daysUntil} Days Ago';
    } else {
      relativeText = activity.state.isNotEmpty ? activity.state : 'Upcoming';
    }

    final isToday = activity.daysUntil == 0;
    final avatarBg = isToday
        ? const Color(0xFFE59A4C)
        : const Color(0xFF5B9BD5);
    final notchWidth = math.max(58.0, relativeText.length * 7.2 + 22.0);
    const notchHeight = 26.0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Stack(
        children: [
          ClipPath(
            clipper: _UpcomingNotchedCardClipper(
              notchWidth: notchWidth,
              notchHeight: notchHeight,
            ),
            child: Material(
              color: const Color(0xFFF3F4F6),
              child: InkWell(
                onTap: () {
                  if (activity.id.isNotEmpty) {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ActivityExecutionPage(
                          activityId: activity.id,
                          siteName: activity.siteName.isNotEmpty
                              ? activity.siteName
                              : null,
                        ),
                      ),
                    );
                  } else {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const ActivitiesPage(isTeam: false),
                      ),
                    );
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // Solid muted squircle date avatar matching Key Alerts style
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: avatarBg,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        alignment: Alignment.center,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              monthStr.toUpperCase(),
                              style: GoogleFonts.outfit(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white.withValues(alpha: 0.9),
                                letterSpacing: 0.4,
                                height: 1.0,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              dayStr,
                              style: GoogleFonts.outfit(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                height: 1.05,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      // Activity title, site & date
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: EdgeInsets.only(right: notchWidth - 6),
                              child: Text(
                                activity.title,
                                style: GoogleFonts.outfit(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF111827),
                                  height: 1.2,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (activity.siteName.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                activity.siteName,
                                style: GoogleFonts.outfit(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF525866),
                                  height: 1.3,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                            if (formattedDate.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                '$formattedDate · $weekdayStr',
                                style: GoogleFonts.outfit(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF94A3B8),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 3,
            right: 8,
            child: Text(
              relativeText,
              style: GoogleFonts.outfit(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: Colors.black.withValues(alpha: 0.65),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Clips the top-right corner of an upcoming activity card with a smooth cutout
/// notch where the due timing label sits.
class _UpcomingNotchedCardClipper extends CustomClipper<Path> {
  final double notchWidth;
  final double notchHeight;

  const _UpcomingNotchedCardClipper({
    required this.notchWidth,
    required this.notchHeight,
  });

  @override
  Path getClip(Size size) {
    const r = 18.0;
    const stepRadius = 11.0;
    final w = size.width;
    final h = size.height;
    final notchLeft = (w - notchWidth).clamp(r + stepRadius * 2, w);

    return Path()
      ..moveTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..lineTo(notchLeft - stepRadius, 0)
      ..quadraticBezierTo(notchLeft, 0, notchLeft, stepRadius)
      ..lineTo(notchLeft, notchHeight - stepRadius)
      ..quadraticBezierTo(
        notchLeft,
        notchHeight,
        notchLeft + stepRadius,
        notchHeight,
      )
      ..lineTo(w - stepRadius, notchHeight)
      ..quadraticBezierTo(w, notchHeight, w, notchHeight + stepRadius)
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(r, h)
      ..quadraticBezierTo(0, h, 0, h - r)
      ..close();
  }

  @override
  bool shouldReclip(covariant _UpcomingNotchedCardClipper oldClipper) =>
      oldClipper.notchWidth != notchWidth ||
      oldClipper.notchHeight != notchHeight;
}

/// Shared compact pagination bar used both on the dashboard card and full page.
class UpcomingActivitiesPaginationBar extends StatelessWidget {
  final int currentPage;
  final int totalPages;
  final int totalItems;
  final int pageSize;
  final ValueChanged<int> onPageChanged;

  const UpcomingActivitiesPaginationBar({
    super.key,
    required this.currentPage,
    required this.totalPages,
    required this.totalItems,
    required this.pageSize,
    required this.onPageChanged,
  });

  @override
  Widget build(BuildContext context) {
    final start = totalItems == 0 ? 0 : (currentPage - 1) * pageSize + 1;
    final end = math.min(currentPage * pageSize, totalItems);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Showing $start–$end of $totalItems',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.outfit(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF64748B),
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _PaginationIconButton(
                icon: Icons.chevron_left_rounded,
                tooltip: 'Previous page',
                enabled: currentPage > 1,
                onTap: () => onPageChanged(currentPage - 1),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  'Page $currentPage of $totalPages',
                  style: GoogleFonts.outfit(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF0F172A),
                  ),
                ),
              ),
              _PaginationIconButton(
                icon: Icons.chevron_right_rounded,
                tooltip: 'Next page',
                enabled: currentPage < totalPages,
                onTap: () => onPageChanged(currentPage + 1),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PaginationIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;

  const _PaginationIconButton({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: enabled ? Colors.white : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: enabled
                    ? const Color(0xFFCBD5E1)
                    : const Color(0xFFE2E8F0),
              ),
            ),
            child: Icon(
              icon,
              size: 18,
              color: enabled
                  ? const Color(0xFF2563EB)
                  : const Color(0xFFCBD5E1),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dedicated full-screen Upcoming Activities page with search and pagination.
class UpcomingActivitiesPage extends StatefulWidget {
  final List<UpcomingActivityModel> upcoming;

  const UpcomingActivitiesPage({super.key, required this.upcoming});

  @override
  State<UpcomingActivitiesPage> createState() => _UpcomingActivitiesPageState();
}

class _UpcomingActivitiesPageState extends State<UpcomingActivitiesPage> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  String _query = '';
  int _currentPage = 1;
  int _pageSize = 10;

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  List<UpcomingActivityModel> get _filteredItems {
    if (_query.trim().isEmpty) return widget.upcoming;
    final q = _query.trim().toLowerCase();
    return widget.upcoming.where((a) {
      return a.title.toLowerCase().contains(q) ||
          a.siteName.toLowerCase().contains(q) ||
          a.dueDate.toLowerCase().contains(q);
    }).toList();
  }

  void _changePage(int newPage) {
    setState(() => _currentPage = newPage);
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredItems;
    final totalPages = filtered.isEmpty
        ? 1
        : ((filtered.length - 1) ~/ _pageSize) + 1;
    final safePage = _currentPage.clamp(1, totalPages);
    final startIdx = (safePage - 1) * _pageSize;
    final pageItems = filtered.skip(startIdx).take(_pageSize).toList();

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            color: Color(0xFF0F172A),
            size: 19,
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(
                'Upcoming Activities',
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.outfit(
                  fontSize: 17.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0F172A),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFDBEAFE)),
              ),
              child: Text(
                '${filtered.length}',
                style: GoogleFonts.outfit(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF2563EB),
                ),
              ),
            ),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: const Color(0xFFE2E8F0)),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    onChanged: (val) => setState(() {
                      _query = val;
                      _currentPage = 1;
                    }),
                    style: GoogleFonts.outfit(
                      fontSize: 13.5,
                      color: const Color(0xFF0F172A),
                    ),
                    decoration: InputDecoration(
                      hintText: 'Search activity or site...',
                      hintStyle: GoogleFonts.outfit(
                        fontSize: 13,
                        color: const Color(0xFF94A3B8),
                      ),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        size: 19,
                        color: Color(0xFF64748B),
                      ),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              icon: const Icon(
                                Icons.close_rounded,
                                size: 17,
                                color: Color(0xFF64748B),
                              ),
                              onPressed: () {
                                _searchController.clear();
                                setState(() {
                                  _query = '';
                                  _currentPage = 1;
                                });
                              },
                            )
                          : null,
                      filled: true,
                      fillColor: Colors.white,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFF2563EB)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<int>(
                  tooltip: 'Items per page',
                  initialValue: _pageSize,
                  onSelected: (size) => setState(() {
                    _pageSize = size;
                    _currentPage = 1;
                  }),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 10, child: Text('10 / page')),
                    PopupMenuItem(value: 20, child: Text('20 / page')),
                    PopupMenuItem(value: 50, child: Text('50 / page')),
                  ],
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$_pageSize / pg',
                          style: GoogleFonts.outfit(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF334155),
                          ),
                        ),
                        const SizedBox(width: 2),
                        const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 16,
                          color: Color(0xFF64748B),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: pageItems.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _query.isNotEmpty
                            ? 'No matching upcoming activities found.'
                            : 'No upcoming activities scheduled.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.outfit(
                          fontSize: 13.5,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    itemCount: pageItems.length,
                    itemBuilder: (_, idx) =>
                        UpcomingActivityItemCard(activity: pageItems[idx]),
                  ),
          ),
          if (filtered.isNotEmpty)
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: SafeArea(
                top: false,
                child: UpcomingActivitiesPaginationBar(
                  currentPage: safePage,
                  totalPages: totalPages,
                  totalItems: filtered.length,
                  pageSize: _pageSize,
                  onPageChanged: _changePage,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
