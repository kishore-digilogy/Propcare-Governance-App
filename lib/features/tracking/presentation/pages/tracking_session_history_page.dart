import 'dart:developer' as developer;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../../core/storage/hive_storage.dart';
import '../../../../injection_container.dart';
import '../../../activities/data/datasources/activities_remote_datasource.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/geo_address_text.dart';
import '../../services/tracking_controller.dart';
import 'session_route_map_page.dart';

enum HistoryDateFilter { today, yesterday, custom }

/// Google Maps is supported only on mobile platforms; fallback to canvas map on desktop/tests.
bool get supportsGoogleMaps =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// Single Employee Web-Adaptive Session & Attendance History Page.
/// Features:
/// 1. Single employee focus: Shows duty timeline and session details for the real logged-in officer (from HiveStorage).
/// 2. Date filter based on Check-In and Check-Out date (Today, Yesterday, Calendar Date Picker).
/// 3. Top field overview metrics (Sessions, Still Live, Visited Sites, Total Distance).
/// 4. Session selector pills to switch between multiple sessions on the same date.
/// 5. Selected session summary bar (Time Tracked, GPS Distance, Activities Count, Site, Status).
/// 6. Web-like adaptive 2-column layout on wide screens (Activity Timeline on left, Route Map on right).
/// 7. Detailed Activity Timeline with human-readable addresses (via GeoAddressText), and tapping focuses the map.
class TrackingSessionHistoryPage extends StatefulWidget {
  final int initialTab;

  const TrackingSessionHistoryPage({super.key, this.initialTab = 0});

  @override
  State<TrackingSessionHistoryPage> createState() =>
      _TrackingSessionHistoryPageState();
}

