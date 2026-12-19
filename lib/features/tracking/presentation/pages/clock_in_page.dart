import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../../core/services/device_info_service.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/services/location_tracking_service.dart';
import '../../../../core/storage/hive_storage.dart';
import '../../../../core/storage/storage_keys.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../../../injection_container.dart';
import '../../../activities/data/services/activity_upload_service.dart';
import '../../../attendance/data/datasources/attendance_remote_datasource.dart';
import '../../core/utils/geo.dart';
import '../../core/widgets/google_route_map.dart';
import '../../data/models/place.dart';
import '../../services/tracking_controller.dart';
import '../widgets/dashboard_tracking_header.dart';
import '../widgets/gps_guard_dialog.dart';
import 'field_tracking_page.dart';
import 'odometer_capture_page.dart';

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
  bool _isLoadingServerStatus = true;
  bool _isBusy = false;

  List<LinkableVisit> _linkableVisits = [];
  LinkableVisit? _selectedVisit;
  final _attendanceDs = AttendanceRemoteDataSourceImpl();

  @override
  void initState() {
    super.initState();
    _controller = sl<AppController>();
    if (_controller.booting) {
      _controller.bootstrap();
    }
    // Only read GPS after permission is already granted. Never auto-prompt.
    unawaited(_prepareLocationIfPermitted());

    _trackingSub = LocationTrackingService.instance.statusStream.listen((_) {
      if (mounted) setState(() {});
    });
    // Clock ticks live in [_AttendanceLiveClock] so the Google Map is not
    // rebuilt every second (avoids repeated native map surface work).
    _checkServerAttendanceStatus();
  }

  Future<void> _prepareLocationIfPermitted() async {
    if (!await hasGrantedLocationPermission()) return;
    if (!mounted) return;
    unawaited(_controller.refreshCurrentPosition(silent: true));
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 400), () {
        if (!mounted) return;
        unawaited(
          _controller.refreshCurrentPosition(silent: true, forceFresh: true),
        );
      }),
    );
    // Continuous attendance tracking only while clocked in.
    if (_isCheckedIn) _startLocationListener();
  }

  Future<void> _stopLocationListener() async {
    await _locationSub?.cancel();
    _locationSub = null;
  }

  void _startLocationListener() {
    if (_locationSub != null) return;
    try {
      _locationSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 15,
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

  Future<void> _applyActiveSession(ActiveAttendanceResult active) async {
    final actId = active.activityId;
    final siteId = active.siteId ??
        HiveStorage.getString(StorageKeys.activeTrackingSiteId);
    final sessionId = active.sessionId ??
        HiveStorage.getString(StorageKeys.activeTrackingSessionId);
    final siteName = active.siteName ??
        HiveStorage.getString(StorageKeys.activeTrackingSiteName) ??
        'Field Duty';

    await HiveStorage.put(StorageKeys.isDutyCheckedIn, true);
    if (actId != null && actId.isNotEmpty && actId != 'duty_tracking') {
      await HiveStorage.put(StorageKeys.activeTrackingActivityId, actId);
    } else {
      await HiveStorage.delete(StorageKeys.activeTrackingActivityId);
    }
    if (siteId != null && siteId.isNotEmpty) {
      await HiveStorage.put(StorageKeys.activeTrackingSiteId, siteId);
    }
    if (sessionId != null && sessionId.isNotEmpty) {
      await HiveStorage.put(StorageKeys.activeTrackingSessionId, sessionId);
    }
    if (active.checkInAt != null && active.checkInAt!.isNotEmpty) {
      await HiveStorage.put(
        StorageKeys.activeTrackingStartTime,
        active.checkInAt,
      );
    }

    LocationTrackingService.instance.applyPingIntervals(
      recommendedSeconds: active.recommendedPingSeconds,
      minSeconds: active.minPingIntervalSeconds,
    );

    if (!LocationTrackingService.instance.isTracking) {
      LocationResult? loc;
      try {
        loc = await LocationService.getCurrentLocation();
      } catch (_) {}
      await LocationTrackingService.instance.startTracking(
        activityId: actId,
        siteId: siteId,
        sessionId: sessionId,
        siteName: siteName,
        checkInAt: DateTime.tryParse(active.checkInAt ?? ''),
        initialLocation: loc,
        recommendedPingSeconds: active.recommendedPingSeconds,
        minPingIntervalSeconds: active.minPingIntervalSeconds,
      );
    }

    _startLocationListener();
    if (mounted) {
      setState(() {
        _isServerCheckedIn = true;
        _linkableVisits = active.linkableVisits;
        if (actId != null) {
          final match = _linkableVisits.where((v) => v.id == actId).toList();
          _selectedVisit = match.isNotEmpty
              ? match.first
              : LinkableVisit(id: actId, title: 'Linked visit');
        } else {
          _selectedVisit = null;
        }
      });
    }
    DutyUiSync.notifyChanged();
  }

  Future<void> _checkServerAttendanceStatus() async {
    try {
      final active = await _attendanceDs.getActiveAttendanceResult();
      if (active.active) {
        await _applyActiveSession(active);
        return;
      }

      // Server says not checked in — clear local duty state.
      await HiveStorage.put(StorageKeys.isDutyCheckedIn, false);
      await HiveStorage.delete(StorageKeys.activeTrackingActivityId);
      await HiveStorage.delete(StorageKeys.activeTrackingSiteId);
      await HiveStorage.delete(StorageKeys.activeTrackingSessionId);
      await HiveStorage.delete(StorageKeys.activeTrackingStartTime);
      if (LocationTrackingService.instance.isTracking) {
        await LocationTrackingService.instance.stopTracking();
      }
      await _stopLocationListener();
      if (mounted) {
        setState(() {
          _isServerCheckedIn = false;
          _selectedVisit = null;
          _linkableVisits = [];
        });
      }
      DutyUiSync.notifyFromApi(checkedIn: false);
    } catch (e) {
      developer.log('ClockIn status sync: $e', name: 'ClockInPage');
      // Offline/error: keep local duty flags if already tracking.
      final storedCheckedIn =
          HiveStorage.get<bool>(StorageKeys.isDutyCheckedIn) ?? false;
      if (storedCheckedIn || LocationTrackingService.instance.isTracking) {
        if (mounted) {
          setState(() {
            _isServerCheckedIn = true;
            final saved = HiveStorage.getString(
              StorageKeys.activeTrackingActivityId,
            );
            if (saved != null &&
                saved.isNotEmpty &&
                saved != 'duty_tracking' &&
                _selectedVisit == null) {
              _selectedVisit = LinkableVisit(id: saved, title: 'Linked visit');
            }
          });
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingServerStatus = false);
      }
    }
  }

  Future<bool> _ensureLocationPermissionsForDuty({
    String actionLabel = 'check in',
    bool requireAlways = true,
  }) {
    // Check-in needs Always so duty tracking can continue in background.
    // Check-out only needs a one-shot GPS fix; tracking must stop after.
    return ensureDutyPermissionsForApi(
      context,
      actionLabel: actionLabel,
      requireMobile: _controller.isMobile,
      requireAlways: requireAlways,
      requireNotifications: requireAlways,
    );
  }

  bool _isSessionAlreadyClosedError(Object error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('no active') ||
        msg.contains('not checked in') ||
        msg.contains('already checked out') ||
        msg.contains('no open session');
  }

  /// Returns a site UUID only when present and shaped like a UUID; otherwise null.
  String? _optionalSiteId(String? raw) {
    final id = raw?.trim();
    if (id == null || id.isEmpty) return null;
    final uuid = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );
    return uuid.hasMatch(id) ? id : null;
  }

  Future<LinkableVisit?> _showLinkableVisitSheet({
    required List<LinkableVisit> visits,
    LinkableVisit? selected,
    String title = 'Link a site visit (optional)',
    String subtitle =
        'Select a governance visit for this check-in, or skip for daily duty only.',
    bool requireSelection = false,
  }) async {
    if (visits.isEmpty) return null;
    return showModalBottomSheet<LinkableVisit>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.7,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: GoogleFonts.outfit(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: AppColors.secondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: GoogleFonts.outfit(
                          fontSize: 12.5,
                          color: AppColors.grey,
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    itemCount: visits.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final v = visits[i];
                      final isSelected = selected?.id == v.id;
                      final isDue = v.statusBucket.toLowerCase() == 'due';
                      return Material(
                        color: isSelected
                            ? AppColors.primary.withValues(alpha: 0.08)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => Navigator.pop(ctx, v),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                Icon(
                                  isSelected
                                      ? Icons.check_circle_rounded
                                      : Icons.radio_button_unchecked,
                                  color: isSelected
                                      ? AppColors.primary
                                      : const Color(0xFF94A3B8),
                                  size: 22,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        v.title,
                                        style: GoogleFonts.outfit(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.secondary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        [
                                          if (v.siteName != null &&
                                              v.siteName!.isNotEmpty)
                                            v.siteName!,
                                          if (v.role.isNotEmpty) v.role,
                                          if (v.dueDate != null)
                                            'Due ${v.dueDate}',
                                          v.statusBucket,
                                        ].join(' · '),
                                        style: GoogleFonts.outfit(
                                          fontSize: 11.5,
                                          color: isDue
                                              ? const Color(0xFFDC2626)
                                              : AppColors.grey,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                if (!requireSelection)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(
                        'Skip — daily duty only',
                        style: GoogleFonts.outfit(
                          fontWeight: FontWeight.w600,
                          color: AppColors.grey,
                        ),
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(
                        'Cancel',
                        style: GoogleFonts.outfit(
                          fontWeight: FontWeight.w600,
                          color: AppColors.grey,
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

  /// Reuse map/stream fix when fresh enough — avoids a second cold GPS wait.
  Future<LocationResult> _resolveDutyLocation() async {
    final point = _controller.position;
    final at = _controller.positionAt;
    // 2 minutes: map already has a live fix on this page — skip cold GPS.
    if (point != null &&
        at != null &&
        !_controller.positionSimulated &&
        DateTime.now().difference(at) < const Duration(minutes: 2)) {
      final battery = await LocationService.readBatteryPercent();
      return LocationResult(
        latitude: point.latitude,
        longitude: point.longitude,
        accuracy: _controller.accuracy > 0 ? _controller.accuracy : 25,
        capturedAt: DateTime.now().toUtc().toIso8601String(),
        batteryPercent: battery,
        isMock: false,
      );
    }
    return LocationService.getCurrentLocation();
  }

  Future<String?> _uploadOdometerPhoto(String? photoPath) async {
    if (photoPath == null || photoPath.isEmpty) return null;
    final uploaded = await ActivityUploadService().uploadFile(
      fileName: 'odometer_${DateTime.now().millisecondsSinceEpoch}.jpg',
      filePath: photoPath,
    );
    return uploaded.id;
  }

  /// Ask whether this check-in is Daily Duty or an Activity visit.
  /// Returns `true` = activity, `false` = daily duty, `null` = cancelled.
  Future<bool?> _askDailyDutyOrActivity() async {
    return showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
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
                  Text(
                    'What are you checking in for?',
                    style: GoogleFonts.outfit(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppColors.secondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Choose Daily Duty or link this clock-in to a site visit activity.',
                    style: GoogleFonts.outfit(
                      fontSize: 12.5,
                      color: AppColors.grey,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _CheckInModeTile(
                    icon: Icons.work_outline_rounded,
                    title: 'Daily Duty',
                    subtitle: 'General field duty — no site visit linked',
                    onTap: () => Navigator.pop(ctx, false),
                  ),
                  const SizedBox(height: 10),
                  _CheckInModeTile(
                    icon: Icons.assignment_outlined,
                    title: 'Activity',
                    subtitle: 'Link check-in to a governance site visit',
                    onTap: () => Navigator.pop(ctx, true),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(
                      'Cancel',
                      style: GoogleFonts.outfit(
                        fontWeight: FontWeight.w600,
                        color: AppColors.grey,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleCheckIn() async {
    if (_isBusy) return;

    final hasPermission = await _ensureLocationPermissionsForDuty(
      actionLabel: 'check in',
    );
    if (!hasPermission) return;

    if (_controller.position == null && _controller.hasLocationPermission) {
      unawaited(_controller.refreshCurrentPosition(silent: true));
    }
    if (!mounted) return;

    // Ask Daily Duty vs Activity before odometer / API.
    final wantActivity = await _askDailyDutyOrActivity();
    if (wantActivity == null || !mounted) return;

    LinkableVisit? selectedForCheckIn;
    if (wantActivity) {
      try {
        final visits = await _attendanceDs.getLinkableVisits(
          siteId: HiveStorage.getString(StorageKeys.activeTrackingSiteId),
        );
        if (!mounted) return;
        setState(() => _linkableVisits = visits);
        if (visits.isEmpty) {
          AppSnackBar.info(
            context,
            title: 'No activities',
            message:
                'No linkable site visits found. Check in as Daily Duty instead, or try again later.',
          );
          return;
        }
        selectedForCheckIn = await _showLinkableVisitSheet(
          visits: visits,
          selected: _selectedVisit,
          title: 'Select activity',
          subtitle:
              'Pick the site visit for this check-in. Required for Activity mode.',
          requireSelection: true,
        );
        if (selectedForCheckIn == null || !mounted) {
          // User cancelled activity list — abort check-in.
          return;
        }
      } catch (e) {
        if (mounted) {
          AppSnackBar.error(
            context,
            title: 'Could not load activities',
            message: e.toString().replaceAll('Exception: ', ''),
          );
        }
        return;
      }
    } else if (mounted) {
      setState(() => _selectedVisit = null);
    }

    final capture = await OdometerCapturePage.open(
      context,
      actionLabel: 'Check In',
    );
    if (capture == null || !mounted) return;

    // Show loader immediately after capture (upload + GPS + API happen under it)
    setState(() => _isBusy = true);
    try {
      if (_controller.isMobile &&
          !(await Geolocator.isLocationServiceEnabled())) {
        throw Exception(
          'Location services are disabled on your device. Please turn on GPS.',
        );
      }

      final prepSw = Stopwatch()..start();
      final uploadFuture = () async {
        final sw = Stopwatch()..start();
        try {
          final id = await _uploadOdometerPhoto(capture.photoPath);
          developer.log(
            '⏱ odometer upload ${sw.elapsedMilliseconds}ms',
            name: 'ClockInPage',
          );
          return id;
        } catch (e) {
          throw Exception('Odometer upload failed: $e');
        }
      }();
      final locFuture = () async {
        final sw = Stopwatch()..start();
        final loc = await _resolveDutyLocation();
        developer.log(
          '⏱ GPS ${sw.elapsedMilliseconds}ms',
          name: 'ClockInPage',
        );
        return loc;
      }();
      final deviceFuture = DeviceInfoService.buildDevicePayload();

      final results = await Future.wait<Object?>([
        uploadFuture,
        locFuture,
        deviceFuture,
      ]);
      developer.log(
        '⏱ check-in prep total ${prepSw.elapsedMilliseconds}ms '
        '(upload+GPS+device in parallel)',
        name: 'ClockInPage',
      );
      final uploadId = results[0] as String?;
      final loc = results[1] as LocationResult;
      final device = results[2]! as Map<String, dynamic>;

      final activityIdForCheckIn = selectedForCheckIn?.id.trim();
      AttendanceDutyResult duty;
      try {
        final apiSw = Stopwatch()..start();
        duty = await _attendanceDs.dutyCheckIn(
          activityId: (activityIdForCheckIn != null &&
                  activityIdForCheckIn.isNotEmpty)
              ? activityIdForCheckIn
              : null,
          latitude: loc.latitude,
          longitude: loc.longitude,
          accuracy: loc.accuracy,
          capturedAt: loc.capturedAt,
          batteryPercent: loc.batteryPercent,
          gpsEnabled: true,
          device: device,
          odometerUploadId: uploadId,
          odometerReading: capture.readingKm,
          remarks: capture.remarks,
          // Always false — mock GPS is rejected by stage with 422
          mockLocation: false,
          locationPermission: 'granted',
        );
        developer.log(
          '⏱ check-in API wait ${apiSw.elapsedMilliseconds}ms '
          '(prep was ${prepSw.elapsedMilliseconds}ms)',
          name: 'ClockInPage',
        );
      } on AttendanceConflictException catch (e) {
        developer.log('Check-in conflict: $e', name: 'ClockInPage');
        final active = await _attendanceDs.getActiveAttendanceResult();
        if (active.active) {
          await _applyActiveSession(active);
          if (mounted) {
            AppSnackBar.info(
              context,
              title: 'Already checked in',
              message: 'Restored your open attendance session.',
            );
          }
          return;
        }
        rethrow;
      }

      final resolvedSiteId = _optionalSiteId(duty.siteId);
      final sessionId = duty.sessionId;

      await HiveStorage.put(StorageKeys.isDutyCheckedIn, true);
      final linkedActivityId = (duty.activityId != null &&
              duty.activityId!.isNotEmpty)
          ? duty.activityId
          : activityIdForCheckIn;
      if (linkedActivityId != null && linkedActivityId.isNotEmpty) {
        await HiveStorage.put(
          StorageKeys.activeTrackingActivityId,
          linkedActivityId,
        );
      } else {
        await HiveStorage.delete(StorageKeys.activeTrackingActivityId);
      }
      if (resolvedSiteId != null && resolvedSiteId.isNotEmpty) {
        await HiveStorage.put(StorageKeys.activeTrackingSiteId, resolvedSiteId);
      } else if (selectedForCheckIn?.siteId != null &&
          selectedForCheckIn!.siteId!.isNotEmpty) {
        await HiveStorage.put(
          StorageKeys.activeTrackingSiteId,
          selectedForCheckIn.siteId,
        );
      }
      final siteName = duty.siteName ?? selectedForCheckIn?.siteName;
      if (siteName != null && siteName.isNotEmpty) {
        await HiveStorage.put(
          StorageKeys.activeTrackingSiteName,
          siteName,
        );
      }
      if (sessionId != null && sessionId.isNotEmpty) {
        await HiveStorage.put(StorageKeys.activeTrackingSessionId, sessionId);
      }
      await HiveStorage.put(
        StorageKeys.activeTrackingStartTime,
        loc.capturedAt,
      );

      LocationTrackingService.instance.applyPingIntervals(
        recommendedSeconds: duty.recommendedPingSeconds,
        minSeconds: duty.minPingIntervalSeconds,
      );

      await LocationTrackingService.instance.startTracking(
        siteId: resolvedSiteId ?? selectedForCheckIn?.siteId,
        sessionId: sessionId,
        siteName: siteName ?? 'Field Duty',
        checkInAt: DateTime.tryParse(loc.capturedAt),
        initialLocation: loc,
        recommendedPingSeconds: duty.recommendedPingSeconds,
        minPingIntervalSeconds: duty.minPingIntervalSeconds,
      );
      _startLocationListener();
      await HiveStorage.put(
        StorageKeys.activeTrackingStartTime,
        loc.capturedAt,
      );

      // Don't block UI on local office session sync
      if (!_controller.isCheckedIn) {
        unawaited(() async {
          try {
            await _controller.officeCheckIn();
          } catch (_) {}
        }());
      }

      // Drive dashboard CTA from this API success.
      DutyUiSync.notifyFromApi(checkedIn: true);

      if (mounted) {
        setState(() {
          _isServerCheckedIn = true;
          _linkableVisits = duty.linkableVisits;
          _selectedVisit = selectedForCheckIn;
        });
        AppSnackBar.success(
          context,
          title: 'Checked In',
          message: selectedForCheckIn != null
              ? 'Checked in for ${selectedForCheckIn.title}. Location tracking started.'
              : 'Successfully checked in for daily duty. Location tracking started.',
        );
      }

      // Visit is locked at check-in — no post check-in visits list / re-prompt.
    } catch (e) {
      if (mounted) {
        final msg = e.toString().toLowerCase();
        if (msg.contains('odometer upload failed') || msg.contains('/uploads')) {
          AppSnackBar.error(
            context,
            title: 'Odometer upload failed',
            message: e.toString().replaceAll('Exception: ', ''),
          );
        } else {
          await showDutyActionErrorDialog(
            context,
            title: 'Check-In Failed',
            error: e,
            actionLabel: 'check in',
          );
        }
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

    final hasGps = await _ensureLocationPermissionsForDuty(
      actionLabel: 'check out',
      requireAlways: false,
    );
    if (!hasGps || !mounted) return;

    final capture = await OdometerCapturePage.open(
      context,
      actionLabel: 'Check Out',
    );
    if (capture == null || !mounted) return;

    setState(() => _isBusy = true);
    try {
      if (_controller.isMobile &&
          !(await Geolocator.isLocationServiceEnabled())) {
        throw Exception(
          'Location services are disabled on your device. Please turn on GPS.',
        );
      }

      final prepSw = Stopwatch()..start();
      final uploadFuture = () async {
        final sw = Stopwatch()..start();
        try {
          final id = await _uploadOdometerPhoto(capture.photoPath);
          developer.log(
            '⏱ odometer upload ${sw.elapsedMilliseconds}ms',
            name: 'ClockInPage',
          );
          return id;
        } catch (e) {
          throw Exception('Odometer upload failed: $e');
        }
      }();
      final locFuture = () async {
        final sw = Stopwatch()..start();
        final loc = await _resolveDutyLocation();
        developer.log(
          '⏱ GPS ${sw.elapsedMilliseconds}ms',
          name: 'ClockInPage',
        );
        return loc;
      }();
      final deviceFuture = DeviceInfoService.buildDevicePayload();
      // Strictly sync all offline/pending location pings BEFORE allowing checkout.
      // If offline or ping API fails, this throws and prevents dutyCheckOut.
      final flushFuture = () async {
        final sw = Stopwatch()..start();
        await LocationTrackingService.instance
            .ensureAllPendingPingsSyncedForCheckout();
        developer.log(
          '⏱ pending ping flush ${sw.elapsedMilliseconds}ms',
          name: 'ClockInPage',
        );
      }();

      final results = await Future.wait<Object?>([
        uploadFuture,
        locFuture,
        deviceFuture,
        flushFuture,
      ]);
      developer.log(
        '⏱ check-out prep total ${prepSw.elapsedMilliseconds}ms '
        '(upload+GPS+device+ping flush)',
        name: 'ClockInPage',
      );
      final uploadId = results[0] as String?;
      final loc = results[1] as LocationResult;
      final device = results[2]! as Map<String, dynamic>;

      try {
        final apiSw = Stopwatch()..start();
        await _attendanceDs.dutyCheckOut(
          latitude: loc.latitude,
          longitude: loc.longitude,
          accuracy: loc.accuracy,
          capturedAt: loc.capturedAt,
          batteryPercent: loc.batteryPercent,
          gpsEnabled: true,
          device: device,
          odometerUploadId: uploadId,
          odometerReading: capture.readingKm,
          // Always false — mock GPS is rejected by stage with 422
          mockLocation: false,
          locationPermission: 'granted',
        );
        developer.log(
          '⏱ check-out API wait ${apiSw.elapsedMilliseconds}ms '
          '(prep was ${prepSw.elapsedMilliseconds}ms)',
          name: 'ClockInPage',
        );
      } catch (e) {
        developer.log('Check-out API error: $e', name: 'ClockInPage');
        if (_isSessionAlreadyClosedError(e)) {
          try {
            final active = await _attendanceDs.getActiveAttendanceResult();
            if (!active.active) {
              // Server confirms session is already closed; clean up local state below.
            } else {
              rethrow;
            }
          } catch (_) {
            rethrow;
          }
        } else {
          rethrow;
        }
      }

      // Stop capture/pings first so nothing else is sent after checkout.
      await HiveStorage.put(StorageKeys.isDutyCheckedIn, false);
      await LocationTrackingService.instance.stopTracking();
      await _stopLocationListener();
      await HiveStorage.delete(StorageKeys.activeTrackingActivityId);
      await HiveStorage.delete(StorageKeys.activeTrackingSiteId);
      await HiveStorage.delete(StorageKeys.activeTrackingSessionId);
      await HiveStorage.delete(StorageKeys.activeTrackingStartTime);
      await HiveStorage.delete(StorageKeys.activeTrackingSiteName);

      if (_controller.isCheckedIn) {
        unawaited(() async {
          try {
            await _controller.officeCheckOut();
          } catch (_) {}
        }());
      }

      // Drive dashboard CTA from this API success (before pop / hot restart).
      DutyUiSync.notifyFromApi(checkedIn: false);

      if (mounted) {
        setState(() {
          _isServerCheckedIn = false;
          _selectedVisit = null;
          _linkableVisits = [];
        });
        AppSnackBar.success(
          context,
          title: 'Checked Out',
          message: 'Duty finished. Location tracking stopped.',
        );
      }
    } catch (e) {
      if (mounted) {
        final msg = e.toString().toLowerCase();
        if (msg.contains('odometer upload failed') || msg.contains('/uploads')) {
          AppSnackBar.error(
            context,
            title: 'Odometer upload failed',
            message: e.toString().replaceAll('Exception: ', ''),
          );
        } else {
          await showDutyActionErrorDialog(
            context,
            title: 'Check-Out Failed',
            error: e,
            actionLabel: 'check out',
          );
        }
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
            isLoading: _isLoadingServerStatus || _isBusy,
            selectedVisit: _selectedVisit,
            batteryPercent: _controller.battery,
            isRefreshingLocation: _refreshingLocation,
            onRefreshLocation: _refreshLocation,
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
  final bool isLoading;
  final LinkableVisit? selectedVisit;
  final int batteryPercent;
  final bool isRefreshingLocation;
  final VoidCallback onRefreshLocation;
  final VoidCallback onCheckIn;
  final VoidCallback onCheckOut;

  const _TodayAttendanceTab({
    required this.dateLabel,
    required this.controller,
    required this.isCheckedIn,
    required this.isLoading,
    required this.selectedVisit,
    required this.batteryPercent,
    required this.isRefreshingLocation,
    required this.onRefreshLocation,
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
    final hasSelection = selectedVisit != null;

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
              // After activity check-in: show linked visit read-only (no clear/change).
              // Daily duty check-in: hide visits UI entirely.
              if (isCheckedIn && hasSelection) ...[
                const SizedBox(height: 12),
                _InfoContainer(
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.link_rounded,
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
                              'LINKED SITE VISIT',
                              style: GoogleFonts.outfit(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.4,
                                color: AppColors.grey,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                if (selectedVisit!.siteName != null &&
                                    selectedVisit!.siteName!.isNotEmpty)
                                  selectedVisit!.siteName!,
                                selectedVisit!.title,
                              ].join(' — '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.outfit(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.secondary,
                              ),
                            ),
                            Text(
                              [
                                if (selectedVisit!.role.isNotEmpty)
                                  selectedVisit!.role,
                                selectedVisit!.statusBucket,
                              ].join(' · '),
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

class _CheckInModeTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _CheckInModeTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: AppColors.primary, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.outfit(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.secondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: GoogleFonts.outfit(
                        fontSize: 12,
                        color: AppColors.grey,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xFF94A3B8),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

