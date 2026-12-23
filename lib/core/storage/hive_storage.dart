import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'storage_keys.dart';

/// Hive-backed local storage wrapper for PropCare Governance.
///
/// Call [HiveStorage.init] once before [runApp].
class HiveStorage {
  HiveStorage._();

  static Box? _box;

  @visibleForTesting
  static set box(Box? b) => _box = b;

  static Future<void> init() async {
    await Hive.initFlutter();
    try {
      _box = await Hive.openBox(StorageKeys.appBox);
    } catch (e) {
      // Corrupted box can crash cold start — wipe and reopen so the app launches.
      debugPrint('Hive open failed, resetting box: $e');
      try {
        await Hive.deleteBoxFromDisk(StorageKeys.appBox);
      } catch (_) {}
      _box = await Hive.openBox(StorageKeys.appBox);
    }
  }

  // ── Generic Getters & Setters ──────────────────────────────────────────────

  static T? get<T>(String key) {
    try {
      return _box?.get(key) as T?;
    } catch (_) {
      return null;
    }
  }

  static String? getString(String key) {
    try {
      return _box?.get(key) as String?;
    } catch (_) {
      return null;
    }
  }

  static bool getBool(String key, {bool defaultValue = false}) {
    try {
      return (_box?.get(key, defaultValue: defaultValue) as bool?) ?? defaultValue;
    } catch (_) {
      return defaultValue;
    }
  }

  static Future<void> put(String key, dynamic value) async {
    try {
      await _box?.put(key, value);
    } catch (_) {
      // Ignored if box is uninitialized in tests or closed
    }
  }

  static Future<void> delete(String key) async {
    try {
      await _box?.delete(key);
    } catch (_) {
      // Ignored if box is uninitialized in tests or closed
    }
  }

  static Future<void> clear() async {
    try {
      await _box?.clear();
    } catch (_) {
      // Ignored if box is uninitialized in tests or closed
    }
  }

  // ── Session Cookie & CSRF Token ────────────────────────────────────────────

  /// The active session cookie value, e.g. `ppATEZ1y2vkeGahXkg...`
  static String? get sessionCookie => getString(StorageKeys.sessionCookie);

  static Future<void> saveSessionCookie(String cookie) =>
      put(StorageKeys.sessionCookie, cookie);

  /// The CSRF token used for mutating requests (POST, PUT, DELETE, PATCH).
  static String? get csrfToken => getString(StorageKeys.csrfToken);

  static Future<void> saveCsrfToken(String token) =>
      put(StorageKeys.csrfToken, token);

  // ── Auth Token ─────────────────────────────────────────────────────────────

  static String? get authToken => getString(StorageKeys.authToken);

  static Future<void> saveAuthToken(String token) =>
      put(StorageKeys.authToken, token);

  static Future<void> deleteAuthToken() => delete(StorageKeys.authToken);

  /// Check whether user has an active session.
  static bool get isLoggedIn {
    final cookie = sessionCookie;
    final token = authToken;
    return (cookie != null && cookie.isNotEmpty) ||
        (token != null && token.isNotEmpty);
  }

  // ── User Profile & Details ─────────────────────────────────────────────────

  static String? _mockUserId;
  static set mockUserId(String? id) => _mockUserId = id;
  static String? get userId {
    if (_mockUserId != null) return _mockUserId;
    return getString(StorageKeys.userId);
  }
  static String? _mockUserRole;
  static final ValueNotifier<String?> roleNotifier = ValueNotifier<String?>(null);
  static set mockUserRole(String? role) {
    _mockUserRole = role;
    roleNotifier.value = role;
  }

  static String? get userEmail => getString(StorageKeys.userEmail);
  static String? get userName => getString(StorageKeys.userName);
  static String? get userRole {
    if (_mockUserRole != null) return _mockUserRole;
    final r = getString(StorageKeys.userRole);
    if (r != null && r.trim().isNotEmpty) return r;
    final profile = userProfile;
    if (profile != null) {
      final pr = profile['role'] ?? profile['roleLabel'] ?? profile['userRole'];
      if (pr != null && pr.toString().trim().isNotEmpty) return pr.toString();
    }
    return null;
  }

