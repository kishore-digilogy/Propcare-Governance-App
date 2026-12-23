/// Governance role dropdown uses Training in place of Transition.
/// Training is not a role code — it queries `/activities` with `kind=TRAINING`.
const String kGovernanceTrainingFilterValue = 'TRAINING';
const String kGovernanceTrainingFilterLabel = 'Training';

bool isGovernanceTrainingFilter(String? role) {
  return (role ?? '').trim().toUpperCase() == kGovernanceTrainingFilterValue;
}

bool isGovernanceTransitionRole({String? role, String? label}) {
  final roleUpper = (role ?? '').trim().toUpperCase();
  final labelUpper = (label ?? '').trim().toUpperCase();
  return roleUpper == 'LD' ||
      roleUpper == 'TRANSITION' ||
      labelUpper == 'TRANSITION';
}

({String role, String label}) mapGovernanceRoleOption({
  required String role,
  required String label,
}) {
  if (isGovernanceTransitionRole(role: role, label: label)) {
    return (
      role: kGovernanceTrainingFilterValue,
      label: kGovernanceTrainingFilterLabel,
    );
  }
  return (role: role, label: label);
}

List<({String role, String label})> mapGovernanceRoleOptions(
  Iterable<({String role, String label})> roles,
) {
  final mapped = <({String role, String label})>[];
  final seen = <String>{};
  for (final item in roles) {
    final next = mapGovernanceRoleOption(role: item.role, label: item.label);
    final key = next.role.trim().toUpperCase();
    if (key.isEmpty || seen.contains(key)) continue;
    seen.add(key);
    mapped.add(next);
  }
  return mapped;
}

/// Training filter omits `role` so the API uses `kind=TRAINING`.
String? governanceActivitiesApiRole(String? role) {
  if (isGovernanceTrainingFilter(role) ||
      isGovernanceTransitionRole(role: role)) {
    return null;
  }
  return role;
}

String? governanceActivitiesApiKind({
  required String? role,
  required String? baseKind,
}) {
  if (isGovernanceTrainingFilter(role) ||
      isGovernanceTransitionRole(role: role)) {
    return kGovernanceTrainingFilterValue;
  }
  return baseKind;
}

String governanceRoleFilterLabel({
  required String? role,
  String? fallbackLabel,
}) {
  if (isGovernanceTrainingFilter(role) ||
      isGovernanceTransitionRole(role: role, label: fallbackLabel)) {
    return kGovernanceTrainingFilterLabel;
  }
  if (fallbackLabel != null && fallbackLabel.trim().isNotEmpty) {
    return fallbackLabel;
  }
  return role ?? '';
}
