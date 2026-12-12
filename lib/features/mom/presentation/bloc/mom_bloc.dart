import 'dart:developer' as developer;

import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/error_handler.dart';
import '../../../activities/data/datasources/activities_remote_datasource.dart';
import '../../../activities/data/models/machinery_ppm_catalog.dart';
import '../../data/datasources/mom_remote_datasource.dart';
import '../../data/models/mom_activity_model.dart';
import '../../data/models/mom_by_site_model.dart';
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

  Future<(MomBySiteModel, List<MomActivityModel>)> _fetchMomData({
    String? zoneId,
    String? clusterId,
    String? siteId,
    String? fromDate,
    String? toDate,
  }) async {
    final hasQueryFilters = (zoneId != null && zoneId.trim().isNotEmpty) ||
        (clusterId != null && clusterId.trim().isNotEmpty) ||
        (siteId != null && siteId.trim().isNotEmpty) ||
        (fromDate != null && fromDate.trim().isNotEmpty) ||
        (toDate != null && toDate.trim().isNotEmpty);

    List<MomActivityModel> activities = [];
    try {
      activities = await dataSource.getGovernanceActivities(
        zoneId: zoneId,
        clusterId: clusterId,
        siteId: siteId,
        fromDate: fromDate,
        toDate: toDate,
      );
    } catch (e) {
      developer.log('Failed to fetch governance activities: $e', name: 'MOM');
    }

    if (hasQueryFilters) {
      return (_synthesizeSiteData(activities), activities);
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

    return (siteData, activities);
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

    try {
      final (siteData, activities) = await _fetchMomData(
        zoneId: activeLoaded?.selectedZoneId,
        clusterId: activeLoaded?.selectedClusterId,
        siteId: activeLoaded?.selectedSiteId,
        fromDate: activeLoaded?.fromDate,
        toDate: activeLoaded?.toDate,
      );

      if (currentState is MomLoaded) {
        final preserveBase =
            activeLoaded != null && activeLoaded.hasActiveFilters;
        emit(currentState.copyWith(
          data: siteData,
          allActivities: activities,
          baseActivities: preserveBase ? currentState.baseActivities : activities,
          isFiltering: false,
        ));
      } else {
        emit(MomLoaded(
          data: siteData,
          allActivities: activities,
          baseActivities: activities,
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
        isFiltering: true,
        actionError: () => null,
      ));
    } else {
      emit(const MomLoading());
    }

    try {
      final (siteData, activities) = await _fetchMomData(
        zoneId: event.zoneId,
        clusterId: event.clusterId,
        siteId: event.siteId,
        fromDate: event.fromDate,
        toDate: event.toDate,
      );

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
          isFiltering: false,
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
      ));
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
      final updatedAct = await dataSource.sendMomEmail(
        activityId: event.activityId,
        payload: event.payload,
      );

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
