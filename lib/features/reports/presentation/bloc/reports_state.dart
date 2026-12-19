import 'package:equatable/equatable.dart';

import '../../data/models/report_catalog_model.dart';
import '../../data/models/report_filter_config.dart';

abstract class ReportsState extends Equatable {
  const ReportsState();

  @override
  List<Object?> get props => [];
}

class ReportsInitial extends ReportsState {
  const ReportsInitial();
}

class ReportsLoading extends ReportsState {
  const ReportsLoading();
}

class ReportsLoaded extends ReportsState {
  final ReportCatalogResponseModel catalog;

  /// Filters keyed by exportKind — each report keeps its own selection.
  final Map<String, ReportFilterValues> filtersByKind;

  /// Report chip currently driving the scope bar / filter sheet.
  final String? activeExportKind;

  final bool isFiltering;
  final bool isRunningReport;
  final String? runningExportKind;
  final String? downloadedCsvContent;
  final String? downloadedReportTitle;
  final String? downloadError;

  const ReportsLoaded({
    required this.catalog,
    this.filtersByKind = const {},
    this.activeExportKind,
    this.isFiltering = false,
    this.isRunningReport = false,
    this.runningExportKind,
    this.downloadedCsvContent,
    this.downloadedReportTitle,
    this.downloadError,
  });

  ReportFilterValues filtersFor(String? exportKind) {
    if (exportKind == null || exportKind.isEmpty) {
      return ReportFilterValues.defaults;
    }
    return filtersByKind[exportKind] ?? ReportFilterValues.defaults;
  }

  ReportFilterValues get activeFilters => filtersFor(activeExportKind);

  ReportsLoaded copyWith({
    ReportCatalogResponseModel? catalog,
    Map<String, ReportFilterValues>? filtersByKind,
    String? Function()? activeExportKind,
    bool? isFiltering,
    bool? isRunningReport,
    String? Function()? runningExportKind,
    String? Function()? downloadedCsvContent,
    String? Function()? downloadedReportTitle,
    String? Function()? downloadError,
  }) {
    return ReportsLoaded(
      catalog: catalog ?? this.catalog,
      filtersByKind: filtersByKind ?? this.filtersByKind,
      activeExportKind: activeExportKind != null
          ? activeExportKind()
          : this.activeExportKind,
      isFiltering: isFiltering ?? this.isFiltering,
      isRunningReport: isRunningReport ?? this.isRunningReport,
      runningExportKind: runningExportKind != null
          ? runningExportKind()
          : this.runningExportKind,
      downloadedCsvContent: downloadedCsvContent != null
          ? downloadedCsvContent()
          : this.downloadedCsvContent,
      downloadedReportTitle: downloadedReportTitle != null
          ? downloadedReportTitle()
          : this.downloadedReportTitle,
      downloadError:
          downloadError != null ? downloadError() : this.downloadError,
    );
  }

  @override
  List<Object?> get props => [
        catalog,
        filtersByKind,
        activeExportKind,
        isFiltering,
        isRunningReport,
        runningExportKind,
        downloadedCsvContent,
        downloadedReportTitle,
        downloadError,
      ];
}

class ReportsError extends ReportsState {
  final String message;
  const ReportsError(this.message);

  @override
  List<Object?> get props => [message];
}
