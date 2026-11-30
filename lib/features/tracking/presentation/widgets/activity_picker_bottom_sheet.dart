import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../activities/data/models/site_activity_item_model.dart';

/// Modal bottom sheet widget for selecting a governance activity with
/// integrated real-time search and paginated browsing.
class ActivityPickerBottomSheet extends StatefulWidget {
  final String title;
  final String subtitle;
  final List<SiteActivityItemModel> activities;
  final SiteActivityItemModel? selectedActivity;
  final ValueChanged<SiteActivityItemModel> onSelect;
  final bool allowCompletedSelection;
  final Color themeColor;
  final int pageSize;

  final Set<String> checkedInActivityIds;
  final Set<String> checkedOutActivityIds;
  final bool isCheckInMode;

  const ActivityPickerBottomSheet({
    super.key,
    required this.title,
    required this.subtitle,
    required this.activities,
    required this.onSelect,
    this.selectedActivity,
    this.allowCompletedSelection = false,
    this.themeColor = const Color(0xFF2563EB),
    this.pageSize = 5,
    this.checkedInActivityIds = const {},
    this.checkedOutActivityIds = const {},
    this.isCheckInMode = true,
  });

  /// Static helper to display the sheet cleanly.
  static Future<SiteActivityItemModel?> show(
    BuildContext context, {
    String title = 'Select Governance Activity',
    String subtitle = 'Choose your destination site visit to perform GPS inspection and complete visit.',
    required List<SiteActivityItemModel> activities,
    SiteActivityItemModel? selectedActivity,
    bool allowCompletedSelection = false,
    Color themeColor = const Color(0xFF2563EB),
    int pageSize = 5,
    Set<String> checkedInActivityIds = const {},
    Set<String> checkedOutActivityIds = const {},
    bool isCheckInMode = true,
  }) {
    return showModalBottomSheet<SiteActivityItemModel>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ActivityPickerBottomSheet(
        title: title,
        subtitle: subtitle,
        activities: activities,
        selectedActivity: selectedActivity,
        allowCompletedSelection: allowCompletedSelection,
        themeColor: themeColor,
        pageSize: pageSize,
        checkedInActivityIds: checkedInActivityIds,
        checkedOutActivityIds: checkedOutActivityIds,
        isCheckInMode: isCheckInMode,
        onSelect: (act) => Navigator.pop(ctx, act),
      ),
    );
  }

  @override
  State<ActivityPickerBottomSheet> createState() => _ActivityPickerBottomSheetState();
}

