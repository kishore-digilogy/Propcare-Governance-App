import 'dart:developer' as developer;
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/services/dashboard_period_store.dart';
import '../../../../core/services/meta_service.dart';
import '../../../../core/storage/hive_storage.dart';
import '../../data/datasources/dashboard_remote_datasource.dart';
import '../../data/models/dashboard_model.dart';
import 'dashboard_event.dart';
import 'dashboard_state.dart';

class DashboardBloc extends Bloc<DashboardEvent, DashboardState> {
  final DashboardRemoteDataSource _dataSource;

  DashboardBloc({required DashboardRemoteDataSource dataSource})
      : _dataSource = dataSource,
        super(const DashboardInitial()) {
    on<LoadDashboard>(_onLoad);
  }

  /// Current role always applied for scope; CRRM family uses OVERALL.
  String? _currentRoleParam(String? explicitRole) {
    if (explicitRole != null && explicitRole.trim().isNotEmpty) {
      return explicitRole.trim();
    }
    final mine = HiveStorage.userRole?.trim();
    if (mine == null || mine.isEmpty) return null;
    final upper = mine.toUpperCase();
    if (upper == 'CRRM' ||
        upper == 'SUPER_ADMIN' ||
        upper == 'SUPERADMIN' ||
        upper == 'ADMIN') {
      return 'OVERALL';
    }
    return mine;
  }

  /// Default period = This Month (web parity). Applied for API even when UI looks normal.
  static (String from, String to) thisMonthRange() {
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, 1);
    final to = DateTime(now.year, now.month + 1, 0);
    String api(DateTime d) {
      final y = d.year.toString().padLeft(4, '0');
      final m = d.month.toString().padLeft(2, '0');
      final day = d.day.toString().padLeft(2, '0');
      return '$y-$m-$day';
    }

    return (api(from), api(to));
  }

  Future<void> _onLoad(
    LoadDashboard event,
    Emitter<DashboardState> emit,
  ) async {
    final currentData = state is DashboardLoaded
        ? (state as DashboardLoaded).data
        : (state is DashboardLoading ? (state as DashboardLoading).previousData : null);

    final isFiltering = currentData != null;
    final roleParam = _currentRoleParam(event.role);

    // Default to This Month unless Overall (no date filter) is requested.
    var dueFrom = event.dueFrom;
    var dueTo = event.dueTo;
    if (event.noDateFilter) {
      dueFrom = null;
      dueTo = null;
      DashboardPeriodStore.instance.setOverall();
    } else {
      if ((dueFrom == null || dueFrom.isEmpty) &&
          (dueTo == null || dueTo.isEmpty)) {
        final range = thisMonthRange();
        dueFrom = range.$1;
        dueTo = range.$2;
      }
      // Push period to Governance pages (one-way: dashboard → governance).
      DashboardPeriodStore.instance.setPeriod(dueFrom, dueTo);
    }

    emit(DashboardLoading(
      previousData: currentData,
      selectedZoneId: event.zoneId,
      selectedClusterId: event.clusterId,
      selectedRole: roleParam,
      selectedDueFrom: dueFrom,
      selectedDueTo: dueTo,
      isFiltering: isFiltering,
    ));
    // Pre-cache global metadata (zones, clusters, sites, users) in the background
    MetaService.instance.fetchMetadata().catchError((_) => MetaService.instance.meta);
    try {
      final data = await _dataSource.getDashboard(
        zoneId: event.zoneId,
        clusterId: event.clusterId,
        role: roleParam,
        dueFrom: dueFrom,
        dueTo: dueTo,
      );
      emit(DashboardLoaded(
        data,
        selectedZoneId: event.zoneId,
        selectedClusterId: event.clusterId,
        selectedRole: roleParam ??
            (data.overview.selectedRole.isNotEmpty
                ? data.overview.selectedRole
                : null),
        selectedDueFrom: dueFrom,
        selectedDueTo: dueTo,
      ));
    } catch (e) {
      final errorStr = e.toString().toLowerCase();
      final is403 = errorStr.contains('403') || errorStr.contains('forbidden');

      developer.log(
        'Dashboard API error (is403: $is403): $e',
        name: 'DashboardBloc',
      );

      // Do not crash the whole page for an error in this category.
      // Retain previous data if present, or fallback to empty model, isolating the error to the category.
      emit(DashboardLoaded(
        currentData ?? DashboardModel.empty,
        selectedZoneId: event.zoneId,
        selectedClusterId: event.clusterId,
        selectedRole: roleParam,
        selectedDueFrom: dueFrom,
        selectedDueTo: dueTo,
        categoryError: e.toString(),
        isOverviewRestricted: is403,
      ));
    }
  }
}

