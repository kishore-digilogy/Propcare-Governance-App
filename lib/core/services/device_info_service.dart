import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Device payload for attendance check-in / check-out.
class DeviceInfoService {
  DeviceInfoService._();

  static Future<Map<String, dynamic>> buildDevicePayload() async {
    final package = await PackageInfo.fromPlatform();
    final plugin = DeviceInfoPlugin();

    if (Platform.isAndroid) {
      final info = await plugin.androidInfo;
      return {
        'model': info.model,
        'make': info.manufacturer,
        'platform': 'android',
        'osVersion': info.version.release,
        'appVersion': package.version,
      };
    }

    if (Platform.isIOS) {
      final info = await plugin.iosInfo;
      return {
        'model': info.utsname.machine.isNotEmpty
            ? info.utsname.machine
            : info.model,
        'make': 'Apple',
        'platform': 'ios',
        'osVersion': info.systemVersion,
        'appVersion': package.version,
      };
    }

    return {
      'model': 'unknown',
      'make': 'unknown',
      'platform': Platform.operatingSystem,
      'osVersion': Platform.operatingSystemVersion,
      'appVersion': package.version,
    };
  }
}
