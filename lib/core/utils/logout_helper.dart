import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../network/dio_client.dart';
import '../router/app_router.dart';
import '../services/location_tracking_service.dart';
import '../storage/hive_storage.dart';
import '../storage/storage_keys.dart';
import '../theme/app_theme.dart';
import '../../features/auth/data/datasources/auth_remote_datasource.dart';
import '../../features/tracking/presentation/widgets/dashboard_tracking_header.dart';
import '../../features/tracking/services/tracking_controller.dart';
import '../../injection_container.dart';

const _kSlate = Color(0xFF64748B);

/// Shared logout flow used by dashboard header and [AppTopHeader].
///
/// As of now: always shows the normal logout confirm (no check-in warning).
/// Checked-in users can log out; local tracking is stopped quietly.
class LogoutHelper {
  LogoutHelper._();

  static bool get _isLocallyCheckedIn =>
      HiveStorage.get<bool>(StorageKeys.isDutyCheckedIn) ?? false;

  /// Opens the normal logout confirm immediately.
  /// Check-in warning dialog is hidden for now.
  static Future<void> showLogoutDialog(BuildContext context) async {
    if (!context.mounted) return;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _LogoutConfirmDialog(rootContext: context),
    );
  }

  /// Clears sticky check-out banner / duty CTA so the next login starts clean.
  static void clearSessionUi() {
    try {
      sl<AppController>().clearUiForLogout();
    } catch (_) {}
    DutyUiSync.resetForLogout();
  }

  /// Quiet local cleanup if duty was checked in — no ping flush / no checkout API.
  static Future<void> _stopTrackingQuietly() async {
    if (!_isLocallyCheckedIn) {
      // Still clear tracking leftovers if any.
      try {
        await LocationTrackingService.instance
            .stopTracking()
            .timeout(const Duration(seconds: 2));
      } catch (_) {}
      return;
    }

    try {
      await LocationTrackingService.instance
          .stopTracking()
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
    await HiveStorage.put(StorageKeys.isDutyCheckedIn, false);
    await HiveStorage.delete(StorageKeys.activeTrackingActivityId);
    await HiveStorage.delete(StorageKeys.activeTrackingSiteId);
    await HiveStorage.delete(StorageKeys.activeTrackingSessionId);
  }

  static Future<void> _performLogout(BuildContext context) async {
    // Don't block logout on tracking / pings.
    unawaited(_stopTrackingQuietly());

    clearSessionUi();

    try {
      await AuthRemoteDataSourceImpl(dio: DioClient.instance)
          .logout()
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
    await HiveStorage.clearAuth();
    if (context.mounted) {
      context.go(AppRoutes.login);
    }
  }
}

class _LogoutConfirmDialog extends StatefulWidget {
  final BuildContext rootContext;

  const _LogoutConfirmDialog({required this.rootContext});

  @override
  State<_LogoutConfirmDialog> createState() => _LogoutConfirmDialogState();
}

class _LogoutConfirmDialogState extends State<_LogoutConfirmDialog> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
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
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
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
                  onPressed: _busy
                      ? null
                      : () async {
                          setState(() => _busy = true);
                          // Keep dialog open with loader until login navigation.
                          final navContext = widget.rootContext.mounted
                              ? widget.rootContext
                              : context;
                          await LogoutHelper._performLogout(navContext);
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEF4444),
                    disabledBackgroundColor:
                        const Color(0xFFEF4444).withValues(alpha: 0.75),
                    disabledForegroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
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
  }
}
