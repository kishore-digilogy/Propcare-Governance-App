import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/services/location_service.dart';
import '../../../../core/services/location_tracking_service.dart';
import '../../../../core/storage/hive_storage.dart';
import '../../../../core/storage/storage_keys.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../../../injection_container.dart';
import '../../../activities/data/datasources/activities_remote_datasource.dart';
import '../../../activities/data/models/site_activity_item_model.dart';
import '../../../attendance/data/datasources/attendance_remote_datasource.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/geo.dart';
import '../../core/widgets/google_route_map.dart';
import '../../data/models/place.dart';
import '../../services/tracking_controller.dart';
import '../widgets/activity_picker_bottom_sheet.dart';
import 'field_tracking_page.dart';

/// Dedicated Clock In / duty attendance page.
class ClockInPage extends StatefulWidget {
  const ClockInPage({super.key});

  @override
  State<ClockInPage> createState() => _ClockInPageState();
}

class _ClockInPageState extends State<ClockInPage> {
  late final AppController _controller;
  StreamSubscription? _trackingSub;
  StreamSubscription<Position>? _locationSub;
  bool _refreshingLocation = false;

  bool _isServerCheckedIn = false;
  String? _serverCheckedInActivityId;
  bool _isLoadingServerStatus = true;
  bool _isBusy = false;

  List<SiteActivityItemModel> _activities = [];
  SiteActivityItemModel? _selectedActivity;
  bool _loadingActivities = true;
  Set<String> _checkedInActivityIds = {};
  Set<String> _checkedOutActivityIds = {};

  @override
  void initState() {
    super.initState();
    _controller = sl<AppController>();
    if (_controller.booting) {
      _controller.bootstrap();
    }
    // Always pull a fresh fix on open so emulator/GPS moves aren't stuck
    // on a stale "last known" office location.
    unawaited(_controller.refreshCurrentPosition(silent: true, forceFresh: true));
    _startLocationListener();

    _trackingSub = LocationTrackingService.instance.statusStream.listen((_) {
      if (mounted) setState(() {});
    });
    // Clock ticks live in [_AttendanceLiveClock] so the Google Map is not
    // rebuilt every second (avoids repeated native map surface work).
    _checkServerAttendanceStatus();
    _loadActivities();
  }

