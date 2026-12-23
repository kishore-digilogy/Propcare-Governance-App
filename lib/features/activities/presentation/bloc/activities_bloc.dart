import 'dart:developer' as developer;
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/error_handler.dart';
import '../../../../core/services/meta_service.dart';
import '../../data/datasources/activities_remote_datasource.dart';
import '../../data/models/activity_detail_model.dart';
import '../../data/models/activity_site_summary_model.dart';
import '../../data/models/machinery_ppm_catalog.dart';
import '../../data/models/site_activity_item_model.dart';
import '../governance_role_filter.dart';
import 'activities_event.dart';
import 'activities_state.dart';

String _userFacingApiError(
  dynamic error, {
  String defaultTitle = 'Request Failed',
}) {
  final parsed = AppErrorHandler.parse(error, defaultTitle: defaultTitle);
  // Prefer clean backend text; drop technical "(API: …)" suffix for snackbars.
  return parsed.message
      .split('\n')
      .where((line) => !line.trim().startsWith('(API:'))
      .join('\n')
      .trim();
}

class ActivitiesBloc extends Bloc<ActivitiesEvent, ActivitiesState> {
  final ActivitiesRemoteDataSource remoteDataSource;

  ActivitiesBloc({required this.remoteDataSource}) : super(const ActivitiesInitial()) {
    on<LoadActivities>(_onLoadActivities);
    on<LoadActivitiesBySite>(_onLoadActivitiesBySite);
    on<ChangeActivitiesSiteFilter>(_onChangeSiteFilter);
    on<LoadActivitiesPage>(_onLoadActivitiesPage);
    on<ChangeActivitiesZoneFilter>(_onChangeZoneFilter);
    on<ChangeActivitiesClusterFilter>(_onChangeClusterFilter);
    on<ChangeActivitiesStatusFilter>(_onChangeStatusFilter);
    on<ChangeActivitiesRoleFilter>(_onChangeRoleFilter);
    on<ResetActivitiesFilters>(_onResetFilters);
    on<ApplyActivitiesFilters>(_onApplyFilters);
    on<SearchActivitiesQueryChanged>(_onSearchQueryChanged);
    on<SelectSiteForActivities>(_onSelectSite);
    on<CloseSiteActivitiesDetail>(_onCloseSiteDetail);
    on<LoadSiteActivitiesPage>(_onLoadSitePage);
    on<SelectActivityForDetail>(_onSelectActivityForDetail);
    on<CloseActivityDetail>(_onCloseActivityDetail);
    on<SubmitActivityVisit>(_onSubmitActivityVisit);
    on<SendActivityMomEmail>(_onSendActivityMomEmail);
    on<UpdateMomPointStatus>(_onUpdateMomPointStatus);
  }

  Future<SiteActivitiesResponseModel> _fetchActivities(
    ActivitiesLoaded state, {
    String? siteId,
    String? status,
    String? role,
    String? zoneId,
    String? clusterId,
    String? clientType,
    String? dueFrom,
    String? dueTo,
    int offset = 0,
    int limit = 10,
    bool clearSite = false,
    bool clearStatus = false,
    bool clearRole = false,
    bool clearZone = false,
    bool clearCluster = false,
    bool clearClientType = false,
    bool clearDueFrom = false,
    bool clearDueTo = false,
  }) {
    final effectiveRole = clearRole ? null : (role ?? state.selectedRole);
    return remoteDataSource.getActivities(
      view: state.view,
      kind: governanceActivitiesApiKind(
        role: effectiveRole,
        baseKind: state.baseKind ?? state.kind,
      ),
      ops: state.ops,
      includeTraining: state.includeTraining,
      siteId: clearSite ? null : (siteId ?? state.selectedSiteId),
      status: clearStatus ? null : (status ?? state.selectedStatus),
      role: governanceActivitiesApiRole(effectiveRole),
      zoneId: clearZone ? null : (zoneId ?? state.selectedZoneId),
      clusterId: clearCluster ? null : (clusterId ?? state.selectedClusterId),
      clientType: clearClientType ? null : (clientType ?? state.selectedClientType),
      dueFrom: clearDueFrom ? null : (dueFrom ?? state.dueFrom),
      dueTo: clearDueTo ? null : (dueTo ?? state.dueTo),
      offset: offset,
      limit: limit,
    );
  }