class _TrackingSessionHistoryPageState
    extends State<TrackingSessionHistoryPage> {
  late final AppController _controller;
  bool _isLoading = false;
  List<Map<String, dynamic>> _serverTrackingActivities = [];
  HistoryDateFilter _dateFilter = HistoryDateFilter.today;
  DateTime? _customSelectedDate;

  // Selected session state
  String? _selectedActivityId;
  bool _isLoadingTrail = false;
  Map<String, dynamic>? _selectedTrailData;
  final Map<String, Map<String, dynamic>> _trailCache = {};
  String _mapFilter = 'ALL'; // 'ALL', 'IN', 'HALT', 'TRAVEL', 'OUT'

  GoogleMapController? _mapController;
  int? _focusedEventIndex;

  @override
  void initState() {
    super.initState();
    _controller = sl<AppController>();
    _refreshHistory();
  }

  void _focusLocation(int index, double lat, double lng) {
    setState(() {
      _focusedEventIndex = index;
    });
    _mapController?.animateCamera(
      CameraUpdate.newLatLngZoom(LatLng(lat, lng), 16.5),
    );
  }

  /// Gets the real logged in user name from HiveStorage / UserProfile, never static Arjun Mehta.
  String get _currentEmployeeName {
    final stored = HiveStorage.userName;
    if (stored != null && stored.trim().isNotEmpty && stored.trim() != 'null' && stored.trim() != 'Arjun Mehta') {
      return stored.trim();
    }
    final profile = HiveStorage.userProfile;
    if (profile != null) {
      final prName = profile['name'] ?? profile['fullName'] ?? profile['userName'] ?? profile['firstName'];
      if (prName != null && prName.toString().trim().isNotEmpty && prName.toString().trim() != 'null' && prName.toString().trim() != 'Arjun Mehta') {
        return prName.toString().trim();
      }
    }
    final empName = _controller.employee?.name;
    if (empName != null && empName.trim().isNotEmpty && empName.trim() != 'Arjun Mehta') {
      return empName.trim();
    }
    return 'Officer';
  }

  Future<void> _refreshHistory() async {
    setState(() => _isLoading = true);
    try {
      final remote = await ActivitiesRemoteDataSourceImpl().getMyTracking(
        activeOnly: false,
      );
      if (mounted) {
        setState(() {
          _serverTrackingActivities = remote;
        });
        _autoSelectActiveSession();
      }
    } catch (e) {
      developer.log('Failed to fetch server tracking: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _autoSelectActiveSession() {
    final filtered = _filteredServerActivities;
    if (filtered.isNotEmpty) {
      final exists = filtered.any((item) => _extractActivityId(item) == _selectedActivityId);
      final idToSelect = exists ? _selectedActivityId! : _extractActivityId(filtered.first);
      if (idToSelect.isNotEmpty) {
        _selectSession(idToSelect);
      }
    } else {
      setState(() {
        _selectedActivityId = null;
        _selectedTrailData = null;
        _focusedEventIndex = null;
      });
    }
  }

  Future<void> _selectSession(String activityId) async {
    setState(() {
      _selectedActivityId = activityId;
      _focusedEventIndex = null;
    });

    if (_trailCache.containsKey(activityId)) {
      setState(() {
        _selectedTrailData = _trailCache[activityId];
        _isLoadingTrail = false;
      });
      return;
    }

    setState(() => _isLoadingTrail = true);
    try {
      final trailData = await ActivitiesRemoteDataSourceImpl().getLocationTrailFull(activityId);
      if (mounted && _selectedActivityId == activityId) {
        _trailCache[activityId] = trailData;
        setState(() {
          _selectedTrailData = trailData;
          _isLoadingTrail = false;
        });
      }
    } catch (e) {
      developer.log('Failed to load location trail for $activityId: $e');
      if (mounted && _selectedActivityId == activityId) {
        setState(() => _isLoadingTrail = false);
      }
    }
  }

  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  DateTime get _selectedTargetDate {
    final now = DateTime.now();
    switch (_dateFilter) {
      case HistoryDateFilter.today:
        return now;
      case HistoryDateFilter.yesterday:
        return now.subtract(const Duration(days: 1));
      case HistoryDateFilter.custom:
        return _customSelectedDate ?? now;
    }
  }

  String get _dateFilterLabel {
    switch (_dateFilter) {
      case HistoryDateFilter.today:
        return 'Today';
      case HistoryDateFilter.yesterday:
        return 'Yesterday';
      case HistoryDateFilter.custom:
        return _customSelectedDate != null
            ? Fmt.date(_customSelectedDate!)
            : 'Selected Date';
    }
  }

  String _extractActivityId(Map<String, dynamic> item) {
    return item['activityId']?.toString() ??
        (item['activity'] is Map ? item['activity']['id']?.toString() : null) ??
        item['id']?.toString() ??
        '';
  }

  /// Filters activities strictly based on Check-In and Check-Out date.
  bool _itemMatchesDate(Map<String, dynamic> item, DateTime targetDate) {
    final checkInStr = item['checkInAt']?.toString() ??
        (item['tracking'] is Map ? item['tracking']['startedAt']?.toString() : null) ??
        (item['activity'] is Map && item['activity']['geo'] is Map
            ? item['activity']['geo']['checkInAt']?.toString()
            : null);
    final checkOutStr = item['checkOutAt']?.toString() ??
        (item['tracking'] is Map ? item['tracking']['stoppedAt']?.toString() : null) ??
        (item['activity'] is Map && item['activity']['geo'] is Map
            ? item['activity']['geo']['checkOutAt']?.toString()
            : null);

    if (checkInStr != null && checkInStr.isNotEmpty) {
      final d = DateTime.tryParse(checkInStr)?.toLocal();
      if (d != null && _isSameDay(d, targetDate)) return true;
    }
    if (checkOutStr != null && checkOutStr.isNotEmpty) {
      final d = DateTime.tryParse(checkOutStr)?.toLocal();
      if (d != null && _isSameDay(d, targetDate)) return true;
    }

    final scheduledDate = item['scheduledDate']?.toString();
    if (scheduledDate != null && scheduledDate.isNotEmpty) {
      final d = DateTime.tryParse(scheduledDate)?.toLocal();
      if (d != null && _isSameDay(d, targetDate)) return true;
    }

    final createdAt = item['createdAt']?.toString();
    if (createdAt != null && createdAt.isNotEmpty) {
      final d = DateTime.tryParse(createdAt)?.toLocal();
      if (d != null && _isSameDay(d, targetDate)) return true;
    }

    return false;
  }

  List<Map<String, dynamic>> get _filteredServerActivities {
    return _serverTrackingActivities.where((item) {
      return _itemMatchesDate(item, _selectedTargetDate);
    }).toList();
  }

  Map<String, dynamic>? get _selectedSessionItem {
    final filtered = _filteredServerActivities;
    if (filtered.isEmpty) return null;
    return filtered.firstWhere(
      (item) => _extractActivityId(item) == _selectedActivityId,
      orElse: () => filtered.first,
    );
  }

  Future<void> _pickCustomDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _customSelectedDate ?? now,
      firstDate: DateTime(2023, 1, 1),
      lastDate: now,
      helpText: 'SELECT SESSION DATE',
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: Color(0xFF2563EB),
              onPrimary: Colors.white,
              onSurface: Color(0xFF0F172A),
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() {
        _customSelectedDate = picked;
        _dateFilter = HistoryDateFilter.custom;
      });
      _autoSelectActiveSession();
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredServerActivities;
    final sessionCount = filtered.length;

    double totalDistance = 0.0;
    int totalSeconds = 0;
    int stillLiveCount = 0;
    final siteNamesSet = <String>{};

    for (final item in filtered) {
      final siteName = item['siteName']?.toString() ??
          (item['site'] is Map ? item['site']['name']?.toString() : null) ??
          (item['activity'] is Map ? item['activity']['siteName']?.toString() : null);
      if (siteName != null && siteName.trim().isNotEmpty) {
        siteNamesSet.add(siteName.trim());
      }

      final tracking = item['tracking'];
      if (tracking is Map && tracking['distanceMeters'] is num) {
        totalDistance += (tracking['distanceMeters'] as num).toDouble();
      }

      final checkInAtStr = item['checkInAt']?.toString() ??
          (tracking is Map ? tracking['startedAt']?.toString() : null) ??
          (item['activity'] is Map && item['activity']['geo'] is Map
              ? item['activity']['geo']['checkInAt']?.toString()
              : null);
      final checkOutAtStr = item['checkOutAt']?.toString() ??
          (tracking is Map ? tracking['stoppedAt']?.toString() : null) ??
          (item['activity'] is Map && item['activity']['geo'] is Map
              ? item['activity']['geo']['checkOutAt']?.toString()
              : null);

      if (checkOutAtStr == null || checkOutAtStr.isEmpty) {
        stillLiveCount++;
      }

      if (checkInAtStr != null && checkInAtStr.isNotEmpty) {
        final start = DateTime.tryParse(checkInAtStr)?.toLocal();
        if (start != null) {
          final end = (checkOutAtStr != null && checkOutAtStr.isNotEmpty)
              ? DateTime.tryParse(checkOutAtStr)?.toLocal()
              : DateTime.now();
          if (end != null && end.isAfter(start)) {
            totalSeconds += end.difference(start).inSeconds;
          }
        }
      }
    }
    final totalSites = siteNamesSet.length;

    final selectedSession = _selectedSessionItem;
    final employeeName = _currentEmployeeName;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 18,
            color: Color(0xFF0F172A),
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Session History',
              style: GoogleFonts.outfit(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF0F172A),
              ),
            ),
            Text(
              'Attendance & field duty timeline',
              style: GoogleFonts.outfit(
                fontSize: 11,
                color: const Color(0xFF64748B),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: _isLoading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF2563EB),
                    ),
                  )
                : const Icon(
                    Icons.refresh_rounded,
                    size: 20,
                    color: Color(0xFF334155),
                  ),
            tooltip: 'Reload History',
            onPressed: _isLoading ? null : _refreshHistory,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 820;

          return ListView(
            padding: EdgeInsets.symmetric(
              horizontal: isWide ? 24 : 16,
              vertical: 16,
            ),
            children: [
              // ── Top Summary Grid (Web & Mobile adaptive overview) ────
              _WebFieldTotalsOverview(
                dateLabel: _dateFilterLabel,
                sessionCount: sessionCount,
                stillLiveCount: stillLiveCount,
                totalSites: totalSites,
                totalDistance: totalDistance,
                totalSeconds: totalSeconds,
              ),
              const SizedBox(height: 14),

              // ── Date Filter Bar (Single-day date filter based on Check-in/Check-out) ──
              _WebDateFilterBar(
                selectedFilter: _dateFilter,
                selectedDate: _selectedTargetDate,
                customDate: _customSelectedDate,
                onFilterChanged: (filter) {
                  setState(() => _dateFilter = filter);
                  _autoSelectActiveSession();
                },
                onPickCustomDate: _pickCustomDate,
              ),
              const SizedBox(height: 16),

              // ── Section Title: DUTY SESSIONS (Preserved for compatibility) ────
              Row(
                children: [
                  const Icon(
                    Icons.history_toggle_off_rounded,
                    size: 18,
                    color: Color(0xFF2563EB),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'DUTY SESSIONS',
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: const Color(0xFF475569),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '$sessionCount session${sessionCount == 1 ? "" : "s"}',
                    style: GoogleFonts.outfit(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              if (_isLoading && _serverTrackingActivities.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  alignment: Alignment.center,
                  child: const CircularProgressIndicator(
                    color: Color(0xFF2563EB),
                  ),
                )
              else if (filtered.isEmpty)
                _EmptyHistoryPlaceholder(
                  dateLabel: _dateFilterLabel,
                  isToday: _dateFilter == HistoryDateFilter.today,
                  onSelectToday: () {
                    setState(() {
                      _dateFilter = HistoryDateFilter.today;
                      _customSelectedDate = null;
                    });
                    _autoSelectActiveSession();
                  },
                  onPickCustomDate: _pickCustomDate,
                  onRefresh: _refreshHistory,
                )
              else ...[
                // ── Single Employee Timeline Header & Session Switcher ────
                _EmployeeTimelineHeader(
                  employeeName: employeeName,
                  selectedDate: _selectedTargetDate,
                  sessions: filtered,
                  selectedActivityId: _selectedActivityId,
                  onSelectSession: (id) => _selectSession(id),
                ),
                const SizedBox(height: 14),

                // ── Selected Session Summary Bar ────────────────────────────
                if (selectedSession != null)
                  _SelectedSessionSummaryBar(
                    session: selectedSession,
                    trailData: _selectedTrailData,
                  ),
                const SizedBox(height: 16),

                // ── Adaptive Layout: Activity Timeline + Route Map ──────────
                if (isWide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Left Column: Activity Timeline (Punch In, Halt, Travel, Punch Out)
                      Expanded(
                        flex: 5,
                        child: _ActivityTimelineCard(
                          session: selectedSession,
                          trailData: _selectedTrailData,
                          isLoadingTrail: _isLoadingTrail,
                          focusedIndex: _focusedEventIndex,
                          onFocusLocation: (idx, lat, lng) => _focusLocation(idx, lat, lng),
                        ),
                      ),
                      const SizedBox(width: 16),
                      // Right Column: Route Map
                      Expanded(
                        flex: 6,
                        child: _RouteMapCard(
                          session: selectedSession,
                          trailData: _selectedTrailData,
                          selectedFilter: _mapFilter,
                          onFilterChanged: (f) => setState(() => _mapFilter = f),
                          onMapCreated: (ctrl) => _mapController = ctrl,
                        ),
                      ),
                    ],
                  )
                else ...[
                  // Mobile view: Stacked Timeline and Map
                  _ActivityTimelineCard(
                    session: selectedSession,
                    trailData: _selectedTrailData,
                    isLoadingTrail: _isLoadingTrail,
                    focusedIndex: _focusedEventIndex,
                    onFocusLocation: (idx, lat, lng) => _focusLocation(idx, lat, lng),
                  ),
                  const SizedBox(height: 16),
                  _RouteMapCard(
                    session: selectedSession,
                    trailData: _selectedTrailData,
                    selectedFilter: _mapFilter,
                    onFilterChanged: (f) => setState(() => _mapFilter = f),
                    onMapCreated: (ctrl) => _mapController = ctrl,
                  ),
                ],
              ],
            ],
          );
        },
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Web-Inspired Overview Metric Cards
// ─────────────────────────────────────────────────────────────────────────────
class _WebFieldTotalsOverview extends StatelessWidget {
  final String dateLabel;
  final int sessionCount;
  final int stillLiveCount;
  final int totalSites;
  final double totalDistance;
  final int totalSeconds;

  const _WebFieldTotalsOverview({
    required this.dateLabel,
    required this.sessionCount,
    required this.stillLiveCount,
    required this.totalSites,
    required this.totalDistance,
    required this.totalSeconds,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x060F172A),
            blurRadius: 12,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  Icons.analytics_outlined,
                  size: 16,
                  color: Color(0xFF2563EB),
                ),
              ),
              const SizedBox(width: 9),
              Text(
                'FIELD TOTALS OVERVIEW',
                style: GoogleFonts.outfit(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: const Color(0xFF1E293B),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFDBEAFE)),
                ),
                child: Text(
                  dateLabel,
                  style: GoogleFonts.outfit(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF2563EB),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 600;
              final pills = [
                _WebMetricPill(
                  label: 'SESSIONS',
                  sublabel: 'Check-Ins Recorded',
                  value: '$sessionCount',
                  icon: Icons.layers_rounded,
                  color: const Color(0xFF2563EB),
                  bg: const Color(0xFFEFF6FF),
                ),
                _WebMetricPill(
                  label: 'STILL LIVE',
                  sublabel: 'Not Checked Out',
                  value: '$stillLiveCount',
                  icon: Icons.sensors_rounded,
                  color: stillLiveCount > 0 ? const Color(0xFF10B981) : const Color(0xFF64748B),
                  bg: stillLiveCount > 0 ? const Color(0xFFECFDF5) : const Color(0xFFF1F5F9),
                ),
                _WebMetricPill(
                  label: 'SITES',
                  sublabel: 'Visited Locations',
                  value: '$totalSites',
                  icon: Icons.apartment_rounded,
                  color: const Color(0xFFD97706),
                  bg: const Color(0xFFFFFBEB),
                ),
                _WebMetricPill(
                  label: 'TOTAL DISTANCE',
                  sublabel: Fmt.duration(Duration(seconds: totalSeconds)),
                  value: Fmt.distance(totalDistance),
                  icon: Icons.route_rounded,
                  color: const Color(0xFF059669),
                  bg: const Color(0xFFECFDF5),
                ),
              ];

              if (isWide) {
                return Row(
                  children: pills
                      .map((p) => Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: p,
                            ),
                          ))
                      .toList(),
                );
              }

              return Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: pills[0]),
                      const SizedBox(width: 8),
                      Expanded(child: pills[1]),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: pills[2]),
                      const SizedBox(width: 8),
                      Expanded(child: pills[3]),
                    ],
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _WebMetricPill extends StatelessWidget {
  final String label;
  final String sublabel;
  final String value;
  final IconData icon;
  final Color color;
  final Color bg;

  const _WebMetricPill({
    required this.label,
    required this.sublabel,
    required this.value,
    required this.icon,
    required this.color,
    required this.bg,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value,
                  style: GoogleFonts.outfit(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF0F172A),
                  ),
                ),
                Text(
                  sublabel,
                  style: GoogleFonts.outfit(
                    fontSize: 10.5,
                    color: const Color(0xFF64748B),
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Date Filter Bar (Single Day Selection: Today / Yesterday / Calendar Picker)
// ─────────────────────────────────────────────────────────────────────────────
class _WebDateFilterBar extends StatelessWidget {
  final HistoryDateFilter selectedFilter;
  final DateTime selectedDate;
  final DateTime? customDate;
  final ValueChanged<HistoryDateFilter> onFilterChanged;
  final VoidCallback onPickCustomDate;

  const _WebDateFilterBar({
    required this.selectedFilter,
    required this.selectedDate,
    required this.customDate,
    required this.onFilterChanged,
    required this.onPickCustomDate,
  });

  @override
  Widget build(BuildContext context) {
    final customLabel = customDate != null && selectedFilter == HistoryDateFilter.custom
        ? Fmt.date(customDate!)
        : 'Pick Date';

    final dateFormatted =
        '${selectedDate.day.toString().padLeft(2, '0')}/${selectedDate.month.toString().padLeft(2, '0')}/${selectedDate.year}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          // Calendar Date Display Button
          InkWell(
            onTap: onPickCustomDate,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFCBD5E1)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.calendar_month_rounded,
                    size: 15,
                    color: Color(0xFF2563EB),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    dateFormatted,
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF0F172A),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          // Quick Chips: Today, Yesterday, Pick Date
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: _FilterChip(
                    label: 'Today',
                    icon: Icons.today_rounded,
                    isSelected: selectedFilter == HistoryDateFilter.today,
                    onTap: () => onFilterChanged(HistoryDateFilter.today),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _FilterChip(
                    label: 'Yesterday',
                    icon: Icons.history_rounded,
                    isSelected: selectedFilter == HistoryDateFilter.yesterday,
                    onTap: () => onFilterChanged(HistoryDateFilter.yesterday),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _FilterChip(
                    label: customLabel,
                    icon: Icons.event_rounded,
                    isSelected: selectedFilter == HistoryDateFilter.custom,
                    onTap: onPickCustomDate,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _FilterChip({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF2563EB) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? const Color(0xFF2563EB) : const Color(0xFFE2E8F0),
            width: 1.2,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 13,
              color: isSelected ? Colors.white : const Color(0xFF64748B),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                style: GoogleFonts.outfit(
                  fontSize: 11.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                  color: isSelected ? Colors.white : const Color(0xFF334155),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Single Employee Timeline Header + Session Switcher Pills
// ─────────────────────────────────────────────────────────────────────────────
class _EmployeeTimelineHeader extends StatelessWidget {
  final String employeeName;
  final DateTime selectedDate;
  final List<Map<String, dynamic>> sessions;
  final String? selectedActivityId;
  final ValueChanged<String> onSelectSession;

  const _EmployeeTimelineHeader({
    required this.employeeName,
    required this.selectedDate,
    required this.sessions,
    required this.selectedActivityId,
    required this.onSelectSession,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '$employeeName · Timeline',
                style: GoogleFonts.outfit(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0F172A),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  Fmt.date(selectedDate),
                  style: GoogleFonts.outfit(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF475569),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Horizontal Session Pills
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: sessions.map((item) {
                final id = item['activityId']?.toString() ??
                    (item['activity'] is Map ? item['activity']['id']?.toString() : null) ??
                    item['id']?.toString() ??
                    '';
                final isSelected = id == selectedActivityId;

                final siteName = item['siteName']?.toString() ??
                    (item['site'] is Map ? item['site']['name']?.toString() : null) ??
                    (item['activity'] is Map ? item['activity']['siteName']?.toString() : null) ??
                    'Site';

                final checkInStr = item['checkInAt']?.toString() ??
                    (item['tracking'] is Map ? item['tracking']['startedAt']?.toString() : null) ??
                    (item['activity'] is Map && item['activity']['geo'] is Map
                        ? item['activity']['geo']['checkInAt']?.toString()
                        : null);
                final checkInTime = checkInStr != null && checkInStr.isNotEmpty
                    ? DateTime.tryParse(checkInStr)?.toLocal()
                    : null;
                final timeLabel = checkInTime != null ? Fmt.time(checkInTime) : 'Session';

                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InkWell(
                    onTap: () => onSelectSession(id),
                    borderRadius: BorderRadius.circular(20),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                      decoration: BoxDecoration(
                        color: isSelected ? const Color(0xFF2563EB) : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isSelected ? const Color(0xFF2563EB) : const Color(0xFFCBD5E1),
                        ),
                        boxShadow: isSelected
                            ? [
                                BoxShadow(
                                  color: const Color(0xFF2563EB).withValues(alpha: 0.25),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ]
                            : null,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.apartment_rounded,
                            size: 13,
                            color: isSelected ? Colors.white : const Color(0xFF64748B),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '$siteName · $timeLabel',
                            style: GoogleFonts.outfit(
                              fontSize: 12,
                              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                              color: isSelected ? Colors.white : const Color(0xFF334155),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Selected Session Summary Bar (Web-like strip)
// ─────────────────────────────────────────────────────────────────────────────
class _SelectedSessionSummaryBar extends StatelessWidget {
  final Map<String, dynamic> session;
  final Map<String, dynamic>? trailData;

  const _SelectedSessionSummaryBar({
    required this.session,
    required this.trailData,
  });

  @override
  Widget build(BuildContext context) {
    final siteName = session['siteName']?.toString() ??
        (session['site'] is Map ? session['site']['name']?.toString() : null) ??
        (session['activity'] is Map ? session['activity']['siteName']?.toString() : null) ??
        (trailData?['siteName']?.toString() ?? 'Site');

    final checkInStr = session['checkInAt']?.toString() ??
        (session['tracking'] is Map ? session['tracking']['startedAt']?.toString() : null) ??
        (session['activity'] is Map && session['activity']['geo'] is Map
            ? session['activity']['geo']['checkInAt']?.toString()
            : null) ??
        trailData?['checkInAt']?.toString();
    final checkOutStr = session['checkOutAt']?.toString() ??
        (session['tracking'] is Map ? session['tracking']['stoppedAt']?.toString() : null) ??
        (session['activity'] is Map && session['activity']['geo'] is Map
            ? session['activity']['geo']['checkOutAt']?.toString()
            : null) ??
        trailData?['checkOutAt']?.toString();

    final checkIn = checkInStr != null && checkInStr.isNotEmpty
        ? DateTime.tryParse(checkInStr)?.toLocal()
        : null;
    final checkOut = checkOutStr != null && checkOutStr.isNotEmpty
        ? DateTime.tryParse(checkOutStr)?.toLocal()
        : null;

    final duration = checkIn != null
        ? (checkOut ?? DateTime.now()).difference(checkIn)
        : Duration.zero;

    // GPS Distance from trail or tracking
    double distanceMeters = (session['tracking'] is Map && session['tracking']['distanceMeters'] is num)
        ? (session['tracking']['distanceMeters'] as num).toDouble()
        : (trailData?['tracking'] is Map && trailData!['tracking']['distanceMeters'] is num
            ? (trailData!['tracking']['distanceMeters'] as num).toDouble()
            : 0.0);

    // Events count
    final itemsList = trailData?['items'];
    final int eventCount = (itemsList is List)
        ? itemsList.length
        : ((session['tracking'] is Map && session['tracking']['pingCount'] is num)
            ? (session['tracking']['pingCount'] as num).toInt() + 2
            : 2);

    final status = (session['status']?.toString() ?? 'OPEN').toUpperCase();
    final isCompleted = checkOut != null || status == 'COMPLETED';
    final statusLabel = isCompleted ? 'Checked Out' : 'On Duty';
    final statusColor = isCompleted ? const Color(0xFF0F172A) : const Color(0xFF2563EB);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 600;

          final items = [
            _BarMetricItem(
              label: 'TIME TRACKED',
              value: Fmt.duration(duration),
            ),
            _BarMetricItem(
              label: 'GPS DISTANCE',
              value: Fmt.distance(distanceMeters),
            ),
            _BarMetricItem(
              label: 'ACTIVITIES',
              value: '$eventCount',
            ),
            _BarMetricItem(
              label: 'SITE',
              value: siteName,
            ),
            _BarMetricItem(
              label: 'STATUS',
              value: statusLabel,
              valueColor: statusColor,
            ),
          ];

          if (isWide) {
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: items.map((it) => Expanded(child: it)).toList(),
            );
          }

          return Wrap(
            spacing: 12,
            runSpacing: 10,
            children: items
                .map((it) => SizedBox(
                      width: (constraints.maxWidth - 24) / 2,
                      child: it,
                    ))
                .toList(),
          );
        },
      ),
    );
  }
}

class _BarMetricItem extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _BarMetricItem({
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
            color: const Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: GoogleFonts.outfit(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: valueColor ?? const Color(0xFF0F172A),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Activity Timeline Card (Matching Image 2 & 3 Web Visual Style with Addresses)
// ─────────────────────────────────────────────────────────────────────────────
class _ActivityTimelineCard extends StatelessWidget {
  final Map<String, dynamic>? session;
  final Map<String, dynamic>? trailData;
  final bool isLoadingTrail;
  final int? focusedIndex;
  final void Function(int index, double lat, double lng) onFocusLocation;

  const _ActivityTimelineCard({
    required this.session,
    required this.trailData,
    required this.isLoadingTrail,
    required this.focusedIndex,
    required this.onFocusLocation,
  });

  @override
  Widget build(BuildContext context) {
    final rawItems = trailData?['items'];
    final itemsList = (rawItems is List)
        ? rawItems.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList()
        : <Map<String, dynamic>>[];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Activity Timeline',
                style: GoogleFonts.outfit(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0F172A),
                ),
              ),
              const Spacer(),
              if (isLoadingTrail)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Color(0xFF2563EB),
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${itemsList.length} Events',
                    style: GoogleFonts.outfit(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF475569),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (itemsList.isEmpty)
            _buildFallbackNodes(session)
          else
            _buildTimelineNodes(itemsList),
        ],
      ),
    );
  }

  Widget _buildTimelineNodes(List<Map<String, dynamic>> items) {
    final sorted = [...items]..sort((a, b) {
        final tA = a['capturedAt'] ?? a['createdAt'] ?? '';
        final tB = b['capturedAt'] ?? b['createdAt'] ?? '';
        return tA.toString().compareTo(tB.toString());
      });

    return Column(
      children: List.generate(sorted.length, (index) {
        final item = sorted[index];
        final prev = index > 0 ? sorted[index - 1] : null;

        final lat = (item['latitude'] as num?)?.toDouble() ?? 0.0;
        final lng = (item['longitude'] as num?)?.toDouble() ?? 0.0;
        final insideGeofence = item['insideGeofence'] == true;
        final source = (item['source']?.toString() ?? 'PING').toUpperCase();

        final capturedAtStr = item['capturedAt']?.toString() ?? item['createdAt']?.toString() ?? '';
        final capturedAt = capturedAtStr.isNotEmpty ? DateTime.tryParse(capturedAtStr)?.toLocal() : null;

        Duration? interval;
        if (prev != null) {
          final prevStr = prev['capturedAt'] ?? prev['createdAt'];
          final prevTime = prevStr.isNotEmpty ? DateTime.tryParse(prevStr)?.toLocal() : null;
          if (capturedAt != null && prevTime != null) {
            interval = capturedAt.difference(prevTime);
          }
        }

        double distFromPrev = 0.0;
        if (prev != null) {
          final pLat = (prev['latitude'] as num?)?.toDouble() ?? 0.0;
          final pLng = (prev['longitude'] as num?)?.toDouble() ?? 0.0;
          if (pLat != 0 && pLng != 0 && lat != 0 && lng != 0) {
            distFromPrev = Geolocator.distanceBetween(pLat, pLng, lat, lng);
          }
        }

        String title = 'Travel';
        String badge = 'TRAVEL';
        Color nodeColor = const Color(0xFF2563EB);
        Color badgeBg = const Color(0xFFEFF6FF);
        Color badgeText = const Color(0xFF2563EB);

        if (source == 'CHECKIN') {
          title = 'Punch In';
          badge = 'CHECKIN';
          nodeColor = const Color(0xFF10B981);
          badgeBg = const Color(0xFFECFDF5);
          badgeText = const Color(0xFF059669);
        } else if (source == 'CHECKOUT') {
          title = 'Punch Out';
          badge = 'CHECKOUT';
          nodeColor = const Color(0xFFEF4444);
          badgeBg = const Color(0xFFFEF2F2);
          badgeText = const Color(0xFFDC2626);
        } else {
          if (distFromPrev < 20.0) {
            title = 'Halt';
            badge = 'HALT';
            nodeColor = const Color(0xFF3B82F6);
            badgeBg = const Color(0xFFF1F5F9);
            badgeText = const Color(0xFF475569);
          } else {
            title = 'Travel';
            badge = 'TRAVEL';
            nodeColor = const Color(0xFF2563EB);
            badgeBg = const Color(0xFFEFF6FF);
            badgeText = const Color(0xFF2563EB);
          }
        }

        final isLast = index == sorted.length - 1;
        final isFocused = focusedIndex == index;

        return _ActivityTimelineNode(
          index: index + 1,
          time: capturedAt != null ? Fmt.time(capturedAt) : '',
          intervalMins: interval != null && interval.inMinutes > 0 ? '${interval.inMinutes}m' : null,
          title: title,
          badge: badge,
          nodeColor: nodeColor,
          badgeBg: badgeBg,
          badgeText: badgeText,
          latitude: lat,
          longitude: lng,
          insideGeofence: insideGeofence,
          distanceMoved: title == 'Travel' && distFromPrev > 0 ? Fmt.distance(distFromPrev) : null,
          isLast: isLast,
          isFocused: isFocused,
          onTap: () => onFocusLocation(index, lat, lng),
        );
      }),
    );
  }

  Widget _buildFallbackNodes(Map<String, dynamic>? session) {
    if (session == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(
            'No activity timeline events recorded',
            style: GoogleFonts.outfit(
              fontSize: 12.5,
              color: const Color(0xFF64748B),
            ),
          ),
        ),
      );
    }

    final checkInStr = session['checkInAt']?.toString() ??
        (session['tracking'] is Map ? session['tracking']['startedAt']?.toString() : null);
    final checkOutStr = session['checkOutAt']?.toString() ??
        (session['tracking'] is Map ? session['tracking']['stoppedAt']?.toString() : null);

    final checkIn = checkInStr != null && checkInStr.isNotEmpty
        ? DateTime.tryParse(checkInStr)?.toLocal()
        : null;
    final checkOut = checkOutStr != null && checkOutStr.isNotEmpty
        ? DateTime.tryParse(checkOutStr)?.toLocal()
        : null;

    final lat = (session['siteLatitude'] as num?)?.toDouble() ?? 13.0827;
    final lng = (session['siteLongitude'] as num?)?.toDouble() ?? 80.2707;

    return Column(
      children: [
        _ActivityTimelineNode(
          index: 1,
          time: checkIn != null ? Fmt.time(checkIn) : 'Check In',
          title: 'Punch In',
          badge: 'CHECKIN',
          nodeColor: const Color(0xFF10B981),
          badgeBg: const Color(0xFFECFDF5),
          badgeText: const Color(0xFF059669),
          latitude: lat,
          longitude: lng,
          insideGeofence: true,
          isLast: checkOut == null,
          isFocused: focusedIndex == 0,
          onTap: () => onFocusLocation(0, lat, lng),
        ),
        if (checkOut != null)
          _ActivityTimelineNode(
            index: 2,
            time: Fmt.time(checkOut),
            title: 'Punch Out',
            badge: 'CHECKOUT',
            nodeColor: const Color(0xFFEF4444),
            badgeBg: const Color(0xFFFEF2F2),
            badgeText: const Color(0xFFDC2626),
            latitude: lat,
            longitude: lng,
            insideGeofence: true,
            isLast: true,
            isFocused: focusedIndex == 1,
            onTap: () => onFocusLocation(1, lat, lng),
          ),
      ],
    );
  }
}

class _ActivityTimelineNode extends StatelessWidget {
  final int index;
  final String time;
  final String? intervalMins;
  final String title;
  final String badge;
  final Color nodeColor;
  final Color badgeBg;
  final Color badgeText;
  final double latitude;
  final double longitude;
  final bool insideGeofence;
  final String? distanceMoved;
  final bool isLast;
  final bool isFocused;
  final VoidCallback onTap;

  const _ActivityTimelineNode({
    required this.index,
    required this.time,
    this.intervalMins,
    required this.title,
    required this.badge,
    required this.nodeColor,
    required this.badgeBg,
    required this.badgeText,
    required this.latitude,
    required this.longitude,
    required this.insideGeofence,
    this.distanceMoved,
    required this.isLast,
    this.isFocused = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left Time Column
          SizedBox(
            width: 58,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  time,
                  style: GoogleFonts.outfit(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF0F172A),
                  ),
                ),
                if (intervalMins != null) ...[
                  const SizedBox(height: 1),
                  Text(
                    intervalMins!,
                    style: GoogleFonts.outfit(
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),

          // Center Rail + Circle Badge
          SizedBox(
            width: 24,
            child: Column(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: nodeColor,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: nodeColor.withValues(alpha: 0.3),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Text(
                      '$index',
                      style: GoogleFonts.outfit(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Center(
                      child: Container(
                        width: 2,
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        color: const Color(0xFFE2E8F0),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),

          // Right Event Card (Interactive: tap focuses the map; displays resolved address)
          Expanded(
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(12),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                margin: EdgeInsets.only(bottom: isLast ? 0 : 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isFocused ? const Color(0xFFEFF6FF) : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isFocused ? const Color(0xFF2563EB) : const Color(0xFFE2E8F0),
                    width: isFocused ? 1.5 : 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Title + Source Pill + Focus hint
                    Row(
                      children: [
                        Text(
                          title,
                          style: GoogleFonts.outfit(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: badgeBg,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badge,
                            style: GoogleFonts.outfit(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: badgeText,
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (isFocused)
                          const Icon(
                            Icons.my_location_rounded,
                            size: 14,
                            color: Color(0xFF2563EB),
                          ),
                      ],
                    ),
                    if (distanceMoved != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        '$distanceMoved moved',
                        style: GoogleFonts.outfit(
                          fontSize: 11,
                          color: const Color(0xFF64748B),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),

                    // Human-readable Address (resolves lat/lng to street address)
                    Padding(
                      padding: const EdgeInsets.only(top: 2, bottom: 2),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 1.5),
                            child: Icon(
                              Icons.location_on_rounded,
                              size: 13,
                              color: Color(0xFF2563EB),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: GeoAddressText(
                              latitude: latitude,
                              longitude: longitude,
                              style: GoogleFonts.outfit(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF334155),
                                height: 1.3,
                              ),
                              maxLines: 2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),

                    // Geofence & Distance Pills
                    Row(
                      children: [
                        if (distanceMoved != null) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEFF6FF),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: const Color(0xFFDBEAFE)),
                            ),
                            child: Text(
                              distanceMoved!,
                              style: GoogleFonts.outfit(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF2563EB),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: insideGeofence ? const Color(0xFFECFDF5) : const Color(0xFFFFF7ED),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: insideGeofence ? const Color(0xFFA7F3D0) : const Color(0xFFFFEDD5),
                            ),
                          ),
                          child: Text(
                            insideGeofence ? 'Inside fence' : 'Outside fence',
                            style: GoogleFonts.outfit(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: insideGeofence ? const Color(0xFF059669) : const Color(0xFFEA580C),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Route Map Card (Matching Image 2 Web Visual Style)
// ─────────────────────────────────────────────────────────────────────────────
class _RouteMapCard extends StatelessWidget {
  final Map<String, dynamic>? session;
  final Map<String, dynamic>? trailData;
  final String selectedFilter;
  final ValueChanged<String> onFilterChanged;
  final ValueChanged<GoogleMapController>? onMapCreated;

  const _RouteMapCard({
    required this.session,
    required this.trailData,
    required this.selectedFilter,
    required this.onFilterChanged,
    this.onMapCreated,
  });

  @override
  Widget build(BuildContext context) {
    final siteName = session?['siteName']?.toString() ??
        (session?['site'] is Map ? session!['site']['name']?.toString() : null) ??
        trailData?['siteName']?.toString() ??
        'Site';

    final siteLat = (trailData?['siteLatitude'] as num?)?.toDouble() ??
        (session?['siteLatitude'] as num?)?.toDouble() ??
        13.0827;
    final siteLng = (trailData?['siteLongitude'] as num?)?.toDouble() ??
        (session?['siteLongitude'] as num?)?.toDouble() ??
        80.2707;
    final radius = (trailData?['geoRadiusMeters'] as num?)?.toDouble() ?? 150.0;

    final rawItems = trailData?['items'];
    final itemsList = (rawItems is List)
        ? rawItems.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList()
        : <Map<String, dynamic>>[];

    final routePoints = <LatLng>[];
    for (final it in itemsList) {
      final lat = (it['latitude'] as num?)?.toDouble();
      final lng = (it['longitude'] as num?)?.toDouble();
      if (lat != null && lng != null) {
        routePoints.add(LatLng(lat, lng));
      }
    }

    final initialTarget = routePoints.isNotEmpty
        ? routePoints.first
        : LatLng(siteLat, siteLng);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Bar with Filter Chips
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Route Map · $siteName',
                    style: GoogleFonts.outfit(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF0F172A),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                // Filter Pills: In, Halt, Travel, Out
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      _MapFilterChip(
                        label: 'All',
                        isSelected: selectedFilter == 'ALL',
                        onTap: () => onFilterChanged('ALL'),
                      ),
                      _MapFilterChip(
                        label: 'In',
                        isSelected: selectedFilter == 'IN',
                        onTap: () => onFilterChanged('IN'),
                      ),
                      _MapFilterChip(
                        label: 'Halt',
                        isSelected: selectedFilter == 'HALT',
                        onTap: () => onFilterChanged('HALT'),
                      ),
                      _MapFilterChip(
                        label: 'Travel',
                        isSelected: selectedFilter == 'TRAVEL',
                        onTap: () => onFilterChanged('TRAVEL'),
                      ),
                      _MapFilterChip(
                        label: 'Out',
                        isSelected: selectedFilter == 'OUT',
                        onTap: () => onFilterChanged('OUT'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Map View Body
          Container(
            height: 380,
            decoration: const BoxDecoration(
              color: Color(0xFFE2E8F0),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(16)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                if (supportsGoogleMaps)
                  GoogleMap(
                    initialCameraPosition: CameraPosition(
                      target: initialTarget,
                      zoom: 14,
                    ),
                    zoomControlsEnabled: true,
                    mapToolbarEnabled: false,
                    myLocationButtonEnabled: false,
                    compassEnabled: true,
                    markers: _buildMarkers(itemsList, siteLat, siteLng, siteName),
                    polylines: _buildPolylines(routePoints),
                    circles: {
                      Circle(
                        circleId: const CircleId('site_fence'),
                        center: LatLng(siteLat, siteLng),
                        radius: radius,
                        fillColor: const Color(0x222563EB),
                        strokeColor: const Color(0xFF2563EB),
                        strokeWidth: 2,
                      ),
                    },
                    onMapCreated: onMapCreated,
                  )
                else
                  _FallbackRouteCanvas(
                    routePoints: routePoints,
                    siteTarget: LatLng(siteLat, siteLng),
                    siteName: siteName,
                  ),

                // "View Full Map" floating button in top-left
                Positioned(
                  bottom: 12,
                  right: 12,
                  child: InkWell(
                    onTap: () {
                      final actId = session?['activityId']?.toString() ?? session?['id']?.toString() ?? '';
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => SessionRouteMapPage(
                            activityId: actId,
                            activityTitle: session?['title']?.toString(),
                            siteName: siteName,
                            siteLatitude: siteLat,
                            siteLongitude: siteLng,
                            siteGeoRadiusMeters: radius,
                            activityStatus: session?['status']?.toString(),
                            serverTracking: session?['tracking'] is Map ? Map<String, dynamic>.from(session!['tracking'] as Map) : null,
                            trailData: trailData,
                            sessionData: session,
                          ),
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFCBD5E1)),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x1A000000),
                            blurRadius: 6,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.fullscreen_rounded,
                            size: 16,
                            color: Color(0xFF2563EB),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Full Screen',
                            style: GoogleFonts.outfit(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Set<Marker> _buildMarkers(
    List<Map<String, dynamic>> items,
    double siteLat,
    double siteLng,
    String siteName,
  ) {
    final markers = <Marker>{};

    // Site marker
    markers.add(
      Marker(
        markerId: const MarkerId('marker_site'),
        position: LatLng(siteLat, siteLng),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
        infoWindow: InfoWindow(title: '🏢 SITE: $siteName'),
      ),
    );

    // Numbered item markers
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final lat = (item['latitude'] as num?)?.toDouble();
      final lng = (item['longitude'] as num?)?.toDouble();
      final src = (item['source']?.toString() ?? 'PING').toUpperCase();

      if (lat != null && lng != null) {
        double hue = BitmapDescriptor.hueBlue;
        if (src == 'CHECKIN') hue = BitmapDescriptor.hueGreen;
        if (src == 'CHECKOUT') hue = BitmapDescriptor.hueRed;

        markers.add(
          Marker(
            markerId: MarkerId('marker_item_$i'),
            position: LatLng(lat, lng),
            icon: BitmapDescriptor.defaultMarkerWithHue(hue),
            infoWindow: InfoWindow(
              title: '#${i + 1} $src',
              snippet: '${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}',
            ),
          ),
        );
      }
    }
    return markers;
  }

  Set<Polyline> _buildPolylines(List<LatLng> points) {
    if (points.length < 2) return {};
    return {
      Polyline(
        polylineId: const PolylineId('route_line'),
        points: points,
        color: const Color(0xFF2563EB),
        width: 5,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
        jointType: JointType.round,
      ),
    };
  }
}

class _MapFilterChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _MapFilterChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          boxShadow: isSelected
              ? const [
                  BoxShadow(
                    color: Color(0x10000000),
                    blurRadius: 3,
                    offset: Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 10.5,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? const Color(0xFF0F172A) : const Color(0xFF64748B),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Fallback Canvas Map (Rendered on web / tests / desktop when GoogleMap unavailable)
// ─────────────────────────────────────────────────────────────────────────────
class _FallbackRouteCanvas extends StatelessWidget {
  final List<LatLng> routePoints;
  final LatLng siteTarget;
  final String siteName;

  const _FallbackRouteCanvas({
    required this.routePoints,
    required this.siteTarget,
    required this.siteName,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF0F172A),
      padding: const EdgeInsets.all(20),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: const Color(0xFF1E293B),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF3B82F6), width: 1.5),
              ),
              child: const Icon(
                Icons.map_rounded,
                color: Color(0xFF3B82F6),
                size: 26,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Route Map · $siteName',
              style: GoogleFonts.outfit(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${routePoints.length} GPS Breadcrumbs Recorded',
              style: GoogleFonts.outfit(
                fontSize: 12,
                color: const Color(0xFF94A3B8),
              ),
            ),
            if (routePoints.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Latest: ${routePoints.last.latitude.toStringAsFixed(4)}, ${routePoints.last.longitude.toStringAsFixed(4)}',
                  style: GoogleFonts.outfit(
                    fontSize: 11,
                    color: const Color(0xFF38BDF8),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Empty State Placeholder
// ─────────────────────────────────────────────────────────────────────────────
class _EmptyHistoryPlaceholder extends StatelessWidget {
  final String dateLabel;
  final bool isToday;
  final VoidCallback onSelectToday;
  final VoidCallback onPickCustomDate;
  final VoidCallback onRefresh;

  const _EmptyHistoryPlaceholder({
    required this.dateLabel,
    required this.isToday,
    required this.onSelectToday,
    required this.onPickCustomDate,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
              color: Color(0xFFEFF6FF),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.event_busy_rounded,
              size: 28,
              color: Color(0xFF2563EB),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'No Sessions for $dateLabel',
            style: GoogleFonts.outfit(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            isToday
                ? 'No duty sessions or site check-ins have been recorded today yet.'
                : 'No attendance check-ins or tracking duty were recorded on this date.',
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(
              fontSize: 12.5,
              color: const Color(0xFF64748B),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          if (!isToday)
            ElevatedButton.icon(
              onPressed: onSelectToday,
              icon: const Icon(Icons.today_rounded, size: 16),
              label: Text(
                'View Today',
                style: GoogleFonts.outfit(fontWeight: FontWeight.w600),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            )
          else
            OutlinedButton.icon(
              onPressed: onRefresh,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: Text(
                'Refresh',
                style: GoogleFonts.outfit(fontWeight: FontWeight.w600),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF2563EB),
                side: const BorderSide(color: Color(0xFFBFDBFE)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
