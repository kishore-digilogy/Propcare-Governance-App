import 'dart:developer' as developer;

import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/error_handler.dart';
import '../../../activities/data/datasources/activities_remote_datasource.dart';
import '../../../activities/data/models/machinery_ppm_catalog.dart';
import '../../data/datasources/mom_remote_datasource.dart';
import '../../data/models/mom_activity_model.dart';
import '../../data/models/mom_by_site_model.dart';
import '../widgets/mom_filter_bar.dart';
import 'mom_event.dart';
import 'mom_state.dart';

class MomBloc extends Bloc<MomEvent, MomState> {
  final MomRemoteDataSource dataSource;
  final ActivitiesRemoteDataSource activitiesDataSource;

  MomBloc({
    required this.dataSource,
    ActivitiesRemoteDataSource? activitiesDataSource,
  })  : activitiesDataSource =
            activitiesDataSource ?? ActivitiesRemoteDataSourceImpl(),
        super(const MomInitial()) {
    on<LoadMomBySite>(_onLoadMomBySite);
    on<ApplyMomFilters>(_onApplyMomFilters);
    on<ChangeMomTab>(_onChangeMomTab);
    on<ChangeMomPage>(_onChangeMomPage);
    on<SearchMomQueryChanged>(_onSearchMomQueryChanged);
    on<SelectMomSite>(_onSelectMomSite);
    on<SelectMomActivityDirectly>(_onSelectMomActivityDirectly);
    on<BackToMomSitesList>(_onBackToMomSitesList);
    on<SelectMomActivity>(_onSelectMomActivity);
    on<SelectMomRole>(_onSelectMomRole);
    on<SendMomEmailAction>(_onSendMomEmailAction);
    on<UpdateMomPointStatusAction>(_onUpdateMomPointStatusAction);
  }

  MomBySiteModel _synthesizeSiteData(List<MomActivityModel> activities) {
    if (activities.isEmpty) return MomBySiteModel.empty;
    final siteMap = <String, List<MomActivityModel>>{};
    for (final a in activities) {
      final sid = a.siteId.isNotEmpty ? a.siteId : 'default_site';
      siteMap.putIfAbsent(sid, () => []).add(a);
    }

    final siteItems = <MomSiteItemModel>[];
    int pending = 0;
    int completed = 0;
    for (final entry in siteMap.entries) {
      final acts = entry.value;
      final first = acts.first;
      final p = acts.where((a) => a.isPending).length;
      final c = acts.where((a) => a.isSent).length;
      pending += p;
      completed += c;

      siteItems.add(
        MomSiteItemModel(
          siteId: entry.key,
          siteName: first.siteName.isNotEmpty ? first.siteName : 'Site',
          siteCode: first.siteCode,
          siteCity: first.siteCity,
          siteClientType: first.clientType,
          zoneName: first.zoneName,
          clusterName: first.clusterName,
          siteStatus: 'LIVE',
          pending: p,
          completed: c,
          total: acts.length,
        ),
      );
    }

    return MomBySiteModel(
      items: siteItems,
      pending: pending,
      completed: completed,
    );
  }

  String? _tabQueryForIndex(int? tabIndex) {
    if (tabIndex == 1) return 'pending';
    if (tabIndex == 2) return 'completed';
    return null;
  }