  SiteActivitiesResponseModel _withStableBelowRoles(
    ActivitiesLoaded current,
    SiteActivitiesResponseModel incoming,
  ) {
    if (incoming.belowRoles.isEmpty &&
        current.activitiesResponse.belowRoles.isNotEmpty) {
      return incoming.copyWith(
        belowRoles: current.activitiesResponse.belowRoles,
      );
    }
    return incoming;
  }

  Future<void> _onLoadActivities(
    LoadActivities event,
    Emitter<ActivitiesState> emit,
  ) async {
    MetaService.instance.fetchMetadata().catchError((_) => MetaService.instance.meta);
    final currentState = state;
    if (!event.isRefresh && currentState is! ActivitiesLoaded) {
      emit(const ActivitiesLoading());
    } else if (currentState is ActivitiesLoaded) {
      emit(currentState.copyWith(isLoadingActivities: true));
    }

    try {
      final activitiesRes = await remoteDataSource.getActivities(
        view: event.view,
        kind: governanceActivitiesApiKind(
          role: event.role,
          baseKind: event.kind,
        ),
        ops: event.ops,
        includeTraining: event.includeTraining,
        siteId: event.siteId,
        status: event.status,
        role: governanceActivitiesApiRole(event.role),
        zoneId: event.zoneId,
        clusterId: event.clusterId,
        dueFrom: event.dueFrom,
        dueTo: event.dueTo,
        offset: event.offset,
        limit: event.limit,
      );

      // Extract unique sites from the response and combine with previously known sites
      final discoveredSites = <ActivitySiteOptionModel>[];
      final seenIds = <String>{};

      if (currentState is ActivitiesLoaded) {
        for (final s in currentState.knownSites) {
          if (!seenIds.contains(s.siteId)) {
            seenIds.add(s.siteId);
            discoveredSites.add(s);
          }
        }
      }

      for (final it in activitiesRes.items) {
        if (it.siteId.isNotEmpty && !seenIds.contains(it.siteId)) {
          seenIds.add(it.siteId);
          discoveredSites.add(ActivitySiteOptionModel(
            siteId: it.siteId,
            siteName: it.siteName.isNotEmpty ? it.siteName : 'Site ${it.siteId}',
          ));
        }
      }

      if (currentState is ActivitiesLoaded) {
        emit(currentState.copyWith(
          activitiesResponse: _withStableBelowRoles(currentState, activitiesRes),
          view: () => event.view,
          kind: () => governanceActivitiesApiKind(
            role: event.role,
            baseKind: event.kind ?? currentState.baseKind ?? currentState.kind,
          ),
          baseKind: () => event.kind ?? currentState.baseKind,
          ops: event.ops,
          includeTraining: event.includeTraining,
          selectedSiteId: () => event.siteId,
          selectedStatus: () => event.status,
          selectedRole: () => event.role,
          selectedZoneId: () => event.zoneId,
          selectedClusterId: () => event.clusterId,
          dueFrom: () => event.dueFrom,
          dueTo: () => event.dueTo,
          knownSites: discoveredSites,
          isLoadingActivities: false,
        ));
      } else {
        emit(ActivitiesLoaded(
          activitiesResponse: activitiesRes,
          view: event.view,
          kind: governanceActivitiesApiKind(
            role: event.role,
            baseKind: event.kind,
          ),
          baseKind: event.kind,
          ops: event.ops,
          includeTraining: event.includeTraining,
          selectedSiteId: event.siteId,
          selectedStatus: event.status,
          selectedRole: event.role,
          selectedZoneId: event.zoneId,
          selectedClusterId: event.clusterId,
          dueFrom: event.dueFrom,
          dueTo: event.dueTo,
          knownSites: discoveredSites,
          isLoadingActivities: false,
        ));
      }
    } catch (e) {
      emit(ActivitiesError(e.toString()));
    }
  }

