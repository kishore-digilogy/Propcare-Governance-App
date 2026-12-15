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

class DutyPermissionStatus {
  final bool gpsOn;
  final bool locationGranted;
  final bool alwaysAllow;
  final bool notifications;

  const DutyPermissionStatus({
    required this.gpsOn,
    required this.locationGranted,
    required this.alwaysAllow,
    required this.notifications,
  });

  bool get isReady =>
      gpsOn && locationGranted && alwaysAllow && notifications;

  List<String> get pending {
    final items = <String>[];
    if (!gpsOn) items.add('Turn on GPS / Location Services');
    if (!locationGranted) items.add('Allow location access');
    if (!alwaysAllow) {
      items.add('Set location to “Allow all the time” / Always');
    }
    if (!notifications) items.add('Allow notifications');
    return items;
  }
}

Future<DutyPermissionStatus> _readDutyPermissionStatus() async {
  final gpsOn = await Geolocator.isLocationServiceEnabled();
  final geo = await Geolocator.checkPermission();
  final locationGranted = geo == LocationPermission.whileInUse ||
      geo == LocationPermission.always;
  final alwaysStatus = await Permission.locationAlways.status;
  final alwaysAllow =
      geo == LocationPermission.always || alwaysStatus.isGranted;
  final notifications = (await Permission.notification.status).isGranted;
  return DutyPermissionStatus(
    gpsOn: gpsOn,
    locationGranted: locationGranted,
    alwaysAllow: alwaysAllow,
    notifications: notifications,
  );
}

/// Alert listing why permissions are needed + what is still pending.
Future<void> showDutyPermissionsPendingDialog(
  BuildContext context, {
  required String actionLabel,
  required DutyPermissionStatus status,
}) async {
  if (!context.mounted) return;
  final pending = status.pending;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          const Icon(
            Icons.privacy_tip_outlined,
            color: Color(0xFFEA580C),
            size: 22,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Permissions required',
              style: GoogleFonts.outfit(
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Before you can $actionLabel, PropCare needs these so we can verify attendance, keep your field route accurate when the phone is locked, and alert you while tracking is active.',
              style: GoogleFonts.outfit(
                fontSize: 13.5,
                color: const Color(0xFF475569),
                height: 1.45,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Why we need them',
              style: GoogleFonts.outfit(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 8),
            _PermissionWhyRow(
              icon: Icons.gps_fixed_rounded,
              title: 'GPS on',
              detail: 'Confirm you are at the site when you check in or out.',
            ),
            const SizedBox(height: 8),
            _PermissionWhyRow(
              icon: Icons.all_inclusive_rounded,
              title: 'Allow all the time',
              detail:
                  'Continue route tracking in the background when the app is closed or the screen is off.',
            ),
            const SizedBox(height: 8),
            _PermissionWhyRow(
              icon: Icons.notifications_active_outlined,
              title: 'Notifications',
              detail:
                  'Show the ongoing tracking notice and important duty alerts.',
            ),
            if (pending.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'Still pending',
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFFB45309),
                ),
              ),
              const SizedBox(height: 8),
              ...pending.map(
                (item) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 2),
                        child: Icon(
                          Icons.warning_amber_rounded,
                          size: 16,
                          color: Color(0xFFEA580C),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          item,
                          style: GoogleFonts.outfit(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF9A3412),
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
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
            if (!status.gpsOn) {
              Geolocator.openLocationSettings();
            } else {
              openAppSettings();
            }
          },
          child: Text(!status.gpsOn ? 'Turn On GPS' : 'Open Settings'),
        ),
      ],
    ),
  );
}

class _PermissionWhyRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String detail;

  const _PermissionWhyRow({
    required this.icon,
    required this.title,
    required this.detail,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: const Color(0xFF2563EB)),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0F172A),
                ),
              ),
              Text(
                detail,
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  color: const Color(0xFF64748B),
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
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
  // Full gate: GPS + Always + Notifications (blocks API until ready).
  return ensureDutyPermissionsForApi(
    context,
    actionLabel: actionLabel,
    requireMobile: requireMobile,
    showDisclosure: showDisclosure,
  );
}

/// Hard gate before check-in / check-out API: GPS on, Allow all the time,
/// and notifications. Shows why + pending items if anything is missing.
Future<bool> ensureDutyPermissionsForApi(
  BuildContext context, {
  required String actionLabel,
  bool requireMobile = true,
  bool showDisclosure = true,
}) async {
  if (!requireMobile) return true;

  var status = await _readDutyPermissionStatus();
  if (status.isReady) return true;

  final needsOsPrompt = !status.locationGranted ||
      !status.alwaysAllow ||
      !status.notifications;

  if (showDisclosure && needsOsPrompt) {
    if (!context.mounted) return false;
    final accepted = await showBackgroundLocationDisclosureDialog(context);
    if (!accepted || !context.mounted) return false;
  }

  // Request missing permissions in order.
  if (!status.gpsOn) {
    if (context.mounted) {
      await showDutyPermissionsPendingDialog(
        context,
        actionLabel: actionLabel,
        status: status,
      );
    }
    return false;
  }

  var geo = await Geolocator.checkPermission();
  if (geo == LocationPermission.denied) {
    geo = await Geolocator.requestPermission();
  }
  if (geo == LocationPermission.denied ||
      geo == LocationPermission.deniedForever) {
    status = await _readDutyPermissionStatus();
    if (context.mounted) {
      await showDutyPermissionsPendingDialog(
        context,
        actionLabel: actionLabel,
        status: status,
      );
    }
    return false;
  }

  if (geo != LocationPermission.always) {
    try {
      await Permission.locationAlways.request();
    } catch (_) {}
  }

  final notif = await Permission.notification.status;
  if (!notif.isGranted) {
    try {
      await Permission.notification.request();
    } catch (_) {}
  }

  status = await _readDutyPermissionStatus();
  if (status.isReady) return true;

  if (context.mounted) {
    await showDutyPermissionsPendingDialog(
      context,
      actionLabel: actionLabel,
      status: status,
    );
  }
  return false;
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