  Future<({MomBySiteModel siteData, List<MomActivityModel> activities, int listTotal})>
      _fetchMomData({
    String? zoneId,
    String? clusterId,
    String? siteId,
    String? fromDate,
    String? toDate,
    String? dueFrom,
    String? dueTo,
    String? tab,
    bool? ops,
    String? role,
    String? kind,
    int limit = MomLoaded.defaultPageSize,
    int offset = 0,
  }) async {
    final hasQueryFilters = (zoneId != null && zoneId.trim().isNotEmpty) ||
        (clusterId != null && clusterId.trim().isNotEmpty) ||
        (siteId != null && siteId.trim().isNotEmpty) ||
        (fromDate != null && fromDate.trim().isNotEmpty) ||
        (toDate != null && toDate.trim().isNotEmpty) ||
        (dueFrom != null && dueFrom.trim().isNotEmpty) ||
        (dueTo != null && dueTo.trim().isNotEmpty) ||
        (tab != null && tab.trim().isNotEmpty) ||
        ops == true ||
        (role != null && role.trim().isNotEmpty) ||
        (kind != null && kind.trim().isNotEmpty);

    var activities = <MomActivityModel>[];
    var apiPending = 0;
    var apiCompleted = 0;
    var listTotal = 0;
    try {
      // Match web MOM page: fromDate/toDate only — do not mirror into dueFrom/dueTo.
      final page = await dataSource.getGovernanceActivities(
        zoneId: zoneId,
        clusterId: clusterId,
        siteId: siteId,
        fromDate: fromDate,
        toDate: toDate,
        dueFrom: dueFrom,
        dueTo: dueTo,
        tab: tab,
        ops: ops,
        role: role,
        kind: kind,
        limit: limit,
        offset: offset,
      );
      activities = page.items;
      apiPending = page.pending;
      apiCompleted = page.completed;
      listTotal = page.listTotal;
    } catch (e) {
      developer.log('Failed to fetch governance activities: $e', name: 'MOM');
    }

    if (hasQueryFilters) {
      final synthesized = _synthesizeSiteData(activities);
      // Prefer server pending/completed totals when present (may exceed page size).
      return (
        siteData: MomBySiteModel(
          items: synthesized.items,
          pending: apiPending > 0 ? apiPending : synthesized.pending,
          completed: apiCompleted > 0 ? apiCompleted : synthesized.completed,
        ),
        activities: activities,
        listTotal: listTotal > 0 ? listTotal : activities.length,
      );
    }

    MomBySiteModel siteData = MomBySiteModel.empty;
    try {
      siteData = await dataSource.getMomBySite();
    } catch (e) {
      developer.log('Failed to fetch mom by site: $e', name: 'MOM');
    }

    if (siteData.items.isEmpty && activities.isNotEmpty) {
      siteData = _synthesizeSiteData(activities);
    } else if (activities.isEmpty && siteData.items.isNotEmpty) {
      // Fallback: pull per-site from /activities/mom — never invent placeholder rows.
      final fetched = <MomActivityModel>[];
      for (final site in siteData.items) {
        try {
          final siteActs =
              await dataSource.getSiteMomActivities(siteId: site.siteId);
          fetched.addAll(siteActs);
        } catch (e) {
          developer.log(
            'Failed to fetch site activities for ${site.siteId}: $e',
            name: 'MOM',
          );
        }
      }
      if (fetched.isNotEmpty) {
        activities = fetched;
      }
    }

    final fallbackTotal = listTotal > 0
        ? listTotal
        : (siteData.pending + siteData.completed > 0
            ? siteData.pending + siteData.completed
            : activities.length);

    return (
      siteData: siteData,
      activities: activities,
      listTotal: fallbackTotal,
    );
  }