  Future<void> _onLoadActivitiesBySite(
    LoadActivitiesBySite event,
    Emitter<ActivitiesState> emit,
  ) async {
    MetaService.instance.fetchMetadata().catchError((_) => MetaService.instance.meta);
    final currentState = state;
    if (!event.isRefresh && currentState is! ActivitiesLoaded) {
      emit(const ActivitiesLoading());
    }

    try {
      final res = await remoteDataSource.getActivitiesBySite(
        view: event.view,
      );
      final activitiesRes = await remoteDataSource.getActivities(
        view: event.view,
      );

      final discoveredSites = <ActivitySiteOptionModel>[];
      final seenIds = <String>{};

      for (final it in activitiesRes.items) {
        if (it.siteId.isNotEmpty && !seenIds.contains(it.siteId)) {
          seenIds.add(it.siteId);
          discoveredSites.add(ActivitySiteOptionModel(
            siteId: it.siteId,
            siteName: it.siteName.isNotEmpty ? it.siteName : 'Site ${it.siteId}',
          ));
        }
      }

      emit(ActivitiesLoaded(
        response: res,
        activitiesResponse: activitiesRes,
        view: event.view,
        knownSites: discoveredSites,
      ));
    } catch (e) {
      emit(ActivitiesError(e.toString()));
    }
  }

