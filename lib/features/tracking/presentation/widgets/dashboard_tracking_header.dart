import 'dart:async';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';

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
import '../pages/clock_in_page.dart';
import '../pages/field_tracking_page.dart';
import 'activity_picker_bottom_sheet.dart';
import 'gps_guard_dialog.dart';

/// Broadcasts duty check-in/out so the dashboard header updates immediately
/// (Clock In page sits above an IndexedStack-mounted header).
class DutyUiSync {
  DutyUiSync._();
  static final ValueNotifier<int> tick = ValueNotifier<int>(0);

  /// Last duty flag from Clock In page API handling (`null` = unknown).
  static bool? lastCheckedInFromApi;

  /// When set, ignore a brief stale `/attendance/active=true` after checkout.
  static DateTime? _checkedOutAtUtc;

  static bool get recentlyCheckedOut {
    final at = _checkedOutAtUtc;
    if (at == null) return false;
    return DateTime.now().toUtc().difference(at) < const Duration(seconds: 20);
  }

  static void notifyChanged() {
    tick.value++;
  }

  /// Call after check-in / check-out API succeeds on Clock In page.
  static void notifyFromApi({required bool checkedIn}) {
    lastCheckedInFromApi = checkedIn;
    _checkedOutAtUtc = checkedIn ? null : DateTime.now().toUtc();
    tick.value++;
  }

  /// Dashboard tab / pull-to-refresh: re-read GET /attendance/active as source of truth.
  static void requestServerRefresh() {
    // Drop sticky Clock In override so server can flip Check in ↔ Open correctly.
    if (!recentlyCheckedOut) {
      lastCheckedInFromApi = null;
    }
    tick.value++;
  }

  /// Align override with authoritative /attendance/active result.
  static void syncFromActiveApi({required bool checkedIn}) {
    lastCheckedInFromApi = checkedIn;
    if (checkedIn) {
      _checkedOutAtUtc = null;
    }
  }

  /// Clear sticky check-in/out UI so the next login does not inherit banners.
  static void resetForLogout() {
    lastCheckedInFromApi = null;
    _checkedOutAtUtc = null;
    _DashboardTrackingHeaderState.resetCacheForLogout();
    tick.value++;
  }
}

/// Clean & Compact Attendance Duty Card for Dashboard Header.
/// When user checks in for duty, it starts tracking and opens the dedicated FieldTrackingPage.
class DashboardTrackingHeader extends StatefulWidget {
  const DashboardTrackingHeader({super.key});

  @override
  State<DashboardTrackingHeader> createState() =>
      _DashboardTrackingHeaderState();
}

class _DashboardTrackingHeaderState extends State<DashboardTrackingHeader> {
  static String? _cachedUserId;
  static bool _cachedServerCheckedIn = false;
  static String? _cachedServerActivityId;
  static DateTime? _cachedServerCheckInAt;

  /// Drop cross-account cached duty CTA when logging out.
  static void resetCacheForLogout() {
    _cachedUserId = null;
    _cachedServerCheckedIn = false;
    _cachedServerActivityId = null;
    _cachedServerCheckInAt = null;
  }

