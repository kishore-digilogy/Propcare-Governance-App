import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Device payload for attendance check-in / check-out.
class DeviceInfoService {
  DeviceInfoService._();

  static Map<String, dynamic>? _cached;

  /// Cached after first call — device/app info does not change mid-session.
  static Future<Map<String, dynamic>> buildDevicePayload() async {
    if (_cached != null) return Map<String, dynamic>.from(_cached!);

    final package = await PackageInfo.fromPlatform();
    final plugin = DeviceInfoPlugin();

    late final Map<String, dynamic> payload;
    if (Platform.isAndroid) {
      final info = await plugin.androidInfo;
      payload = {
        'model': info.model,
        'make': info.manufacturer,
        'platform': 'android',
        'osVersion': info.version.release,
        'appVersion': package.version,
      };
    } else if (Platform.isIOS) {
      final info = await plugin.iosInfo;
      payload = {
        'model': info.utsname.machine.isNotEmpty
            ? info.utsname.machine
            : info.model,
        'make': 'Apple',
        'platform': 'ios',
        'osVersion': info.systemVersion,
        'appVersion': package.version,
      };
    } else {
      payload = {
        'model': 'unknown',
        'make': 'unknown',
        'platform': Platform.operatingSystem,
        'osVersion': Platform.operatingSystemVersion,
        'appVersion': package.version,
      };
    }

    _cached = payload;
    return Map<String, dynamic>.from(payload);
  }
}
