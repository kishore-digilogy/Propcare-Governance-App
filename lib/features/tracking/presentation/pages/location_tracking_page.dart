import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../../core/storage/hive_storage.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../../activities/data/datasources/activities_remote_datasource.dart';
import '../../../attendance/data/datasources/attendance_remote_datasource.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/geo_address_text.dart';
import '../../data/attendance_trail_loader.dart';
import '../../data/models/live_tracking_item_model.dart';
import 'location_tracking_detail_page.dart';

/// Mobile Location Tracking (Attendance Timeline tab).
/// Loads both live and completed sessions via `/activities/tracking/live?active=false`
/// (with fallbacks to `/attendance/live` and `/attendance/mine`).
class LocationTrackingPage extends StatefulWidget {
  final Future<Map<String, dynamic>> Function(String date)? loadSessions;

  /// When false (IndexedStack off-tab), skip load/poll so logs stay quiet.
  final bool isActive;

  const LocationTrackingPage({
    super.key,
    this.loadSessions,
    this.isActive = true,
  });

  @override
  State<LocationTrackingPage> createState() => _LocationTrackingPageState();
}

class _LocationTrackingPageState extends State<LocationTrackingPage> {
  final _searchController = TextEditingController();
  final _activitiesDs = ActivitiesRemoteDataSourceImpl();
  final _attendanceDs = AttendanceRemoteDataSourceImpl();

  DateTime _selectedDate = DateTime.now();
  bool _loading = true;
  String? _error;
  List<LiveTrackingItemModel> _items = [];
  int _total = 0;
  Timer? _liveRefresh;
  bool _loadInFlight = false;

  String? get _myUserId => HiveStorage.userId;
  String? get _myUserName => HiveStorage.userName?.trim().toLowerCase();

  bool _isMine(LiveTrackingItemModel item) {
    final id = _myUserId;
    if (id != null && id.isNotEmpty && item.userId == id) return true;
    final name = _myUserName;
    if (name != null &&
        name.isNotEmpty &&
        item.userName.trim().toLowerCase() == name) {
      return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() => setState(() {}));
    if (widget.isActive) {
      _load();
    } else {
      _loading = false;
    }
  }

