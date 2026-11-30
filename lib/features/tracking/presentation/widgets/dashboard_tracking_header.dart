import 'dart:async';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../injection_container.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/services/location_tracking_service.dart';
import '../../../../core/storage/hive_storage.dart';
import '../../../../core/storage/storage_keys.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../../activities/data/datasources/activities_remote_datasource.dart';
import '../../../activities/data/models/site_activity_item_model.dart';
import '../../../attendance/data/datasources/attendance_remote_datasource.dart';
import '../../core/utils/formatters.dart';
import '../../services/tracking_controller.dart';
import '../pages/field_tracking_page.dart';
import '../pages/tracking_session_history_page.dart';
import 'activity_picker_bottom_sheet.dart';

/// Clean & Compact Attendance Duty Card for Dashboard Header.
/// When user checks in for duty, it starts tracking and opens the dedicated FieldTrackingPage.
class DashboardTrackingHeader extends StatefulWidget {
  const DashboardTrackingHeader({super.key});

  @override
  State<DashboardTrackingHeader> createState() =>
      _DashboardTrackingHeaderState();
}

class _DashboardTrackingHeaderState extends State<DashboardTrackingHeader> {
  late final AppController _controller;
  StreamSubscription? _trackingSub;
  bool _isServerCheckedIn = false;
  String? _serverCheckedInActivityId;
  bool _isLoadingServerStatus = true;

  @override
  void initState() {
    super.initState();
    _controller = sl<AppController>();
    if (_controller.booting) {
      _controller.bootstrap();
    } else if (_controller.position == null &&
        _controller.hasLocationPermission) {
      _controller.refreshCurrentPosition(silent: true);
    }
    _trackingSub = LocationTrackingService.instance.statusStream.listen((_) {
      if (mounted) setState(() {});
    });
    _checkServerAttendanceStatus();
  }

  bool _isMapActive(Map<String, dynamic> item) {
    // 1. Direct status and tracking flags
    final status = item['status']?.toString().toUpperCase();
    final active = item['active'];
    final trackingActive = item['trackingActive'];
    final type = item['type']?.toString().toLowerCase();
    final checkOutAt = item['checkOutAt'];

    if (active == true || trackingActive == true || status == 'ACTIVE') {
      return true;
    }
    if (type == 'checkin' && (checkOutAt == null || checkOutAt.toString().isEmpty)) {
      return true;
    }

    // 2. Inner tracking object
    final tracking = item['tracking'];
    if (tracking is Map && tracking['active'] == true) {
      return true;
    }

    // 3. Inner activity object
    final activity = item['activity'];
    if (activity is Map) {
      final actStatus = activity['status']?.toString().toUpperCase();
      final actGeo = activity['geo'];
      if (actGeo is Map) {
        final actTracking = actGeo['tracking'];
        if (actTracking is Map && actTracking['active'] == true) {
          return true;
        }
        if (actGeo['checkInAt'] != null && actGeo['checkOutAt'] == null) {
          return true;
        }
      }
      if (actStatus == 'ACTIVE' || actStatus == 'ON SITE' || actStatus == 'IN_PROGRESS') {
        return true;
      }
    }
    return false;
  }

  String? _extractActivityId(Map<String, dynamic> item) {
    return item['activityId']?.toString() ??
        (item['activity'] is Map ? item['activity']['id']?.toString() : null) ??
        item['id']?.toString();
  }

  String? _extractSiteName(Map<String, dynamic> item) {
    return (item['site'] is Map ? item['site']['name']?.toString() : null) ??
        (item['activity'] is Map ? item['activity']['siteName']?.toString() : null) ??
        item['siteName']?.toString();
  }

  String? _extractCheckInAt(Map<String, dynamic> item) {
    return item['checkInAt']?.toString() ??
        (item['tracking'] is Map ? item['tracking']['startedAt']?.toString() : null) ??
        (item['activity'] is Map && item['activity']['geo'] is Map
            ? item['activity']['geo']['checkInAt']?.toString()
            : null);
  }

