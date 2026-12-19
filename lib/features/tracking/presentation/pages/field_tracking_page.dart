import 'dart:async';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../../injection_container.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/services/location_tracking_service.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../../activities/data/datasources/activities_remote_datasource.dart';
import '../../../activities/data/models/site_activity_item_model.dart';
import '../../../activities/presentation/pages/activity_execution_page.dart';
import '../../core/config/tracking_config.dart';
import '../../core/utils/geo.dart';
import '../../core/widgets/google_route_map.dart';
import '../../data/models/place.dart';
import '../../services/tracking_controller.dart';
import '../widgets/activity_picker_bottom_sheet.dart';
import '../widgets/gps_guard_dialog.dart';
import 'location_tracking_page.dart';

/// Dedicated Field Tracking & Site Attendance Page.
/// Opens when the user checks in or taps "Open Live Radar & Site Clock".
class FieldTrackingPage extends StatefulWidget {
  const FieldTrackingPage({super.key});

  @override
  State<FieldTrackingPage> createState() => _FieldTrackingPageState();
}

class _FieldTrackingPageState extends State<FieldTrackingPage> {
  late final AppController _controller;
  List<SiteActivityItemModel> _activities = [];
  SiteActivityItemModel? _selectedActivity;
  bool _loadingActivities = true;
  bool _isCompleting = false;

  @override
  void initState() {
    super.initState();
    _controller = sl<AppController>();
    _loadActivities();
  }

  Future<void> _loadActivities() async {
    setState(() {
      _loadingActivities = true;
    });
    try {
      final res = await ActivitiesRemoteDataSourceImpl().getActivities(
        view: 'mine',
        limit: 100,
      );
      if (!mounted) return;
      setState(() {
        _activities = res.items;
        _loadingActivities = false;
        if (_selectedActivity == null ||
            !_activities.any((a) => a.id == _selectedActivity!.id)) {
          final openList =
              _activities.where((a) => !a.isCompleted && a.status.toUpperCase() != 'COMPLETED');
          _selectedActivity = openList.isNotEmpty
              ? openList.first
              : (_activities.isNotEmpty ? _activities.first : null);
        } else {
          _selectedActivity = _activities.firstWhere((a) => a.id == _selectedActivity!.id);
        }
      });
      if (_selectedActivity != null) {
        _checkSelectedActivityStatus();
        if (!LocationTrackingService.instance.isTracking ||
            LocationTrackingService.instance.activeActivityId != _selectedActivity!.id) {
          LocationTrackingService.instance.startTracking(
            activityId: _selectedActivity!.id,
            siteName: _selectedActivity!.siteName,
          );
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingActivities = false;
      });
    }
  }

  Future<void> _checkSelectedActivityStatus() async {
    final activity = _selectedActivity;
    if (activity == null) return;
    try {
      final detail = await ActivitiesRemoteDataSourceImpl().getActivityDetail(activity.id);
      if (!mounted || _selectedActivity?.id != activity.id) return;
      if (detail.isCompleted) {
        setState(() {
          _selectedActivity = _selectedActivity!.copyWith(
            status: 'COMPLETED',
            statusLabel: 'Completed',
            completedAt: detail.completedAt ?? DateTime.now().toIso8601String(),
          );
          final idx = _activities.indexWhere((a) => a.id == activity.id);
          if (idx != -1) {
            _activities[idx] = _selectedActivity!;
          }
        });
      }
    } catch (_) {}
  }

  void _onActivitySelected(SiteActivityItemModel act) {
    setState(() => _selectedActivity = act);
    _checkSelectedActivityStatus();
    if (!LocationTrackingService.instance.isTracking ||
        LocationTrackingService.instance.activeActivityId != act.id) {
      LocationTrackingService.instance.startTracking(
        activityId: act.id,
        siteName: act.siteName,
      );
    }
  }