class _ActivityPickerBottomSheetState extends State<ActivityPickerBottomSheet> {
  late final TextEditingController _searchController;
  int _currentPage = 1;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _searchController.addListener(_onSearchChanged);
  }

  void _onSearchChanged() {
    final query = _searchController.text.trim().toLowerCase();
    if (query != _searchQuery) {
      setState(() {
        _searchQuery = query;
        _currentPage = 1; // Reset to page 1 on new search
      });
    }
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  List<SiteActivityItemModel> get _filteredActivities {
    if (_searchQuery.isEmpty) return widget.activities;
    return widget.activities.where((act) {
      final name = act.siteName.toLowerCase();
      final title = act.title.toLowerCase();
      final code = act.code.toLowerCase();
      final role = act.roleLabel.toLowerCase();
      final city = act.siteCity.toLowerCase();
      final cluster = act.clusterName.toLowerCase();
      final status = act.statusLabel.toLowerCase();
      return name.contains(_searchQuery) ||
          title.contains(_searchQuery) ||
          code.contains(_searchQuery) ||
          role.contains(_searchQuery) ||
          city.contains(_searchQuery) ||
          cluster.contains(_searchQuery) ||
          status.contains(_searchQuery);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredActivities;
    final totalCount = filtered.length;
    final totalPages = totalCount == 0 ? 1 : ((totalCount - 1) ~/ widget.pageSize) + 1;
    final safePage = _currentPage.clamp(1, totalPages);

    final startIndex = (safePage - 1) * widget.pageSize;
    final paginatedItems = filtered.skip(startIndex).take(widget.pageSize).toList();

    final startDisplay = totalCount == 0 ? 0 : startIndex + 1;
    final endDisplay = (startIndex + widget.pageSize).clamp(0, totalCount);

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.82,
      ),
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 14,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Drag Handle
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFCBD5E1),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // ── Header Title & Count Badge
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: widget.themeColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.domain_rounded,
                  size: 18,
                  color: widget.themeColor,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.outfit(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF0F172A),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFDBEAFE)),
                ),
                child: Text(
                  _searchQuery.isNotEmpty
                      ? '$totalCount matches'
                      : '${widget.activities.length} visits',
                  style: GoogleFonts.outfit(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: widget.themeColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            widget.subtitle,
            style: GoogleFonts.outfit(
              fontSize: 12.5,
              color: const Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 12),

          // ── Real-Time Search Bar
          Container(
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: TextField(
              controller: _searchController,
              style: GoogleFonts.outfit(
                fontSize: 13,
                color: const Color(0xFF0F172A),
              ),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                hintText: 'Search site, activity, code, or role...',
                hintStyle: GoogleFonts.outfit(
                  fontSize: 13,
                  color: const Color(0xFF94A3B8),
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  size: 18,
                  color: Color(0xFF94A3B8),
                ),
                prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                suffixIcon: _searchQuery.isNotEmpty
                    ? GestureDetector(
                        onTap: () {
                          _searchController.clear();
                        },
                        child: const Icon(
                          Icons.cancel_rounded,
                          size: 16,
                          color: Color(0xFF94A3B8),
                        ),
                      )
                    : null,
                suffixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                border: InputBorder.none,
              ),
            ),
          ),
          const SizedBox(height: 12),

          // ── Content Area: Empty or List
          if (paginatedItems.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
              alignment: Alignment.center,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _searchQuery.isNotEmpty ? Icons.search_off_rounded : Icons.folder_open_rounded,
                    size: 38,
                    color: const Color(0xFF94A3B8),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _searchQuery.isNotEmpty
                        ? 'No governance visits match "$_searchQuery"'
                        : 'No assigned activities found.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.outfit(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                  if (_searchQuery.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: widget.themeColor,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      ),
                      onPressed: () => _searchController.clear(),
                      icon: const Icon(Icons.clear_all_rounded, size: 16),
                      label: Text(
                        'Clear Search',
                        style: GoogleFonts.outfit(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ],
              ),
            )
          else
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: paginatedItems.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                  final act = paginatedItems[i];
                  final isSelected = act.id == widget.selectedActivity?.id;
                  final isCompleted = act.isCompleted || act.status.toUpperCase() == 'COMPLETED';
                  final isAlreadyCheckedIn = widget.checkedInActivityIds.contains(act.id);
                  final isAlreadyCheckedOut = widget.checkedOutActivityIds.contains(act.id);

                  bool isDisabled = false;
                  String? disabledLabel;

                  if (widget.isCheckInMode) {
                    if (isCompleted && !widget.allowCompletedSelection) {
                      isDisabled = true;
                      disabledLabel = 'Completed';
                    } else if (isAlreadyCheckedIn) {
                      isDisabled = true;
                      disabledLabel = 'On Duty';
                    } else if (isAlreadyCheckedOut) {
                      isDisabled = true;
                      disabledLabel = 'Checked Out';
                    }
                  } else {
                    if (isAlreadyCheckedOut) {
                      isDisabled = true;
                      disabledLabel = 'Checked Out';
                    } else if (isCompleted && !widget.allowCompletedSelection) {
                      isDisabled = true;
                      disabledLabel = 'Completed';
                    }
                  }

                  final effectiveStatusBadgeText = isAlreadyCheckedIn
                      ? 'On Duty'
                      : isAlreadyCheckedOut
                          ? 'Checked Out'
                          : isCompleted
                              ? 'Completed'
                              : act.statusLabel;

                  final effectiveStatusColor = isAlreadyCheckedIn
                      ? const Color(0xFFF59E0B)
                      : isAlreadyCheckedOut
                          ? const Color(0xFF64748B)
                          : isCompleted
                              ? const Color(0xFF059669)
                              : const Color(0xFF2563EB);

                  final effectiveStatusBgColor = isAlreadyCheckedIn
                      ? const Color(0xFFFEF3C7)
                      : isAlreadyCheckedOut
                          ? const Color(0xFFF1F5F9)
                          : isCompleted
                              ? const Color(0xFFECFDF5)
                              : const Color(0xFFEFF6FF);

                  final effectiveStatusBorderColor = isAlreadyCheckedIn
                      ? const Color(0xFFFDE68A)
                      : isAlreadyCheckedOut
                          ? const Color(0xFFE2E8F0)
                          : isCompleted
                              ? const Color(0xFFA7F3D0)
                              : const Color(0xFFDBEAFE);

                  return Opacity(
                    opacity: isDisabled ? 0.6 : 1.0,
                    child: InkWell(
                      onTap: isDisabled ? null : () => widget.onSelect(act),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? const Color(0xFFEFF6FF)
                              : (isDisabled ? const Color(0xFFF1F5F9) : const Color(0xFFF8FAFC)),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isSelected ? widget.themeColor : const Color(0xFFE2E8F0),
                            width: isSelected ? 1.5 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: isCompleted
                                    ? const Color(0xFFECFDF5)
                                    : (isSelected ? const Color(0xFFDBEAFE) : Colors.white),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isCompleted
                                      ? const Color(0xFFA7F3D0)
                                      : (isSelected ? const Color(0xFF93C5FD) : const Color(0xFFE2E8F0)),
                                ),
                              ),
                              child: Icon(
                                isCompleted ? Icons.check_circle_rounded : Icons.location_city_rounded,
                                color: isCompleted ? const Color(0xFF059669) : widget.themeColor,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${act.siteName} — ${act.title}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.outfit(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: isDisabled
                                          ? const Color(0xFF64748B)
                                          : const Color(0xFF0F172A),
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          '${act.code} · ${act.roleLabel}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.outfit(
                                            fontSize: 11,
                                            color: const Color(0xFF64748B),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: effectiveStatusBgColor,
                                          borderRadius: BorderRadius.circular(5),
                                          border: Border.all(
                                            color: effectiveStatusBorderColor,
                                          ),
                                        ),
                                        child: Text(
                                          effectiveStatusBadgeText,
                                          style: GoogleFonts.outfit(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w600,
                                            color: effectiveStatusColor,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (isDisabled)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.lock_outline_rounded,
                                      size: 11,
                                      color: Color(0xFF94A3B8),
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      disabledLabel ?? 'Disabled',
                                      style: GoogleFonts.outfit(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF94A3B8),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            else if (isSelected)
                              Icon(
                                Icons.check_circle_rounded,
                                color: widget.themeColor,
                                size: 20,
                              )
                            else
                              const Icon(
                                Icons.radio_button_unchecked_rounded,
                                color: Color(0xFFCBD5E1),
                                size: 20,
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

          // ── Pagination Controls Footer
          if (totalCount > 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.only(top: 8),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Color(0xFFF1F5F9))),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Showing $startDisplay–$endDisplay of $totalCount visits',
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                  if (totalPages > 1)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          onTap: safePage > 1 ? () => setState(() => _currentPage--) : null,
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: safePage > 1 ? const Color(0xFFF1F5F9) : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: safePage > 1 ? const Color(0xFFCBD5E1) : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Icon(
                              Icons.chevron_left_rounded,
                              size: 18,
                              color: safePage > 1 ? const Color(0xFF0F172A) : const Color(0xFFCBD5E1),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                          decoration: BoxDecoration(
                            color: widget.themeColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: widget.themeColor.withValues(alpha: 0.25)),
                          ),
                          child: Text(
                            '$safePage / $totalPages',
                            style: GoogleFonts.outfit(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: widget.themeColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: safePage < totalPages ? () => setState(() => _currentPage++) : null,
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: safePage < totalPages ? const Color(0xFFF1F5F9) : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: safePage < totalPages ? const Color(0xFFCBD5E1) : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                              color: safePage < totalPages ? const Color(0xFF0F172A) : const Color(0xFFCBD5E1),
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
