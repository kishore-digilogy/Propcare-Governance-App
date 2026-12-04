import 'dart:developer' as developer;
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/services/location_service.dart';
import '../../../../core/services/meta_service.dart';
import '../../data/datasources/activities_remote_datasource.dart';
import '../../data/models/activity_site_summary_model.dart';
import '../../data/models/site_activity_item_model.dart';
import 'activities_event.dart';
import 'activities_state.dart';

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
    return remoteDataSource.getActivities(
      view: state.view,
      kind: state.kind,
      siteId: clearSite ? null : (siteId ?? state.selectedSiteId),
      status: clearStatus ? null : (status ?? state.selectedStatus),
      role: clearRole ? null : (role ?? state.selectedRole),
      zoneId: clearZone ? null : (zoneId ?? state.selectedZoneId),
      clusterId: clearCluster ? null : (clusterId ?? state.selectedClusterId),
      clientType: clearClientType ? null : (clientType ?? state.selectedClientType),
      dueFrom: clearDueFrom ? null : (dueFrom ?? state.dueFrom),
      dueTo: clearDueTo ? null : (dueTo ?? state.dueTo),
      offset: offset,
      limit: limit,
    );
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
        kind: event.kind,
        siteId: event.siteId,
        status: event.status,
        role: event.role,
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
          activitiesResponse: activitiesRes,
          view: () => event.view,
          kind: () => event.kind ?? currentState.kind,
          selectedSiteId: () => event.siteId,
          selectedStatus: () => event.status,
          selectedRole: () => event.role,
          knownSites: discoveredSites,
          isLoadingActivities: false,
        ));
      } else {
        emit(ActivitiesLoaded(
          activitiesResponse: activitiesRes,
          view: event.view,
          kind: event.kind,
          selectedSiteId: event.siteId,
          selectedStatus: event.status,
          selectedRole: event.role,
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
            activitiesResponse: res,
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
            activitiesResponse: res,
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
            activitiesResponse: res,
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

  Future<void> _onResetFilters(
    ResetActivitiesFilters event,
    Emitter<ActivitiesState> emit,
  ) async {
    final currentState = state;
    if (currentState is! ActivitiesLoaded) return;

    emit(currentState.copyWith(
      selectedSiteId: () => null,
      selectedZoneId: () => null,
      selectedClusterId: () => null,
      selectedStatus: () => null,
      selectedRole: () => null,
      selectedClientType: () => null,
      dueFrom: () => null,
      dueTo: () => null,
      searchQuery: '',
      isLoadingActivities: true,
    ));

    try {
      final res = await remoteDataSource.getActivities(
        view: currentState.view,
        kind: currentState.kind,
        offset: 0,
        limit: 10,
      );

      final latest = state;
      if (latest is ActivitiesLoaded) {
        emit(latest.copyWith(
          activitiesResponse: res,
          selectedSiteId: () => null,
          selectedZoneId: () => null,
          selectedClusterId: () => null,
          selectedStatus: () => null,
          selectedRole: () => null,
          selectedClientType: () => null,
          dueFrom: () => null,
          dueTo: () => null,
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

    emit(currentState.copyWith(
      selectedSiteId: () => event.siteId,
      selectedZoneId: () => event.zoneId,
      selectedClusterId: () => event.clusterId,
      selectedStatus: () => event.status,
      selectedRole: () => event.role,
      selectedClientType: () => event.clientType,
      dueFrom: () => event.dueFrom,
      dueTo: () => event.dueTo,
      isLoadingActivities: true,
    ));

    try {
      final res = await remoteDataSource.getActivities(
        view: currentState.view,
        kind: currentState.kind,
        siteId: event.siteId,
        status: event.status,
        role: event.role,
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
          activitiesResponse: res,
          selectedSiteId: () => event.siteId,
          selectedZoneId: () => event.zoneId,
          selectedClusterId: () => event.clusterId,
          selectedStatus: () => event.status,
          selectedRole: () => event.role,
          selectedClientType: () => event.clientType,
          dueFrom: () => event.dueFrom,
          dueTo: () => event.dueTo,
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
      emit(currentState.copyWith(
        selectedRole: () => event.role,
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
            activitiesResponse: res,
            selectedRole: () => event.role,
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
          role: currentState.selectedRole,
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
          role: currentState.selectedRole,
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
        LocationResult? geo = event.geo;
        if (geo == null) {
          try {
            geo = await LocationService.getCurrentLocation();
          } catch (locErr) {
            developer.log(
              'GPS location not available for site complete: $locErr',
              name: 'ActivitiesBloc',
            );
          }
        }

        final updatedActivity = await remoteDataSource.completeActivity(
          activityId: event.activityId,
          visitDate: event.visitDate,
          clientMet: event.clientMet,
          note: event.note,
          answers: event.answers,
          findings: event.findings,
          geo: geo,
        );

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
        }
      } catch (e) {
        String msg = 'Failed to submit visit: $e';
        if (e is DioException && e.response?.data != null) {
          final data = e.response!.data;
          if (data is Map) {
            if (data['message'] != null) {
              msg = data['message'].toString();
            } else if (data['error'] != null) {
              msg = data['error'].toString();
            }
          } else if (data is String && data.isNotEmpty) {
            msg = data;
          }
        }
        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(
            isSubmittingVisit: false,
            actionErrorMessage: () => msg,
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
        final updatedActivity = await remoteDataSource.sendMomEmail(
          activityId: event.activityId,
          payload: event.payload,
        );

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
        }
      } catch (e) {
        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(
            isSendingMom: false,
            actionErrorMessage: () => 'Error sending MOM: $e',
          ));
        }
      }
    }
  }

  Future<void> _onUpdateMomPointStatus(
    UpdateMomPointStatus event,
    Emitter<ActivitiesState> emit,
  ) async {
    final currentState = state;
    if (currentState is ActivitiesLoaded &&
        currentState.selectedActivityDetail != null) {
      try {
        final updatedActivity = await remoteDataSource.updateMomPointStatus(
          activityId: event.activityId,
          pointId: event.pointId,
          status: event.status,
        );

        final updatedDetail = currentState.selectedActivityDetail!.copyWith(
          activity: updatedActivity,
        );

        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(
            selectedActivityDetail: () => updatedDetail,
            actionSuccessMessage: () => 'Action point updated',
          ));
        }
      } catch (e) {
        final latest = state;
        if (latest is ActivitiesLoaded) {
          emit(latest.copyWith(
            actionErrorMessage: () => 'Failed to update action point: $e',
          ));
        }
      }
    }
  }
}