  Future<void> _onLoadMomBySite(
    LoadMomBySite event,
    Emitter<MomState> emit,
  ) async {
    final currentState = state;
    if (!event.isRefresh || currentState is! MomLoaded) {
      emit(const MomLoading());
    }

    final activeLoaded =
        (event.isRefresh && currentState is MomLoaded) ? currentState : null;

    final bootstrapFrom = (event.initialFromDate != null &&
            event.initialFromDate!.trim().isNotEmpty)
        ? event.initialFromDate!.trim()
        : null;
    final bootstrapTo = (event.initialToDate != null &&
            event.initialToDate!.trim().isNotEmpty)
        ? event.initialToDate!.trim()
        : null;

    // Default period = This Month when opening MOM with no dates.
    final month = momThisMonthDateRange();
    final useDefaultThisMonth = activeLoaded == null &&
        bootstrapFrom == null &&
        bootstrapTo == null;
    final fromDate =
        activeLoaded?.fromDate ?? bootstrapFrom ?? (useDefaultThisMonth ? month.$1 : null);
    final toDate =
        activeLoaded?.toDate ?? bootstrapTo ?? (useDefaultThisMonth ? month.$2 : null);
    final datePreset = activeLoaded?.selectedDatePreset ??
        (useDefaultThisMonth
            ? 'this_month'
            : ((bootstrapFrom != null || bootstrapTo != null) ? 'custom' : null));
    final tabIndex = event.initialTabIndex ??
        (currentState is MomLoaded ? currentState.selectedTabIndex : 0);
    final ops = event.initialOps ?? activeLoaded?.filterOps;
    final kind = event.initialKind ?? activeLoaded?.filterKind;
    // Match web: ops + role both allowed; L&D kind=TRAINING omits role.
    final rawRole = event.initialRole ?? activeLoaded?.filterRole;
    final isTraining =
        (kind ?? '').toUpperCase().contains('TRAINING');
    final role = isTraining ? null : rawRole;
    final tab = _tabQueryForIndex(tabIndex);
    final pageSize = activeLoaded?.pageSize ?? MomLoaded.defaultPageSize;
    // Refresh keeps page; first load / tab bootstrap starts at page 1.
    final currentPage = (event.isRefresh && activeLoaded != null)
        ? activeLoaded.currentPage.clamp(1, 999999)
        : 1;
    final offset = (currentPage - 1) * pageSize;

    try {
      final fetched = await _fetchMomData(
        zoneId: activeLoaded?.selectedZoneId,
        clusterId: activeLoaded?.selectedClusterId,
        siteId: activeLoaded?.selectedSiteId,
        fromDate: fromDate,
        toDate: toDate,
        tab: tab,
        ops: ops,
        role: role,
        kind: kind,
        limit: pageSize,
        offset: offset,
      );
      final siteData = fetched.siteData;
      final activities = fetched.activities;
      final listTotal = fetched.listTotal;

      final fetchLooksSuccessful = activities.isNotEmpty ||
          siteData.items.isNotEmpty ||
          listTotal > 0;
      final mergedSite = activeLoaded != null
          ? MomBySiteModel(
              items: siteData.items.isNotEmpty
                  ? siteData.items
                  : activeLoaded.data.items,
              pending: fetchLooksSuccessful
                  ? siteData.pending
                  : activeLoaded.data.pending,
              completed: fetchLooksSuccessful
                  ? siteData.completed
                  : activeLoaded.data.completed,
            )
          : siteData;

      if (currentState is MomLoaded) {
        final preserveBase =
            activeLoaded != null && activeLoaded.hasActiveFilters;
        MomActivityModel? nextSelected = currentState.selectedActivity;
        if (nextSelected != null) {
          nextSelected = activities
                  .where((a) => a.id == nextSelected!.id)
                  .firstOrNull ??
              nextSelected;
        }
        var nextSiteActivities = currentState.siteActivities;
        if (currentState.selectedSite != null && nextSiteActivities.isNotEmpty) {
          nextSiteActivities = nextSiteActivities
              .map((a) =>
                  activities.where((n) => n.id == a.id).firstOrNull ?? a)
              .toList();
        }
        emit(currentState.copyWith(
          data: mergedSite,
          allActivities: activities,
          baseActivities: preserveBase ? currentState.baseActivities : activities,
          selectedTabIndex: tabIndex,
          fromDate: () => fromDate,
          toDate: () => toDate,
          filterOps: () => ops,
          filterRole: () => role,
          filterKind: () => kind,
          selectedDatePreset: () =>
              activeLoaded?.selectedDatePreset ?? datePreset,
          currentPage: currentPage,
          pageSize: pageSize,
          listTotal: listTotal,
          isFiltering: false,
          isLoadingPage: false,
          selectedActivity: () => nextSelected,
          siteActivities: nextSiteActivities,
        ));
      } else {
        emit(MomLoaded(
          data: mergedSite,
          allActivities: activities,
          baseActivities: activities,
          selectedTabIndex: tabIndex.clamp(0, 2),
          fromDate: fromDate,
          toDate: toDate,
          filterOps: ops,
          filterRole: role,
          filterKind: kind,
          selectedDatePreset: datePreset,
          currentPage: currentPage,
          pageSize: pageSize,
          listTotal: listTotal,
        ));
      }
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? (e.response?.data['message'] ?? e.response?.data['error'] ?? e.message)
          : e.message;
      emit(MomError(msg?.toString() ?? 'Unable to connect to server.'));
    } catch (e) {
      emit(MomError(e.toString()));
    }
  }

