import 'package:equatable/equatable.dart';

import '../../data/models/report_filter_config.dart';

abstract class ReportsEvent extends Equatable {
  const ReportsEvent();

  @override
  List<Object?> get props => [];
}

class LoadReportCatalog extends ReportsEvent {
  final bool isRefresh;
  /// When set, catalog query uses this report's filter schema + values.
  final String? forExportKind;

  const LoadReportCatalog({this.isRefresh = false, this.forExportKind});

  @override
  List<Object?> get props => [isRefresh, forExportKind];
}

class SetActiveReportKind extends ReportsEvent {
  final String exportKind;
  const SetActiveReportKind(this.exportKind);

  @override
  List<Object?> get props => [exportKind];
}

class RunReportCsv extends ReportsEvent {
  final String exportKind;
  final String reportTitle;
  const RunReportCsv({required this.exportKind, required this.reportTitle});

  @override
  List<Object?> get props => [exportKind, reportTitle];
}

class DismissCsvPreview extends ReportsEvent {
  const DismissCsvPreview();
}

/// Reset filters for one report only, then reload.
class ResetReportFilters extends ReportsEvent {
  final String exportKind;
  const ResetReportFilters(this.exportKind);

  @override
  List<Object?> get props => [exportKind];
}

/// Commit filters for one report only, then reload catalog + CSV.
class ApplyReportFilters extends ReportsEvent {
  final String exportKind;
  final ReportFilterValues filters;

  const ApplyReportFilters({
    required this.exportKind,
    required this.filters,
  });

  @override
  List<Object?> get props => [exportKind, filters];
}
