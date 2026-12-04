import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/services/location_service.dart';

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
