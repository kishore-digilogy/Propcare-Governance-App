import '../../../core/storage/hive_storage.dart';

/// Machine Technician, EHS, and HR activities are shared across the same role.
/// Any logged-in user with that role can edit checklist, visit details, and MOM.
bool isSharedRoleActivity(String? activityRole) {
  return HiveStorage.isMachineTechnicianRole(activityRole) ||
      isEhsActivityRole(activityRole) ||
      isHrActivityRole(activityRole);
}

bool isEhsActivityRole(String? raw) {
  final upper = (raw ?? '').trim().toUpperCase();
  return upper == 'EHS' || upper.contains('EHS');
}

bool isHrActivityRole(String? raw) {
  final upper = (raw ?? '').trim().toUpperCase();
  return upper == 'HR' ||
      upper == 'HR_HEAD' ||
      upper == 'HR HEAD' ||
      upper.startsWith('HR_') ||
      upper.startsWith('HR ');
}

bool currentUserMatchesSharedActivityRole(String? activityRole) {
  if (HiveStorage.isMachineTechnicianRole(activityRole)) {
    return HiveStorage.isMachineTechnician;
  }
  if (isEhsActivityRole(activityRole)) {
    return HiveStorage.isEhs;
  }
  if (isHrActivityRole(activityRole)) {
    return HiveStorage.isHr;
  }
  return false;
}

String sharedRoleAccessLabel(String? activityRole) {
  if (HiveStorage.isMachineTechnicianRole(activityRole)) {
    return HiveStorage.scmEquipmentDisplayLabel;
  }
  if (isEhsActivityRole(activityRole)) return 'EHS';
  if (isHrActivityRole(activityRole)) return 'HR';
  return activityRole?.trim() ?? 'this';
}

String activityEditDeniedMessage({
  required String? activityRole,
  required String? assignedToName,
}) {
  if (isSharedRoleActivity(activityRole)) {
    return 'Only ${sharedRoleAccessLabel(activityRole)} role can edit and submit this activity.';
  }
  final assignee = assignedToName?.trim() ?? '';
  if (assignee.isNotEmpty) {
    return 'Only $assignee can edit and submit this activity.';
  }
  return 'View only — Site Visit and MOM can be completed only by the assigned SPOC.';
}

/// Whether the current user can edit/submit this activity.
/// Machine Technician / EHS / HR: same role only, ignore [assignedToId].
/// Other roles stay assignee-locked.
bool canCurrentUserEditActivity({
  required String? activityRole,
  required String? assignedToId,
  required String? assignedToName,
  bool isLdHeadOverride = false,
}) {
  if (isSharedRoleActivity(activityRole)) {
    return currentUserMatchesSharedActivityRole(activityRole);
  }
  if (isLdHeadOverride) return true;

  final assignedId = assignedToId?.trim() ?? '';
  final myId = HiveStorage.userId?.trim() ?? '';
  if (assignedId.isNotEmpty && myId.isNotEmpty) {
    return assignedId.toLowerCase() == myId.toLowerCase();
  }

  final assignedName = assignedToName?.trim().toLowerCase() ?? '';
  final myName = HiveStorage.userName?.trim().toLowerCase() ?? '';
  if (assignedName.isNotEmpty && myName.isNotEmpty) {
    return assignedName == myName;
  }
  return true;
}
