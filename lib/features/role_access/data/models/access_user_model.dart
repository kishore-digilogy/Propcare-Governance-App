class AccessUserModel {
  final String id;
  final String name;
  final String email;
  final String role;
  final String roleLabel;
  final bool isHead;
  final bool canGrant;
  final bool enabled;
  final bool transitionEnabled;
  final bool trainingEnabled;
  final String zoneKey;
  final String zoneLabel;
  final List<String> zoneIds;

  const AccessUserModel({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.roleLabel,
    required this.isHead,
    required this.canGrant,
    required this.enabled,
    required this.transitionEnabled,
    required this.trainingEnabled,
    required this.zoneKey,
    required this.zoneLabel,
    required this.zoneIds,
  });

  factory AccessUserModel.fromJson(Map<String, dynamic> json) {
    final zonesRaw = json['zoneIds'];
    return AccessUserModel(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString().trim(),
      email: (json['email'] ?? '').toString().trim(),
      role: (json['role'] ?? '').toString().trim(),
      roleLabel: (json['roleLabel'] ?? json['role'] ?? '').toString().trim(),
      isHead: json['isHead'] == true,
      canGrant: json['canGrant'] == true,
      enabled: json['enabled'] == true,
      transitionEnabled: json['transitionEnabled'] == true,
      trainingEnabled: json['trainingEnabled'] == true,
      zoneKey: (json['zoneKey'] ?? '').toString(),
      zoneLabel: (json['zoneLabel'] ?? 'Unassigned').toString().trim(),
      zoneIds: zonesRaw is List
          ? zonesRaw.map((e) => e.toString()).toList()
          : const [],
    );
  }

  AccessUserModel copyWith({
    bool? enabled,
    bool? transitionEnabled,
    bool? trainingEnabled,
  }) {
    return AccessUserModel(
      id: id,
      name: name,
      email: email,
      role: role,
      roleLabel: roleLabel,
      isHead: isHead,
      canGrant: canGrant,
      enabled: enabled ?? this.enabled,
      transitionEnabled: transitionEnabled ?? this.transitionEnabled,
      trainingEnabled: trainingEnabled ?? this.trainingEnabled,
      zoneKey: zoneKey,
      zoneLabel: zoneLabel,
      zoneIds: zoneIds,
    );
  }

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first.substring(0, parts.first.length.clamp(1, 2)).toUpperCase();
    }
    final a = parts.first.isNotEmpty ? parts.first[0] : '';
    final b = parts.last.isNotEmpty ? parts.last[0] : '';
    return ('$a$b').toUpperCase();
  }
}