  /// Known roles map matching backend role definitions
  static const Map<String, String> knownRoles = {
    'CRRM': 'CRRM / Super Admin',
    'SUPER_ADMIN': 'CRRM / Super Admin',
    'SUPERADMIN': 'CRRM / Super Admin',
    'ADMIN': 'CRRM / Super Admin',
    'CEO': 'CEO',
    'COO': 'COO',
    'OPERATIONS_HEAD': 'Operations Head',
    'ZONAL_HEAD': 'Zonal Head',
    'GROUP_CLUSTER_HEAD': 'Group Cluster Head',
    'CLUSTER_HEAD': 'Cluster Head',
    'CLUSTER_LEAD': 'Cluster Lead',
    'CLUSTER_EXECUTIVE': 'Cluster Executive',
    'FIELD_EXECUTIVE': 'Field Executive',
    'LD': 'Transition',
    'LD_HEAD': 'L&D Head',
    'LD_LEAD': 'L&D Lead',
    'LD_TRAINER': 'L&D Trainer',
    'L_D_ASSIT_MANAGER': 'L&D-Assit-Manager',
    'L_D_DEPUTY_MANAGER': 'L&D-Deputy-manager',
    'L_D_EXECUTIVE': 'L&D-Executive',
    'L_D_SR_EXECUTIVE': 'L&D-Sr.Executive',
    'HR': 'HR',
    'EHS': 'EHS',
    'MACHINE_TECHNICIAN': 'SCM - Equipments',
    'SALES': 'Sales',
  };

  /// Display role string for the logged-in user.
  /// CRRM is treated with full Super Admin parity across PropCare Governance.
  static String get displayRole {
    final raw = userRole;
    if (raw == null || raw.trim().isEmpty) return 'CRRM / Super Admin';
    final upper = raw.trim().toUpperCase();
    if (knownRoles.containsKey(upper)) {
      return knownRoles[upper]!;
    }
    if (upper == 'CRRM' ||
        upper == 'SUPER_ADMIN' ||
        upper == 'SUPERADMIN' ||
        upper == 'ADMIN' ||
        upper == 'CRRM / SUPER ADMIN' ||
        upper == 'CRRM/SUPER ADMIN') {
      return 'CRRM / Super Admin';
    }
    if (isLdRole) {
      if (upper == 'LD_HEAD' || upper == 'LD HEAD' || upper == 'L&D_HEAD' || upper == 'L&D HEAD') {
        return 'L&D Head';
      }
      if (upper == 'LD_LEAD' || upper == 'LD LEAD' || upper == 'L&D_LEAD' || upper == 'L&D LEAD') {
        return 'L&D Lead';
      }
      return 'L&D';
    }
    return raw;
  }

  /// Whether the logged-in user has an L&D (Learning & Development) role.
  /// (e.g. LD, LD_HEAD, LD_LEAD, LD_TRAINER, L_D_ASSIT_MANAGER, etc.).
  static bool get isLdRole {
    final raw = userRole;
    if (raw == null || raw.trim().isEmpty) return false;
    final upper = raw.trim().toUpperCase();
    return upper.startsWith('LD') ||
        upper.startsWith('L_D') ||
        upper.startsWith('L&D') ||
        upper.contains('L&D') ||
        upper.contains('TRANSITION') ||
        upper.contains(RegExp(r'(^|[_\s\W])(LD|L_D|L&D)([_\s\W]|$)'));
  }

  /// Whether the logged-in user specifically has an L&D Head role.
  static bool get isLdHead {
    final raw = userRole;
    if (raw == null || raw.trim().isEmpty) return false;
    final upper = raw.trim().toUpperCase();
    if (isSuperAdmin) return false;
    return upper == 'LD_HEAD' ||
        upper == 'L&D_HEAD' ||
        upper == 'L&D HEAD' ||
        upper.contains('LD_HEAD') ||
        (isLdRole && upper.contains('HEAD'));
  }