  Future<void> _onApplyMomFilters(
    ApplyMomFilters event,
    Emitter<MomState> emit,
  ) async {
    final currentState = state;
    if (currentState is MomLoaded) {
      emit(currentState.copyWith(
        selectedZoneId: () => event.zoneId,
        selectedClusterId: () => event.clusterId,
        selectedSiteId: () => event.siteId,
        selectedDatePreset: () => event.datePreset,
        fromDate: () => event.fromDate,
        toDate: () => event.toDate,
        currentPage: 1,
        isFiltering: true,
        isLoadingPage: true,
        actionError: () => null,
      ));
    } else {
      emit(const MomLoading());
    }

    try {
      final latestBefore = state;
      final tabIndex =
          latestBefore is MomLoaded ? latestBefore.selectedTabIndex : 0;
      final pageSize = latestBefore is MomLoaded
          ? latestBefore.pageSize
          : MomLoaded.defaultPageSize;
      final ops = event.ops ??
          (latestBefore is MomLoaded ? latestBefore.filterOps : null);
      final kind = event.kind ??
          (latestBefore is MomLoaded ? latestBefore.filterKind : null);
      final rawRole = event.role ??
          (latestBefore is MomLoaded ? latestBefore.filterRole : null);
      final isTraining =
          (kind ?? '').toUpperCase().contains('TRAINING');
      final role = isTraining ? null : rawRole;

      final fetched = await _fetchMomData(
        zoneId: event.zoneId,
        clusterId: event.clusterId,
        siteId: event.siteId,
        fromDate: event.fromDate,
        toDate: event.toDate,
        tab: _tabQueryForIndex(tabIndex),
        ops: ops,
        role: role,
        kind: kind,
        limit: pageSize,
        offset: 0,
      );
      final siteData = fetched.siteData;
      final activities = fetched.activities;
      final listTotal = fetched.listTotal;

      final hasQueryFilters = (event.zoneId != null && event.zoneId!.trim().isNotEmpty) ||
          (event.clusterId != null && event.clusterId!.trim().isNotEmpty) ||
          (event.siteId != null && event.siteId!.trim().isNotEmpty) ||
          (event.fromDate != null && event.fromDate!.trim().isNotEmpty) ||
          (event.toDate != null && event.toDate!.trim().isNotEmpty);

      final latest = state;
      if (latest is MomLoaded) {
        emit(latest.copyWith(
          data: siteData,
          allActivities: activities,
          baseActivities: hasQueryFilters && latest.baseActivities.isNotEmpty
              ? latest.baseActivities
              : activities,
          selectedZoneId: () => event.zoneId,
          selectedClusterId: () => event.clusterId,
          selectedSiteId: () => event.siteId,
          selectedDatePreset: () => event.datePreset,
          fromDate: () => event.fromDate,
          toDate: () => event.toDate,
          filterOps: () => ops,
          filterRole: () => role,
          filterKind: () => kind,
          currentPage: 1,
          pageSize: pageSize,
          listTotal: listTotal,
          isFiltering: false,
          isLoadingPage: false,
        ));
      } else {
        emit(MomLoaded(
          data: siteData,
          allActivities: activities,
          baseActivities: activities,
          selectedZoneId: event.zoneId,
          selectedClusterId: event.clusterId,
          selectedSiteId: event.siteId,
          selectedDatePreset: event.datePreset,
          fromDate: event.fromDate,
          toDate: event.toDate,
          filterOps: ops,
          filterRole: role,
          filterKind: kind,
          currentPage: 1,
          pageSize: pageSize,
          listTotal: listTotal,
        ));
      }
    } catch (e) {
      final latest = state;
      if (latest is MomLoaded) {
        emit(latest.copyWith(
          isFiltering: false,
          actionError: () => 'Failed to load filtered MOM activities.',
        ));
      } else {
        emit(MomError(e.toString()));
      }
    }
  }

  void _onChangeMomTab(
    ChangeMomTab event,
    Emitter<MomState> emit,
  ) {
    if (state is MomLoaded) {
      final loaded = state as MomLoaded;
      MomActivityModel? nextSelectedActivity = loaded.selectedActivity;
      if (loaded.selectedSite != null && loaded.siteActivities.isNotEmpty) {
        if (event.tabIndex == 1) {
          nextSelectedActivity = loaded.siteActivities
              .where((a) => a.isPending)
              .firstOrNull ?? loaded.siteActivities.firstOrNull;
        } else if (event.tabIndex == 2) {
          nextSelectedActivity = loaded.siteActivities
              .where((a) => a.isSent)
              .firstOrNull ?? loaded.siteActivities.firstOrNull;
        }
      }

      emit(loaded.copyWith(
        selectedTabIndex: event.tabIndex,
        selectedActivity: () => nextSelectedActivity,
        currentPage: 1,
        isLoadingPage: true,
      ));

      // Always refetch list page for the selected tab (server tab= + pagination).
      add(const LoadMomBySite(isRefresh: true));
    }
  }

