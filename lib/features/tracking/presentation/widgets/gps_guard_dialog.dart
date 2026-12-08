import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/constants/app_assets.dart';
import '../../../../core/services/location_service.dart';

/// Recommended in-app disclosure before the system location permission prompt.
/// Returns `true` when the user taps Continue.
Future<bool> showBackgroundLocationDisclosureDialog(
  BuildContext context,
) async {
  if (!context.mounted) return false;
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (ctx) => const _BackgroundLocationDisclosureDialog(),
  );
  return result ?? false;
}

class _BackgroundLocationDisclosureDialog extends StatelessWidget {
  const _BackgroundLocationDisclosureDialog();

  static const _yellow = Color(0xFFD4A017);
  static const _title = Color(0xFF0F172A);
  static const _body = Color(0xFF475569);
  static const _border = Color(0xFFE8EDF2);

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.of(context).size.height * 0.86;

    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: 0.18),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 420, maxHeight: maxH),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Illustration
                Container(
                  height: 148,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: _border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: Image.asset(
                          AppAssets.attendanceHeaderIllustration,
                          fit: BoxFit.contain,
                        ),
                      ),
                      Positioned(
                        right: 10,
                        bottom: 8,
                        child: Image.asset(
                          AppAssets.youAreHere,
                          height: 44,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF8E7),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _yellow.withValues(alpha: 0.35),
                        ),
                      ),
                      child: const Icon(
                        Icons.my_location_rounded,
                        color: _yellow,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Background Location Access',
                        style: GoogleFonts.outfit(
                          color: _title,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'We use location so PropCare can track site visits and attendance reliably.',
                  style: GoogleFonts.outfit(
                    color: _body,
                    fontSize: 13.5,
                    height: 1.45,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                const SizedBox(height: 14),

                _DisclosurePoint(
                  icon: Icons.route_rounded,
                  color: const Color(0xFF0EA5E9),
                  text:
                      'Collects location for site visit tracking, attendance verification and halt detection — even when the app is closed or not in use.',
                ),
                const SizedBox(height: 10),
                _DisclosurePoint(
                  icon: Icons.shield_outlined,
                  color: const Color(0xFF22C55E),
                  text:
                      'Stored securely and visible to your authorized reporting managers. Review history anytime under Attendance.',
                ),
                const SizedBox(height: 10),
                _DisclosurePoint(
                  icon: Icons.notifications_active_outlined,
                  color: const Color(0xFFF59E0B),
                  text:
                      'You’ll get notifications while background location tracking is active.',
                ),

                const SizedBox(height: 20),
                SizedBox(
                  height: 48,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(context, true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _yellow,
                      foregroundColor: Colors.black,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      'Continue',
                      style: GoogleFonts.outfit(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: Colors.black,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  style: TextButton.styleFrom(
                    foregroundColor: _body,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  child: Text(
                    'Not Now',
                    style: GoogleFonts.outfit(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DisclosurePoint extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  const _DisclosurePoint({
    required this.icon,
    required this.color,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE8EDF2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 17, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: GoogleFonts.outfit(
                color: const Color(0xFF334155),
                fontSize: 12.5,
                height: 1.45,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows an alert asking the user to turn on device GPS and opens location settings.
Future<void> showTurnOnGpsDialog(
  BuildContext context, {
  String actionLabel = 'check in or check out',
}) async {
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          const Icon(
            Icons.location_disabled_rounded,
            color: Color(0xFFEF4444),
            size: 22,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Please Turn On GPS',
              style: GoogleFonts.outfit(
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
          ),
        ],
      ),
      content: Text(
        'Device GPS is turned off. Please turn on GPS to $actionLabel. Users can only check in or check out while GPS is turned on.',
        style: GoogleFonts.outfit(
          fontSize: 13.5,
          color: const Color(0xFF475569),
          height: 1.4,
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
}

/// Shows an alert when location permission is denied or permanently denied.
Future<void> showLocationPermissionDialog(
  BuildContext context, {
  String actionLabel = 'record attendance',
}) async {
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          const Icon(
            Icons.security_rounded,
            color: Color(0xFFEF4444),
            size: 22,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Location Permission Needed',
              style: GoogleFonts.outfit(
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
          ),
        ],
      ),
      content: Text(
        'Location access is required to $actionLabel. Please allow location permission in Settings.',
        style: GoogleFonts.outfit(
          fontSize: 13.5,
          color: const Color(0xFF475569),
          height: 1.4,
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
}

/// Ensures GPS is switched on and location permission is granted on mobile before
/// allowing duty check-in or check-out.
Future<bool> ensureGpsEnabledForDuty(
  BuildContext context, {
  required String actionLabel,
  bool requireMobile = true,
  bool requestBackgroundPermission = false,
  bool showDisclosure = true,
}) async {
  if (!requireMobile) return true;

  final isGpsEnabled = await Geolocator.isLocationServiceEnabled();
  if (!isGpsEnabled) {
    if (context.mounted) {
      await showTurnOnGpsDialog(context, actionLabel: actionLabel);
    }
    return false;
  }

  var permission = await Geolocator.checkPermission();
  final willRequestForeground = permission == LocationPermission.denied;
  final willRequestBackground = requestBackgroundPermission &&
      permission != LocationPermission.always &&
      permission != LocationPermission.deniedForever;

  if (showDisclosure && (willRequestForeground || willRequestBackground)) {
    if (!context.mounted) return false;
    final accepted = await showBackgroundLocationDisclosureDialog(context);
    if (!accepted || !context.mounted) return false;
  }

  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.denied ||
      permission == LocationPermission.deniedForever) {
    if (context.mounted) {
      await showLocationPermissionDialog(context, actionLabel: actionLabel);
    }
    return false;
  }

  if (requestBackgroundPermission && permission != LocationPermission.always) {
    try {
      await Permission.locationAlways.request();
    } catch (_) {}
  }

  return true;
}

/// Shows an informative alert dialog whenever check-in or check-out fails.
Future<void> showDutyActionErrorDialog(
  BuildContext context, {
  required String title,
  required Object error,
  String actionLabel = 'continue',
}) async {
  if (!context.mounted) return;
  if (LocationService.isGpsDisabledError(error)) {
    await showTurnOnGpsDialog(context, actionLabel: actionLabel);
    return;
  }
  if (LocationService.isPermissionError(error)) {
    await showLocationPermissionDialog(context, actionLabel: actionLabel);
    return;
  }

  final raw = error.toString().replaceAll('Exception: ', '').trim();
  final msg = raw.isEmpty ? 'Something went wrong. Please try again.' : raw;

  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: Color(0xFFEF4444),
            size: 22,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: GoogleFonts.outfit(
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
          ),
        ],
      ),
      content: Text(
        msg,
        style: GoogleFonts.outfit(
          fontSize: 13.5,
          color: const Color(0xFF475569),
          height: 1.4,
        ),
      ),
      actions: [
        ElevatedButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}
