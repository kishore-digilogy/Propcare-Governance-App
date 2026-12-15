/// Keys used for Hive box and field storage.
class StorageKeys {
  StorageKeys._();

  // Box names
  static const String appBox = 'app_box';

  // Auth & Session
  static const String authToken = 'auth_token';
  static const String sessionCookie = 'session_cookie';
  static const String csrfToken = 'csrf_token';
  static const String userProfile = 'user_profile';
  static const String userId = 'user_id';
  static const String userEmail = 'user_email';
  static const String userName = 'user_name';
  static const String userRole = 'user_role';

  /// L&D module gates from GET /ld-transition/access
  static const String ldAccessAllowed = 'ld_access_allowed';
  static const String ldAccessTransition = 'ld_access_transition';
  static const String ldAccessTraining = 'ld_access_training';

  // App flags & history
  /// Legacy boolean flag (pre story v2). Prefer [onboardingVersion].
  static const String isOnboardingSeen = 'is_onboarding_seen';
  /// Bump when story content changes so users see the new story once.
  static const String onboardingVersion = 'onboarding_version';
  static const String recentEmails = 'recent_emails';
  static const String savedRecipientEmails = 'saved_recipient_emails';

  // Continuous Location Tracking
  static const String isDutyCheckedIn = 'is_duty_checked_in';
  static const String activeTrackingActivityId = 'active_tracking_activity_id';
  static const String activeTrackingSiteId = 'active_tracking_site_id';
  static const String activeTrackingSessionId = 'active_tracking_session_id';
  static const String activeTrackingSiteName = 'active_tracking_site_name';
  static const String activeTrackingStartTime = 'active_tracking_start_time';
  static const String activeTrackingLastPingTime = 'active_tracking_last_ping_time';
  static const String activeTrackingLastLat = 'active_tracking_last_lat';
  static const String activeTrackingLastLng = 'active_tracking_last_lng';
  static const String activeTrackingPingCount = 'active_tracking_ping_count';
}