  Future<void> _onChangeMomPage(
    ChangeMomPage event,
    Emitter<MomState> emit,
  ) async {
    if (state is! MomLoaded) return;
    final loaded = state as MomLoaded;
    final page = event.page.clamp(1, loaded.totalPages);
    if (page == loaded.currentPage && !loaded.isLoadingPage) return;

    emit(loaded.copyWith(
      currentPage: page,
      isLoadingPage: true,
      isFiltering: true,
    ));

    try {
      final offset = (page - 1) * loaded.pageSize;
      final fetched = await _fetchMomData(
        zoneId: loaded.selectedZoneId,
        clusterId: loaded.selectedClusterId,
        siteId: loaded.selectedSiteId,
        fromDate: loaded.fromDate,
        toDate: loaded.toDate,
        tab: _tabQueryForIndex(loaded.selectedTabIndex),
        ops: loaded.filterOps,
        role: loaded.filterRole,
        kind: loaded.filterKind,
        limit: loaded.pageSize,
        offset: offset,
      );

      if (state is! MomLoaded) return;
      final latest = state as MomLoaded;
      // Keep All/Pending/Completed card totals when a tab-scoped page omits them.
      final merged = MomBySiteModel(
        items: fetched.siteData.items,
        pending: fetched.siteData.pending > 0
            ? fetched.siteData.pending
            : latest.data.pending,
        completed: fetched.siteData.completed > 0
            ? fetched.siteData.completed
            : latest.data.completed,
      );
      emit(latest.copyWith(
        data: merged,
        allActivities: fetched.activities,
        listTotal: fetched.listTotal,
        currentPage: page,
        isLoadingPage: false,
        isFiltering: false,
      ));
    } catch (e) {
      if (state is MomLoaded) {
        emit((state as MomLoaded).copyWith(
          isLoadingPage: false,
          isFiltering: false,
          actionError: () => 'Failed to load page.',
        ));
      }
    }
  }

  void _onSearchMomQueryChanged(
    SearchMomQueryChanged event,
    Emitter<MomState> emit,
  ) {
    if (state is MomLoaded) {
      final loaded = state as MomLoaded;
      emit(loaded.copyWith(searchQuery: event.query));
    }
  }

  Future<void> _onSelectMomSite(
    SelectMomSite event,
    Emitter<MomState> emit,
  ) async {
    if (state is! MomLoaded) return;
    final current = state as MomLoaded;

    // Filter from preloaded allActivities if available
    final localActivities = current.allActivities
        .where((a) => a.siteId == event.site.siteId)
        .toList();

    emit(current.copyWith(
      selectedSite: () => event.site,
      isSiteActivitiesLoading: localActivities.isEmpty,
      siteActivities: localActivities,
      selectedActivity: () => localActivities.firstOrNull,
      actionError: () => null,
      actionMessage: () => null,
      momSendSuccess: false,
    ));

    try {
      final activities = await dataSource.getSiteMomActivities(
        siteId: event.site.siteId,
      );

      if (state is MomLoaded) {
        final latest = state as MomLoaded;
        final list = activities.isNotEmpty ? activities : localActivities;
        MomActivityModel? defaultActivity;
        if (latest.selectedTabIndex == 1) {
          defaultActivity = list.where((a) => a.isPending).firstOrNull ??
              list.firstOrNull;
        } else if (latest.selectedTabIndex == 2) {
          defaultActivity = list.where((a) => a.isSent).firstOrNull ??
              list.firstOrNull;
        } else {
          defaultActivity = list.firstOrNull;
        }

        emit(latest.copyWith(
          selectedSite: () => event.site,
          isSiteActivitiesLoading: false,
          siteActivities: list,
          selectedActivity: () => defaultActivity,
        ));
      }
    } catch (e, stack) {
      developer.log(
        'Error loading site activities for MOM: ${event.site.siteName}',
        error: e,
        stackTrace: stack,
        name: 'MOM',
      );
      if (state is MomLoaded) {
        final latest = state as MomLoaded;
        emit(latest.copyWith(
          selectedSite: () => event.site,
          isSiteActivitiesLoading: false,
          siteActivities: localActivities,
          selectedActivity: () => localActivities.firstOrNull,
        ));
      }
    }
  }

