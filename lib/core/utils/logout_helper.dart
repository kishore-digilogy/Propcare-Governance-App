import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../network/dio_client.dart';
import '../router/app_router.dart';
import '../services/device_info_service.dart';
import '../services/location_service.dart';
import '../services/location_tracking_service.dart';
import '../storage/hive_storage.dart';
import '../storage/storage_keys.dart';
import '../theme/app_theme.dart';
import '../../features/attendance/data/datasources/attendance_remote_datasource.dart';
import '../../features/auth/data/datasources/auth_remote_datasource.dart';

const _kSlate = Color(0xFF64748B);

/// Shared logout flow used by dashboard header and [AppTopHeader].
///
/// If the user is checked in, shows a warning that checkout + tracking stop
/// will run on Proceed. Cancel leaves the session as-is.
class LogoutHelper {
  LogoutHelper._();

  static bool get _isLocallyCheckedIn =>
      HiveStorage.get<bool>(StorageKeys.isDutyCheckedIn) ?? false;

  static Future<bool> _isServerCheckedIn() async {
    try {
      final active = await AttendanceRemoteDataSourceImpl()
          .getActiveAttendanceResult();
      return active.active;
    } catch (_) {
      return _isLocallyCheckedIn;
    }
  }

  static Future<void> showLogoutDialog(BuildContext context) async {
    final checkedIn = _isLocallyCheckedIn || await _isServerCheckedIn();
    if (!context.mounted) return;

    if (checkedIn) {
      await _showCheckedInLogoutDialog(context);
    } else {
      await _showNormalLogoutDialog(context);
    }
  }

  static Future<void> _showNormalLogoutDialog(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          contentPadding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(
                  color: Color(0xFFFFF1F2),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.logout_rounded,
                  color: Color(0xFFEF4444),
                  size: 28,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Log Out',
                style: GoogleFonts.outfit(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: AppColors.secondary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Are you sure you want to log out of PropCare Governance? You will need your credentials to log back in.',
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  color: _kSlate,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        side: const BorderSide(color: Color(0xFFE2E8F0)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        'Cancel',
                        style: GoogleFonts.outfit(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: _kSlate,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        await _performLogout(context);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFEF4444),
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        'Yes, Log Out',
                        style: GoogleFonts.outfit(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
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

  static Future<void> _showCheckedInLogoutDialog(BuildContext context) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        var busy = false;
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              contentPadding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: const BoxDecoration(
                      color: Color(0xFFFFF7ED),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.warning_amber_rounded,
                      color: Color(0xFFEA580C),
                      size: 28,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Check-In In Progress',
                    style: GoogleFonts.outfit(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: AppColors.secondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'You are currently checked in. If you log out, location tracking will stop and you will be checked out automatically.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.outfit(
                      fontSize: 13,
                      color: _kSlate,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => Navigator.of(ctx).pop(),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            side: const BorderSide(color: Color(0xFFE2E8F0)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Text(
                            'Cancel',
                            style: GoogleFonts.outfit(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: _kSlate,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: busy
                              ? null
                              : () async {
                                  setState(() => busy = true);
                                  final rootContext = context;
                                  try {
                                    await _forceCheckoutAndStopTracking();
                                  } catch (_) {
                                    // Still stop tracking so local state
                                    // is not stuck checked-in.
                                    try {
                                      await LocationTrackingService.instance
                                          .stopTracking();
                                    } catch (_) {}
                                    await HiveStorage.put(
                                      StorageKeys.isDutyCheckedIn,
                                      false,
                                    );
                                  }
                                  if (ctx.mounted) Navigator.of(ctx).pop();
                                  if (rootContext.mounted) {
                                    await _performLogout(rootContext);
                                  }
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFEA580C),
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  'Proceed',
                                  style: GoogleFonts.outfit(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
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
      },
    );
  }

  /// Check out via API (best-effort) and stop local tracking.
  static Future<void> _forceCheckoutAndStopTracking() async {
    // Flush any queued pings BEFORE punch-out so backend does not skip them as afterCheckOut.
    try {
      await LocationTrackingService.instance
          .ensureAllPendingPingsSyncedForCheckout();
    } catch (_) {}

    try {
      final loc = await LocationService.getCurrentLocation();
      final device = await DeviceInfoService.buildDevicePayload();
      await AttendanceRemoteDataSourceImpl().dutyCheckOut(
        latitude: loc.latitude,
        longitude: loc.longitude,
        accuracy: loc.accuracy,
        capturedAt: loc.capturedAt,
        batteryPercent: loc.batteryPercent,
        gpsEnabled: true,
        device: device,
        mockLocation: false,
        locationPermission: 'granted',
      );
    } catch (_) {
      // Continue with local cleanup even if API checkout fails.
    }

    await HiveStorage.put(StorageKeys.isDutyCheckedIn, false);
    await LocationTrackingService.instance.stopTracking();
    await HiveStorage.delete(StorageKeys.activeTrackingActivityId);
    await HiveStorage.delete(StorageKeys.activeTrackingSiteId);
    await HiveStorage.delete(StorageKeys.activeTrackingSessionId);
  }

  static Future<void> _performLogout(BuildContext context) async {
    try {
      await AuthRemoteDataSourceImpl(dio: DioClient.instance).logout();
    } catch (_) {}
    await HiveStorage.clearAuth();
    if (context.mounted) {
      context.go(AppRoutes.login);
    }
  }
}