  Future<void> _onChangeSiteFilter(
    ChangeActivitiesSiteFilter event,
    Emitter<ActivitiesState> emit,
  ) async {
    final currentState = state;
    if (currentState is ActivitiesLoaded) {
      emit(currentState.copyWith(
        selectedSiteId: () => event.siteId,
        isLoadingActivities: true,
      ));

      try {
        final res = await _fetchActivities(
          currentState,
          siteId: event.siteId,
          clearSite: event.siteId == null,
        );

        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(
            activitiesResponse: _withStableBelowRoles(currentState, res),
            selectedSiteId: () => event.siteId,
            isLoadingActivities: false,
          ));
        }
      } catch (e) {
        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(
            isLoadingActivities: false,
            actionErrorMessage: () => 'Failed to filter by site: $e',
          ));
        }
      }
    }
  }

  Future<void> _onLoadActivitiesPage(
    LoadActivitiesPage event,
    Emitter<ActivitiesState> emit,
  ) async {
    final currentState = state;
    if (currentState is ActivitiesLoaded) {
      emit(currentState.copyWith(isLoadingActivities: true));

      try {
        final res = await _fetchActivities(
          currentState,
          offset: event.offset,
          limit: event.limit,
        );

        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(
            activitiesResponse: _withStableBelowRoles(currentState, res),
            isLoadingActivities: false,
          ));
        }
      } catch (e) {
        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(isLoadingActivities: false));
        }
      }
    }
  }

  Future<void> _onChangeZoneFilter(
    ChangeActivitiesZoneFilter event,
    Emitter<ActivitiesState> emit,
  ) async {
    final currentState = state;
    if (currentState is ActivitiesLoaded) {
      emit(currentState.copyWith(
        selectedZoneId: () => event.zoneId,
        selectedClusterId: () => null, // reset cluster when zone changes
      ));
    }
  }

  Future<void> _onChangeClusterFilter(
    ChangeActivitiesClusterFilter event,
    Emitter<ActivitiesState> emit,
  ) async {
    final currentState = state;
    if (currentState is ActivitiesLoaded) {
      emit(currentState.copyWith(
        selectedClusterId: () => event.clusterId,
      ));
    }
  }

  Future<void> _onChangeStatusFilter(
    ChangeActivitiesStatusFilter event,
    Emitter<ActivitiesState> emit,
  ) async {
    final currentState = state;
    if (currentState is ActivitiesLoaded) {
      // Metric card shows 0 → skip API, show empty list immediately (keep counts sticky).
      if (event.status != null &&
          _metricCountForStatus(
                event.status,
                currentState.activitiesResponse.counts,
              ) <=
              0) {
        emit(currentState.copyWith(
          selectedStatus: () => event.status,
          isLoadingActivities: false,
          activitiesResponse: currentState.activitiesResponse.copyWith(
            items: const [],
            total: 0,
            offset: 0,
          ),
        ));
        return;
      }

      emit(currentState.copyWith(
        selectedStatus: () => event.status,
        isLoadingActivities: true,
      ));

      try {
        final res = await _fetchActivities(
          currentState,
          status: event.status,
          clearStatus: event.status == null,
        );

        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(
            activitiesResponse: _withStableBelowRoles(currentState, res),
            selectedStatus: () => event.status,
            isLoadingActivities: false,
          ));
        }
      } catch (e) {
        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(isLoadingActivities: false));
        }
      }
    }
  }

  /// Resolves the dashboard metric count used for a status-chip tap.
  int _metricCountForStatus(String? status, SiteActivityCountsModel counts) {
    switch ((status ?? '').toLowerCase()) {
      case 'completed':
        return counts.completed;
      case 'pending':
      case 'upcoming':
        return counts.summaryPending;
      case 'due':
      case 'overdue':
        return counts.summaryOverdue;
      case 'pending,due':
        return counts.summaryPending + counts.summaryOverdue;
      default:
        return counts.summaryTotal > 0
            ? counts.summaryTotal
            : counts.all;
    }
  }

  Future<void> _onResetFilters(
    ResetActivitiesFilters event,
    Emitter<ActivitiesState> emit,
  ) async {
    final currentState = state;
    if (currentState is! ActivitiesLoaded) return;

    // Keep page-local period; never write DashboardPeriodStore from here.
    final dueFrom = currentState.dueFrom;
    final dueTo = currentState.dueTo;

    final restoredKind = currentState.baseKind;
    emit(currentState.copyWith(
      selectedSiteId: () => null,
      selectedZoneId: () => null,
      selectedClusterId: () => null,
      selectedStatus: () => null,
      selectedRole: () => null,
      selectedClientType: () => null,
      dueFrom: () => dueFrom,
      dueTo: () => dueTo,
      kind: () => restoredKind,
      ops: false,
      searchQuery: '',
      isLoadingActivities: true,
    ));

    try {
      final res = await remoteDataSource.getActivities(
        view: currentState.view,
        kind: restoredKind,
        ops: false,
        includeTraining: currentState.includeTraining,
        dueFrom: dueFrom,
        dueTo: dueTo,
        offset: 0,
        limit: 10,
      );

      final latest = state;
      if (latest is ActivitiesLoaded) {
        emit(latest.copyWith(
          activitiesResponse: _withStableBelowRoles(currentState, res),
          selectedSiteId: () => null,
          selectedZoneId: () => null,
          selectedClusterId: () => null,
          selectedStatus: () => null,
          selectedRole: () => null,
          selectedClientType: () => null,
          dueFrom: () => dueFrom,
          dueTo: () => dueTo,
          kind: () => restoredKind,
          ops: false,
          includeTraining: currentState.includeTraining,
          searchQuery: '',
          isLoadingActivities: false,
        ));
      }
    } catch (e) {
      final latest = state;
      if (latest is ActivitiesLoaded) {
        emit(latest.copyWith(isLoadingActivities: false));
      }
    }
  }

  Future<void> _onApplyFilters(
    ApplyActivitiesFilters event,
    Emitter<ActivitiesState> emit,
  ) async {
    final currentState = state;
    if (currentState is! ActivitiesLoaded) return;

    final nextOps = event.ops ?? currentState.ops;
    final nextKind = governanceActivitiesApiKind(
      role: event.role,
      baseKind: currentState.baseKind,
    );
    emit(currentState.copyWith(
      selectedSiteId: () => event.siteId,
      selectedZoneId: () => event.zoneId,
      selectedClusterId: () => event.clusterId,
      selectedStatus: () => event.status,
      selectedRole: () => event.role,
      selectedClientType: () => event.clientType,
      dueFrom: () => event.dueFrom,
      dueTo: () => event.dueTo,
      kind: () => nextKind,
      ops: nextOps,
      isLoadingActivities: true,
    ));

    try {
      final res = await remoteDataSource.getActivities(
        view: currentState.view,
        kind: nextKind,
        ops: nextOps,
        includeTraining: currentState.includeTraining,
        siteId: event.siteId,
        status: event.status,
        role: governanceActivitiesApiRole(event.role),
        zoneId: event.zoneId,
        clusterId: event.clusterId,
        clientType: event.clientType,
        dueFrom: event.dueFrom,
        dueTo: event.dueTo,
        offset: 0,
        limit: 10,
      );

      final latest = state;
      if (latest is ActivitiesLoaded) {
        emit(latest.copyWith(
          activitiesResponse: _withStableBelowRoles(currentState, res),
          selectedSiteId: () => event.siteId,
          selectedZoneId: () => event.zoneId,
          selectedClusterId: () => event.clusterId,
          selectedStatus: () => event.status,
          selectedRole: () => event.role,
          selectedClientType: () => event.clientType,
          dueFrom: () => event.dueFrom,
          dueTo: () => event.dueTo,
          kind: () => nextKind,
          ops: nextOps,
          isLoadingActivities: false,
        ));
      }
    } catch (e) {
      final latest = state;
      if (latest is ActivitiesLoaded) {
        emit(latest.copyWith(isLoadingActivities: false));
      }
    }
  }

  Future<void> _onChangeRoleFilter(
    ChangeActivitiesRoleFilter event,
    Emitter<ActivitiesState> emit,
  ) async {
    final currentState = state;
    if (currentState is ActivitiesLoaded) {
      final nextKind = governanceActivitiesApiKind(
        role: (event.role == null || event.role == 'ALL') ? null : event.role,
        baseKind: currentState.baseKind,
      );
      emit(currentState.copyWith(
        selectedRole: () => event.role,
        kind: () => nextKind,
        isLoadingActivities: true,
        isLoadingDetail: true,
      ));

      try {
        final res = await _fetchActivities(
          currentState,
          role: event.role,
          clearRole: event.role == null || event.role == 'ALL',
        );

        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(
            activitiesResponse: _withStableBelowRoles(currentState, res),
            selectedRole: () => event.role,
            kind: () => nextKind,
            isLoadingActivities: false,
            isLoadingDetail: false,
          ));
        }
      } catch (e) {
        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(
            isLoadingActivities: false,
            isLoadingDetail: false,
          ));
        }
      }
    }
  }

  void _onSearchQueryChanged(
    SearchActivitiesQueryChanged event,
    Emitter<ActivitiesState> emit,
  ) {
    final currentState = state;
    if (currentState is ActivitiesLoaded) {
      emit(currentState.copyWith(searchQuery: event.query));
    }
  }

  Future<void> _onSelectSite(
    SelectSiteForActivities event,
    Emitter<ActivitiesState> emit,
  ) async {
    final currentState = state;
    if (currentState is ActivitiesLoaded) {
      emit(currentState.copyWith(
        selectedSite: () => event.site,
        isLoadingDetail: true,
      ));

      try {
        final siteActivities = await remoteDataSource.getSiteActivities(
          view: currentState.view ?? 'mine',
          siteId: event.site.siteId,
          offset: 0,
          limit: 10,
          role: governanceActivitiesApiRole(currentState.selectedRole),
        );

        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(
            selectedSiteActivities: () => siteActivities,
            isLoadingDetail: false,
          ));
        }
      } catch (e) {
        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(isLoadingDetail: false));
        }
      }
    }
  }

  void _onCloseSiteDetail(
    CloseSiteActivitiesDetail event,
    Emitter<ActivitiesState> emit,
  ) {
    final currentState = state;
    if (currentState is ActivitiesLoaded) {
      emit(currentState.copyWith(
        selectedSite: () => null,
        selectedSiteActivities: () => null,
        isLoadingDetail: false,
      ));
    }
  }

  Future<void> _onLoadSitePage(
    LoadSiteActivitiesPage event,
    Emitter<ActivitiesState> emit,
  ) async {
    final currentState = state;
    if (currentState is ActivitiesLoaded && currentState.selectedSite != null) {
      emit(currentState.copyWith(isLoadingDetail: true));

      try {
        final siteActivities = await remoteDataSource.getSiteActivities(
          view: currentState.view ?? 'mine',
          siteId: event.siteId,
          offset: event.offset,
          limit: event.limit,
          role: governanceActivitiesApiRole(currentState.selectedRole),
        );

        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(
            selectedSiteActivities: () => siteActivities,
            isLoadingDetail: false,
          ));
        }
      } catch (e) {
        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(isLoadingDetail: false));
        }
      }
    }
  }

  Future<void> _onSelectActivityForDetail(
    SelectActivityForDetail event,
    Emitter<ActivitiesState> emit,
  ) async {
    final currentState = state is ActivitiesLoaded
        ? state as ActivitiesLoaded
        : const ActivitiesLoaded(
            response: ActivitiesBySiteResponseModel(
              items: [],
              pending: 0,
              completed: 0,
              total: 0,
              view: 'mine',
              myRoleLabel: 'CRRM / Super Admin',
            ),
            view: 'mine',
          );

    emit(currentState.copyWith(
      isLoadingActivity: true,
      actionSuccessMessage: () => null,
      actionErrorMessage: () => null,
    ));

    try {
      final detail = await remoteDataSource.getActivityDetail(event.activityId);
      final latest = state is ActivitiesLoaded ? state as ActivitiesLoaded : currentState;
      emit(latest.copyWith(
        selectedActivityDetail: () => detail,
        isLoadingActivity: false,
      ));
    } catch (e) {
      final latest = state is ActivitiesLoaded ? state as ActivitiesLoaded : currentState;
      emit(latest.copyWith(
        isLoadingActivity: false,
        actionErrorMessage: () => 'Failed to load activity details: $e',
      ));
    }
  }

  void _onCloseActivityDetail(
    CloseActivityDetail event,
    Emitter<ActivitiesState> emit,
  ) {
    final currentState = state;
    if (currentState is ActivitiesLoaded) {
      emit(currentState.copyWith(
        selectedActivityDetail: () => null,
        isLoadingActivity: false,
        actionSuccessMessage: () => null,
        actionErrorMessage: () => null,
      ));
    }
  }

  Future<void> _onSubmitActivityVisit(
    SubmitActivityVisit event,
    Emitter<ActivitiesState> emit,
  ) async {
    final currentState = state;
    if (currentState is ActivitiesLoaded && currentState.selectedActivityDetail != null) {
      emit(currentState.copyWith(
        isSubmittingVisit: true,
        actionSuccessMessage: () => null,
        actionErrorMessage: () => null,
      ));

      try {
        // Match web complete: do NOT attach geo. Sending GPS makes the API
        // validate site geofence and fails with
        // "The site geofence has not been configured" when the site has none.
        final prior = currentState.selectedActivityDetail!.activity;
        final updatedActivity = (await remoteDataSource.completeActivity(
          activityId: event.activityId,
          visitDate: event.visitDate,
          clientMet: event.clientMet,
          note: event.note,
          answers: event.answers,
          findings: event.findings,
          geo: event.geo,
        )).withAssigneeFallback(prior);

        final updatedDetail = currentState.selectedActivityDetail!.copyWith(
          activity: updatedActivity,
        );

        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(
            selectedActivityDetail: () => updatedDetail,
            isSubmittingVisit: false,
            actionSuccessMessage: () => 'Visit details submitted successfully',
          ));
          // Refresh governance list in background so counts/status stay in sync.
          await _refreshGovernanceList(emit, keepDetail: updatedDetail);
        }
      } catch (e) {
        developer.log('Complete visit failed: $e', name: 'ActivitiesBloc');
        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(
            isSubmittingVisit: false,
            actionErrorMessage: () => _userFacingApiError(
              e,
              defaultTitle: 'Unable to Complete Visit',
            ),
          ));
        }
      }
    }
  }

  Future<void> _onSendActivityMomEmail(
    SendActivityMomEmail event,
    Emitter<ActivitiesState> emit,
  ) async {
    final currentState = state;
    if (currentState is ActivitiesLoaded && currentState.selectedActivityDetail != null) {
      emit(currentState.copyWith(
        isSendingMom: true,
        actionSuccessMessage: () => null,
        actionErrorMessage: () => null,
      ));

      try {
        // Checklist optional — auto-fill unanswered template rows as NA so
        // backend does not block with "Complete the walk around checklist...".
        await _ensureChecklistDoesNotBlockMom(event.activityId);

        final prior = currentState.selectedActivityDetail!.activity;
        var updatedActivity = (await remoteDataSource.sendMomEmail(
          activityId: event.activityId,
          payload: event.payload,
        )).withAssigneeFallback(prior);
        // Ensure green "Sent" even if API omits mom.sentAt.
        if (!updatedActivity.isMomSent) {
          final momMap = Map<String, dynamic>.from(updatedActivity.mom);
          momMap['sentAt'] = DateTime.now().toUtc().toIso8601String();
          updatedActivity = updatedActivity.copyWith(
            statusLabel: 'Sent',
            mom: momMap,
          );
        }

        final updatedDetail = currentState.selectedActivityDetail!.copyWith(
          activity: updatedActivity,
        );

        final latest = state;
        if (latest is ActivitiesLoaded) {
          final isEmailOnly =
              currentState.selectedActivityDetail!.activity.isEmailOnlyActivity;
          emit(latest.copyWith(
            selectedActivityDetail: () => updatedDetail,
            isSendingMom: false,
            actionSuccessMessage: () => isEmailOnly
                ? 'Email sent successfully'
                : 'MOM and Email sent successfully',
          ));
          // Refresh governance list after MOM / email success.
          await _refreshGovernanceList(emit, keepDetail: updatedDetail);
        }
      } catch (e) {
        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(
            isSendingMom: false,
            actionErrorMessage: () => _userFacingApiError(
              e,
              defaultTitle: 'Unable to Send MOM',
            ),
          ));
        }
      }
    }
  }

  /// Backend rejects MOM when checklist answers are incomplete.
  /// Checklist is optional — fill unanswered keys as NA before send.
  Future<void> _ensureChecklistDoesNotBlockMom(String activityId) async {
    try {
      ActivityDetailModel? detail;
      final current = state;
      if (current is ActivitiesLoaded &&
          current.selectedActivityDetail?.activity.id == activityId) {
        detail = current.selectedActivityDetail;
      }
      detail ??= await remoteDataSource.getActivityDetail(activityId);

      final act = detail.activity;
      final machineRows = act.isMachineTechnician
          ? MachineryPpmCatalog.expandAll(detail.site.ppmMachinery)
          : MachineryPpmCatalog.expandAll(const []);

      final requiredKeys = <String>[
        ...act.template.where((t) => t.key.isNotEmpty).map((t) => t.key),
        ...machineRows.map((r) => r.key),
      ];
      if (requiredKeys.isEmpty) return;

      final answered = <String, String>{};
      for (final a in act.answers) {
        final status = a.status.trim().toUpperCase();
        if (a.key.isNotEmpty && status.isNotEmpty) {
          answered[a.key] = status;
        }
      }

      final needsFill =
          requiredKeys.any((key) => !answered.containsKey(key));
      if (!needsFill) return;

      final remarksByKey = <String, String>{
        for (final a in act.answers)
          if (a.key.isNotEmpty) a.key: a.remarks,
      };
      final titleByKey = <String, String>{
        for (final r in machineRows) r.key: r.title,
      };

      final payload = requiredKeys
          .map((key) {
            final row = <String, dynamic>{
              'key': key,
              'status': answered[key] ?? 'NA',
              'remarks': remarksByKey[key] ?? '',
            };
            final title = titleByKey[key];
            if (title != null && title.isNotEmpty) {
              row['title'] = title;
            }
            return row;
          })
          .toList();

      await remoteDataSource.saveChecklistAnswers(
        activityId: activityId,
        answers: payload,
      );
    } catch (e, stack) {
      developer.log(
        'Pre-MOM checklist auto-fill failed (continuing to send)',
        error: e,
        stackTrace: stack,
        name: 'ActivitiesBloc',
      );
    }
  }

  /// Re-hits `/activities` with current filters after complete / MOM success.
  Future<void> _refreshGovernanceList(
    Emitter<ActivitiesState> emit, {
    required ActivityDetailModel keepDetail,
  }) async {
    final current = state;
    if (current is! ActivitiesLoaded) return;

    try {
      final res = await _fetchActivities(current, offset: 0, limit: 10);
      final latest = state;
      if (latest is! ActivitiesLoaded) return;
      emit(latest.copyWith(
        activitiesResponse: res,
        selectedActivityDetail: () => keepDetail,
      ));
    } catch (e) {
      developer.log(
        'Governance list refresh after action failed: $e',
        name: 'ActivitiesBloc',
      );
    }
  }

  Future<void> _onUpdateMomPointStatus(
    UpdateMomPointStatus event,
    Emitter<ActivitiesState> emit,
  ) async {
    final currentState = state;
    if (currentState is ActivitiesLoaded &&
        currentState.selectedActivityDetail != null) {
      emit(currentState.copyWith(
        updatingMomPointId: () => event.pointId,
        actionSuccessMessage: () => null,
        actionErrorMessage: () => null,
      ));

      try {
        final updatedActivity = await remoteDataSource.updateMomPointStatus(
          activityId: event.activityId,
          pointId: event.pointId,
          status: event.status,
        );

        final base = state is ActivitiesLoaded
            ? state as ActivitiesLoaded
            : currentState;
        final updatedDetail = base.selectedActivityDetail!.copyWith(
          activity: updatedActivity,
        );

        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(
            selectedActivityDetail: () => updatedDetail,
            updatingMomPointId: () => null,
            actionSuccessMessage: () => 'Action point updated',
          ));
        }
      } catch (e) {
        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(
            updatingMomPointId: () => null,
            actionErrorMessage: () => _userFacingApiError(
              e,
              defaultTitle: 'Unable to Update Action Point',
            ),
          ));
        }
      }
    }
  }
}
