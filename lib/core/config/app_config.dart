import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Supported deployment environments for PropCare Governance.
enum AppEnvironment { stage, live }

/// Central application and environment configuration.
///
/// Switch environments by:
/// 1. Changing [currentEnvironment] here (e.g. `AppEnvironment.live` or `AppEnvironment.stage`).
/// 2. Or passing `--dart-define=ENV=live` during `flutter run` / `flutter build`.
/// 3. Or programmatically via [setEnvironment].
///
/// Secrets (Maps API key, etc.) live in the gitignored root `.env` file.
class AppConfig {
  AppConfig._();

  /// The active environment. Defaults to **stage** (or `--dart-define=ENV=live` for production).
  static AppEnvironment currentEnvironment = _resolveDefaultEnvironment();

  /// Loads gitignored `.env` (safe if missing — falls back to dart-define / empty).
  static Future<void> loadEnv() async {
    await dotenv.load(fileName: '.env', isOptional: true);
  }

  static String _env(
    String key, {
    String defaultValue = '',
    String fromDefine = '',
  }) {
    // Prefer compile-time --dart-define / --dart-define-from-file=.env
    if (fromDefine.trim().isNotEmpty) return fromDefine.trim();
    final fromFile = dotenv.isInitialized ? dotenv.env[key] : null;
    if (fromFile != null && fromFile.trim().isNotEmpty) {
      return fromFile.trim();
    }
    return defaultValue;
  }

  /// Google Maps SDK key (native Android/iOS also read this from platform config).
  static String get googleMapsApiKey => _env(
    'GOOGLE_MAPS_API_KEY',
    fromDefine: const String.fromEnvironment('GOOGLE_MAPS_API_KEY'),
  );

  /// Stage / Testing root URL
  static const String stageUrl = 'https://stagegovernance.digilogy.dev';

  /// Live / Production root URL
  static const String liveUrl = 'https://governance.digilogy.dev';

  /// Backend API path prefix
  static const String apiPrefix = '/api';

  /// PropCare tickets API host (MOM raise-ticket POST only — follows app env).
  static const String stageTicketsUrl = 'https://stage.casagrandepropcare.com';
  static const String liveTicketsUrl = 'https://casagrandepropcare.com';

  /// Base URL for `/tickets/governance`.
  static String get ticketsBaseUrl {
    switch (currentEnvironment) {
      case AppEnvironment.live:
        return '$liveTicketsUrl$apiPrefix';
      case AppEnvironment.stage:
        return '$stageTicketsUrl$apiPrefix';
    }
  }

  /// True for PropCare tickets hosts (stage / live casagrandepropcare).
  /// 401 here is a governance-token issue — not Digilogy session expiry.
  static bool isTicketsHost(String? hostOrUrl) {
    final raw = (hostOrUrl ?? '').toLowerCase();
    if (raw.isEmpty) return false;
    return raw.contains('casagrandepropcare.com') ||
        raw.contains('/tickets/governance');
  }

  /// Shared secret for PropCare tickets APIs only (`POST /tickets/governance`).
  /// Sent as `x-governance-token`. Override via `.env` / dart-define if needed.
  static String get governanceTicketsToken => _env(
    'GOVERNANCE_TICKETS_TOKEN',
    defaultValue: 'K8P#2M9@X4L7Q1Z',
    fromDefine: const String.fromEnvironment('GOVERNANCE_TICKETS_TOKEN'),
  );

  /// Application origin matching server APP_ORIGIN (defaults to active root URL, e.g. https://stagegovernance.digilogy.dev).
  static String get appOrigin {
    const customOrigin = String.fromEnvironment('APP_ORIGIN');
    if (customOrigin.isNotEmpty) {
      return customOrigin;
    }
    return rootUrl;
  }

  /// Returns the base API URL for the currently active environment.
  static String get baseUrl {
    switch (currentEnvironment) {
      case AppEnvironment.live:
        return '$liveUrl$apiPrefix';
      case AppEnvironment.stage:
        return '$stageUrl$apiPrefix';
    }
  }

  /// Returns the fallback base API URL if the primary host is unreachable.
  static String get fallbackBaseUrl {
    switch (currentEnvironment) {
      case AppEnvironment.live:
        return '$stageUrl$apiPrefix';
      case AppEnvironment.stage:
        return '$liveUrl$apiPrefix';
    }
  }

  /// Returns the root domain for the active environment.
  static String get rootUrl {
    switch (currentEnvironment) {
      case AppEnvironment.live:
        return liveUrl;
      case AppEnvironment.stage:
        return stageUrl;
    }
  }

  /// Authenticated upload preview URL for the active stage/live API.
  /// Example: `https://stagegovernance.digilogy.dev/api/uploads/<id>?view=1`
  static String uploadViewUrl(String uploadId) {
    final id = uploadId.trim();
    return '$baseUrl/uploads/$id?view=1';
  }

  /// Human-readable label of the active environment.
  static String get environmentName {
    switch (currentEnvironment) {
      case AppEnvironment.live:
        return 'Live / Production';
      case AppEnvironment.stage:
        return 'Stage / UAT';
    }
  }

  /// Helper to check if currently on Live.
  static bool get isLive => currentEnvironment == AppEnvironment.live;

  /// Helper to check if currently on Stage.
  static bool get isStage => currentEnvironment == AppEnvironment.stage;

  /// Programmatically switch the environment.
  static void setEnvironment(AppEnvironment env) {
    currentEnvironment = env;
  }

  /// Resolves the default environment from compile-time `--dart-define=ENV=live|stage`.
  /// Defaults to **stage**. Pass `--dart-define=ENV=live` for production.
  static AppEnvironment _resolveDefaultEnvironment() {
    const envArg = String.fromEnvironment('ENV', defaultValue: 'stage');
    if (envArg.toLowerCase() == 'live' || envArg.toLowerCase() == 'prod') {
      return AppEnvironment.live;
    }
    return AppEnvironment.stage;
  } 
}





