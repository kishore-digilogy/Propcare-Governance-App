import 'dart:developer' as developer;

import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/services/meta_service.dart';
import '../../../../core/errors/error_handler.dart';
import '../../data/datasources/reports_remote_datasource.dart';
import '../../data/models/report_filter_config.dart';
import 'reports_event.dart';
import 'reports_state.dart';

class ReportsBloc extends Bloc<ReportsEvent, ReportsState> {
  final ReportsRemoteDataSource dataSource;

  ReportsBloc({required this.dataSource}) : super(const ReportsInitial()) {
    on<LoadReportCatalog>(_onLoadReportCatalog);
    on<SetActiveReportKind>(_onSetActiveReportKind);
    on<ApplyReportFilters>(_onApplyReportFilters);
    on<ResetReportFilters>(_onResetReportFilters);
    on<RunReportCsv>(_onRunReportCsv);
    on<DismissCsvPreview>(_onDismissCsvPreview);
  }

  Future<void> _onLoadReportCatalog(
    LoadReportCatalog event,
    Emitter<ReportsState> emit,
  ) async {
    final current = state;
    if (event.isRefresh && current is ReportsLoaded) {
      emit(current.copyWith(isFiltering: true));
    } else if (current is! ReportsLoaded) {
      emit(const ReportsLoading());
    }

    if (!MetaService.instance.isLoaded ||
        MetaService.instance.meta.zones.isEmpty) {
      await MetaService.instance
          .fetchMetadata()
          .catchError((_) => MetaService.instance.meta);
    }

    final loaded = state is ReportsLoaded ? state as ReportsLoaded : null;
    final kind = event.forExportKind ??
        loaded?.activeExportKind ??
        'governance';
    final filters = loaded?.filtersFor(kind) ?? ReportFilterValues.defaults;

    try {
      final res = await dataSource.getReportCatalog(
        filters: filters,
        forExportKind: kind,
      );

      if (state is ReportsLoaded) {
        final latest = state as ReportsLoaded;
        emit(latest.copyWith(catalog: res, isFiltering: false));
      } else {
        emit(
          ReportsLoaded(
            catalog: res,
            filtersByKind: const {},
            activeExportKind: kind,
            isFiltering: false,
          ),
        );
      }
    } on DioException catch (e) {
      developer.log(
        'Failed to load reports catalog: ${e.message}',
        name: 'Reports',
      );
      final msg = e.response?.data is Map
          ? (e.response?.data['message'] ??
              e.response?.data['error'] ??
              e.message)
          : e.message;
      if (state is ReportsLoaded) {
        emit((state as ReportsLoaded).copyWith(isFiltering: false));
      } else {
        emit(ReportsError(
            msg?.toString() ?? 'Failed to load reports catalog.'));
      }
    } catch (e) {
      developer.log('Failed to load reports catalog: $e', name: 'Reports');
      if (state is ReportsLoaded) {
        emit((state as ReportsLoaded).copyWith(isFiltering: false));
      } else {
        emit(ReportsError(e.toString()));
      }
    }
  }

  void _onSetActiveReportKind(
    SetActiveReportKind event,
    Emitter<ReportsState> emit,
  ) {
    if (state is! ReportsLoaded) return;
    final current = state as ReportsLoaded;
    if (current.activeExportKind == event.exportKind) return;
    emit(current.copyWith(activeExportKind: () => event.exportKind));
  }

  void _onApplyReportFilters(
    ApplyReportFilters event,
    Emitter<ReportsState> emit,
  ) {
    if (state is! ReportsLoaded) return;
    final current = state as ReportsLoaded;
    final nextMap = Map<String, ReportFilterValues>.from(current.filtersByKind)
      ..[event.exportKind] = event.filters;

    emit(current.copyWith(
      filtersByKind: nextMap,
      activeExportKind: () => event.exportKind,
      isFiltering: true,
    ));

    // Catalog refresh; page sync reloads CSV with this report's filters.
    add(LoadReportCatalog(isRefresh: true, forExportKind: event.exportKind));
  }

  void _onResetReportFilters(
    ResetReportFilters event,
    Emitter<ReportsState> emit,
  ) {
    if (state is! ReportsLoaded) return;
    final current = state as ReportsLoaded;
    final nextMap = Map<String, ReportFilterValues>.from(current.filtersByKind)
      ..[event.exportKind] = ReportFilterValues.defaults;

    emit(current.copyWith(
      filtersByKind: nextMap,
      activeExportKind: () => event.exportKind,
      isFiltering: true,
    ));

    add(LoadReportCatalog(isRefresh: true, forExportKind: event.exportKind));
  }

  Future<void> _onRunReportCsv(
    RunReportCsv event,
    Emitter<ReportsState> emit,
  ) async {
    if (state is! ReportsLoaded) return;
    final current = state as ReportsLoaded;
    final filters = current.filtersFor(event.exportKind);

    emit(current.copyWith(
      isRunningReport: true,
      runningExportKind: () => event.exportKind,
      activeExportKind: () => event.exportKind,
      downloadedCsvContent: () => null,
      downloadedReportTitle: () => null,
      downloadError: () => null,
    ));

    try {
      final csv = await dataSource.downloadReportCsv(
        exportKind: event.exportKind,
        filters: filters,
      );

      if (state is ReportsLoaded) {
        final latest = state as ReportsLoaded;
        emit(latest.copyWith(
          isRunningReport: false,
          runningExportKind: () => null,
          downloadedCsvContent: () => csv,
          downloadedReportTitle: () => event.reportTitle,
        ));
      }
    } catch (e) {
      if (state is ReportsLoaded) {
        final latest = state as ReportsLoaded;
        final parsed = AppErrorHandler.parse(e);
        emit(latest.copyWith(
          isRunningReport: false,
          runningExportKind: () => null,
          downloadError: () => parsed.message,
        ));
      }
    }
  }

  void _onDismissCsvPreview(
    DismissCsvPreview event,
    Emitter<ReportsState> emit,
  ) {
    if (state is ReportsLoaded) {
      final current = state as ReportsLoaded;
      emit(current.copyWith(
        downloadedCsvContent: () => null,
        downloadedReportTitle: () => null,
        downloadError: () => null,
      ));
    }
  }
}