  Future<void> _checkServerAttendanceStatus() async {
    try {
      // 1. Check local persistent store to immediately show initial state
      final storedCheckedIn =
          HiveStorage.get<bool>(StorageKeys.isDutyCheckedIn) ?? false;
      final savedActivityId =
          LocationTrackingService.instance.activeActivityId ??
              HiveStorage.getString(StorageKeys.activeTrackingActivityId);

      if (storedCheckedIn ||
          (savedActivityId != null && savedActivityId.isNotEmpty)) {
        if (mounted) {
          setState(() {
            _isServerCheckedIn = true;
            _serverCheckedInActivityId = savedActivityId;
          });
        }
      }

      // 2. Fetch server tracking activities (server is authoritative truth for active vs inactive)
      try {
        final activeList = await ActivitiesRemoteDataSourceImpl().getMyTracking(activeOnly: false);
        Map<String, dynamic>? activeSession;
        for (final item in activeList) {
          if (_isMapActive(item)) {
            activeSession = item;
            break;
          }
        }

        if (activeSession != null) {
          // Server confirms user is ACTIVE: show Check Out!
          final actId = _extractActivityId(activeSession) ?? savedActivityId;
          final siteName = _extractSiteName(activeSession);
          final checkInAt = _extractCheckInAt(activeSession);

          await HiveStorage.put(StorageKeys.isDutyCheckedIn, true);
          if (actId != null && actId.isNotEmpty) {
            await HiveStorage.put(StorageKeys.activeTrackingActivityId, actId);
          }
          if (checkInAt != null && checkInAt.isNotEmpty) {
            await HiveStorage.put(StorageKeys.activeTrackingStartTime, checkInAt);
          }

          if (!LocationTrackingService.instance.isTracking && actId != null) {
            final loc = await LocationService.getCurrentLocation();
            await LocationTrackingService.instance.startTracking(
              activityId: actId,
              siteName: siteName ?? 'Field Duty',
              initialLocation: loc,
            );
          }

          if (mounted) {
            setState(() {
              _isServerCheckedIn = true;
              _serverCheckedInActivityId = actId;
            });
          }
          return;
        } else if (activeList.isNotEmpty || !storedCheckedIn) {
          // Server returned tracking data and NO active session found: show Check In!
          await HiveStorage.put(StorageKeys.isDutyCheckedIn, false);
          await HiveStorage.delete(StorageKeys.activeTrackingActivityId);
          await HiveStorage.delete(StorageKeys.activeTrackingStartTime);

          if (LocationTrackingService.instance.isTracking) {
            await LocationTrackingService.instance.stopTracking();
          }

          if (mounted) {
            setState(() {
              _isServerCheckedIn = false;
              _serverCheckedInActivityId = null;
            });
          }
          return;
        }
      } catch (e) {
        developer.log('Check server attendance notice: $e', name: 'Dashboard');
        // On network failure, retain local storage state gracefully
      }

      // 3. Check open activities to link default activity if user was checked in locally
      try {
        final res = await ActivitiesRemoteDataSourceImpl().getActivities(
          view: 'mine',
          limit: 20,
        );
        final openActivities = res.items
            .where((a) => a.status.toUpperCase() != 'COMPLETED')
            .toList();
        if (storedCheckedIn && openActivities.isNotEmpty) {
          _serverCheckedInActivityId ??= openActivities.first.id;
        }
      } catch (_) {}
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingServerStatus = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _trackingSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        if (_controller.booting) {
          return Container(
            height: 120,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Color(0xFF2563EB),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  'Initializing Field Tracking Engine...',
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          );
        }

        final isTrackingActive = LocationTrackingService.instance.isTracking;
        final isDutyStored =
            HiveStorage.get<bool>(StorageKeys.isDutyCheckedIn) ?? false;
        final isCheckedIn = _isServerCheckedIn ||
            isDutyStored ||
            isTrackingActive ||
            _controller.isCheckedIn;
        final isLive = isTrackingActive || _controller.isTrackingLive || isCheckedIn;
        final distanceToOffice = _controller.distanceToOffice;
        final insideOffice =
            distanceToOffice != null &&
            _controller.isInsideOffice(distanceToOffice);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Notice Banner if any
            if (_controller.notice != null) ...[
              _NoticePill(
                message: _controller.notice!,
                isError: false,
                onDismiss: _controller.dismissNotice,
              ),
              const SizedBox(height: 12),
            ],
            if (_controller.error != null) ...[
              _NoticePill(
                message: _controller.error!,
                isError: true,
                onDismiss: () => setState(() => _controller.error = null),
              ),
              const SizedBox(height: 12),
            ],

            // ── Clean Single Duty Attendance Card ─────────────────────
            _AttendanceDutyCard(
              controller: _controller,
              isCheckedIn: isCheckedIn,
              isLive: isLive,
              insideOffice: insideOffice,
              distanceToOffice: distanceToOffice,
              isLoading: _isLoadingServerStatus,
              onCheckIn: _handleOfficeCheckIn,
              onCheckOut: _handleOfficeCheckOut,
              onOpenTrackingPage: _openTrackingPage,
              onOpenHistory: _openHistoryPage,
            ),
          ],
        );
      },
    );
  }

  void _openTrackingPage() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const FieldTrackingPage()));
  }

  void _openHistoryPage() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const TrackingSessionHistoryPage()),
    );
  }

  Future<bool> _ensureLocationPermissionsForDuty() async {
    if (!_controller.isMobile) return true;

    // 1. Verify GPS service is enabled
    final isGpsEnabled = await Geolocator.isLocationServiceEnabled();
    if (!isGpsEnabled) {
      if (!mounted) return false;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.location_disabled_rounded, color: Color(0xFFEF4444), size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text('GPS Location Required', style: GoogleFonts.outfit(fontWeight: FontWeight.w700, fontSize: 16)),
              ),
            ],
          ),
          content: Text(
            'GPS location services are currently turned off. Please turn on GPS on your device to start field duty tracking.',
            style: GoogleFonts.outfit(fontSize: 13.5, color: const Color(0xFF475569)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel', style: GoogleFonts.outfit(color: const Color(0xFF64748B))),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () {
                Navigator.pop(ctx);
                Geolocator.openLocationSettings();
              },
              child: Text('Turn On GPS', style: GoogleFonts.outfit(fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      );
      return false;
    }

    // 2. Check location permission
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      if (!mounted) return false;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.security_rounded, color: Color(0xFFEF4444), size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Location Permission Needed', style: GoogleFonts.outfit(fontWeight: FontWeight.w700, fontSize: 16)),
              ),
            ],
          ),
          content: Text(
            'Location access is required to verify your field attendance and track visits. Please enable location permissions in Settings.',
            style: GoogleFonts.outfit(fontSize: 13.5, color: const Color(0xFF475569)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel', style: GoogleFonts.outfit(color: const Color(0xFF64748B))),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () {
                Navigator.pop(ctx);
                openAppSettings();
              },
              child: Text('Open Settings', style: GoogleFonts.outfit(fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      );
      return false;
    }

    // 3. Check for "Always Allow" background location
    if (permission != LocationPermission.always) {
      try {
        final bgStatus = await Permission.locationAlways.request();
        if (bgStatus.isGranted) return true;
      } catch (_) {}

      final rechecked = await Geolocator.checkPermission();
      if (rechecked == LocationPermission.always) return true;

      if (!mounted) return false;
      final continueAnyway = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.share_location_rounded, color: Color(0xFF2563EB), size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Always Allow Needed', style: GoogleFonts.outfit(fontWeight: FontWeight.w700, fontSize: 16)),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'To track your field duty route continuously even when your phone is locked or in your pocket, location access must be set to "Always Allow".',
                style: GoogleFonts.outfit(fontSize: 13.5, color: const Color(0xFF334155), height: 1.4),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFDBEAFE)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline_rounded, size: 16, color: Color(0xFF2563EB)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Settings → Location → Select "Always"',
                        style: GoogleFonts.outfit(fontSize: 12, fontWeight: FontWeight.w600, color: const Color(0xFF1E40AF)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Cancel', style: GoogleFonts.outfit(color: const Color(0xFF64748B))),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () {
                Navigator.pop(ctx, false);
                openAppSettings();
              },
              child: Text('Open Settings', style: GoogleFonts.outfit(fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      );

      return continueAnyway == true;
    }

    return true;
  }

  Future<void> _handleOfficeCheckIn() async {
    final hasPermission = await _ensureLocationPermissionsForDuty();
    if (!hasPermission) return;

    if (_controller.position == null && _controller.hasLocationPermission) {
      unawaited(_controller.refreshCurrentPosition(silent: true));
    }

    if (!mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _ConfirmDutyCheckInDialog(
        controller: _controller,
        onConfirm: (selectedActivity) async {
          final loc = await LocationService.getCurrentLocation();

          if (selectedActivity != null) {
            // Server attendance call: if this fails (e.g. 409 "Already checked in", stale GPS, etc.),
            // let it throw so tracking does NOT start and the user is shown the exact server error.
            await AttendanceRemoteDataSourceImpl().markAttendance(
              activityId: selectedActivity.id,
              type: 'checkin',
              latitude: loc.latitude,
              longitude: loc.longitude,
              accuracy: loc.accuracy,
              capturedAt: loc.capturedAt,
            );
          }

          await HiveStorage.put(StorageKeys.isDutyCheckedIn, true);
          if (selectedActivity != null) {
            await HiveStorage.put(
              StorageKeys.activeTrackingActivityId,
              selectedActivity.id,
            );
          }

          await LocationTrackingService.instance.startTracking(
            activityId: selectedActivity?.id ?? 'duty_tracking',
            siteName: selectedActivity?.siteName ?? 'Field Duty',
            initialLocation: loc,
          );

          if (!_controller.isCheckedIn) {
            try {
              await _controller.officeCheckIn();
            } catch (_) {}
          }

          if (mounted) {
            setState(() {
              _isServerCheckedIn = true;
              _serverCheckedInActivityId = selectedActivity?.id;
            });
          }
        },
      ),
    );

    if (confirmed == true && mounted) {
      setState(() {
        _isServerCheckedIn = true;
      });
      AppSnackBar.success(
        context,
        title: 'Checked In',
        message: 'Successfully checked in for duty. Location tracking started.',
      );
    }
  }

  Future<void> _handleOfficeCheckOut() async {
    if (_controller.hasActiveSiteVisit) {
      final active = _controller.activeSiteVisit;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            'Site Check-Out Required',
            style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
          ),
          content: Text(
            'You are currently clocked in at "${active?.siteName ?? 'a site'}". Please complete or clock out of the site visit first before ending your overall duty.',
            style: GoogleFonts.outfit(
              fontSize: 13.5,
              color: const Color(0xFF475569),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                'Cancel',
                style: GoogleFonts.outfit(color: const Color(0xFF64748B)),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () {
                Navigator.pop(ctx);
                _openTrackingPage();
              },
              child: Text(
                'Go to Site & Clock Out',
                style: GoogleFonts.outfit(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
      return;
    }

    final activeId =
        LocationTrackingService.instance.activeActivityId ??
        _serverCheckedInActivityId ??
        HiveStorage.getString(StorageKeys.activeTrackingActivityId);

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _ConfirmDutyCheckOutDialog(
        controller: _controller,
        defaultActivityId: activeId,
        onConfirm: (selectedActivity) async {
          final loc = await LocationService.getCurrentLocation();
          final checkOutId = selectedActivity?.id ?? activeId;

          if (checkOutId != null && checkOutId.isNotEmpty) {
            try {
              await AttendanceRemoteDataSourceImpl().markAttendance(
                activityId: checkOutId,
                type: 'checkout',
                latitude: loc.latitude,
                longitude: loc.longitude,
                accuracy: loc.accuracy,
                capturedAt: loc.capturedAt,
              );
            } catch (e) {
              developer.log('Check-out notice: $e', name: 'Dashboard');
            }
          }

          await LocationTrackingService.instance.stopTracking();
          await HiveStorage.put(StorageKeys.isDutyCheckedIn, false);
          await HiveStorage.delete(StorageKeys.activeTrackingActivityId);

          if (_controller.isCheckedIn) {
            try {
              await _controller.officeCheckOut();
            } catch (_) {}
          }

          if (mounted) {
            setState(() {
              _isServerCheckedIn = false;
              _serverCheckedInActivityId = null;
            });
          }
        },
      ),
    );

    if (confirmed == true && mounted) {
      setState(() {
        _isServerCheckedIn = false;
        _serverCheckedInActivityId = null;
      });
      AppSnackBar.success(
        context,
        title: 'Checked Out',
        message: 'Duty finished. Location tracking stopped.',
      );
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Day Duty Attendance Card
// ─────────────────────────────────────────────────────────────────────────────

class _AttendanceDutyCard extends StatelessWidget {
  final AppController controller;
  final bool isCheckedIn;
  final bool isLive;
  final bool insideOffice;
  final double? distanceToOffice;
  final bool isLoading;
  final VoidCallback onCheckIn;
  final VoidCallback onCheckOut;
  final VoidCallback onOpenTrackingPage;
  final VoidCallback onOpenHistory;

  const _AttendanceDutyCard({
    required this.controller,
    required this.isCheckedIn,
    required this.isLive,
    required this.insideOffice,
    required this.distanceToOffice,
    this.isLoading = false,
    required this.onCheckIn,
    required this.onCheckOut,
    required this.onOpenTrackingPage,
    required this.onOpenHistory,
  });

  @override
  Widget build(BuildContext context) {
    final attendance = controller.attendance;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isLive
              ? const Color(0xFF10B981).withValues(alpha: 0.35)
              : const Color(0xFFE2E8F0),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: isLive ? const Color(0x0C10B981) : const Color(0x0A0F172A),
            blurRadius: 18,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Header Status Row
          Row(
            children: [
              _StatusBeacon(
                label: isLive
                    ? 'TRACKING LIVE'
                    : isCheckedIn
                    ? 'DUTY PAUSED'
                    : 'OFF DUTY',
                color: isLive
                    ? const Color(0xFF10B981)
                    : isCheckedIn
                    ? const Color(0xFFF59E0B)
                    : const Color(0xFF64748B),
                isPulsing: isLive,
              ),
              const Spacer(),
              // Session History Button
              InkWell(
                onTap: onOpenHistory,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.history_rounded,
                        size: 13,
                        color: Color(0xFF2563EB),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'History',
                        style: GoogleFonts.outfit(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF2563EB),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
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
                    const Icon(
                      Icons.gps_fixed_rounded,
                      size: 12,
                      color: Color(0xFF0284C7),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      controller.position != null
                          ? '±${controller.accuracy.round()}m'
                          : 'GPS Ready',
                      style: GoogleFonts.outfit(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF334155),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // ── Timer & Duty Status
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isCheckedIn
                        ? [const Color(0xFF10B981), const Color(0xFF059669)]
                        : [const Color(0xFF3B82F6), const Color(0xFF1D4ED8)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color:
                          (isCheckedIn
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFF3B82F6))
                              .withValues(alpha: 0.25),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Icon(
                  isCheckedIn ? Icons.timer_outlined : Icons.touch_app_rounded,
                  color: Colors.white,
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isCheckedIn ? 'ON DUTY TIME' : 'DAILY ATTENDANCE',
                      style: GoogleFonts.outfit(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 2),
                    if (isCheckedIn)
                      _LiveClockWidget(
                        startAt: attendance?.checkInAt ??
                            (HiveStorage.getString(StorageKeys.activeTrackingStartTime) != null
                                ? DateTime.tryParse(HiveStorage.getString(StorageKeys.activeTrackingStartTime)!)
                                : null) ??
                            DateTime.now(),
                        endAt: attendance?.checkOutAt,
                      )
                    else
                      Text(
                        'Not Checked In',
                        style: GoogleFonts.outfit(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // ── Current Address / Geofence Snippet (With Permission Request & Multi-Line Address)
          _LocationFieldTile(
            controller: controller,
            insideOffice: insideOffice,
            distanceToOffice: distanceToOffice,
            onOpenHistory: onOpenHistory,
          ),
          const SizedBox(height: 16),

          // ── Main Attendance Actions
          if (isCheckedIn)
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: onOpenTrackingPage,
                      icon: const Icon(Icons.explore_rounded, size: 18),
                      label: Text(
                        'Field Map & Sites →',
                        style: GoogleFonts.outfit(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  height: 46,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: const Color(0xFFEF4444),
                      disabledBackgroundColor: const Color(0xFFFCA5A5),
                      disabledForegroundColor: Colors.white70,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                    ),
                    onPressed: (controller.busy || isLoading) ? null : onCheckOut,
                    icon: (controller.busy || isLoading)
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.logout_rounded, size: 18),
                    label: Text(
                      isLoading ? 'Syncing...' : 'Check Out',
                      style: GoogleFonts.outfit(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            )
          else
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(0xFF93C5FD),
                  disabledForegroundColor: Colors.white70,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: (controller.busy || isLoading) ? null : onCheckIn,
                icon: (controller.busy || isLoading)
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.fingerprint_rounded, size: 20),
                label: Text(
                  isLoading ? 'Syncing Duty Status...' : 'Check In for Duty',
                  style: GoogleFonts.outfit(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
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
// Reusable Sub-Widgets: Status Beacon, Battery Capsule, Live Clock, Notice Pill
// ─────────────────────────────────────────────────────────────────────────────

class _StatusBeacon extends StatelessWidget {
  final String label;
  final Color color;
  final bool isPulsing;

  const _StatusBeacon({
    required this.label,
    required this.color,
    this.isPulsing = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: isPulsing
                  ? [
                      BoxShadow(
                        color: color.withValues(alpha: 0.6),
                        blurRadius: 6,
                        spreadRadius: 1,
                      ),
                    ]
                  : null,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: GoogleFonts.outfit(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveClockWidget extends StatefulWidget {
  final DateTime startAt;
  final DateTime? endAt;

  const _LiveClockWidget({required this.startAt, this.endAt});

  @override
  State<_LiveClockWidget> createState() => _LiveClockWidgetState();
}

class _LiveClockWidgetState extends State<_LiveClockWidget> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  void _startTimer() {
    if (widget.endAt == null) {
      _ticker?.cancel();
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void didUpdateWidget(covariant _LiveClockWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.endAt != null) {
      _ticker?.cancel();
      _ticker = null;
    } else if (widget.startAt != oldWidget.startAt || _ticker == null) {
      _startTimer();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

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
        fontSize: 24,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
        color: const Color(0xFF0F172A),
      ),
    );
  }
}

class _LocationFieldTile extends StatefulWidget {
  final AppController controller;
  final bool insideOffice;
  final double? distanceToOffice;
  final VoidCallback onOpenHistory;

  const _LocationFieldTile({
    required this.controller,
    required this.insideOffice,
    required this.distanceToOffice,
    required this.onOpenHistory,
  });

  @override
  State<_LocationFieldTile> createState() => _LocationFieldTileState();
}

class _LocationFieldTileState extends State<_LocationFieldTile> {
  bool _isRequestingPermission = false;

  Future<void> _handlePermissionRequest() async {
    setState(() => _isRequestingPermission = true);
    try {
      final report = await widget.controller.requestPermissions();
      if (report.foreground) {
        await widget.controller.refreshCurrentPosition(silent: true);
      }
    } finally {
      if (mounted) {
        setState(() => _isRequestingPermission = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final needsPermission =
        controller.isMobile && !controller.hasLocationPermission;
    final hasAddress =
        controller.currentAddress != null &&
        controller.currentAddress!.isNotEmpty;

    // 1. Permission Needed state (First time or location permission disabled)
    if (needsPermission) {
      return InkWell(
        onTap: _isRequestingPermission ? null : _handlePermissionRequest,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFFEFF6FF),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFBFDBFE)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0A2563EB),
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: const Color(0xFFDBEAFE),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: _isRequestingPermission
                    ? const Padding(
                        padding: EdgeInsets.all(6),
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF2563EB),
                        ),
                      )
                    : const Icon(
                        Icons.location_on_rounded,
                        size: 16,
                        color: Color(0xFF2563EB),
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Enable Location Permission',
                      style: GoogleFonts.outfit(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF1E40AF),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      'Tap to allow GPS and fetch your field address',
                      style: GoogleFonts.outfit(
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF3B82F6),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF2563EB),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Enable',
                  style: GoogleFonts.outfit(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // 2. Address obtained or locating position state
    final isLocating = controller.isLocatingPosition;
    final displayText = hasAddress
        ? controller.currentAddress!
        : (widget.insideOffice
              ? 'Inside Office Geofence'
              : widget.distanceToOffice != null
              ? '${Fmt.distance(widget.distanceToOffice!)} from Base Office'
              : isLocating
              ? 'Locating field position...'
              : 'Tap to locate field position');

    return InkWell(
      onTap: () {
        if (!hasAddress && controller.position == null) {
          controller.refreshCurrentPosition(silent: false);
        } else {
          widget.onOpenHistory();
        }
      },
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: isLocating
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFF0284C7),
                      ),
                    )
                  : const Icon(
                      Icons.location_on_rounded,
                      size: 16,
                      color: Color(0xFF0284C7),
                    ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                displayText,
                style: GoogleFonts.outfit(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF1E293B),
                  height: 1.35,
                ),
                maxLines: 3, // Show on next line if overflow happened!
                softWrap: true,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 6),
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: isLocating
                  ? const Icon(
                      Icons.refresh_rounded,
                      size: 13,
                      color: Color(0xFF94A3B8),
                    )
                  : const Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 11,
                      color: Color(0xFF94A3B8),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoticePill extends StatelessWidget {
  final String message;
  final bool isError;
  final VoidCallback onDismiss;

  const _NoticePill({
    required this.message,
    required this.isError,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final color = isError ? const Color(0xFFEF4444) : const Color(0xFF059669);
    final bg = isError ? const Color(0xFFFEF2F2) : const Color(0xFFECFDF5);
    final border = isError ? const Color(0xFFFECACA) : const Color(0xFFA7F3D0);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(
            isError
                ? Icons.error_outline_rounded
                : Icons.check_circle_outline_rounded,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: GoogleFonts.outfit(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: color,
              ),
            ),
          ),
          IconButton(
            icon: Icon(Icons.close_rounded, size: 16, color: color),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}

class _ConfirmDutyCheckInDialog extends StatefulWidget {
  const _ConfirmDutyCheckInDialog({
    required this.controller,
    required this.onConfirm,
  });

  final AppController controller;
  final Future<void> Function(SiteActivityItemModel? selectedActivity) onConfirm;

  @override
  State<_ConfirmDutyCheckInDialog> createState() =>
      _ConfirmDutyCheckInDialogState();
}

class _ConfirmDutyCheckInDialogState extends State<_ConfirmDutyCheckInDialog> {
  bool _isSubmitting = false;
  List<SiteActivityItemModel> _activities = [];
  SiteActivityItemModel? _selectedActivity;
  bool _loadingActivities = true;
  Set<String> _checkedInActivityIds = {};
  Set<String> _checkedOutActivityIds = {};

  // Real-time location listener
  StreamSubscription<Position>? _locationSub;

  @override
  void initState() {
    super.initState();
    _loadActivities();
    _startLocationListener();
  }

  /// Subscribe to GPS position stream so the location card updates live
  /// as the device moves. Uses distanceFilter: 10m so it only fires on
  /// meaningful movement (avoids rapid noise updates).
  void _startLocationListener() {
    try {
      _locationSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          distanceFilter: 10, // metres
        ),
      ).listen(
        (position) {
          if (!mounted) return;
          // Forward the new GPS fix into the AppController so the
          // existing location card UI rebuilds automatically via
          // ListenableBuilder → widget.controller.
          widget.controller.updatePositionFromStream(position);
        },
        onError: (_) {/* silently ignore stream errors */},
        cancelOnError: false,
      );
    } catch (_) {/* permission denied / location service off */}
  }

  @override
  void dispose() {
    _locationSub?.cancel();
    super.dispose();
  }

  Future<void> _loadActivities() async {
    try {
      final res = await ActivitiesRemoteDataSourceImpl().getActivities(
        view: 'mine',
        limit: 100,
      );

      final checkedIn = <String>{};
      final checkedOut = <String>{};
      try {
        final trackingList = await ActivitiesRemoteDataSourceImpl().getMyTracking(activeOnly: false);
        for (final item in trackingList) {
          final actId = item['activityId']?.toString() ??
              (item['activity'] is Map ? item['activity']['id']?.toString() : null) ??
              item['id']?.toString();
          if (actId == null || actId.isEmpty) continue;

          final checkInAt = item['checkInAt'] ??
              (item['tracking'] is Map ? item['tracking']['startedAt'] : null) ??
              (item['activity'] is Map && item['activity']['geo'] is Map ? item['activity']['geo']['checkInAt'] : null);
          final checkOutAt = item['checkOutAt'] ??
              (item['tracking'] is Map ? item['tracking']['stoppedAt'] : null) ??
              (item['activity'] is Map && item['activity']['geo'] is Map ? item['activity']['geo']['checkOutAt'] : null);
          final isTrackingActive = item['tracking'] is Map && item['tracking']['active'] == true;

          if (checkInAt != null && checkOutAt != null && checkOutAt.toString().isNotEmpty) {
            checkedOut.add(actId);
          } else if (isTrackingActive || (checkInAt != null && (checkOutAt == null || checkOutAt.toString().isEmpty))) {
            checkedIn.add(actId);
          }
        }
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        _activities = res.items;
        _checkedInActivityIds = checkedIn;
        _checkedOutActivityIds = checkedOut;
        _loadingActivities = false;

        // Auto-select the first fresh activity that is NOT completed, NOT checked in, and NOT checked out
        final available = _activities.where((a) {
          final isCompleted = a.status.toUpperCase() == 'COMPLETED';
          final isIn = _checkedInActivityIds.contains(a.id);
          final isOut = _checkedOutActivityIds.contains(a.id);
          return !isCompleted && !isIn && !isOut;
        }).toList();

        if (available.isNotEmpty) {
          _selectedActivity = available.first;
        } else {
          _selectedActivity = null;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _loadingActivities = false);
      }
    }
  }

  Future<void> _showActivityPicker(BuildContext context) async {
    if (_activities.isEmpty) return;

    final selected = await ActivityPickerBottomSheet.show(
      context,
      title: 'Select Governance Activity',
      subtitle:
          'Choose your destination site visit to perform GPS inspection and complete visit.',
      activities: _activities,
      selectedActivity: _selectedActivity,
      allowCompletedSelection: false,
      themeColor: const Color(0xFF2563EB),
      checkedInActivityIds: _checkedInActivityIds,
      checkedOutActivityIds: _checkedOutActivityIds,
      isCheckInMode: true,
    );

    if (selected != null && mounted) {
      setState(() => _selectedActivity = selected);
    }
  }

  Future<void> _handleConfirm() async {
    if (_activities.isNotEmpty && _selectedActivity == null) {
      AppSnackBar.show(
        context,
        message: 'Please select an assigned activity to proceed.',
      );
      return;
    }
    setState(() => _isSubmitting = true);
    try {
      await widget.onConfirm(_selectedActivity);
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        final errorMsg = e.toString().replaceAll('Exception: ', '');
        // Show as AlertDialog so it appears IN FRONT of this check-in dialog
        await showDialog<void>(
          context: context,
          barrierDismissible: true,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Row(
              children: [
                const Icon(Icons.error_outline_rounded,
                    color: Color(0xFFDC2626), size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Check-In Failed',
                    style: GoogleFonts.outfit(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF0F172A),
                    ),
                  ),
                ),
              ],
            ),
            content: Text(
              errorMsg,
              style: GoogleFonts.outfit(
                fontSize: 13.5,
                color: const Color(0xFF475569),
                height: 1.4,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                  'OK',
                  style: GoogleFonts.outfit(
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF2563EB),
                  ),
                ),
              ),
            ],
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final address = widget.controller.currentAddress;
        final pos = widget.controller.position;
        final isLocating = widget.controller.isLocatingPosition;
        final accuracy = widget.controller.accuracy;
        final distToOffice = widget.controller.distanceToOffice;
        final insideOffice =
            distToOffice != null &&
            widget.controller.isInsideOffice(distToOffice);

        final String locationText;
        if (address != null && address.trim().isNotEmpty) {
          locationText = address.trim();
        } else if (pos != null) {
          if (insideOffice) {
            locationText =
                'Inside Office Geofence (${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)})';
          } else if (distToOffice != null) {
            locationText =
                '${Fmt.distance(distToOffice)} from Office (${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)})';
          } else {
            locationText =
                '${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)}';
          }
        } else if (isLocating) {
          locationText = 'Locating current GPS position...';
        } else {
          locationText = 'Current Field Position';
        }

        final canCheckIn = !_isSubmitting && (pos != null || !isLocating);

        return PopScope(
          canPop: !_isSubmitting,
          child: AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
            ),
            contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            title: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFFBFDBFE),
                      width: 1.5,
                    ),
                  ),
                  child: const Icon(
                    Icons.how_to_reg_rounded,
                    color: Color(0xFF2563EB),
                    size: 26,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Confirm Duty Check-In',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Select your destination activity and verify GPS location to start tracking.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(
                    fontSize: 12.5,
                    color: const Color(0xFF64748B),
                    height: 1.35,
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Assigned Site & Activity Picker (Image 4)
                  Row(
                    children: [
                      const Icon(
                        Icons.apartment_rounded,
                        size: 14,
                        color: Color(0xFF64748B),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'ASSIGNED SITE & ACTIVITY',
                        style: GoogleFonts.outfit(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                      const Spacer(),
                      if (_loadingActivities)
                        const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.5,
                            color: Color(0xFF2563EB),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  InkWell(
                    onTap: _loadingActivities ? null : () => _showActivityPicker(context),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _selectedActivity != null
                                      ? '${_selectedActivity!.siteName} — ${_selectedActivity!.title}'
                                      : (_loadingActivities
                                          ? 'Loading activities...'
                                          : 'No assigned activity'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.outfit(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF0F172A),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _selectedActivity != null
                                      ? '${_selectedActivity!.code} · ${_selectedActivity!.roleLabel}'
                                      : 'Tap to pick an assigned visit',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.outfit(
                                    fontSize: 11,
                                    color: const Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_selectedActivity != null) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0xFFDBEAFE),
                                ),
                              ),
                              child: Text(
                                _selectedActivity!.statusLabel,
                                style: GoogleFonts.outfit(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.arrow_drop_down_rounded,
                            color: Color(0xFF64748B),
                            size: 20,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Current Location Card
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: const BoxDecoration(
                                color: Color(0xFFEFF6FF),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.location_on_rounded,
                                size: 14,
                                color: Color(0xFF2563EB),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'CURRENT LOCATION',
                              style: GoogleFonts.outfit(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.5,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                            const Spacer(),
                            if (accuracy > 0)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEFF6FF),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '±${accuracy.toStringAsFixed(0)}m',
                                  style: GoogleFonts.outfit(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF2563EB),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (isLocating && address == null && pos == null)
                          Row(
                            children: [
                              const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Color(0xFF2563EB),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Locating field position...',
                                  style: GoogleFonts.outfit(
                                    fontSize: 13,
                                    color: const Color(0xFF64748B),
                                  ),
                                ),
                              ),
                            ],
                          )
                        else ...[
                          Text(
                            locationText,
                            style: GoogleFonts.outfit(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF1E293B),
                              height: 1.35,
                            ),
                          ),
                          if (pos != null &&
                              address != null &&
                              address.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              '${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)}',
                              style: GoogleFonts.outfit(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF94A3B8),
                              ),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Session Meta: Time & Battery
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.schedule_rounded,
                                size: 13,
                                color: Color(0xFF64748B),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                Fmt.time(DateTime.now()),
                                style: GoogleFonts.outfit(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF334155),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.battery_charging_full_rounded,
                                size: 13,
                                color: Color(0xFF10B981),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                '${widget.controller.battery}% Battery',
                                style: GoogleFonts.outfit(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF334155),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            actions: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        foregroundColor: const Color(0xFF64748B),
                        side: const BorderSide(color: Color(0xFFCBD5E1)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _isSubmitting
                          ? null
                          : () => Navigator.pop(context, false),
                      child: Text(
                        'Cancel',
                        style: GoogleFonts.outfit(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        backgroundColor: const Color(0xFF2563EB),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: canCheckIn ? _handleConfirm : null,
                      icon: _isSubmitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.fingerprint_rounded, size: 18),
                      label: Text(
                        _isSubmitting ? 'Checking In...' : 'Confirm & Check In',
                        style: GoogleFonts.outfit(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ConfirmDutyCheckOutDialog extends StatefulWidget {
  const _ConfirmDutyCheckOutDialog({
    required this.controller,
    this.defaultActivityId,
    required this.onConfirm,
  });

  final AppController controller;
  final String? defaultActivityId;
  final Future<void> Function(SiteActivityItemModel? selectedActivity) onConfirm;

  @override
  State<_ConfirmDutyCheckOutDialog> createState() =>
      _ConfirmDutyCheckOutDialogState();
}

class _ConfirmDutyCheckOutDialogState
    extends State<_ConfirmDutyCheckOutDialog> {
  bool _isSubmitting = false;
  List<SiteActivityItemModel> _activities = [];
  SiteActivityItemModel? _selectedActivity;
  bool _loadingActivities = true;
  Set<String> _checkedInActivityIds = {};

  @override
  void initState() {
    super.initState();
    final savedSiteName = HiveStorage.getString(StorageKeys.activeTrackingSiteName);
    if (widget.defaultActivityId != null && widget.defaultActivityId!.isNotEmpty) {
      final actId = widget.defaultActivityId!;
      _selectedActivity = SiteActivityItemModel(
        id: actId,
        siteId: '',
        siteName: savedSiteName ?? 'Checked-In Site',
        title: 'Duty Session',
        role: '',
        roleLabel: 'Field Duty',
        code: 'ACT-${actId.length > 5 ? actId.substring(0, 5).toUpperCase() : actId.toUpperCase()}',
        scheduledDate: '',
        dueDate: '',
        status: 'ACTIVE',
        statusLabel: 'Checked In',
        clientType: '',
        clusterName: '',
        frequencyLabel: '',
        functionLabel: '',
        kind: 'GOVERNANCE',
        priority: 'MEDIUM',
        siteCity: '',
      );
    }
    _loadActivities();
  }

  Future<void> _loadActivities() async {
    try {
      final res = await ActivitiesRemoteDataSourceImpl().getActivities(
        view: 'mine',
        limit: 100,
      );

      final checkedIn = <String>{};
      try {
        final trackingList = await ActivitiesRemoteDataSourceImpl().getMyTracking(activeOnly: false);
        for (final item in trackingList) {
          final actId = item['activityId']?.toString() ??
              (item['activity'] is Map ? item['activity']['id']?.toString() : null) ??
              item['id']?.toString();
          if (actId == null || actId.isEmpty) continue;

          final checkInAt = item['checkInAt'] ??
              (item['tracking'] is Map ? item['tracking']['startedAt'] : null) ??
              (item['activity'] is Map && item['activity']['geo'] is Map ? item['activity']['geo']['checkInAt'] : null);
          final checkOutAt = item['checkOutAt'] ??
              (item['tracking'] is Map ? item['tracking']['stoppedAt'] : null) ??
              (item['activity'] is Map && item['activity']['geo'] is Map ? item['activity']['geo']['checkOutAt'] : null);
          final isTrackingActive = item['tracking'] is Map && item['tracking']['active'] == true;

          if (isTrackingActive || (checkInAt != null && (checkOutAt == null || checkOutAt.toString().isEmpty))) {
            checkedIn.add(actId);
          }
        }
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        _activities = res.items;
        _checkedInActivityIds = checkedIn;
        _loadingActivities = false;

        if (widget.defaultActivityId != null && widget.defaultActivityId!.isNotEmpty) {
          final match =
              _activities.where((a) => a.id == widget.defaultActivityId);
          if (match.isNotEmpty) {
            _selectedActivity = match.first;
            return;
          }
        }

        // Strictly prefer the currently checked-in activity for check-out
        final checkedInActivities =
            _activities.where((a) => _checkedInActivityIds.contains(a.id)).toList();
        if (checkedInActivities.isNotEmpty) {
          _selectedActivity = checkedInActivities.first;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _loadingActivities = false);
      }
    }
  }

  Future<void> _handleConfirm() async {
    setState(() => _isSubmitting = true);
    try {
      await widget.onConfirm(_selectedActivity);
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        AppSnackBar.showError(
          context,
          error: e,
          title: 'Check-Out Notice',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final address = widget.controller.currentAddress;
        final pos = widget.controller.position;
        final isLocating = widget.controller.isLocatingPosition;
        final accuracy = widget.controller.accuracy;
        final distToOffice = widget.controller.distanceToOffice;
        final insideOffice =
            distToOffice != null &&
            widget.controller.isInsideOffice(distToOffice);

        final String locationText;
        if (address != null && address.trim().isNotEmpty) {
          locationText = address.trim();
        } else if (pos != null) {
          if (insideOffice) {
            locationText =
                'Inside Office Geofence (${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)})';
          } else if (distToOffice != null) {
            locationText =
                '${Fmt.distance(distToOffice)} from Office (${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)})';
          } else {
            locationText =
                '${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)}';
          }
        } else if (isLocating) {
          locationText = 'Locating current GPS position...';
        } else {
          locationText = 'Current Field Position';
        }

        final canCheckOut = !_isSubmitting && (pos != null || !isLocating);

        return PopScope(
          canPop: !_isSubmitting,
          child: AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
            ),
            contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            title: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFFFECACA),
                      width: 1.5,
                    ),
                  ),
                  child: const Icon(
                    Icons.logout_rounded,
                    color: Color(0xFFEF4444),
                    size: 24,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Confirm Duty Check-Out',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Verify GPS location to complete duty departure.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(
                    fontSize: 12.5,
                    color: const Color(0xFF64748B),
                    height: 1.35,
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Checked-In Site & Activity (locked on checkout)
                  Row(
                    children: [
                      const Icon(
                        Icons.apartment_rounded,
                        size: 14,
                        color: Color(0xFF64748B),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'CHECKED-IN SITE & ACTIVITY',
                        style: GoogleFonts.outfit(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                      const Spacer(),
                      if (_loadingActivities)
                        const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.5,
                            color: Color(0xFFEF4444),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _selectedActivity != null
                                    ? '${_selectedActivity!.siteName} — ${_selectedActivity!.title}'
                                    : (_loadingActivities
                                        ? 'Loading checked-in activity...'
                                        : 'Current Duty Activity'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.outfit(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _selectedActivity != null
                                    ? '${_selectedActivity!.code} · ${_selectedActivity!.roleLabel.isNotEmpty ? _selectedActivity!.roleLabel : "Active Duty"}'
                                    : 'Locked to current duty session',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.outfit(
                                  fontSize: 11,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_selectedActivity != null) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: const Color(0xFFCBD5E1),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.lock_rounded,
                                  size: 11,
                                  color: Color(0xFF64748B),
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  _selectedActivity!.statusLabel,
                                  style: GoogleFonts.outfit(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF475569),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Current Location Card
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: const BoxDecoration(
                                color: Color(0xFFEFF6FF),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.location_on_rounded,
                                size: 14,
                                color: Color(0xFF2563EB),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'CURRENT LOCATION',
                              style: GoogleFonts.outfit(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.5,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                            const Spacer(),
                            if (accuracy > 0)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEFF6FF),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '±${accuracy.toStringAsFixed(0)}m',
                                  style: GoogleFonts.outfit(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF2563EB),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (isLocating && address == null && pos == null)
                          Row(
                            children: [
                              const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Color(0xFF2563EB),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Locating field position...',
                                  style: GoogleFonts.outfit(
                                    fontSize: 13,
                                    color: const Color(0xFF64748B),
                                  ),
                                ),
                              ),
                            ],
                          )
                        else ...[
                          Text(
                            locationText,
                            style: GoogleFonts.outfit(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF1E293B),
                              height: 1.35,
                            ),
                          ),
                          if (pos != null &&
                              address != null &&
                              address.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              '${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)}',
                              style: GoogleFonts.outfit(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF94A3B8),
                              ),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Session Meta: Time & Battery
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.schedule_rounded,
                                size: 13,
                                color: Color(0xFF64748B),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                Fmt.time(DateTime.now()),
                                style: GoogleFonts.outfit(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF334155),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.battery_charging_full_rounded,
                                size: 13,
                                color: Color(0xFF10B981),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                '${widget.controller.battery}% Battery',
                                style: GoogleFonts.outfit(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF334155),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            actions: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        foregroundColor: const Color(0xFF64748B),
                        side: const BorderSide(color: Color(0xFFCBD5E1)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _isSubmitting
                          ? null
                          : () => Navigator.pop(context, false),
                      child: Text(
                        'Cancel',
                        style: GoogleFonts.outfit(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        backgroundColor: const Color(0xFFEF4444),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: canCheckOut ? _handleConfirm : null,
                      icon: _isSubmitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.logout_rounded, size: 18),
                      label: Text(
                        _isSubmitting ? 'Checking Out...' : 'Confirm & Check Out',
                        style: GoogleFonts.outfit(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