  Future<void> _handleCompleteVisit() async {
    final activity = _selectedActivity;
    if (activity == null) {
      AppSnackBar.error(context, message: 'Please select an activity visit to complete.');
      return;
    }
    if (activity.status.toUpperCase() == 'COMPLETED') {
      AppSnackBar.info(context, message: 'This activity visit has already been completed.');
      return;
    }

    final allowed = await ensureDutyPermissionsForApi(
      context,
      actionLabel: 'complete this visit',
      requireAlways: false,
      requireNotifications: false,
    );
    if (!allowed || !mounted) return;

    setState(() => _isCompleting = true);
    try {
      final loc = await LocationService.getCurrentLocation();
      final now = DateTime.now();
      final visitDate =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

      await ActivitiesRemoteDataSourceImpl().completeActivity(
        activityId: activity.id,
        visitDate: visitDate,
        clientMet: true,
        note: 'Completed via App',
        geo: loc,
      );

      if (mounted) {
        AppSnackBar.success(
          context,
          title: 'Visit Completed',
          message: 'Site visit for ${activity.siteName} (${activity.code}) completed successfully!',
        );
        await _loadActivities();
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          error: e,
          title: 'Could Not Complete Visit',
        );
      }
    } finally {
      if (mounted) setState(() => _isCompleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final office = _controller.office ?? OfficeConfig.fromMap(AppConfig.office.toMap());
        final sites = _controller.sites.isNotEmpty
            ? _controller.sites
            : AppConfig.sites.map((s) => Site.fromMap(s.toMap())).toList();
        final isLive = _controller.isTrackingLive;
        final attendance = _controller.attendance;

        return Scaffold(
          backgroundColor: const Color(0xFFF8FAFC),
          appBar: AppBar(
            backgroundColor: Colors.white,
            elevation: 0,
            surfaceTintColor: Colors.transparent,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: Color(0xFF0F172A)),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Live Field Tracking',
                  style: GoogleFonts.outfit(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF0F172A),
                  ),
                ),
                Text(
                  isLive ? 'Background GPS is actively streaming' : 'Tracking paused',
                  style: GoogleFonts.outfit(
                    fontSize: 11,
                    color: isLive ? const Color(0xFF059669) : const Color(0xFF64748B),
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh_rounded, size: 20, color: Color(0xFF334155)),
                tooltip: 'Refresh Activities',
                onPressed: _loadingActivities ? null : _loadActivities,
              ),
              IconButton(
                icon: const Icon(Icons.history_rounded, size: 20, color: Color(0xFF334155)),
                tooltip: 'Session History',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const LocationTrackingPage()),
                ),
              ),
              const SizedBox(width: 4),
              // GPS Accuracy Pill
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.gps_fixed_rounded, size: 12, color: Color(0xFF0284C7)),
                    const SizedBox(width: 4),
                    Text(
                      _controller.position != null ? '±${_controller.accuracy.round()}m' : 'GPS Ready',
                      style: GoogleFonts.outfit(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF334155),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Live Status Badge
              Container(
                margin: const EdgeInsets.only(right: 14),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: isLive ? const Color(0xFFECFDF5) : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isLive ? const Color(0xFFA7F3D0) : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: isLive ? const Color(0xFF10B981) : const Color(0xFF64748B),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      isLive ? 'LIVE' : 'OFFLINE',
                      style: GoogleFonts.outfit(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: isLive ? const Color(0xFF059669) : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 720;

              final siteClockSection = _DedicatedSiteClockCard(
                controller: _controller,
                activities: _activities,
                selectedActivity: _selectedActivity,
                isLoading: _loadingActivities,
                isCompleting: _isCompleting,
                onActivitySelected: _onActivitySelected,
                onCompleteVisit: _handleCompleteVisit,
                onRefreshActivities: _loadActivities,
              );

              final mapSection = _DedicatedLiveMapCard(
                office: office,
                sites: sites,
                currentPosition: _controller.position,
                accuracy: _controller.accuracy,
                activeSiteId: _selectedActivity?.siteId,
                isLive: isLive,
              );

              final statsRow = _DutyStatsRow(
                attendance: attendance,
                controller: _controller,
                onCheckOut: () => _handleOfficeCheckOut(),
              );

              if (isWide) {
                return ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    statsRow,
                    const SizedBox(height: 16),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 5, child: siteClockSection),
                        const SizedBox(width: 16),
                        Expanded(flex: 5, child: mapSection),
                      ],
                    ),
                  ],
                );
              }

              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  statsRow,
                  const SizedBox(height: 14),
                  siteClockSection,
                  const SizedBox(height: 14),
                  mapSection,
                  const SizedBox(height: 24),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _handleOfficeCheckOut() async {
    final hasGps = await ensureDutyPermissionsForApi(
      context,
      actionLabel: 'check out',
      requireMobile: _controller.isMobile,
      requireAlways: false,
      requireNotifications: false,
    );
    if (!hasGps || !mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('End Field Duty?', style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
        content: Text(
          'This will stop background tracking and record your departure time.',
          style: GoogleFonts.outfit(fontSize: 13.5, color: const Color(0xFF475569)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel', style: GoogleFonts.outfit(color: const Color(0xFF64748B))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Check Out', style: GoogleFonts.outfit(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        if (_controller.isMobile &&
            !(await Geolocator.isLocationServiceEnabled())) {
          throw Exception(
            'Location services are disabled on your device. Please turn on GPS.',
          );
        }
        await LocationService.getCurrentLocation();
        await LocationTrackingService.instance
            .ensureAllPendingPingsSyncedForCheckout();
        await _controller.officeCheckOut();
        await LocationTrackingService.instance.stopTracking();
        if (mounted) {
          Navigator.of(context).pop();
        }
      } catch (e) {
        if (mounted) {
          await showDutyActionErrorDialog(
            context,
            title: 'Check-Out Failed',
            error: e,
            actionLabel: 'check out',
          );
        }
      }
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Duty Stats Row (Live Stopwatch + GPS Status + Check Out Option)
// ─────────────────────────────────────────────────────────────────────────────

class _DutyStatsRow extends StatelessWidget {
  final dynamic attendance;
  final AppController controller;
  final VoidCallback onCheckOut;

  const _DutyStatsRow({
    required this.attendance,
    required this.controller,
    required this.onCheckOut,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x060F172A),
            blurRadius: 14,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.timer_outlined, color: Color(0xFF2563EB), size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'DUTY DURATION',
                  style: GoogleFonts.outfit(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: const Color(0xFF64748B),
                  ),
                ),
                if (attendance != null)
                  _DedicatedLiveClockWidget(
                    startAt: attendance.checkInAt,
                    endAt: attendance.checkOutAt,
                    fontSize: 20,
                    color: const Color(0xFF0F172A),
                  )
                else
                  Text(
                    '00:00:00',
                    style: GoogleFonts.outfit(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF0F172A),
                    ),
                  ),
              ],
            ),
          ),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFEF4444),
              side: const BorderSide(color: Color(0xFFFCA5A5)),
              backgroundColor: const Color(0xFFFEF2F2),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            onPressed: onCheckOut,
            icon: const Icon(Icons.logout_rounded, size: 16),
            label: Text(
              'End Duty',
              style: GoogleFonts.outfit(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Dedicated Site Visit & Complete Action Card
// ─────────────────────────────────────────────────────────────────────────────

class _DedicatedSiteClockCard extends StatelessWidget {
  final AppController controller;
  final List<SiteActivityItemModel> activities;
  final SiteActivityItemModel? selectedActivity;
  final bool isLoading;
  final bool isCompleting;
  final ValueChanged<SiteActivityItemModel> onActivitySelected;
  final VoidCallback onCompleteVisit;
  final VoidCallback onRefreshActivities;

  const _DedicatedSiteClockCard({
    required this.controller,
    required this.activities,
    required this.selectedActivity,
    required this.isLoading,
    required this.isCompleting,
    required this.onActivitySelected,
    required this.onCompleteVisit,
    required this.onRefreshActivities,
  });

  @override
  Widget build(BuildContext context) {
    final activity = selectedActivity;
    final isCompleted = activity != null &&
        (activity.isCompleted || activity.status.toUpperCase() == 'COMPLETED');

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: const Color(0xFFE2E8F0),
          width: 1.2,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 18,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.business_rounded, size: 16, color: Color(0xFF2563EB)),
              ),
              const SizedBox(width: 10),
              Text(
                'GOVERNANCE SITE VISIT',
                style: GoogleFonts.outfit(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                  color: const Color(0xFF1E293B),
                ),
              ),
              const Spacer(),
              if (activity != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: isCompleted ? const Color(0xFFECFDF5) : const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isCompleted ? const Color(0xFFA7F3D0) : const Color(0xFFDBEAFE),
                    ),
                  ),
                  child: Text(
                    isCompleted ? 'COMPLETED' : activity.statusLabel.toUpperCase(),
                    style: GoogleFonts.outfit(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: isCompleted ? const Color(0xFF059669) : const Color(0xFF2563EB),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),

          // ── Real Activity Selector Tile ────────────────────────────────────
          _SiteSelectorTile(
            activity: activity,
            isLoading: isLoading,
            onTap: () => _showActivityPickerSheet(
              context,
              activities: activities,
              currentActivity: activity,
              onSelect: onActivitySelected,
            ),
          ),

          const SizedBox(height: 14),

          // ── Complete Action Button (Disabled if Completed) ─────────────────
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: isCompleted
                    ? const Color(0xFFE2E8F0)
                    : const Color(0xFF16A34A),
                foregroundColor: isCompleted
                    ? const Color(0xFF64748B)
                    : Colors.white,
                disabledBackgroundColor: const Color(0xFFE2E8F0),
                disabledForegroundColor: const Color(0xFF64748B),
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: (isCompleting || activity == null || isCompleted)
                  ? null
                  : onCompleteVisit,
              icon: isCompleting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : Icon(
                      isCompleted ? Icons.check_circle_rounded : Icons.task_alt_rounded,
                      size: 20,
                      color: isCompleted ? const Color(0xFF059669) : Colors.white,
                    ),
              label: Text(
                isCompleting
                    ? 'Completing Site Visit...'
                    : (isCompleted ? 'Site Visit Completed' : 'Complete Site Visit'),
                style: GoogleFonts.outfit(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: isCompleted ? const Color(0xFF475569) : Colors.white,
                ),
              ),
            ),
          ),
          if (isCompleted) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF2563EB),
                  side: const BorderSide(color: Color(0xFF93C5FD)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ActivityExecutionPage(
                        activityId: activity.id,
                        siteName: activity.siteName,
                      ),
                    ),
                  ).then((_) => onRefreshActivities());
                },
                icon: const Icon(Icons.description_outlined, size: 18),
                label: Text(
                  'View Activity Details & MOM →',
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _showActivityPickerSheet(
    BuildContext context, {
    required List<SiteActivityItemModel> activities,
    required SiteActivityItemModel? currentActivity,
    required ValueChanged<SiteActivityItemModel> onSelect,
  }) async {
    final chosen = await ActivityPickerBottomSheet.show(
      context,
      title: 'Select Governance Activity',
      subtitle:
          'Choose your destination site visit to perform GPS inspection and complete visit.',
      activities: activities,
      selectedActivity: currentActivity,
      allowCompletedSelection: false,
      themeColor: const Color(0xFF2563EB),
    );
    if (chosen != null) {
      onSelect(chosen);
    }
  }
}