  late final AppController _controller;
  StreamSubscription? _trackingSub;
  bool _isServerCheckedIn = false;
  String? _serverCheckedInActivityId;
  /// Check-in start from GET /attendance/active only (never local clock).
  DateTime? _serverCheckInAt;
  bool _isLoadingServerStatus = false;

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
    _applyLocalDutyFromHive();
    DutyUiSync.tick.addListener(_onDutyUiSync);
    _trackingSub = LocationTrackingService.instance.statusStream.listen((_) {
      if (mounted) setState(() {});
    });
    // Cold start / first paint: always resolve CTA from /attendance/active.
    DutyUiSync.requestServerRefresh();
  }

  void _onDutyUiSync() {
    if (!mounted) return;
    final fromApi = DutyUiSync.lastCheckedInFromApi;
    if (fromApi != null) {
      // Trust Clock In page API result immediately (don't wait for /active).
      if (fromApi) {
        _applyLocalDutyFromHive();
      } else {
        _isServerCheckedIn = false;
        _serverCheckedInActivityId = null;
        _serverCheckInAt = null;
        _cachedServerCheckedIn = false;
        _cachedServerActivityId = null;
        _cachedServerCheckInAt = null;
      }
      setState(() {});
    } else {
      // Dashboard refresh / tab return — paint from Hive, then trust /active.
      _applyLocalDutyFromHive();
      setState(() {});
    }
    unawaited(_checkServerAttendanceStatus());
  }

  /// Prefer Hive + live tracking over stale static cache so CTA flips immediately.
  void _applyLocalDutyFromHive() {
    final currentUserId = HiveStorage.userId;
    if (_cachedUserId != currentUserId) {
      _cachedUserId = currentUserId;
      _cachedServerCheckedIn = false;
      _cachedServerActivityId = null;
      _cachedServerCheckInAt = null;
    }

    final storedCheckedIn =
        HiveStorage.get<bool>(StorageKeys.isDutyCheckedIn) ?? false;
    final isTracking = LocationTrackingService.instance.isTracking;
    final savedActivityId =
        LocationTrackingService.instance.activeActivityId ??
            HiveStorage.getString(StorageKeys.activeTrackingActivityId);
    final startRaw = HiveStorage.getString(StorageKeys.activeTrackingStartTime);
    final localCheckInAt = _parseApiCheckInAt(startRaw);

    if (storedCheckedIn || isTracking) {
      _isServerCheckedIn = true;
      _cachedServerCheckedIn = true;
      _serverCheckedInActivityId =
          (savedActivityId != null &&
                  savedActivityId.isNotEmpty &&
                  savedActivityId != 'duty_tracking')
              ? savedActivityId
              : _cachedServerActivityId;
      _cachedServerActivityId = _serverCheckedInActivityId;
      _serverCheckInAt = localCheckInAt ?? _cachedServerCheckInAt;
      _cachedServerCheckInAt = _serverCheckInAt;
    } else {
      _isServerCheckedIn = false;
      _cachedServerCheckedIn = false;
      _serverCheckedInActivityId = null;
      _cachedServerActivityId = null;
      _serverCheckInAt = null;
      _cachedServerCheckInAt = null;
    }
  }

  DateTime? _parseApiCheckInAt(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return DateTime.tryParse(raw)?.toLocal();
  }

  Future<void> _checkServerAttendanceStatus() async {
    if (_isLoadingServerStatus) return;
    if (mounted) {
      setState(() => _isLoadingServerStatus = true);
    } else {
      _isLoadingServerStatus = true;
    }
    try {
      // Optimistic local paint while /attendance/active loads.
      // Skip optimistic "on duty" if we just checked out (stale Hive / tracking).
      final storedCheckedIn =
          HiveStorage.get<bool>(StorageKeys.isDutyCheckedIn) ?? false;
      final savedActivityId =
          LocationTrackingService.instance.activeActivityId ??
              HiveStorage.getString(StorageKeys.activeTrackingActivityId);
      final optimisticOnDuty = !DutyUiSync.recentlyCheckedOut &&
          (storedCheckedIn || LocationTrackingService.instance.isTracking);

      if (optimisticOnDuty) {
        if (mounted) {
          setState(() {
            _isServerCheckedIn = true;
            _serverCheckedInActivityId =
                (savedActivityId != null &&
                        savedActivityId.isNotEmpty &&
                        savedActivityId != 'duty_tracking')
                    ? savedActivityId
                    : null;
            final startRaw =
                HiveStorage.getString(StorageKeys.activeTrackingStartTime);
            _serverCheckInAt =
                _parseApiCheckInAt(startRaw) ?? _serverCheckInAt;
          });
        }
      } else if (mounted) {
        // Reflect checkout immediately while /attendance/active loads.
        setState(() {
          _isServerCheckedIn = false;
          _serverCheckedInActivityId = null;
          _serverCheckInAt = null;
        });
      }

      final ds = AttendanceRemoteDataSourceImpl();
      final active = await ds.getActiveAttendanceResult();

      LocationTrackingService.instance.applyPingIntervals(
        recommendedSeconds: active.recommendedPingSeconds,
        minSeconds: active.minPingIntervalSeconds,
      );

      if (active.active) {
        // Only ignore stale /active=true during the short post-checkout window.
        // Do NOT permanently block on lastCheckedInFromApi == false (that froze
        // the CTA on "Check in" even after a real active session).
        if (DutyUiSync.recentlyCheckedOut) {
          developer.log(
            'Ignoring stale /attendance/active=true after checkout',
            name: 'Dashboard',
          );
          await HiveStorage.put(StorageKeys.isDutyCheckedIn, false);
          await HiveStorage.delete(StorageKeys.activeTrackingActivityId);
          await HiveStorage.delete(StorageKeys.activeTrackingStartTime);
          await HiveStorage.delete(StorageKeys.activeTrackingSessionId);
          await HiveStorage.delete(StorageKeys.activeTrackingSiteId);
          _cachedServerCheckedIn = false;
          _cachedServerActivityId = null;
          _cachedServerCheckInAt = null;
          if (mounted) {
            setState(() {
              _isServerCheckedIn = false;
              _serverCheckedInActivityId = null;
              _serverCheckInAt = null;
            });
          }
          return;
        }
        DutyUiSync.syncFromActiveApi(checkedIn: true);

        // /active sometimes omits checkInAt — fall back to /attendance/mine?active=true.
        var apiCheckInAt = _parseApiCheckInAt(active.checkInAt);
        if (apiCheckInAt == null) {
          try {
            final mine = await ds.getMineSessions(active: true);
            final items = mine['items'];
            if (items is List) {
              for (final row in items.whereType<Map>()) {
                final at = _parseApiCheckInAt(row['checkInAt']?.toString());
                if (at != null) {
                  apiCheckInAt = at;
                  break;
                }
              }
            }
            if (apiCheckInAt == null && mine['session'] is Map) {
              apiCheckInAt = _parseApiCheckInAt(
                (mine['session'] as Map)['checkInAt']?.toString(),
              );
            }
          } catch (e) {
            developer.log(
              'Mine active checkInAt fallback: $e',
              name: 'Dashboard',
            );
          }
        }

        final actId = active.activityId;
        await HiveStorage.put(StorageKeys.isDutyCheckedIn, true);
        if (actId != null && actId.isNotEmpty) {
          await HiveStorage.put(StorageKeys.activeTrackingActivityId, actId);
        } else {
          await HiveStorage.delete(StorageKeys.activeTrackingActivityId);
        }
        if (active.siteId != null && active.siteId!.isNotEmpty) {
          await HiveStorage.put(
            StorageKeys.activeTrackingSiteId,
            active.siteId,
          );
        }
        if (active.sessionId != null && active.sessionId!.isNotEmpty) {
          await HiveStorage.put(
            StorageKeys.activeTrackingSessionId,
            active.sessionId,
          );
        }
        // Persist API check-in time only — never invent a local start time.
        final apiCheckInRaw = active.checkInAt?.trim().isNotEmpty == true
            ? active.checkInAt!.trim()
            : (apiCheckInAt?.toUtc().toIso8601String());
        if (apiCheckInRaw != null && apiCheckInRaw.isNotEmpty) {
          await HiveStorage.put(
            StorageKeys.activeTrackingStartTime,
            apiCheckInRaw,
          );
        }

        if (!LocationTrackingService.instance.isTracking) {
          final loc = await LocationService.getCurrentLocation();
          await LocationTrackingService.instance.startTracking(
            activityId: actId,
            siteId: active.siteId,
            sessionId: active.sessionId,
            siteName: active.siteName ?? 'Field Duty',
            checkInAt: apiCheckInAt,
            initialLocation: loc,
            recommendedPingSeconds: active.recommendedPingSeconds,
            minPingIntervalSeconds: active.minPingIntervalSeconds,
          );
          // startTracking writes DateTime.now() — restore API timestamp after.
          if (apiCheckInRaw != null && apiCheckInRaw.isNotEmpty) {
            await HiveStorage.put(
              StorageKeys.activeTrackingStartTime,
              apiCheckInRaw,
            );
          }
        }

        _cachedUserId = HiveStorage.userId;
        _cachedServerCheckedIn = true;
        _cachedServerActivityId = actId;
        _cachedServerCheckInAt = apiCheckInAt;

        if (mounted) {
          setState(() {
            _isServerCheckedIn = true;
            _serverCheckedInActivityId = actId;
            _serverCheckInAt = apiCheckInAt;
          });
        }
        return;
      }

      DutyUiSync.syncFromActiveApi(checkedIn: false);
      await HiveStorage.put(StorageKeys.isDutyCheckedIn, false);
      await HiveStorage.delete(StorageKeys.activeTrackingActivityId);
      await HiveStorage.delete(StorageKeys.activeTrackingStartTime);
      await HiveStorage.delete(StorageKeys.activeTrackingSessionId);

      if (LocationTrackingService.instance.isTracking) {
        await LocationTrackingService.instance.stopTracking();
      }

      _cachedUserId = HiveStorage.userId;
      _cachedServerCheckedIn = false;
      _cachedServerActivityId = null;
      _cachedServerCheckInAt = null;

      if (mounted) {
        setState(() {
          _isServerCheckedIn = false;
          _serverCheckedInActivityId = null;
          _serverCheckInAt = null;
        });
      }
    } catch (e) {
      developer.log('Check server attendance notice: $e', name: 'Dashboard');
      // Keep Hive/local duty UI if the active API call fails.
      if (mounted) {
        _applyLocalDutyFromHive();
        setState(() {});
      }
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
    DutyUiSync.tick.removeListener(_onDutyUiSync);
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

        // Checked-in UI is driven by GET /attendance/active, not local flags.
        final isCheckedIn = _isServerCheckedIn;
        final isLive = isCheckedIn;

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

            // ── Welcome check-in card (opens dedicated Clock In page)
            _WelcomeCheckInCard(
              isCheckedIn: isCheckedIn,
              isLive: isLive,
              isLoading: _isLoadingServerStatus,
              checkInAt: _serverCheckInAt,
              onOpenClockIn: () => _openClockInPage(),
            ),
          ],
        );
      },
    );
  }

  void _openClockInPage() {
    Navigator.of(context)
        .push(
      MaterialPageRoute(
        builder: (_) => const ClockInPage(),
      ),
    )
        .then((_) async {
      if (!mounted) return;
      // Prefer Clock In page API result when returning to dashboard.
      final fromApi = DutyUiSync.lastCheckedInFromApi;
      if (fromApi == false) {
        setState(() {
          _isServerCheckedIn = false;
          _serverCheckedInActivityId = null;
          _serverCheckInAt = null;
        });
      } else {
        _applyLocalDutyFromHive();
        setState(() {});
      }
      await _checkServerAttendanceStatus();
    });
  }

  void _openTrackingPage() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const FieldTrackingPage()));
  }

  Future<bool> _ensureLocationPermissionsForDuty({
    String actionLabel = 'check in',
    bool checkAlways = true,
  }) {
    // Hard gate: GPS on + Always + notifications before check-in/out API.
    return ensureDutyPermissionsForApi(
      context,
      actionLabel: actionLabel,
      requireMobile: _controller.isMobile,
      requireAlways: checkAlways,
      requireNotifications: checkAlways,
    );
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
      builder: (ctx) => ConfirmDutyCheckInDialog(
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
              batteryPercent: loc.batteryPercent,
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

          _cachedUserId = HiveStorage.userId;
          _cachedServerCheckedIn = true;
          _cachedServerActivityId = selectedActivity?.id;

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

    final hasGps = await _ensureLocationPermissionsForDuty(
      actionLabel: 'check out',
      checkAlways: false,
    );
    if (!hasGps || !mounted) return;

    final activeId =
        LocationTrackingService.instance.activeActivityId ??
        _serverCheckedInActivityId ??
        HiveStorage.getString(StorageKeys.activeTrackingActivityId);

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => ConfirmDutyCheckOutDialog(
        controller: _controller,
        defaultActivityId: activeId,
        onConfirm: (selectedActivity) async {
          if (_controller.isMobile &&
              !(await Geolocator.isLocationServiceEnabled())) {
            throw Exception(
              'Location services are disabled on your device. Please turn on GPS.',
            );
          }
          final loc = await LocationService.getCurrentLocation();
          await LocationTrackingService.instance
              .ensureAllPendingPingsSyncedForCheckout();
          final checkOutId = selectedActivity?.id ?? activeId;

          if (checkOutId != null && checkOutId.isNotEmpty) {
            await AttendanceRemoteDataSourceImpl().markAttendance(
              activityId: checkOutId,
              type: 'checkout',
              latitude: loc.latitude,
              longitude: loc.longitude,
              accuracy: loc.accuracy,
              capturedAt: loc.capturedAt,
              batteryPercent: loc.batteryPercent,
            );
          }

          await LocationTrackingService.instance.stopTracking();
          await HiveStorage.put(StorageKeys.isDutyCheckedIn, false);
          await HiveStorage.delete(StorageKeys.activeTrackingActivityId);

          if (_controller.isCheckedIn) {
            try {
              await _controller.officeCheckOut();
            } catch (_) {}
          }

          _cachedUserId = HiveStorage.userId;
          _cachedServerCheckedIn = false;
          _cachedServerActivityId = null;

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
// Welcome check-in card (dashboard)
// ─────────────────────────────────────────────────────────────────────────────

class _WelcomeCheckInCard extends StatelessWidget {
  final bool isCheckedIn;
  final bool isLive;
  final bool isLoading;
  /// API check-in time from GET /attendance/active (null until server confirms).
  final DateTime? checkInAt;
  final VoidCallback onOpenClockIn;

  const _WelcomeCheckInCard({
    required this.isCheckedIn,
    required this.isLive,
    this.isLoading = false,
    this.checkInAt,
    required this.onOpenClockIn,
  });

  String get _userFirstName {
    final raw = HiveStorage.userName?.trim();
    if (raw != null && raw.isNotEmpty && raw != 'null') {
      return raw.split(RegExp(r'\s+')).first;
    }
    final profile = HiveStorage.userProfile;
    final fromProfile = profile?['name'] ?? profile?['fullName'] ?? profile?['firstName'];
    if (fromProfile != null && fromProfile.toString().trim().isNotEmpty) {
      return fromProfile.toString().trim().split(RegExp(r'\s+')).first;
    }
    return 'there';
  }

  String get _greeting {
    final hour = DateTime.now().hour;
    // Match dashboard greeting windows: morning < 12, afternoon < 17, else evening
    if (hour >= 4 && hour < 12) return 'Good Morning';
    if (hour >= 12 && hour < 17) return 'Good Afternoon';
    return 'Good Evening';
  }

  IconData get _greetingIcon {
    final hour = DateTime.now().hour;
    if (hour >= 4 && hour < 12) return Icons.wb_sunny_rounded; // morning
    if (hour >= 12 && hour < 17) return Icons.wb_twilight_rounded; // afternoon
    return Icons.nights_stay_rounded; // evening / night
  }

  Color get _greetingIconColor {
    final hour = DateTime.now().hour;
    if (hour >= 4 && hour < 12) return const Color(0xFFFFB300);
    if (hour >= 12 && hour < 17) return const Color(0xFFFF8A00);
    return const Color(0xFF5C6BC0);
  }

  String get _formattedDate {
    const days = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final now = DateTime.now();
    return '${days[now.weekday - 1]}, ${months[now.month - 1]} ${now.day}';
  }

  @override
  Widget build(BuildContext context) {
    final ctaLabel = isLoading
        ? 'Syncing...'
        : isCheckedIn
            ? 'Open'
            : 'Check in';
    final prompt = isCheckedIn
        ? (isLive ? 'Duty tracking is live' : 'You are on duty')
        : 'Ready to start your day?';

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
      decoration: BoxDecoration(
        color: const Color(0xFFE8F5E9),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _formattedDate,
                      style: GoogleFonts.outfit(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF4CAF50),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '$_greeting, $_userFirstName.',
                      style: GoogleFonts.outfit(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF1A1A1A),
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isCheckedIn
                          ? 'Stay productive — your field duty session is active.'
                          : 'Have a great day with full of productivity and good vibes!',
                      style: GoogleFonts.outfit(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w400,
                        color: const Color(0xFF757575),
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                width: 52,
                height: 52,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _greetingIcon,
                  color: _greetingIconColor,
                  size: 28,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            elevation: 0.5,
            shadowColor: Colors.black26,
            child: InkWell(
              onTap: isLoading ? null : onOpenClockIn,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F5F5),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        isCheckedIn
                            ? Icons.timer_outlined
                            : Icons.meeting_room_rounded,
                        color: const Color(0xFFFF8A00),
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            prompt,
                            style: GoogleFonts.outfit(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF1A1A1A),
                            ),
                          ),
                          if (isCheckedIn && checkInAt != null) ...[
                            const SizedBox(height: 2),
                            _DutyElapsedTimer(checkInAt: checkInAt!),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF8A00),
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: isLoading
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              ctaLabel,
                              style: GoogleFonts.outfit(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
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

/// Live elapsed duty timer — starts from API `checkInAt` only.
class _DutyElapsedTimer extends StatefulWidget {
  final DateTime checkInAt;

  const _DutyElapsedTimer({required this.checkInAt});

  @override
  State<_DutyElapsedTimer> createState() => _DutyElapsedTimerState();
}

class _DutyElapsedTimerState extends State<_DutyElapsedTimer> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = DateTime.now().difference(widget.checkInAt);
    final safe = elapsed.isNegative ? Duration.zero : elapsed;
    return Text(
      Fmt.clock(safe),
      style: GoogleFonts.outfit(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: const Color(0xFF9CA3AF),
        letterSpacing: 0.2,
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

  const _LocationFieldTile({
    required this.controller,
    required this.insideOffice,
    required this.distanceToOffice,
  });

  @override
  State<_LocationFieldTile> createState() => _LocationFieldTileState();
}

class _LocationFieldTileState extends State<_LocationFieldTile> {
  bool _isRequestingPermission = false;

  Future<void> _handlePermissionRequest() async {
    setState(() => _isRequestingPermission = true);
    try {
      final granted = await ensureDutyPermissionsForApi(
        context,
        actionLabel: 'use location',
        requireAlways: false,
        requireNotifications: false,
      );
      if (granted) {
        await widget.controller.refreshPermissions();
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
        controller.refreshCurrentPosition(silent: false);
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

class ConfirmDutyCheckInDialog extends StatefulWidget {
  const ConfirmDutyCheckInDialog({
    required this.controller,
    required this.onConfirm,
  });

  final AppController controller;
  final Future<void> Function(SiteActivityItemModel? selectedActivity) onConfirm;

  @override
  State<ConfirmDutyCheckInDialog> createState() =>
      ConfirmDutyCheckInDialogState();
}

class ConfirmDutyCheckInDialogState extends State<ConfirmDutyCheckInDialog> {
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
    unawaited(() async {
      if (!await hasGrantedLocationPermission()) return;
      if (!mounted) return;
      _attachLocationStream();
    }());
  }

  void _attachLocationStream() {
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

        // Do not auto-select — activity is optional for daily duty check-in.
        _selectedActivity = null;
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
          'Optional — pick a site visit, or leave empty for daily duty check-in.',
      activities: _activities,
      selectedActivity: _selectedActivity,
      allowCompletedSelection: false,
      themeColor: const Color(0xFF2563EB),
      checkedInActivityIds: _checkedInActivityIds,
      checkedOutActivityIds: _checkedOutActivityIds,
      isCheckInMode: true,
    );

    if (!mounted) return;
    // null from picker means user dismissed; keep current selection.
    // To clear, use the clear action on the field.
    if (selected != null) {
      setState(() => _selectedActivity = selected);
    }
  }

  Future<bool> _confirmCheckInWithoutActivity() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'No activity selected',
          style: GoogleFonts.outfit(fontWeight: FontWeight.w700, fontSize: 16),
        ),
        content: Text(
          'Check in for daily duty without an assigned site activity? You can still track location.',
          style: GoogleFonts.outfit(
            fontSize: 13.5,
            color: const Color(0xFF475569),
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Cancel',
              style: GoogleFonts.outfit(
                fontWeight: FontWeight.w600,
                color: const Color(0xFF64748B),
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'Continue',
              style: GoogleFonts.outfit(
                fontWeight: FontWeight.w700,
                color: const Color(0xFF2563EB),
              ),
            ),
          ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> _handleConfirm() async {
    if (_selectedActivity == null) {
      final ok = await _confirmCheckInWithoutActivity();
      if (!ok) return;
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
                        'SITE & ACTIVITY (OPTIONAL)',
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
                                          : 'Optional — for daily duty leave empty'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.outfit(
                                    fontSize: 13,
                                    fontWeight: _selectedActivity != null
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: _selectedActivity != null
                                        ? const Color(0xFF0F172A)
                                        : const Color(0xFF64748B),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _selectedActivity != null
                                      ? '${_selectedActivity!.code} · ${_selectedActivity!.roleLabel}'
                                      : 'Tap to pick a site visit if needed',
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
                            IconButton(
                              tooltip: 'Clear activity',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              onPressed: () =>
                                  setState(() => _selectedActivity = null),
                              icon: const Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: Color(0xFF94A3B8),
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

class ConfirmDutyCheckOutDialog extends StatefulWidget {
  const ConfirmDutyCheckOutDialog({
    required this.controller,
    this.defaultActivityId,
    required this.onConfirm,
  });

  final AppController controller;
  final String? defaultActivityId;
  final Future<void> Function(SiteActivityItemModel? selectedActivity) onConfirm;

  @override
  State<ConfirmDutyCheckOutDialog> createState() =>
      ConfirmDutyCheckOutDialogState();
}

class ConfirmDutyCheckOutDialogState
    extends State<ConfirmDutyCheckOutDialog> {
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
        await showDutyActionErrorDialog(
          context,
          title: 'Check-Out Failed',
          error: e,
          actionLabel: 'check out',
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