  /// Whether the logged-in user specifically has a Cluster Lead role.
  static bool get isClusterLead {
    final raw = userRole;
    if (raw == null || raw.trim().isEmpty) return false;
    final upper = raw.trim().toUpperCase();
    return upper == 'CLUSTER_LEAD' ||
        upper == 'CLUSTER LEAD' ||
        upper.contains('CLUSTER_LEAD') ||
        upper.contains('CLUSTER LEAD');
  }

  /// Whether the logged-in user specifically has a Zonal Head role.
  static bool get isZonalHead {
    final raw = userRole;
    if (raw == null || raw.trim().isEmpty) return false;
    final upper = raw.trim().toUpperCase();
    return upper == 'ZONAL_HEAD' ||
        upper == 'ZONAL HEAD' ||
        upper.contains('ZONAL_HEAD') ||
        upper.contains('ZONAL HEAD');
  }

  /// Manpower update on site detail: CRRM, COO, Cluster Head, Cluster Lead.
  static bool get canUpdateManpower =>
      isSuperAdmin || isCoo || isClusterHead || isClusterLead;

  /// MMR / MIS Quick Action: CRRM, COO, Cluster Lead.
  static bool get canAccessMmrMis =>
      isSuperAdmin || isCoo || isClusterLead;

  /// R&R visibility: CRRM, COO, CEO, Zonal Head only (not EHS / others).
  static bool get canAccessRr =>
      isSuperAdmin || isCoo || isCeo || isZonalHead;

  /// R&R edit: Zonal Head only. CRRM / COO / CEO are view-only.
  static bool get canEditRr => isZonalHead;

  /// Whether the logged-in user specifically has a Cluster Head role.
  static bool get isClusterHead {
    final raw = userRole;
    if (raw == null || raw.trim().isEmpty) return false;
    final upper = raw.trim().toUpperCase();
    return upper == 'CLUSTER_HEAD' ||
        upper == 'CLUSTER HEAD' ||
        upper == 'GROUP_CLUSTER_HEAD' ||
        upper == 'GROUP CLUSTER HEAD' ||
        upper.contains('CLUSTER_HEAD') ||
        upper.contains('CLUSTER HEAD');
  }

  /// Whether the logged-in user specifically has a Cluster Executive role.
  static bool get isClusterExecutive {
    final raw = userRole;
    if (raw == null || raw.trim().isEmpty) return false;
    final upper = raw.trim().toUpperCase();
    return upper == 'CLUSTER_EXECUTIVE' ||
        upper == 'CLUSTER EXECUTIVE' ||
        upper.contains('CLUSTER_EXECUTIVE') ||
        upper.contains('CLUSTER EXECUTIVE');
  }

  /// Whether [raw] represents the Machine Technician / SCM Equipment role.
  static bool isMachineTechnicianRole(String? raw) {
    if (raw == null || raw.trim().isEmpty) return false;
    final upper = raw.trim().toUpperCase().replaceAll('-', '_');
    return upper == 'MACHINE_TECHNICIAN' ||
        upper == 'MACHINE TECHNICIAN' ||
        upper == 'EQUIPMENT_PPM' ||
        upper == 'EQUIPMENT PPM' ||
        upper.contains('MACHINE_TECHNICIAN') ||
        upper.contains('MACHINE TECHNICIAN') ||
        upper.contains('EQUIPMENT_PPM') ||
        upper.contains('EQUIPMENT PPM') ||
        upper.contains('SCM EQUIPMENT');
  }

  /// UI label for Machine Technician role — always "SCM - Equipments".
  static const String scmEquipmentDisplayLabel = 'SCM - Equipments';

  /// UI label for Machine Technician / SCM Equipment role (never show "Machine Technician").
  static String scmEquipmentRoleLabel(String? raw) {
    if (isMachineTechnicianRole(raw)) return scmEquipmentDisplayLabel;
    return raw?.trim() ?? '';
  }

