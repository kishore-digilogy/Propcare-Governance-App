/// Which filter fields a given report exposes (matches web Reports & Export).
class ReportFilterConfig {
  final bool dateRange;
  final bool zone;
  final bool cluster;
  final bool clientType;
  final bool function;
  final bool status;

  const ReportFilterConfig({
    required this.dateRange,
    required this.zone,
    required this.cluster,
    required this.clientType,
    required this.function,
    required this.status,
  });

  /// Site Report has no date range; other reports include it.
  /// Params are otherwise largely the same (zone / cluster / clientType / status).
  static ReportFilterConfig forExportKind(String exportKind) {
    final k = exportKind.trim().toLowerCase();
    final isSites = k == 'sites' || k.contains('site');

    if (isSites) {
      return const ReportFilterConfig(
        dateRange: false,
        zone: true,
        cluster: true,
        clientType: true,
        function: false,
        status: true,
      );
    }

    // governance, issues, transition, ehs, hr, machines, …
    return const ReportFilterConfig(
      dateRange: true,
      zone: true,
      cluster: true,
      clientType: true,
      function: false,
      status: true,
    );
  }
}

/// Filter values stored separately per [exportKind].
class ReportFilterValues {
  final String dateRange;
  final String? zoneId;
  final String? clusterId;
  final String? clientType;
  final String? function;
  final String? status;

  const ReportFilterValues({
    this.dateRange = 'last_30',
    this.zoneId,
    this.clusterId,
    this.clientType,
    this.function,
    this.status,
  });

  static const defaults = ReportFilterValues();

  ReportFilterValues copyWith({
    String? dateRange,
    String? Function()? zoneId,
    String? Function()? clusterId,
    String? Function()? clientType,
    String? Function()? function,
    String? Function()? status,
  }) {
    return ReportFilterValues(
      dateRange: dateRange ?? this.dateRange,
      zoneId: zoneId != null ? zoneId() : this.zoneId,
      clusterId: clusterId != null ? clusterId() : this.clusterId,
      clientType: clientType != null ? clientType() : this.clientType,
      function: function != null ? function() : this.function,
      status: status != null ? status() : this.status,
    );
  }

  int activeCount(ReportFilterConfig config) {
    int count = 0;
    if (config.dateRange && dateRange != 'last_30') count++;
    if (config.zone && zoneId != null) count++;
    if (config.cluster && clusterId != null) count++;
    if (config.clientType && clientType != null) count++;
    if (config.function && function != null) count++;
    if (config.status && status != null) count++;
    return count;
  }

  /// Query params for catalog / CSV / JSON report APIs.
  Map<String, dynamic> toQueryParams(ReportFilterConfig config) {
    final params = <String, dynamic>{};
    if (config.dateRange) {
      params['dateRange'] = dateRange;
    }
    if (config.zone && zoneId != null && zoneId!.isNotEmpty && zoneId != 'ALL') {
      params['zoneId'] = zoneId;
    }
    if (config.cluster &&
        clusterId != null &&
        clusterId!.isNotEmpty &&
        clusterId != 'ALL') {
      params['clusterId'] = clusterId;
    }
    if (config.clientType &&
        clientType != null &&
        clientType!.isNotEmpty &&
        clientType != 'ALL') {
      params['clientType'] = clientType;
    }
    if (config.function &&
        function != null &&
        function!.isNotEmpty &&
        function != 'ALL') {
      params['function'] = function;
    }
    if (config.status && status != null && status!.isNotEmpty && status != 'ALL') {
      params['status'] = status;
    }
    return params;
  }

  @override
  bool operator ==(Object other) {
    return other is ReportFilterValues &&
        other.dateRange == dateRange &&
        other.zoneId == zoneId &&
        other.clusterId == clusterId &&
        other.clientType == clientType &&
        other.function == function &&
        other.status == status;
  }

  @override
  int get hashCode => Object.hash(
        dateRange,
        zoneId,
        clusterId,
        clientType,
        function,
        status,
      );
}