class _SiteSelectorTile extends StatelessWidget {
  final SiteActivityItemModel? activity;
  final bool isLoading;
  final VoidCallback onTap;

  const _SiteSelectorTile({
    required this.activity,
    required this.isLoading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isCompleted = activity != null && activity!.status.toUpperCase() == 'COMPLETED';

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: const Color(0xFFE2E8F0),
            width: 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: isCompleted ? const Color(0xFFECFDF5) : const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                isCompleted ? Icons.check_circle_rounded : Icons.apartment_rounded,
                color: isCompleted ? const Color(0xFF059669) : const Color(0xFF2563EB),
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    activity != null
                        ? '${activity!.siteName} — ${activity!.title}'
                        : (isLoading ? 'Loading activities...' : 'Select Target Site & Activity'),
                    style: GoogleFonts.outfit(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF0F172A),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    activity != null
                        ? '${activity!.code} · ${activity!.roleLabel} (${activity!.statusLabel})'
                        : 'Tap to pick an assigned governance visit',
                    style: GoogleFonts.outfit(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF64748B),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFCBD5E1)),
                boxShadow: const [
                  BoxShadow(color: Color(0x08000000), blurRadius: 4, offset: Offset(0, 1)),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Select',
                    style: GoogleFonts.outfit(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(width: 3),
                  const Icon(Icons.unfold_more_rounded, size: 14, color: Color(0xFF64748B)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Dedicated Live Map Card
// ─────────────────────────────────────────────────────────────────────────────

class _DedicatedLiveMapCard extends StatefulWidget {
  final OfficeConfig office;
  final List<Site> sites;
  final GeoPoint? currentPosition;
  final double accuracy;
  final String? activeSiteId;
  final bool isLive;

  const _DedicatedLiveMapCard({
    required this.office,
    required this.sites,
    required this.currentPosition,
    required this.accuracy,
    required this.activeSiteId,
    required this.isLive,
  });

  @override
  State<_DedicatedLiveMapCard> createState() => _DedicatedLiveMapCardState();
}

class _DedicatedLiveMapCardState extends State<_DedicatedLiveMapCard> {
  bool _expanded = true;
  List<Map<String, dynamic>> _liveOfficers = [];
  bool _isLoadingLive = false;
  LatLng? _focusedPosition;
  String? _selectedOfficerId;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _loadLiveOfficers();
    // Slower poll — this page can sit open while user is idle on the map.
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 90),
      (_) => _loadLiveOfficers(silent: true),
    );
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadLiveOfficers({bool silent = false}) async {
    if (!silent) setState(() => _isLoadingLive = true);
    try {
      final items = await ActivitiesRemoteDataSourceImpl().getLiveTracking(
        activeOnly: false,
        limit: 200,
      );
      if (mounted) {
        setState(() {
          _liveOfficers = items;
          _isLoadingLive = false;
        });
      }
    } catch (e) {
      developer.log('Live tracking fetch failed: $e');
      if (mounted) setState(() => _isLoadingLive = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeCount = _liveOfficers.where((e) => e['trackingActive'] == true).length;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 1.2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 18,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
            child: Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.radar_rounded,
                        size: 16,
                        color: Color(0xFF10B981),
                      ),
                    ),
                    if (activeCount > 0)
                      Positioned(
                        right: -1,
                        top: -1,
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 1.2),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 8),
                Text(
                  'LIVE FIELD RADAR',
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: const Color(0xFF1E293B),
                  ),
                ),
                if (_liveOfficers.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: activeCount > 0
                          ? const Color(0xFFDCFCE7)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: activeCount > 0
                            ? const Color(0xFF86EFAC)
                            : const Color(0xFFCBD5E1),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: activeCount > 0
                                ? const Color(0xFF16A34A)
                                : const Color(0xFF94A3B8),
                          ),
                        ),
                        const SizedBox(width: 3.5),
                        Text(
                          '$activeCount Active',
                          style: GoogleFonts.outfit(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: activeCount > 0
                                ? const Color(0xFF166534)
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const Spacer(),
                IconButton(
                  icon: _isLoadingLive
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: Color(0xFF10B981),
                          ),
                        )
                      : const Icon(
                          Icons.refresh_rounded,
                          size: 18,
                          color: Color(0xFF64748B),
                        ),
                  tooltip: 'Refresh Live Radar',
                  onPressed: _isLoadingLive ? null : () => _loadLiveOfficers(),
                ),
                IconButton(
                  icon: Icon(
                    _expanded ? Icons.unfold_less_rounded : Icons.unfold_more_rounded,
                    size: 20,
                    color: const Color(0xFF64748B),
                  ),
                  tooltip: _expanded ? 'Collapse Map' : 'Expand Map',
                  onPressed: () => setState(() => _expanded = !_expanded),
                ),
              ],
            ),
          ),
          ClipRRect(
            borderRadius: BorderRadius.vertical(
              bottom: Radius.circular(_expanded && _liveOfficers.isNotEmpty ? 0 : 21),
            ),
            child: SizedBox(
              height: _expanded ? 340 : 230,
              width: double.infinity,
              child: GoogleRouteMap(
                office: widget.office,
                sites: widget.sites,
                current: widget.currentPosition,
                accuracy: widget.accuracy,
                route: const [], // No criss-crossing lines!
                liveOfficers: _liveOfficers,
                focusPosition: _focusedPosition,
                activeSiteId: widget.activeSiteId,
                height: _expanded ? 340 : 230,
                radius: 0,
              ),
            ),
          ),
          if (_expanded && _liveOfficers.isNotEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              decoration: const BoxDecoration(
                color: Color(0xFFF8FAFC),
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(21)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 2, bottom: 6),
                    child: Row(
                      children: [
                        Text(
                          'FIELD OFFICERS (${_liveOfficers.length})',
                          style: GoogleFonts.outfit(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: const Color(0xFF64748B),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          'Tap to focus on map',
                          style: GoogleFonts.outfit(
                            fontSize: 9.5,
                            color: const Color(0xFF94A3B8),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 52,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _liveOfficers.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (context, idx) {
                        final item = _liveOfficers[idx];
                        final id = item['activityId']?.toString() ??
                            item['userId']?.toString() ??
                            '$idx';
                        final isSelected = _selectedOfficerId == id;
                        final isActive = item['trackingActive'] == true;
                        final name = item['userName'] as String? ?? 'Officer';
                        final role = item['userRole'] as String? ??
                            item['role'] as String? ??
                            item['title'] as String? ??
                            '';
                        final site = item['siteName'] as String? ?? '';
                        final lat = (item['lastLatitude'] as num?)?.toDouble();
                        final lng = (item['lastLongitude'] as num?)?.toDouble();

                        return InkWell(
                          onTap: () {
                            if (lat != null && lng != null && lat != 0.0 && lng != 0.0) {
                              setState(() {
                                _selectedOfficerId = id;
                                _focusedPosition = LatLng(lat, lng);
                              });
                            }
                          },
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: isSelected ? const Color(0xFFEFF6FF) : Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSelected
                                    ? const Color(0xFF3B82F6)
                                    : const Color(0xFFE2E8F0),
                                width: isSelected ? 1.5 : 1,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x06000000),
                                  blurRadius: 3,
                                  offset: Offset(0, 1),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircleAvatar(
                                  radius: 14,
                                  backgroundColor: isActive
                                      ? const Color(0xFFDCFCE7)
                                      : const Color(0xFFF1F5F9),
                                  child: Text(
                                    name.isNotEmpty ? name[0].toUpperCase() : 'O',
                                    style: GoogleFonts.outfit(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: isActive
                                          ? const Color(0xFF16A34A)
                                          : const Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          name,
                                          style: GoogleFonts.outfit(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: const Color(0xFF0F172A),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Container(
                                          width: 5,
                                          height: 5,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: isActive
                                                ? const Color(0xFF10B981)
                                                : const Color(0xFFCBD5E1),
                                          ),
                                        ),
                                      ],
                                    ),
                                    Text(
                                      site.isNotEmpty ? '$site · $role' : role,
                                      style: GoogleFonts.outfit(
                                        fontSize: 10,
                                        color: const Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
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

// ─────────────────────────────────────────────────────────────────────────────
// Sub-widgets
// ─────────────────────────────────────────────────────────────────────────────

class _DedicatedLiveClockWidget extends StatefulWidget {
  final DateTime startAt;
  final DateTime? endAt;
  final double fontSize;
  final Color color;

  const _DedicatedLiveClockWidget({
    required this.startAt,
    this.endAt,
    this.fontSize = 24,
    this.color = const Color(0xFF0F172A),
  });

  @override
  State<_DedicatedLiveClockWidget> createState() => _DedicatedLiveClockWidgetState();
}

class _DedicatedLiveClockWidgetState extends State<_DedicatedLiveClockWidget> {
  @override
  Widget build(BuildContext context) {
    final now = widget.endAt ?? DateTime.now();
    final diff = now.difference(widget.startAt);
    final duration = diff.isNegative ? Duration.zero : diff;

    final hours = duration.inHours.toString().padLeft(2, '0');
    final minutes = (duration.inMinutes % 60).toString().padLeft(2, '0');
    final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');

    return Text(
      '$hours:$minutes:$seconds',
      style: GoogleFonts.outfit(
        fontSize: widget.fontSize,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
        color: widget.color,
      ),
    );
  }
}
