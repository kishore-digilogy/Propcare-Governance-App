/// Governance role dropdown uses Training in place of Transition.
/// Training is not a role code — it queries `/activities` with `kind=TRAINING`.
const String kGovernanceTrainingFilterValue = 'TRAINING';
const String kGovernanceTrainingFilterLabel = 'Training';

/// Overall / Team Governance role filter allow-list, in API order.
const List<String> kGovernanceFilterRoleCodes = [
  'CRRM',
  'COO',
  'ZONAL_HEAD',
  'GROUP_CLUSTER_HEAD',
  'CLUSTER_HEAD',
  'CLUSTER_LEAD',
  'CLUSTER_EXECUTIVE',
  'FIELD_EXECUTIVE',
  'HR',
  'EHS',
  'MACHINE_TECHNICIAN',
  'LD',
];

const Map<String, String> kGovernanceFilterRoleLabels = {
  'CRRM': 'CRRM',
  'COO': 'COO',
  'ZONAL_HEAD': 'Zonal Head',
  'GROUP_CLUSTER_HEAD': 'Group Cluster Head',
  'CLUSTER_HEAD': 'Cluster Head',
  'CLUSTER_LEAD': 'Cluster Lead',
  'CLUSTER_EXECUTIVE': 'Cluster Executive',
  'FIELD_EXECUTIVE': 'Field Executive',
  'HR': 'HR',
  'EHS': 'EHS',
  'MACHINE_TECHNICIAN': 'SCM - Equipments',
  'LD': 'Training',
};

bool isAllowedGovernanceFilterRole(String? role) {
  final upper = (role ?? '').trim().toUpperCase();
  return kGovernanceFilterRoleCodes.contains(upper) ||
      upper == kGovernanceTrainingFilterValue;
}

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
  final labelsByCode = <String, String>{};
  for (final item in roles) {
    final mapped = mapGovernanceRoleOption(role: item.role, label: item.label);
    final code = mapped.role.trim().toUpperCase() == kGovernanceTrainingFilterValue
        ? 'LD'
        : mapped.role.trim().toUpperCase();
    if (!isAllowedGovernanceFilterRole(code) &&
        !isAllowedGovernanceFilterRole(mapped.role)) {
      continue;
    }
    if (mapped.label.trim().isNotEmpty) {
      labelsByCode[code] = mapped.label;
    }
  }

  return [
    for (final code in kGovernanceFilterRoleCodes)
      mapGovernanceRoleOption(
        role: code,
        label: labelsByCode[code] ??
            kGovernanceFilterRoleLabels[code] ??
            code,
      ),
  ];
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