  @override
  void didUpdateWidget(covariant LocationTrackingPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive) {
      _load();
    } else if (oldWidget.isActive && !widget.isActive) {
      _liveRefresh?.cancel();
      _liveRefresh = null;
    }
  }

  @override
  void dispose() {
    _liveRefresh?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  String get _dateParam => DateFormat('yyyy-MM-dd').format(_selectedDate);

  bool get _isTodaySelected {
    final now = DateTime.now();
    return _selectedDate.year == now.year &&
        _selectedDate.month == now.month &&
        _selectedDate.day == now.day;
  }

  List<LiveTrackingItemModel> _parseSessionItems(Map<String, dynamic> full) {
    final raw = full['items'];
    if (raw is! List) return [];
    return raw
        .whereType<Map>()
        .map((m) => LiveTrackingItemModel.fromJson(
              Map<String, dynamic>.from(m),
            ))
        .where((e) => e.userId.isNotEmpty || e.sessionId.isNotEmpty || e.checkInAt != null)
        .toList();
  }

  Future<void> _load({bool silent = false}) async {
    if (!widget.isActive) return;
    if (_loadInFlight) return;
    _loadInFlight = true;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      Map<String, dynamic> full;
      final customLoader = widget.loadSessions;
      if (customLoader != null) {
        full = await customLoader(_dateParam);
      } else {
        try {
          full = await _activitiesDs.getLiveTrackingFull(
            activeOnly: false,
            date: _dateParam,
            limit: 100,
            offset: 0,
          );
        } catch (_) {
          // Fallback: attendance/live or mine sessions for roles without tracking/live access.
          try {
            full = await _attendanceDs.getLiveAttendance(
              active: false,
              date: _dateParam,
              limit: 100,
              offset: 0,
            );
          } catch (_) {
            full = await _attendanceDs.getMineSessions(date: _dateParam);
          }
        }
      }

      final raw = _parseSessionItems(full);
      final total = (full['total'] as num?)?.toInt() ?? raw.length;

      if (!mounted) return;
      setState(() {
        _items = raw;
        _total = total;
        _loading = false;
        _error = null;
      });
      _scheduleLiveRefresh();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceAll('Exception: ', '');
      });
    } finally {
      _loadInFlight = false;
    }
  }

  void _scheduleLiveRefresh() {
    _liveRefresh?.cancel();
    _liveRefresh = null;
    // Only poll while this tab is visible and someone is live today.
    if (!widget.isActive) return;
    final hasLive = _isTodaySelected && _items.any((e) => e.isLive);
    if (!hasLive) return;
    _liveRefresh = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted && widget.isActive) _load(silent: true);
    });
  }

  Future<void> _shiftDate(int days) async {
    setState(() {
      _selectedDate = _selectedDate.add(Duration(days: days));
    });
    await _load();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2024),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked == null) return;
    setState(() {
      _selectedDate = picked;
    });
    await _load();
  }

  List<LiveTrackingItemModel> get _filtered {
    final q = _searchController.text.trim().toLowerCase();
    if (q.isEmpty) return _items;
    return _items.where((i) {
      return i.userName.toLowerCase().contains(q) ||
          i.userId.toLowerCase().contains(q) ||
          i.siteName.toLowerCase().contains(q) ||
          i.siteCode.toLowerCase().contains(q) ||
          i.title.toLowerCase().contains(q) ||
          i.userRole.toLowerCase().contains(q) ||
          i.role.toLowerCase().contains(q);
    }).toList();
  }

  List<LiveTrackingItemModel> get _myItems =>
      _filtered.where(_isMine).toList();

  List<LiveTrackingItemModel> get _teamItems =>
      _filtered.where((e) => !_isMine(e)).toList();

  int get _userCount =>
      _items.map((e) => e.userId).where((e) => e.isNotEmpty).toSet().length;
  int get _siteCount =>
      _items.map((e) => e.siteId).where((e) => e.isNotEmpty).toSet().length;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'ATTENDANCE',
                    style: GoogleFonts.outfit(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.4,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Field operations',
                    style: GoogleFonts.outfit(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF0F172A),
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Attendance timeline — live presence and day history.',
                    style: GoogleFonts.outfit(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF64748B),
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _DateBar(
                    date: _selectedDate,
                    onPrev: () => _shiftDate(-1),
                    onNext: () => _shiftDate(1),
                    onPick: _pickDate,
                    onRefresh: () => _load(),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _MetricInline(
                            label: 'Users',
                            value: '$_userCount',
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 28,
                          color: const Color(0xFFE2E8F0),
                        ),
                        Expanded(
                          child: _MetricInline(
                            label: 'Sessions',
                            value: '$_total',
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 28,
                          color: const Color(0xFFE2E8F0),
                        ),
                        Expanded(
                          child: _MetricInline(
                            label: 'Sites',
                            value: '$_siteCount',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _searchController,
                    style: GoogleFonts.outfit(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF0F172A),
                    ),
                    decoration: InputDecoration(
                      hintText: 'Search by name, site, code, or role',
                      hintStyle: GoogleFonts.outfit(
                        fontSize: 13.5,
                        color: const Color(0xFF94A3B8),
                      ),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        color: Color(0xFF94A3B8),
                      ),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(
                          color: Color(0xFF334155),
                          width: 1.2,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(String title, int count) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 10),
      child: Row(
        children: [
          Text(
            title.toUpperCase(),
            style: GoogleFonts.outfit(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
              color: const Color(0xFF64748B),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2F7),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '$count',
              style: GoogleFonts.outfit(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF334155),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cardFor(LiveTrackingItemModel item, {required bool isMine}) {
    return _TrackingUserCard(
      item: item,
      isMine: isMine,
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return AppErrorView(
        error: _error!,
        onRetry: () => _load(),
      );
    }
    final mine = _myItems;
    final team = _teamItems;
    if (mine.isEmpty && team.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No attendance sessions for ${Fmt.dateShort(_selectedDate)}.',
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(
              fontSize: 14,
              color: AppColors.grey,
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _load(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          if (mine.isNotEmpty) ...[
            _sectionHeader('My attendance', mine.length),
            ...mine.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _cardFor(item, isMine: true),
              ),
            ),
          ],
          if (team.isNotEmpty) ...[
            _sectionHeader('Users', team.length),
            ...team.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _cardFor(item, isMine: false),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DateBar extends StatelessWidget {
  final DateTime date;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback onPick;
  final VoidCallback onRefresh;

  const _DateBar({
    required this.date,
    required this.onPrev,
    required this.onNext,
    required this.onPick,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: onPrev,
            icon: const Icon(Icons.chevron_left_rounded),
            visualDensity: VisualDensity.compact,
          ),
          Expanded(
            child: InkWell(
              onTap: onPick,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  Fmt.dateShort(date),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.secondary,
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            onPressed: onNext,
            icon: const Icon(Icons.chevron_right_rounded),
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh_rounded, size: 20),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

class _MetricInline extends StatelessWidget {
  final String label;
  final String value;

  const _MetricInline({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: GoogleFonts.outfit(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF0F172A),
            height: 1.1,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF64748B),
          ),
        ),
      ],
    );
  }
}

class _TrackingUserCard extends StatefulWidget {
  final LiveTrackingItemModel item;
  final bool isMine;

  const _TrackingUserCard({
    required this.item,
    this.isMine = false,
  });

  @override
  State<_TrackingUserCard> createState() => _TrackingUserCardState();
}

class _TrackingUserCardState extends State<_TrackingUserCard> {
  bool _expanded = false;
  bool _trailLoading = false;
  String? _trailError;
  Map<String, dynamic>? _trail;
  List<Map<String, dynamic>> _events = [];
  double? _checkInLat;
  double? _checkInLng;
  double? _checkOutLat;
  double? _checkOutLng;

  static const _avatarPalette = <(Color, Color)>[
    (Color(0xFFE8F1FF), Color(0xFF3B82F6)),
    (Color(0xFFEAF7F0), Color(0xFF059669)),
    (Color(0xFFF3E8FF), Color(0xFF7C3AED)),
    (Color(0xFFFFF1E8), Color(0xFFEA580C)),
    (Color(0xFFE8F7FB), Color(0xFF0891B2)),
    (Color(0xFFFFEBF0), Color(0xFFDB2777)),
    (Color(0xFFF1F5F9), Color(0xFF475569)),
  ];

  /// Prefer local-storage name for "My attendance", then API userName, else userId.
  String get _displayName {
    if (widget.isMine) {
      final local = HiveStorage.userName?.trim();
      if (local != null && local.isNotEmpty) return local;
    }
    final name = widget.item.userName.trim();
    if (name.isNotEmpty && name.toLowerCase() != 'officer') return name;
    final userId = widget.item.userId.trim();
    if (userId.isNotEmpty) return userId;
    return widget.item.siteName;
  }

  (Color, Color) get _avatarColors {
    final key = _displayName.isNotEmpty
        ? _displayName
        : widget.item.siteName;
    final idx = key.codeUnits.fold<int>(0, (a, b) => a + b) %
        _avatarPalette.length;
    return _avatarPalette[idx];
  }

  String get _firstLetter {
    final trimmed = _displayName.trim();
    if (trimmed.isEmpty) return '?';
    return trimmed[0].toUpperCase();
  }

  Future<void> _ensureTrailLoaded() async {
    // Live sessions show the current point from /activities/tracking/live.
    // Full trail is loaded only after the session is completed.
    if (widget.item.isLive) return;
    if (_trail != null || _trailLoading) return;
    setState(() {
      _trailLoading = true;
      _trailError = null;
    });
    try {
      final result = await AttendanceTrailLoader.load(widget.item);
      if (!mounted) return;
      setState(() {
        _trail = result.trail;
        _events = result.events;
        _checkInLat = result.checkInLat;
        _checkInLng = result.checkInLng;
        _checkOutLat = result.checkOutLat;
        _checkOutLng = result.checkOutLng;
        _trailLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _trailLoading = false;
        _trailError = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  void _openMapDetail() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LocationTrackingDetailPage(
          item: widget.item,
          initialTrail: _trail,
          initialEvents: _events.isEmpty ? null : _events,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final isMine = widget.isMine;
    final title = _displayName;
    final roleText = item.userRole.isNotEmpty ? item.userRole : item.role;
    final subtitle = isMine
        ? (item.displayTitle.isNotEmpty ? item.displayTitle : roleText)
        : roleText;
    final colors = _avatarColors;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: _expanded ? const Color(0xFFCBD5E1) : const Color(0xFFE2E8F0),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: false,
          onExpansionChanged: (v) {
            setState(() => _expanded = v);
            if (v) unawaited(_ensureTrailLoaded());
          },
          tilePadding: const EdgeInsets.fromLTRB(12, 4, 10, 4),
          childrenPadding: EdgeInsets.zero,
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          trailing: Icon(
            _expanded
                ? Icons.keyboard_arrow_up_rounded
                : Icons.keyboard_arrow_down_rounded,
            color: const Color(0xFF94A3B8),
          ),
          title: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: colors.$1,
                child: Text(
                  _firstLetter,
                  style: GoogleFonts.outfit(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.$2,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.outfit(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        if (isMine) ...[
                          const SizedBox(width: 6),
                          _StatusPill(
                            label: 'You',
                            bg: const Color(0xFFEFF6FF),
                            fg: const Color(0xFF2563EB),
                          ),
                        ],
                        if (item.isLive) ...[
                          const SizedBox(width: 6),
                          _StatusPill(
                            label: 'Live',
                            bg: const Color(0xFFECFDF5),
                            fg: const Color(0xFF059669),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.outfit(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          children: [
            Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                color: Color(0xFFF8FAFC),
                border: Border(
                  top: BorderSide(color: Color(0xFFE2E8F0)),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.displayTitle,
                    style: GoogleFonts.outfit(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (_trailLoading && _trail == null)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 18),
                      child: Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.2),
                        ),
                      ),
                    )
                  else ...[
                    if (_trailError != null && _trail == null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          _trailError!,
                          style: GoogleFonts.outfit(
                            fontSize: 12,
                            color: const Color(0xFFDC2626),
                          ),
                        ),
                      ),
                    _CheckTrack(
                      checkInAt: item.checkInAt,
                      checkOutAt: item.checkOutAt,
                      isLive: item.isLive || item.isOpenVisit,
                      // Trail CHECKIN/CHECKOUT GPS first (same source as map detail).
                      checkInLat: _checkInLat ??
                          item.checkInLatitude ??
                          item.currentLatitude,
                      checkInLng: _checkInLng ??
                          item.checkInLongitude ??
                          item.currentLongitude,
                      checkOutLat: _checkOutLat ??
                          item.checkOutLatitude ??
                          item.lastLatitude,
                      checkOutLng: _checkOutLng ??
                          item.checkOutLongitude ??
                          item.lastLongitude,
                      checkInBattery: item.checkInBatteryPercent,
                      checkOutBattery: item.checkOutBatteryPercent,
                      lastBattery: item.lastBatteryPercent,
                    ),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _trailLoading ? null : _openMapDetail,
                      icon: const Icon(Icons.map_outlined, size: 18),
                      label: Text(
                        'View on map',
                        style: GoogleFonts.outfit(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF0F172A),
                        side: const BorderSide(color: Color(0xFFCBD5E1)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final String label;
  final Color bg;
  final Color fg;

  const _StatusPill({
    required this.label,
    required this.bg,
    required this.fg,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: GoogleFonts.outfit(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

class _CheckTrack extends StatelessWidget {
  final DateTime? checkInAt;
  final DateTime? checkOutAt;
  final bool isLive;
  final double? checkInLat;
  final double? checkInLng;
  final double? checkOutLat;
  final double? checkOutLng;
  final int? checkInBattery;
  final int? checkOutBattery;
  final int? lastBattery;

  const _CheckTrack({
    required this.checkInAt,
    required this.checkOutAt,
    required this.isLive,
    this.checkInLat,
    this.checkInLng,
    this.checkOutLat,
    this.checkOutLng,
    this.checkInBattery,
    this.checkOutBattery,
    this.lastBattery,
  });

  @override
  Widget build(BuildContext context) {
    final hasOut = checkOutAt != null;
    // Address must reflect GPS of the event only (no fallback to default site coords/name).
    final inLat = checkInLat;
    final inLng = checkInLng;
    final outLat = checkOutLat;
    final outLng = checkOutLng;
    return Column(
      children: [
        _TrackStep(
          label: 'Check in',
          time: Fmt.stamp(checkInAt),
          color: const Color(0xFF059669),
          isFirst: true,
          isLast: false,
          lineActive: true,
          batteryPercent: checkInBattery,
          address: _addressBlock(
            lat: inLat,
            lng: inLng,
            emptyText: '—',
          ),
        ),
        _TrackStep(
          label: hasOut ? 'Check out' : (isLive ? 'On field' : 'Check out'),
          time: hasOut
              ? Fmt.stamp(checkOutAt)
              : (isLive ? 'In progress' : '—'),
          color: hasOut
              ? const Color(0xFFDC2626)
              : (isLive ? const Color(0xFFF59E0B) : const Color(0xFF94A3B8)),
          isFirst: false,
          isLast: true,
          lineActive: false,
          batteryPercent: hasOut ? checkOutBattery : lastBattery,
          address: _addressBlock(
            lat: outLat,
            lng: outLng,
            emptyText: hasOut || isLive ? '—' : 'No checkout yet',
          ),
        ),
      ],
    );
  }

  Widget _addressBlock({
    required double? lat,
    required double? lng,
    required String emptyText,
  }) {
    if (lat != null && lng != null && lat != 0 && lng != 0) {
      return GeoAddressText(
        latitude: lat,
        longitude: lng,
        // Live GPS path — do not snap to registered office/site labels.
        liveGps: true,
        showCoordinatesFallback: true,
        maxLines: 2,
        style: GoogleFonts.outfit(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: const Color(0xFF64748B),
          height: 1.35,
        ),
      );
    }
    return Text(
      emptyText,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: GoogleFonts.outfit(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: const Color(0xFF64748B),
        height: 1.35,
      ),
    );
  }
}

class _TrackStep extends StatelessWidget {
  final String label;
  final String time;
  final Color color;
  final bool isFirst;
  final bool isLast;
  final bool lineActive;
  final Widget address;
  final int? batteryPercent;

  const _TrackStep({
    required this.label,
    required this.time,
    required this.color,
    required this.isFirst,
    required this.isLast,
    required this.lineActive,
    required this.address,
    this.batteryPercent,
  });

  @override
  Widget build(BuildContext context) {
    final batteryColor = batteryPercent == null
        ? const Color(0xFF94A3B8)
        : batteryPercent! >= 50
            ? const Color(0xFF059669)
            : batteryPercent! >= 20
                ? const Color(0xFFD97706)
                : const Color(0xFFDC2626);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 22,
            child: Column(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  margin: const EdgeInsets.only(top: 3),
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: color.withValues(alpha: 0.35),
                        blurRadius: 4,
                      ),
                    ],
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: lineActive
                          ? const Color(0xFF86EFAC)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        label,
                        style: GoogleFonts.outfit(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        time,
                        style: GoogleFonts.outfit(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                  if (batteryPercent != null) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          Icons.battery_std_rounded,
                          size: 14,
                          color: batteryColor,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '$batteryPercent%',
                          style: GoogleFonts.outfit(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: batteryColor,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 4),
                  address,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