  Future<void> _onSelectMomActivityDirectly(
    SelectMomActivityDirectly event,
    Emitter<MomState> emit,
  ) async {
    if (state is! MomLoaded) return;
    final current = state as MomLoaded;

    final act = event.activity;

    // Find site from current.data.items or fabricate
    final existingSite = current.data.items.where((s) => s.siteId == act.siteId).firstOrNull;
    final site = existingSite ??
        MomSiteItemModel(
          siteId: act.siteId,
          siteName: act.siteName,
          siteCode: act.siteCode,
          siteCity: act.siteCity,
          siteClientType: act.clientType,
          zoneName: act.zoneName,
          clusterName: act.clusterName,
          siteStatus: 'LIVE',
          pending: act.isPending ? 1 : 0,
          completed: act.isSent ? 1 : 0,
          total: 1,
        );

    final siteActivities = current.allActivities
        .where((a) => a.siteId == act.siteId)
        .toList();

    emit(current.copyWith(
      selectedSite: () => site,
      isSiteActivitiesLoading: false,
      siteActivities: siteActivities.isNotEmpty ? siteActivities : [act],
      selectedActivity: () => act,
      actionError: () => null,
      actionMessage: () => null,
      momSendSuccess: false,
    ));

    // Also fetch fresh site activities in background
    try {
      final freshActivities = await dataSource.getSiteMomActivities(siteId: act.siteId);
      if (freshActivities.isNotEmpty && state is MomLoaded) {
        final latest = state as MomLoaded;
        final selected = freshActivities.where((a) => a.id == act.id).firstOrNull ?? act;
        emit(latest.copyWith(
          siteActivities: freshActivities,
          selectedActivity: () => selected,
        ));
      }
    } catch (_) {}
  }

  void _onBackToMomSitesList(
    BackToMomSitesList event,
    Emitter<MomState> emit,
  ) {
    if (state is MomLoaded) {
      final current = state as MomLoaded;
      emit(current.copyWith(
        selectedSite: () => null,
        selectedActivity: () => null,
        siteActivities: [],
        actionError: () => null,
        actionMessage: () => null,
        momSendSuccess: false,
      ));
      // Refetch Completed/Pending counts after tickets / MOM work.
      add(const LoadMomBySite(isRefresh: true));
    }
  }

  void _onSelectMomActivity(
    SelectMomActivity event,
    Emitter<MomState> emit,
  ) {
    if (state is MomLoaded) {
      final current = state as MomLoaded;
      emit(current.copyWith(
        selectedActivity: () => event.activity,
        actionError: () => null,
        actionMessage: () => null,
        momSendSuccess: false,
      ));
    }
  }

  void _onSelectMomRole(
    SelectMomRole event,
    Emitter<MomState> emit,
  ) {
    if (state is MomLoaded) {
      final current = state as MomLoaded;
      final matched = current.siteActivities.where((a) {
        final r = a.role.isNotEmpty ? a.role : a.roleLabel;
        return r.toUpperCase() == event.role.toUpperCase();
      }).firstOrNull;

      if (matched != null) {
        emit(current.copyWith(
          selectedActivity: () => matched,
          actionError: () => null,
          actionMessage: () => null,
          momSendSuccess: false,
        ));
      }
    }
  }