  void _startLocationListener() {
    try {
      _locationSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          distanceFilter: 5,
        ),
      ).listen(
        (position) {
          if (!mounted) return;
          _controller.updatePositionFromStream(position);
        },
        onError: (_) {},
        cancelOnError: false,
      );
    } catch (_) {}
  }

  Future<void> _refreshAttendancePage() async {
    if (_isBusy) return;
    setState(() => _isLoadingServerStatus = true);
    try {
      await Future.wait([
        _checkServerAttendanceStatus(),
        _loadActivities(),
        _controller.refreshCurrentPosition(forceFresh: true, silent: true),
      ]);
    } finally {
      if (mounted) setState(() => _isLoadingServerStatus = false);
    }
  }

  Future<void> _refreshLocation() async {
    if (_refreshingLocation) return;
    setState(() => _refreshingLocation = true);
    try {
      await _controller.refreshCurrentPosition(silent: true, forceFresh: true);
    } finally {
      if (mounted) setState(() => _refreshingLocation = false);
    }
  }

  @override
  void dispose() {
    _trackingSub?.cancel();
    _locationSub?.cancel();
    super.dispose();
  }

  bool get _isCheckedIn {
    final isDutyStored =
        HiveStorage.get<bool>(StorageKeys.isDutyCheckedIn) ?? false;
    return _isServerCheckedIn ||
        isDutyStored ||
        LocationTrackingService.instance.isTracking ||
        _controller.isCheckedIn;
  }

  String get _formattedDate {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final now = DateTime.now();
    return '${now.day} ${months[now.month - 1]}, ${now.year}';
  }

  /// API / stored check-in time used for the on-duty elapsed timer.
  DateTime? get _checkInAt {
    final raw = HiveStorage.getString(StorageKeys.activeTrackingStartTime);
    if (raw == null || raw.trim().isEmpty) return null;
    return DateTime.tryParse(raw)?.toLocal();
  }

  bool _isMapActive(Map<String, dynamic> item) {
    final checkOutAt = item['checkOutAt'];
    if (checkOutAt != null && checkOutAt.toString().trim().isNotEmpty) {
      return false;
    }

    final trackingActive = item['trackingActive'];
    if (trackingActive == true) return true;
    if (trackingActive == false) return false;

    final active = item['active'];
    final status = item['status']?.toString().toUpperCase();
    final type = item['type']?.toString().toLowerCase();

    if (active == true || status == 'ACTIVE') return true;
    if (type == 'checkin') return true;

    final tracking = item['tracking'];
    if (tracking is Map) {
      if (tracking['active'] == true) return true;
      if (tracking['stoppedAt'] != null &&
          tracking['stoppedAt'].toString().trim().isNotEmpty) {
        return false;
      }
    }

    final activity = item['activity'];
    if (activity is Map) {
      final actGeo = activity['geo'];
      if (actGeo is Map) {
        final actCheckOut = actGeo['checkOutAt'];
        if (actCheckOut != null && actCheckOut.toString().trim().isNotEmpty) {
          return false;
        }
        final actTracking = actGeo['tracking'];
        if (actTracking is Map && actTracking['active'] == true) return true;
        if (actGeo['checkInAt'] != null && actCheckOut == null) return true;
      }
      final actStatus = activity['status']?.toString().toUpperCase();
      if (actStatus == 'ACTIVE' ||
          actStatus == 'ON SITE' ||
          actStatus == 'IN_PROGRESS') {
        return true;
      }
    }

    final checkInAt = item['checkInAt'];
    if (checkInAt != null && checkInAt.toString().trim().isNotEmpty) {
      return true;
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
        (item['activity'] is Map
            ? item['activity']['siteName']?.toString()
            : null) ??
        item['siteName']?.toString();
  }

  String? _extractCheckInAt(Map<String, dynamic> item) {
    return item['checkInAt']?.toString() ??
        (item['tracking'] is Map
            ? item['tracking']['startedAt']?.toString()
            : null) ??
        (item['activity'] is Map && item['activity']['geo'] is Map
            ? item['activity']['geo']['checkInAt']?.toString()
            : null);
  }

  Future<void> _checkServerAttendanceStatus() async {
    try {
      final storedCheckedIn =
          HiveStorage.get<bool>(StorageKeys.isDutyCheckedIn) ?? false;
      final savedActivityId =
          LocationTrackingService.instance.activeActivityId ??
              HiveStorage.getString(StorageKeys.activeTrackingActivityId);
      final trackingLive = LocationTrackingService.instance.isTracking;

      // Only treat as checked-in from local duty/tracking flags — not a leftover activity id.
      if (storedCheckedIn || trackingLive) {
        if (mounted) {
          setState(() {
            _isServerCheckedIn = true;
            _serverCheckedInActivityId =
                (savedActivityId != null &&
                        savedActivityId.isNotEmpty &&
                        savedActivityId != 'duty_tracking')
                    ? savedActivityId
                    : null;
          });
        }
      }

      try {
        Map<String, dynamic>? activeSession;

        // Prefer new daily-duty active endpoint.
        try {
          final activePayload =
              await AttendanceRemoteDataSourceImpl().getActiveAttendance();
          final items = activePayload['items'];
          if (items is List) {
            for (final row in items.whereType<Map>()) {
              final map = Map<String, dynamic>.from(row);
              if (_isMapActive(map) ||
                  (map['checkOutAt'] == null && map['checkInAt'] != null)) {
                activeSession = map;
                break;
              }
            }
          }
          if (activeSession == null && activePayload['session'] is Map) {
            activeSession =
                Map<String, dynamic>.from(activePayload['session'] as Map);
          }
        } catch (e) {
          developer.log(
            'ClockIn active attendance: $e',
            name: 'ClockInPage',
          );
        }

        // Fallback: activity-linked live tracking.
        if (activeSession == null) {
          final activeList =
              await ActivitiesRemoteDataSourceImpl().getMyTracking(
            activeOnly: false,
          );
          for (final item in activeList) {
            if (_isMapActive(item)) {
              activeSession = item;
              break;
            }
          }
        }

        if (activeSession != null) {
          final actId = _extractActivityId(activeSession) ?? savedActivityId;
          final siteName = _extractSiteName(activeSession);
          final checkInAt = _extractCheckInAt(activeSession);
          final siteId = activeSession['siteId']?.toString() ??
              HiveStorage.getString(StorageKeys.activeTrackingSiteId);
          final sessionId = activeSession['sessionId']?.toString() ??
              HiveStorage.getString(StorageKeys.activeTrackingSessionId);

          await HiveStorage.put(StorageKeys.isDutyCheckedIn, true);
          if (actId != null && actId.isNotEmpty && actId != 'duty_tracking') {
            await HiveStorage.put(StorageKeys.activeTrackingActivityId, actId);
          }
          if (siteId != null && siteId.isNotEmpty) {
            await HiveStorage.put(StorageKeys.activeTrackingSiteId, siteId);
          }
          if (sessionId != null && sessionId.isNotEmpty) {
            await HiveStorage.put(
              StorageKeys.activeTrackingSessionId,
              sessionId,
            );
          }
          if (!LocationTrackingService.instance.isTracking) {
            final loc = await LocationService.getCurrentLocation();
            await LocationTrackingService.instance.startTracking(
              activityId: (actId != null && actId != 'duty_tracking')
                  ? actId
                  : null,
              siteId: siteId,
              sessionId: sessionId,
              siteName: siteName ?? 'Field Duty',
              initialLocation: loc,
            );
          }

          // Prefer API check-in time for the elapsed duty timer.
          if (checkInAt != null && checkInAt.isNotEmpty) {
            await HiveStorage.put(
              StorageKeys.activeTrackingStartTime,
              checkInAt,
            );
          }

          if (mounted) {
            setState(() {
              _isServerCheckedIn = true;
              _serverCheckedInActivityId =
                  (actId != null && actId != 'duty_tracking') ? actId : null;
            });
          }
          return;
        }

        // Local duty without a live tracking/activity row (optional activity).
        if (storedCheckedIn) {
          final siteId =
              HiveStorage.getString(StorageKeys.activeTrackingSiteId);
          final sessionId =
              HiveStorage.getString(StorageKeys.activeTrackingSessionId);
          if (!LocationTrackingService.instance.isTracking) {
            final loc = await LocationService.getCurrentLocation();
            await LocationTrackingService.instance.startTracking(
              activityId: (savedActivityId != null &&
                      savedActivityId.isNotEmpty &&
                      savedActivityId != 'duty_tracking')
                  ? savedActivityId
                  : null,
              siteId: siteId,
              sessionId: sessionId,
              siteName: HiveStorage.getString(StorageKeys.activeTrackingSiteName) ??
                  'Field Duty',
              initialLocation: loc,
            );
          }
          if (mounted) {
            setState(() {
              _isServerCheckedIn = true;
              _serverCheckedInActivityId =
                  (savedActivityId != null && savedActivityId != 'duty_tracking')
                      ? savedActivityId
                      : null;
            });
          }
          return;
        }

        // No active session — restore ready / check-in UI
        await HiveStorage.put(StorageKeys.isDutyCheckedIn, false);
        await HiveStorage.delete(StorageKeys.activeTrackingActivityId);
        await HiveStorage.delete(StorageKeys.activeTrackingSiteId);
        await HiveStorage.delete(StorageKeys.activeTrackingSessionId);
        await HiveStorage.delete(StorageKeys.activeTrackingStartTime);
        if (LocationTrackingService.instance.isTracking) {
          await LocationTrackingService.instance.stopTracking();
        }
        if (mounted) {
          setState(() {
            _isServerCheckedIn = false;
            _serverCheckedInActivityId = null;
            _selectedActivity = null;
          });
        }
        return;
      } catch (e) {
        developer.log('ClockIn status sync: $e', name: 'ClockInPage');
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingServerStatus = false);
      }
    }
  }

  Future<bool> _ensureLocationPermissionsForDuty() async {
    if (!_controller.isMobile) return true;

    final isGpsEnabled = await Geolocator.isLocationServiceEnabled();
    if (!isGpsEnabled) {
      if (!mounted) return false;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(
            'GPS Location Required',
            style: GoogleFonts.outfit(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          content: Text(
            'Please turn on GPS to start field duty tracking.',
            style: GoogleFonts.outfit(
              fontSize: 13.5,
              color: const Color(0xFF475569),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                Geolocator.openLocationSettings();
              },
              child: const Text('Turn On GPS'),
            ),
          ],
        ),
      );
      return false;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      if (!mounted) return false;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(
            'Location Permission Needed',
            style: GoogleFonts.outfit(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          content: Text(
            'Location access is required for attendance check-in.',
            style: GoogleFonts.outfit(
              fontSize: 13.5,
              color: const Color(0xFF475569),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                openAppSettings();
              },
              child: const Text('Open Settings'),
            ),
          ],
        ),
      );
      return false;
    }

    if (permission != LocationPermission.always) {
      try {
        final bgStatus = await Permission.locationAlways.request();
        if (bgStatus.isGranted) return true;
      } catch (_) {}
      final rechecked = await Geolocator.checkPermission();
      if (rechecked == LocationPermission.always) return true;
    }

    return true;
  }

  Future<void> _loadActivities() async {
    setState(() => _loadingActivities = true);
    try {
      final res = await ActivitiesRemoteDataSourceImpl().getActivities(
        view: 'mine',
        limit: 50,
      );

      final checkedIn = <String>{};
      final checkedOut = <String>{};
      try {
        final tracking =
            await ActivitiesRemoteDataSourceImpl().getMyTracking(
          activeOnly: false,
        );
        for (final item in tracking) {
          final actId = item['activityId']?.toString() ??
              (item['activity'] is Map
                  ? item['activity']['id']?.toString()
                  : null) ??
              item['id']?.toString();
          if (actId == null || actId.isEmpty) continue;

          final checkInAt = item['checkInAt'] ??
              (item['tracking'] is Map
                  ? item['tracking']['startedAt']
                  : null) ??
              (item['activity'] is Map && item['activity']['geo'] is Map
                  ? item['activity']['geo']['checkInAt']
                  : null);
          final checkOutAt = item['checkOutAt'] ??
              (item['tracking'] is Map
                  ? item['tracking']['stoppedAt']
                  : null) ??
              (item['activity'] is Map && item['activity']['geo'] is Map
                  ? item['activity']['geo']['checkOutAt']
                  : null);
          final isTrackingActive =
              item['tracking'] is Map && item['tracking']['active'] == true;

          if (checkInAt != null &&
              checkOutAt != null &&
              checkOutAt.toString().isNotEmpty) {
            checkedOut.add(actId);
          } else if (isTrackingActive ||
              (checkInAt != null &&
                  (checkOutAt == null || checkOutAt.toString().isEmpty))) {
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

        // Never default-select an activity for daily duty.
        // Only restore when already checked in with that activity locked.
        if (_isCheckedIn &&
            _serverCheckedInActivityId != null &&
            _serverCheckedInActivityId!.isNotEmpty) {
          final locked = _activities
              .where((a) => a.id == _serverCheckedInActivityId)
              .toList();
          _selectedActivity = locked.isNotEmpty ? locked.first : null;
        } else {
          _selectedActivity = null;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _loadingActivities = false);
    }
  }

  /// Returns a site UUID only when present and shaped like a UUID; otherwise null.
  /// Office / non-UUID ids must not be sent — API siteId is optional.
  String? _optionalSiteId(String? raw) {
    final id = raw?.trim();
    if (id == null || id.isEmpty) return null;
    final uuid = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );
    return uuid.hasMatch(id) ? id : null;
  }

  Future<void> _showActivityPicker() async {
    if (_activities.isEmpty) {
      await _loadActivities();
    }
    if (!mounted || _activities.isEmpty) return;

    final selected = await ActivityPickerBottomSheet.show(
      context,
      title: 'Select activity (optional)',
      subtitle:
          'Leave empty for daily duty, or pick a site visit if you have one assigned.',
      activities: _activities,
      selectedActivity: _selectedActivity,
      allowCompletedSelection: false,
      themeColor: AppColors.primary,
      checkedInActivityIds: _checkedInActivityIds,
      checkedOutActivityIds: _checkedOutActivityIds,
      isCheckInMode: !_isCheckedIn,
    );

    if (selected != null && mounted) {
      setState(() => _selectedActivity = selected);
    }
  }

  /// Confirm continuing check-in when no activity is selected.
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
          'Are you sure you want to check in without an assigned site activity? You can still track duty location.',
          style: GoogleFonts.outfit(
            fontSize: 13.5,
            color: const Color(0xFF475569),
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
                color: AppColors.primary,
              ),
            ),
          ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> _handleCheckIn() async {
    if (_isBusy) return;

    if (_selectedActivity == null) {
      final ok = await _confirmCheckInWithoutActivity();
      if (!ok) return;
    }

    final hasPermission = await _ensureLocationPermissionsForDuty();
    if (!hasPermission) return;

    if (_controller.position == null && _controller.hasLocationPermission) {
      unawaited(_controller.refreshCurrentPosition(silent: true));
    }
    if (!mounted) return;

    setState(() => _isBusy = true);
    try {
      final loc = await LocationService.getCurrentLocation();
      final selectedActivity = _selectedActivity;
      // siteId is optional — only send a real activity site UUID, never office id.
      final siteId = _optionalSiteId(selectedActivity?.siteId);

      final duty = await AttendanceRemoteDataSourceImpl().dutyCheckIn(
        siteId: siteId,
        latitude: loc.latitude,
        longitude: loc.longitude,
        accuracy: loc.accuracy,
        capturedAt: loc.capturedAt,
        batteryPercent: loc.batteryPercent,
      );

      final resolvedSiteId = _optionalSiteId(duty.siteId) ?? siteId;
      final sessionId = duty.sessionId;

      await HiveStorage.put(StorageKeys.isDutyCheckedIn, true);
      if (selectedActivity != null) {
        await HiveStorage.put(
          StorageKeys.activeTrackingActivityId,
          selectedActivity.id,
        );
      } else {
        await HiveStorage.delete(StorageKeys.activeTrackingActivityId);
      }
      if (resolvedSiteId != null && resolvedSiteId.isNotEmpty) {
        await HiveStorage.put(StorageKeys.activeTrackingSiteId, resolvedSiteId);
      }
      if (sessionId != null && sessionId.isNotEmpty) {
        await HiveStorage.put(StorageKeys.activeTrackingSessionId, sessionId);
      }
      await HiveStorage.put(
        StorageKeys.activeTrackingStartTime,
        loc.capturedAt,
      );

      await LocationTrackingService.instance.startTracking(
        activityId: selectedActivity?.id,
        siteId: resolvedSiteId,
        sessionId: sessionId,
        siteName: selectedActivity?.siteName ?? 'Field Duty',
        initialLocation: loc,
      );
      // Keep check-in timestamp from attendance capture (not tracking start).
      await HiveStorage.put(
        StorageKeys.activeTrackingStartTime,
        loc.capturedAt,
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
          if (selectedActivity != null) {
            _checkedInActivityIds = {
              ..._checkedInActivityIds,
              selectedActivity.id,
            };
          }
        });
        AppSnackBar.success(
          context,
          title: 'Checked In',
          message:
              'Successfully checked in for duty. Location tracking started.',
        );
      }
    } catch (e) {
      if (mounted) {
        final errorMsg = e.toString().replaceAll('Exception: ', '');
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Text(
              'Check-In Failed',
              style: GoogleFonts.outfit(
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
            content: Text(
              errorMsg,
              style: GoogleFonts.outfit(
                fontSize: 13.5,
                color: const Color(0xFF475569),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _handleCheckOut() async {
    if (_isBusy) return;

    if (_controller.hasActiveSiteVisit) {
      final active = _controller.activeSiteVisit;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(
            'Site Check-Out Required',
            style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
          ),
          content: Text(
            'You are currently clocked in at "${active?.siteName ?? 'a site'}". Complete the site visit first.',
            style: GoogleFonts.outfit(
              fontSize: 13.5,
              color: const Color(0xFF475569),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const FieldTrackingPage()),
                );
              },
              child: const Text('Go to Site'),
            ),
          ],
        ),
      );
      return;
    }

    setState(() => _isBusy = true);
    try {
      final loc = await LocationService.getCurrentLocation();
      try {
        await AttendanceRemoteDataSourceImpl().dutyCheckOut(
          latitude: loc.latitude,
          longitude: loc.longitude,
          accuracy: loc.accuracy,
          capturedAt: loc.capturedAt,
          batteryPercent: loc.batteryPercent,
        );
      } catch (e) {
        developer.log('Check-out notice: $e', name: 'ClockInPage');
      }

      await LocationTrackingService.instance.stopTracking();
      await HiveStorage.put(StorageKeys.isDutyCheckedIn, false);
      await HiveStorage.delete(StorageKeys.activeTrackingActivityId);
      await HiveStorage.delete(StorageKeys.activeTrackingSiteId);
      await HiveStorage.delete(StorageKeys.activeTrackingSessionId);

      if (_controller.isCheckedIn) {
        try {
          await _controller.officeCheckOut();
        } catch (_) {}
      }

      if (mounted) {
        setState(() {
          _isServerCheckedIn = false;
          _serverCheckedInActivityId = null;
          _selectedActivity = null;
        });
        AppSnackBar.success(
          context,
          title: 'Checked Out',
          message: 'Duty finished. Location tracking stopped.',
        );
        unawaited(_loadActivities());
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            backgroundColor: AppColors.cardBg,
            elevation: 0,
            surfaceTintColor: Colors.transparent,
            leading: IconButton(
              icon: const Icon(
                Icons.arrow_back_ios_new_rounded,
                size: 18,
                color: AppColors.secondary,
              ),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: Text(
              'Attendance',
              style: GoogleFonts.outfit(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.secondary,
              ),
            ),
            centerTitle: true,
            actions: [
              IconButton(
                tooltip: 'Refresh',
                onPressed: (_isBusy || _isLoadingServerStatus)
                    ? null
                    : _refreshAttendancePage,
                icon: _isLoadingServerStatus
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(
                        Icons.refresh_rounded,
                        color: AppColors.secondary,
                      ),
              ),
            ],
          ),
          body: _TodayAttendanceTab(
            dateLabel: _formattedDate,
            controller: _controller,
            isCheckedIn: _isCheckedIn,
            checkInAt: _checkInAt,
            isLoading: _isLoadingServerStatus || _isBusy,
            loadingActivities: _loadingActivities,
            selectedActivity: _selectedActivity,
            batteryPercent: _controller.battery,
            isRefreshingLocation: _refreshingLocation,
            onRefreshLocation: _refreshLocation,
            onPickActivity: _showActivityPicker,
            onClearActivity: () => setState(() => _selectedActivity = null),
            onCheckIn: _handleCheckIn,
            onCheckOut: _handleCheckOut,
          ),
        );
      },
    );
  }
}

