/// Departments for MOM points + governance ticket raise (matches portal list).
const List<String> kMomDepartments = [
  'Admin',
  'CRRM & Commercials',
  'Compliance',
  'EHS',
  'Finance',
  'Human Resource',
  'IT',
  'Learning And Development',
  'Payroll',
  'SCM',
  'SCM - Equipments',
  'Operations',
];

bool isOperationsDepartment(String? raw) =>
    momDepartmentLabel(raw).toLowerCase() == 'operations';

/// L&D Transition raise-ticket omits Operations; MOM / Governance keep the full list.
List<String> momDepartmentPickerOptions({bool includeOperations = true}) {
  if (includeOperations) return kMomDepartments;
  return [
    for (final d in kMomDepartments)
      if (!isOperationsDepartment(d)) d,
  ];
}

/// Map API / stored codes (e.g. COMPLIANCE) to display labels.
String momDepartmentLabel(String? raw) {
  final value = (raw ?? '').trim();
  if (value.isEmpty) return '';

  final normalized = value
      .toUpperCase()
      .replaceAll('&', ' ')
      .replaceAll('-', ' ')
      .replaceAll('_', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  switch (normalized) {
    case 'ADMIN':
      return 'Admin';
    case 'CRRM COMMERCIALS':
    case 'CRRM AND COMMERCIALS':
      return 'CRRM & Commercials';
    case 'COMPLIANCE':
      return 'Compliance';
    case 'EHS':
      return 'EHS';
    case 'FINANCE':
      return 'Finance';
    case 'HUMAN RESOURCE':
    case 'HUMAN RESOURCES':
    case 'HR':
      return 'Human Resource';
    case 'IT':
      return 'IT';
    case 'LEARNING AND DEVELOPMENT':
    case 'L D':
    case 'LD':
    case 'L&D':
      return 'Learning And Development';
    case 'PAYROLL':
      return 'Payroll';
    case 'SCM':
      return 'SCM';
    case 'SCM EQUIPMENTS':
    case 'SCM EQUIPMENT':
      return 'SCM - Equipments';
    case 'OPERATIONS':
      return 'Operations';
    case 'TECHNICAL':
      return 'Technical';
    case 'SALES':
      return 'Sales';
    default:
      // Already a display label from the list?
      for (final d in kMomDepartments) {
        if (d.toLowerCase() == value.toLowerCase()) return d;
      }
      return value;
  }
}