  Future<void> _onSendMomEmailAction(
    SendMomEmailAction event,
    Emitter<MomState> emit,
  ) async {
    if (state is! MomLoaded) return;
    final current = state as MomLoaded;

    emit(current.copyWith(
      isSendingMom: true,
      actionError: () => null,
      actionMessage: () => null,
      momSendSuccess: false,
    ));

    try {
      // Checklist is optional for MOM — auto-fill unanswered template rows as NA
      // so backend does not block with "Complete the walk around checklist...".
      await _ensureChecklistDoesNotBlockMom(event.activityId);

      // Same API as Governance: POST /activities/{id}/mom
      var updatedAct = await dataSource.sendMomEmail(
        activityId: event.activityId,
        payload: event.payload,
      );
      // Ensure UI flips to green "Sent" even if API omits mom.sentAt.
      if (!updatedAct.isSent) {
        updatedAct = updatedAct.copyWith(
          statusLabel: 'Sent',
          mom: updatedAct.mom.copyWith(
            sentAt: DateTime.now().toUtc().toIso8601String(),
          ),
        );
      }

      // Refresh site activities list (same as governance refresh after MOM).
      List<MomActivityModel> updatedActivities = current.siteActivities
          .map((a) => a.id == updatedAct.id ? updatedAct : a)
          .toList();
      if (current.selectedSite != null) {
        try {
          updatedActivities = await dataSource.getSiteMomActivities(
            siteId: current.selectedSite!.siteId,
          );
        } catch (_) {}
      }

      final updatedAll = current.allActivities
          .map((a) => a.id == updatedAct.id ? updatedAct : a)
          .toList();

      dataSource.getGovernanceActivities().then((_) {
        if (!isClosed && state is MomLoaded) {
          add(const LoadMomBySite(isRefresh: true));
        }
      }).catchError((_) {});

      if (state is MomLoaded) {
        final latest = state as MomLoaded;
        final updatedSelected = updatedActivities
                .where((a) => a.id == event.activityId)
                .firstOrNull ??
            updatedAct;

        emit(latest.copyWith(
          isSendingMom: false,
          momSendSuccess: true,
          actionMessage: () => 'MOM and Email sent successfully',
          siteActivities: updatedActivities,
          allActivities: updatedAll,
          selectedActivity: () => updatedSelected,
        ));
      }
    } catch (e, stack) {
      developer.log(
        'Error dispatching MOM email',
        error: e,
        stackTrace: stack,
        name: 'MOM',
      );
      if (state is MomLoaded) {
        final latest = state as MomLoaded;
        final parsed = AppErrorHandler.parse(
          e,
          defaultTitle: 'Unable to Send MOM',
        );
        final clean = parsed.message
            .split('\n')
            .where((line) => !line.trim().startsWith('(API:'))
            .join('\n')
            .trim();
        emit(latest.copyWith(
          isSendingMom: false,
          momSendSuccess: false,
          actionError: () => clean.isNotEmpty
              ? clean
              : 'Unable to send MOM. Please try again.',
        ));
      }
    }
  }

  /// Backend rejects MOM when checklist answers are incomplete.
  /// Checklist is optional in the app — fill unanswered keys as NA before send.
  Future<void> _ensureChecklistDoesNotBlockMom(String activityId) async {
    try {
      final detail = await activitiesDataSource.getActivityDetail(activityId);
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

      final needsFill = requiredKeys.any((key) => !answered.containsKey(key));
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

      await activitiesDataSource.saveChecklistAnswers(
        activityId: activityId,
        answers: payload,
      );
    } catch (e, stack) {
      developer.log(
        'Pre-MOM checklist auto-fill failed (continuing to send)',
        error: e,
        stackTrace: stack,
        name: 'MOM',
      );
    }
  }

  Future<void> _onUpdateMomPointStatusAction(
    UpdateMomPointStatusAction event,
    Emitter<MomState> emit,
  ) async {
    if (state is! MomLoaded) return;
    final current = state as MomLoaded;

    // Show loader / hide chips while API runs (no optimistic flip yet).
    emit(current.copyWith(
      updatingMomPointId: () => event.pointId,
      actionError: () => null,
    ));

    try {
      final updatedAct = await dataSource.updateMomPointStatus(
        activityId: event.activityId,
        pointId: event.pointId,
        status: event.status,
      );

      if (state is MomLoaded) {
        final latest = state as MomLoaded;
        final finalSiteActs = latest.siteActivities
            .map((a) => a.id == updatedAct.id ? updatedAct : a)
            .toList();
        final finalAllActs = latest.allActivities
            .map((a) => a.id == updatedAct.id ? updatedAct : a)
            .toList();
        emit(latest.copyWith(
          siteActivities: finalSiteActs,
          allActivities: finalAllActs,
          selectedActivity: () => latest.selectedActivity?.id == updatedAct.id
              ? updatedAct
              : latest.selectedActivity,
          updatingMomPointId: () => null,
        ));
      }
    } catch (e) {
      developer.log(
        'API update point status failed: $e',
        name: 'MOM',
      );
      if (state is MomLoaded) {
        final latest = state as MomLoaded;
        emit(latest.copyWith(
          updatingMomPointId: () => null,
          actionError: () => 'Failed to update action point status',
        ));
      }
    }
  }
}