class _AttendanceHeroBanner extends StatefulWidget {
  final bool isCheckedIn;

  const _AttendanceHeroBanner({required this.isCheckedIn});

  @override
  State<_AttendanceHeroBanner> createState() => _AttendanceHeroBannerState();
}

class _AttendanceHeroBannerState extends State<_AttendanceHeroBanner>
    with TickerProviderStateMixin {
  late final AnimationController _enter;
  late final AnimationController _float;
  late final AnimationController _pulse;
  late final AnimationController _route;

  late final Animation<double> _fadeIn;
  late final Animation<Offset> _slideIn;
  late final Animation<double> _floatY;
  late final Animation<double> _pulseScale;
  late final Animation<double> _routeProgress;

  // Palette pulled from the team-tracking illustration.
  static const _navy = Color(0xFF1E293B);
  static const _sage = Color(0xFF6B8F71);
  static const _coral = Color(0xFFE08A6A);
  static const _sky = Color(0xFFB7D4F0);
  static const _pin = Color(0xFFE11D48);

  @override
  void initState() {
    super.initState();
    _enter = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 720),
    );
    _float = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    );
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    _route = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );

    _fadeIn = CurvedAnimation(parent: _enter, curve: Curves.easeOutCubic);
    _slideIn = Tween<Offset>(
      begin: const Offset(-0.06, 0.08),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _enter, curve: Curves.easeOutCubic));
    _floatY = Tween<double>(begin: -4, end: 4).animate(
      CurvedAnimation(parent: _float, curve: Curves.easeInOut),
    );
    _pulseScale = Tween<double>(begin: 1, end: 1.05).animate(
      CurvedAnimation(parent: _pulse, curve: Curves.easeInOut),
    );
    _routeProgress = CurvedAnimation(parent: _route, curve: Curves.easeInOut);

    _enter.forward();
    _float.repeat(reverse: true);
    _pulse.repeat(reverse: true);
    _route.repeat();
  }

  @override
  void dispose() {
    _enter.dispose();
    _float.dispose();
    _pulse.dispose();
    _route.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isCheckedIn = widget.isCheckedIn;
    final title = isCheckedIn ? "You're on the move" : 'Start strong today';
    final subtitle = isCheckedIn
        ? 'Duty tracking is live — stay visible with your team.'
        : 'Pick your visit, confirm location, and slide to check in.';
    final badgeColor = isCheckedIn ? _sage : AppColors.primary;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 10, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE8EEF5)),
        boxShadow: [
          BoxShadow(
            color: _sky.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _route,
              builder: (context, _) {
                return CustomPaint(
                  painter: _HeroRoutePainter(
                    progress: _routeProgress.value,
                    color: _sage.withValues(alpha: 0.28),
                    pinColor: _pin.withValues(alpha: 0.55),
                  ),
                );
              },
            ),
          ),
          Row(
            children: [
              Expanded(
                child: FadeTransition(
                  opacity: _fadeIn,
                  child: SlideTransition(
                    position: _slideIn,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ScaleTransition(
                          scale: _pulseScale,
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: badgeColor,
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: [
                                BoxShadow(
                                  color: badgeColor.withValues(alpha: 0.28),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Text(
                              isCheckedIn ? 'ON DUTY' : 'FIELD READY',
                              style: GoogleFonts.outfit(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          title,
                          style: GoogleFonts.outfit(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: _navy,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          subtitle,
                          style: GoogleFonts.outfit(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF64748B),
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            _HeroDot(color: _sage),
                            const SizedBox(width: 5),
                            _HeroDot(color: _coral),
                            const SizedBox(width: 5),
                            _HeroDot(color: _sky),
                            const SizedBox(width: 5),
                            _HeroDot(color: _pin),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 2),
              AnimatedBuilder(
                animation: _float,
                builder: (context, child) {
                  return Transform.translate(
                    offset: Offset(0, _floatY.value),
                    child: child,
                  );
                },
                child: FadeTransition(
                  opacity: _fadeIn,
                  child: Image.asset(
                    'assets/images/attendance_header_illustration.jpg',
                    width: 132,
                    height: 118,
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.high,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroDot extends StatelessWidget {
  final Color color;

  const _HeroDot({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
      ),
    );
  }
}

class _HeroRoutePainter extends CustomPainter {
  final double progress;
  final Color color;
  final Color pinColor;

  _HeroRoutePainter({
    required this.progress,
    required this.color,
    required this.pinColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.58, size.height * 0.18)
      ..quadraticBezierTo(
        size.width * 0.78,
        size.height * 0.05,
        size.width * 0.92,
        size.height * 0.28,
      )
      ..quadraticBezierTo(
        size.width * 0.98,
        size.height * 0.48,
        size.width * 0.86,
        size.height * 0.72,
      );

    final metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final metric = metrics.first;
    final extract = metric.extractPath(0, metric.length * progress.clamp(0, 1));

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    // Dashed feel.
    for (final m in extract.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        final next = (d + 5).clamp(0.0, m.length);
        canvas.drawPath(m.extractPath(d, next), paint);
        d += 9;
      }
    }

    final end = metric.getTangentForOffset(metric.length * progress.clamp(0, 1));
    if (end != null) {
      canvas.drawCircle(end.position, 3.2, Paint()..color = pinColor);
    }
  }

  @override
  bool shouldRepaint(covariant _HeroRoutePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.color != color ||
        oldDelegate.pinColor != pinColor;
  }
}

class _TodayAttendanceTab extends StatelessWidget {
  final String dateLabel;
  final AppController controller;
  final bool isCheckedIn;
  final DateTime? checkInAt;
  final bool isLoading;
  final bool loadingActivities;
  final SiteActivityItemModel? selectedActivity;
  final int batteryPercent;
  final bool isRefreshingLocation;
  final VoidCallback onRefreshLocation;
  final VoidCallback onPickActivity;
  final VoidCallback onClearActivity;
  final VoidCallback onCheckIn;
  final VoidCallback onCheckOut;

  const _TodayAttendanceTab({
    required this.dateLabel,
    required this.controller,
    required this.isCheckedIn,
    required this.checkInAt,
    required this.isLoading,
    required this.loadingActivities,
    required this.selectedActivity,
    required this.batteryPercent,
    required this.isRefreshingLocation,
    required this.onRefreshLocation,
    required this.onPickActivity,
    required this.onClearActivity,
    required this.onCheckIn,
    required this.onCheckOut,
  });

  @override
  Widget build(BuildContext context) {
    final batteryColor = batteryPercent >= 50
        ? AppColors.success
        : batteryPercent >= 20
            ? AppColors.warning
            : AppColors.error;
    final hasSelection = selectedActivity != null;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Column(
            children: [
              _AttendanceHeroBanner(isCheckedIn: isCheckedIn),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      dateLabel,
                      style: GoogleFonts.outfit(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: AppColors.secondary,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: batteryColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: batteryColor.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.battery_charging_full_rounded,
                          size: 14,
                          color: batteryColor,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '$batteryPercent%',
                          style: GoogleFonts.outfit(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                            color: batteryColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _AttendanceLiveClock(
                isCheckedIn: isCheckedIn,
                checkInAt: checkInAt,
              ),
              // Activity optional: hide on checkout when none was used;
              // keep locked when checked in with an activity.
              if (!isCheckedIn || hasSelection) ...[
                const SizedBox(height: 12),
                _InfoContainer(
                  onTap:
                      isCheckedIn || loadingActivities ? null : onPickActivity,
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          isCheckedIn && hasSelection
                              ? Icons.lock_outline_rounded
                              : Icons.apartment_rounded,
                          size: 18,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isCheckedIn && hasSelection
                                  ? 'CHECKED-IN ACTIVITY'
                                  : 'SITE & ACTIVITY (OPTIONAL)',
                              style: GoogleFonts.outfit(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.4,
                                color: AppColors.grey,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              loadingActivities
                                  ? 'Loading activities…'
                                  : hasSelection
                                      ? '${selectedActivity!.siteName} — ${selectedActivity!.title}'
                                      : 'Leave empty for daily duty',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.outfit(
                                fontSize: 13,
                                fontWeight: hasSelection
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: hasSelection
                                    ? AppColors.secondary
                                    : AppColors.grey,
                              ),
                            ),
                            Text(
                              hasSelection
                                  ? (isCheckedIn
                                      ? '${selectedActivity!.code} · locked for this duty'
                                      : '${selectedActivity!.code} · ${selectedActivity!.roleLabel}')
                                  : 'Tap to pick a visit only if needed',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.outfit(
                                fontSize: 11,
                                color: AppColors.grey,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (loadingActivities)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else if (!isCheckedIn && hasSelection)
                        IconButton(
                          tooltip: 'Clear activity',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          onPressed: onClearActivity,
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: Color(0xFF94A3B8),
                          ),
                        )
                      else if (!isCheckedIn)
                        const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: AppColors.grey,
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        // Map fills remaining space down to the slide button.
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _LiveLocationMap(
              controller: controller,
              isRefreshing: isRefreshingLocation,
              onRefresh: onRefreshLocation,
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: _SlideToAction(
              key: ValueKey('slide_${isCheckedIn}_$isLoading'),
              label: isCheckedIn ? 'Slide to Check Out' : 'Slide to Check In',
              accent: isCheckedIn ? AppColors.error : AppColors.success,
              icon: Icons.fingerprint_rounded,
              enabled: !isLoading,
              isLoading: isLoading,
              onCompleted: isCheckedIn ? onCheckOut : onCheckIn,
            ),
          ),
        ),
      ],
    );
  }
}

class _InfoContainer extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  const _InfoContainer({
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
  });

  @override
  Widget build(BuildContext context) {
    final content = Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: child,
    );

    if (onTap == null) return content;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: content,
      ),
    );
  }
}

/// Local 1s ticker for duty elapsed / wall clock — keeps map off the rebuild path.
class _AttendanceLiveClock extends StatefulWidget {
  final bool isCheckedIn;
  final DateTime? checkInAt;

  const _AttendanceLiveClock({
    required this.isCheckedIn,
    required this.checkInAt,
  });

  @override
  State<_AttendanceLiveClock> createState() => _AttendanceLiveClockState();
}

class _AttendanceLiveClockState extends State<_AttendanceLiveClock> {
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
    final now = DateTime.now();
    final showElapsed = widget.isCheckedIn && widget.checkInAt != null;
    final elapsed =
        showElapsed ? now.difference(widget.checkInAt!) : Duration.zero;
    final elapsedLabel = Fmt.clock(elapsed);
    final elapsedParts = elapsedLabel.split(':');
    final elapsedH = elapsedParts.isNotEmpty ? elapsedParts[0] : '00';
    final elapsedM = elapsedParts.length > 1 ? elapsedParts[1] : '00';
    final elapsedS = elapsedParts.length > 2 ? elapsedParts[2] : '00';

    final hour12 = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final minute = now.minute.toString().padLeft(2, '0');
    final second = now.second.toString().padLeft(2, '0');
    final period = now.hour >= 12 ? 'PM' : 'AM';
    final hourLabel = hour12.toString().padLeft(2, '0');

    return Column(
      children: [
        Text(
          showElapsed
              ? 'On duty for'
              : (widget.isCheckedIn ? 'Checked in' : 'Current time'),
          textAlign: TextAlign.center,
          style: GoogleFonts.outfit(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: AppColors.grey,
          ),
        ),
        const SizedBox(height: 4),
        if (showElapsed)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '$elapsedH:$elapsedM',
                style: GoogleFonts.outfit(
                  fontSize: 40,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1.5,
                  color: AppColors.secondary,
                  height: 1,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                ':$elapsedS',
                style: GoogleFonts.outfit(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                  height: 1,
                ),
              ),
            ],
          )
        else
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '$hourLabel:$minute',
                style: GoogleFonts.outfit(
                  fontSize: 40,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1.5,
                  color: AppColors.secondary,
                  height: 1,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                ':$second',
                style: GoogleFonts.outfit(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                  height: 1,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                period,
                style: GoogleFonts.outfit(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.warning,
                  height: 1,
                ),
              ),
            ],
          ),
        if (showElapsed) ...[
          const SizedBox(height: 6),
          Text(
            'Since ${Fmt.time(widget.checkInAt)}',
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF94A3B8),
            ),
          ),
        ],
      ],
    );
  }
}

class _LiveLocationMap extends StatelessWidget {
  final AppController controller;
  final bool isRefreshing;
  final VoidCallback onRefresh;

  const _LiveLocationMap({
    required this.controller,
    required this.isRefreshing,
    required this.onRefresh,
  });

  bool get _supportsMaps =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Widget build(BuildContext context) {
    final pos = controller.position;
    final office = controller.office;
    // Prefer live GPS only — never silently pin to office when GPS is missing.
    final lat = pos?.latitude ?? office?.latitude ?? 28.6139;
    final lng = pos?.longitude ?? office?.longitude ?? 77.2090;
    final current =
        pos != null ? GeoPoint(pos.latitude, pos.longitude) : null;
    final locating = controller.isLocatingPosition || isRefreshing;

    return LayoutBuilder(
      builder: (context, constraints) {
        final mapHeight = constraints.maxHeight.clamp(220.0, 900.0);
        return ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: SizedBox(
            height: mapHeight,
            width: double.infinity,
            child: Stack(
              children: [
                Positioned.fill(
                  child: _supportsMaps
                      ? GoogleRouteMap(
                          key: const ValueKey('attendance-live-map'),
                          office: OfficeConfig(
                            id: office?.id ?? 'live',
                            name: 'Current Location',
                            address: '',
                            latitude: lat,
                            longitude: lng,
                            radiusMeters: office?.radiusMeters ?? 100,
                          ),
                          current: current,
                          accuracy: controller.accuracy,
                          height: mapHeight,
                          radius: 0,
                          showTag: false,
                          officeOnly: true,
                          showGeofenceCircles: false,
                          preferAddressForCurrent: true,
                          showLayerControls: false,
                          simplifiedLabels: true,
                          focusPosition: LatLng(lat, lng),
                        )
                      : Container(
                          color: const Color(0xFFEAF2FE),
                          alignment: Alignment.center,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.map_rounded,
                                size: 40,
                                color: AppColors.primary,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                pos == null
                                    ? 'Waiting for GPS…'
                                    : '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}',
                                style: GoogleFonts.outfit(
                                  fontSize: 12,
                                  color: AppColors.grey,
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
                Positioned(
                  top: 10,
                  right: 10,
                  child: Material(
                    color: Colors.white,
                    elevation: 2,
                    shadowColor: Colors.black26,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      onTap: locating ? null : onRefresh,
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: locating
                            ? const Padding(
                                padding: EdgeInsets.all(10),
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.primary,
                                ),
                              )
                            : const Icon(
                                Icons.my_location_rounded,
                                size: 20,
                                color: AppColors.primary,
                              ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// iPhone incoming-call style slide-to-action control.
class _SlideToAction extends StatefulWidget {
  final String label;
  final Color accent;
  final IconData icon;
  final bool enabled;
  final bool isLoading;
  final VoidCallback onCompleted;

  const _SlideToAction({
    super.key,
    required this.label,
    required this.accent,
    required this.icon,
    required this.enabled,
    required this.isLoading,
    required this.onCompleted,
  });

  @override
  State<_SlideToAction> createState() => _SlideToActionState();
}

class _SlideToActionState extends State<_SlideToAction>
    with SingleTickerProviderStateMixin {
  double _dragX = 0;
  late final AnimationController _hintController;

  static const double _thumbSize = 56;
  static const double _trackHeight = 64;
  static const double _horizontalInset = 4;

  @override
  void initState() {
    super.initState();
    _hintController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _hintController.dispose();
    super.dispose();
  }

  void _reset() {
    setState(() => _dragX = 0);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxDrag =
            (constraints.maxWidth - _thumbSize - (_horizontalInset * 2))
                .clamp(0.0, double.infinity);
        final progress = maxDrag == 0 ? 0.0 : (_dragX / maxDrag).clamp(0.0, 1.0);
        final fillColor = Color.lerp(
          widget.accent.withValues(alpha: 0.18),
          widget.accent.withValues(alpha: 0.45),
          progress,
        )!;

        return Container(
          height: _trackHeight,
          decoration: BoxDecoration(
            color: widget.accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(_trackHeight / 2),
            border: Border.all(color: widget.accent.withValues(alpha: 0.28)),
          ),
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              // Fill trail behind thumb
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(_trackHeight / 2),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: ((_dragX + _thumbSize / 2) /
                              constraints.maxWidth)
                          .clamp(0.0, 1.0),
                      child: Container(color: fillColor),
                    ),
                  ),
                ),
              ),

              // Hint label + chevrons
              IgnorePointer(
                child: Opacity(
                  opacity: (1 - progress * 1.4).clamp(0.0, 1.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const SizedBox(width: 28),
                      Text(
                        widget.isLoading ? 'Please wait…' : widget.label,
                        style: GoogleFonts.outfit(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: widget.accent,
                        ),
                      ),
                      const SizedBox(width: 8),
                      FadeTransition(
                        opacity: Tween(begin: 0.35, end: 1.0)
                            .animate(_hintController),
                        child: Icon(
                          Icons.keyboard_double_arrow_right_rounded,
                          color: widget.accent,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Draggable thumb
              Positioned(
                left: _horizontalInset + _dragX,
                child: GestureDetector(
                  onHorizontalDragUpdate: widget.enabled && !widget.isLoading
                      ? (details) {
                          setState(() {
                            _dragX =
                                (_dragX + details.delta.dx).clamp(0.0, maxDrag);
                          });
                        }
                      : null,
                  onHorizontalDragEnd: widget.enabled && !widget.isLoading
                      ? (_) {
                          if (_dragX >= maxDrag * 0.82) {
                            setState(() => _dragX = maxDrag);
                            widget.onCompleted();
                            Future.delayed(
                              const Duration(milliseconds: 250),
                              () {
                                if (mounted) _reset();
                              },
                            );
                          } else {
                            _reset();
                          }
                        }
                      : null,
                  child: Container(
                    width: _thumbSize,
                    height: _thumbSize,
                    decoration: BoxDecoration(
                      color: widget.accent,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: widget.accent.withValues(alpha: 0.35),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: widget.isLoading
                        ? const Padding(
                            padding: EdgeInsets.all(14),
                            child: CircularProgressIndicator(
                              strokeWidth: 2.4,
                              color: Colors.white,
                            ),
                          )
                        : Icon(widget.icon, color: Colors.white, size: 24),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