  /// Rewrite any user-facing string that still says Machine Technician.
  static String replaceMachineTechnicianLabel(String? raw) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return text;
    if (isMachineTechnicianRole(text)) return scmEquipmentDisplayLabel;
    return text
        .replaceAll(RegExp(r'Machine\s+Technician', caseSensitive: false),
            scmEquipmentDisplayLabel)
        .replaceAll(RegExp(r'MACHINE_TECHNICIAN', caseSensitive: false),
            scmEquipmentDisplayLabel);
  }

  /// Whether the logged-in user specifically has a Machine Technician / Equipment PPM role.
  static bool get isMachineTechnician => isMachineTechnicianRole(userRole);

  static bool get isEhs {
    final upper = (userRole ?? '').trim().toUpperCase();
    return upper == 'EHS' || upper.contains('EHS');
  }

  static bool get isHr {
    final upper = (userRole ?? '').trim().toUpperCase();
    return upper == 'HR' ||
        upper == 'HR_HEAD' ||
        upper == 'HR HEAD' ||
        upper.startsWith('HR_') ||
        upper.startsWith('HR ');
  }

  /// Whether the logged-in user specifically has a COO role.
  static bool get isCoo {
    final raw = userRole;
    if (raw == null || raw.trim().isEmpty) return false;
    final upper = raw.trim().toUpperCase();
    return upper == 'COO' ||
        upper == 'CHIEF OPERATING OFFICER' ||
        (upper.contains('COO') && !upper.contains('SCHOOL'));
  }

  /// Whether the logged-in user specifically has a CEO role.
  static bool get isCeo {
    final raw = userRole;
    if (raw == null || raw.trim().isEmpty) return false;
    final upper = raw.trim().toUpperCase();
    return upper == 'CEO' ||
        upper == 'CHIEF EXECUTIVE OFFICER' ||
        (upper.contains('CEO') && !upper.contains('SCHOOL'));
  }

  /// Whether the current logged-in user is Super Admin / CRRM or COO.
  static bool get isSuperAdminOrCoo {
    return isSuperAdmin || isCoo;
  }

  /// Billing PM is only visible to CRRM / Super Admin and COO.
  static bool get canViewBillingPm => isSuperAdmin || isCoo;

  /// True when [billingPm] has a real amount (not null / empty / 0).
  static bool hasBillingPmAmount(String? billingPm) {
    if (billingPm == null) return false;
    final raw = billingPm.trim();
    if (raw.isEmpty || raw == '—' || raw == '-' || raw == '0' || raw == '0.0' || raw == '0.00') {
      return false;
    }
    final parsed = double.tryParse(raw.replaceAll(',', ''));
    if (parsed != null) return parsed != 0;
    return true;
  }

  /// Show Billing PM only for CRRM/COO and when amount is present.
  static bool shouldShowBillingPm(String? billingPm) =>
      canViewBillingPm && hasBillingPmAmount(billingPm);

  /// Whether the current logged-in user is a Super Admin / CRRM.
  /// CRRM has equal rights and full access as Super Admin.
  static bool get isSuperAdmin {
    final raw = userRole;
    if (raw == null || raw.trim().isEmpty) return true;
    final upper = raw.trim().toUpperCase();
    return upper == 'CRRM' ||
        upper == 'SUPER_ADMIN' ||
        upper == 'SUPERADMIN' ||
        upper == 'ADMIN' ||
        upper.contains('CRRM') ||
        upper.contains('SUPER');
  }

  static Map<String, dynamic>? get userProfile {
    final raw = getString(StorageKeys.userProfile);
    if (raw == null || raw.isEmpty) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveUserProfile(Map<String, dynamic> userMap) async {
    // Ignore non-user resource payloads (e.g. attendance trails or sessions).
    if (userMap.containsKey('sessionId') &&
        !userMap.containsKey('accessToken') &&
        userMap['id'] == null) {
      return;
    }
    await put(StorageKeys.userProfile, jsonEncode(userMap));
    if (userMap['id'] != null) {
      await put(StorageKeys.userId, userMap['id'].toString());
    }
    if (userMap['email'] != null) {
      await put(StorageKeys.userEmail, userMap['email'].toString());
    }
    if (userMap['name'] != null) {
      await put(StorageKeys.userName, userMap['name'].toString());
    }
    final r = userMap['role'] ?? userMap['roleLabel'] ?? userMap['userRole'];
    if (r != null) {
      await put(StorageKeys.userRole, r.toString());
      roleNotifier.value = r.toString();
    }
  }

  /// Syncs authoritative logged-in user role (e.g., from /api/meta) and notifies UI.
  static Future<void> syncUserRole(String role) async {
    final clean = role.trim();
    if (clean.isEmpty) return;
    await put(StorageKeys.userRole, clean);
    final existing = userProfile;
    if (existing != null) {
      final cleaned = Map<String, dynamic>.from(existing)..['role'] = clean;
      cleaned.remove('sessionId');
      await put(StorageKeys.userProfile, jsonEncode(cleaned));
    }
    roleNotifier.value = clean;
  }

  /// Clears all credentials and session state on logout.
  static Future<void> clearAuth() async {
    await delete(StorageKeys.authToken);
    await delete(StorageKeys.sessionCookie);
    await delete(StorageKeys.csrfToken);
    await delete(StorageKeys.userProfile);
    await delete(StorageKeys.userId);
    await delete(StorageKeys.userEmail);
    await delete(StorageKeys.userName);
    await delete(StorageKeys.userRole);
    // Duty / tracking must not leak to the next account.
    await put(StorageKeys.isDutyCheckedIn, false);
    await delete(StorageKeys.activeTrackingActivityId);
    await delete(StorageKeys.activeTrackingSiteId);
    await delete(StorageKeys.activeTrackingSessionId);
    await delete(StorageKeys.activeTrackingSiteName);
    await delete(StorageKeys.activeTrackingStartTime);
    await delete(StorageKeys.activeTrackingLastPingTime);
    await delete(StorageKeys.activeTrackingLastLat);
    await delete(StorageKeys.activeTrackingLastLng);
    await delete(StorageKeys.activeTrackingPingCount);
    await clearLdAccess();
    roleNotifier.value = null;
  }

  // ── L&D Transition / Training access gates ─────────────────────────────────

  /// Bumps when [saveLdAccess] / [clearLdAccess] runs so shell nav rebuilds.
  static final ValueNotifier<int> ldAccessNotifier = ValueNotifier<int>(0);

  static bool get ldAccessAllowed =>
      getBool(StorageKeys.ldAccessAllowed, defaultValue: false);

  /// Show Transition tab only when true (L&D roles).
  static bool get ldTransitionAccess =>
      getBool(StorageKeys.ldAccessTransition, defaultValue: false);

  /// Show Training tab only when true (L&D roles).
  static bool get ldTrainingAccess =>
      getBool(StorageKeys.ldAccessTraining, defaultValue: false);

  static Future<void> saveLdAccess({
    required bool allowed,
    required bool transition,
    required bool training,
  }) async {
    await put(StorageKeys.ldAccessAllowed, allowed);
    await put(StorageKeys.ldAccessTransition, allowed && transition);
    await put(StorageKeys.ldAccessTraining, allowed && training);
    ldAccessNotifier.value = ldAccessNotifier.value + 1;
  }

  static Future<void> clearLdAccess() async {
    await delete(StorageKeys.ldAccessAllowed);
    await delete(StorageKeys.ldAccessTransition);
    await delete(StorageKeys.ldAccessTraining);
    ldAccessNotifier.value = ldAccessNotifier.value + 1;
  }

  // ── App State Flags ────────────────────────────────────────────────────────

  /// Current PropCare About / Vision / Mission story.
  /// Bump when story content or illustrations change meaningfully.
  static const int currentOnboardingVersion = 2;

  /// True only after the user finishes/skips the current story version.
  static bool get isOnboardingSeen {
    final stored = get<dynamic>(StorageKeys.onboardingVersion);
    final version = stored is int
        ? stored
        : int.tryParse(stored?.toString() ?? '') ?? 0;
    return version >= currentOnboardingVersion;
  }

  static Future<void> markOnboardingSeen() async {
    await put(StorageKeys.onboardingVersion, currentOnboardingVersion);
    await put(StorageKeys.isOnboardingSeen, true);
  }

  // ── Recent Emails (Max 5, Unique) ──────────────────────────────────────────

  static List<String> get recentEmails {
    try {
      final raw = _box?.get(StorageKeys.recentEmails);
      if (raw == null) return [];
      if (raw is List) {
        return raw
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveRecentEmail(String email) async {
    final trimmed = email.trim();
    if (trimmed.isEmpty || !trimmed.contains('@')) return;

    final current = recentEmails;
    // Remove duplicate case-insensitively
    current.removeWhere((e) => e.toLowerCase() == trimmed.toLowerCase());
    // Prepend the latest email
    current.insert(0, trimmed);
    // Keep max 5
    final updated = current.take(5).toList();
    await put(StorageKeys.recentEmails, updated);
  }

  static Future<void> removeRecentEmail(String email) async {
    final current = recentEmails;
    current.removeWhere((e) => e.toLowerCase() == email.trim().toLowerCase());
    await put(StorageKeys.recentEmails, current);
  }

  static Future<void> clearRecentEmails() async {
    await delete(StorageKeys.recentEmails);
  }

  // ── Recipient Email History (Store All Entered, Suggest Top 5) ────────────

  static final List<String> _memoryRecipientEmails = [];

  @visibleForTesting
  static void clearRecipientEmailHistoryForTesting() {
    _memoryRecipientEmails.clear();
  }

  /// Returns all persisted recipient emails (most recently used first).
  static List<String> get savedRecipientEmails {
    try {
      if (_box != null) {
        final raw = _box!.get(StorageKeys.savedRecipientEmails);
        if (raw is List) {
          return raw
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList();
        }
        return [];
      }
    } catch (_) {}
    return List<String>.from(_memoryRecipientEmails);
  }

  /// Persists a recipient email without capping history length.
  static Future<void> saveRecipientEmail(String email) async {
    await saveRecipientEmails([email]);
  }

  /// Persists multiple recipient emails without capping history length.
  static Future<void> saveRecipientEmails(Iterable<String> emails) async {
    final current = savedRecipientEmails;
    var changed = false;

    for (final raw in emails) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty || !trimmed.contains('@')) continue;
      current.removeWhere((e) => e.toLowerCase() == trimmed.toLowerCase());
      current.insert(0, trimmed);
      changed = true;
    }

    if (!changed) return;

    if (_box != null) {
      await put(StorageKeys.savedRecipientEmails, current);
    } else {
      _memoryRecipientEmails
        ..clear()
        ..addAll(current);
    }
  }

  /// Returns up to [limit] (default 5) stored/extra email suggestions matching [query],
  /// excluding addresses already present in [exclude].
  static List<String> topRecipientEmailSuggestions({
    String query = '',
    Iterable<String> exclude = const [],
    Iterable<String> extraPool = const [],
    int limit = 5,
  }) {
    final excludedLower = exclude
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toSet();
    final q = query.trim().toLowerCase();

    final seen = <String>{};
    final ordered = <String>[];

    void addCandidate(String raw) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty || !trimmed.contains('@')) return;
      final lower = trimmed.toLowerCase();
      if (excludedLower.contains(lower)) return;
      if (!seen.add(lower)) return;
      if (q.isEmpty || lower.contains(q)) {
        ordered.add(trimmed);
      }
    }

    for (final e in savedRecipientEmails) {
      addCandidate(e);
      if (ordered.length >= limit) return ordered;
    }
    for (final e in extraPool) {
      addCandidate(e);
      if (ordered.length >= limit) return ordered;
    }
    return ordered;
  }
}
