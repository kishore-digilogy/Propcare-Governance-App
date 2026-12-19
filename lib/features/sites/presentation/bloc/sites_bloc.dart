import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/services/industry_type_service.dart';
import '../../../../core/services/meta_service.dart';
import '../../data/datasources/sites_remote_datasource.dart';
import 'sites_event.dart';
import 'sites_state.dart';

class SitesBloc extends Bloc<SitesEvent, SitesState> {
  final SitesRemoteDataSource dataSource;

  SitesBloc({required this.dataSource}) : super(const SitesInitial()) {
    on<LoadSites>(_onLoadSites);
    on<ChangeSitesTab>(_onChangeSitesTab);
    on<ChangeZoneFilter>(_onChangeZoneFilter);
    on<ChangeClusterFilter>(_onChangeClusterFilter);
    on<ChangeStatusFilter>(_onChangeStatusFilter);
    on<ChangeClientTypeFilter>(_onChangeClientTypeFilter);
    on<ChangeModeFilter>(_onChangeModeFilter);
    on<ChangeTransitionFilter>(_onChangeTransitionFilter);
    on<ChangeIndustryTypeFilter>(_onChangeIndustryTypeFilter);
    on<SearchQueryChanged>(_onSearchQueryChanged);
    on<ChangeSitesPage>(_onChangeSitesPage);
    on<ResetSitesFilters>((event, emit) {
      if (state is SitesLoaded) {
        final current = state as SitesLoaded;
        emit(current.copyWith(
          selectedTab: 'All',
          selectedZoneId: () => null,
          selectedClusterId: () => null,
          selectedStatus: () => null,
          selectedClientType: () => null,
          selectedMode: () => null,
          selectedTransition: () => null,
          selectedIndustryTypeId: () => null,
          searchQuery: '',
          currentPage: 1,
        ));
        add(const LoadSites(isRefresh: true, initialTab: 'All'));
      }
    });
    on<ApplySitesFilters>(_onApplySitesFilters);
    on<ApplySiteStatsPatch>(_onApplySiteStatsPatch);
  }

  void _onApplySiteStatsPatch(
    ApplySiteStatsPatch event,
    Emitter<SitesState> emit,
  ) {
    final current = state;
    if (current is! SitesLoaded) return;

    final items = current.response.items.map((s) {
      if (s.id != event.siteId) return s;
      final required = event.manpowerRequired ?? s.manpowerRequired;
      final deployed = event.manpowerDeployed ?? s.manpowerDeployed;
      final shortage = (required - deployed).clamp(0, 1 << 30);
      final special = event.specialAttention;
      return s.copyWith(
        manpowerRequired: required,
        manpowerDeployed: deployed,
        shortage: shortage,
        specialAttention: special,
        special: special,
        specialAttentionActive: special,
      );
    }).toList();

    emit(current.copyWith(
      response: current.response.copyWith(items: items),
    ));
  }

  Future<void> _fetchAndEmit({
    required Emitter<SitesState> emit,
    required int page,
    required String tab,
    String? zoneId,
    String? clusterId,
    String? status,
    String? clientType,
    String? mode,
    String? transition,
    String? industryTypeId,
    String searchQuery = '',
  }) async {
    const limit = 20;
    final offset = (page - 1) * limit;

    try {
      // Status filter / metric → API query. All = no status/tab params.
      // Counts + items always from response (no frontend filter).
      String? apiTab;
      String? apiStatus;

      final statusUpper = status?.trim().toUpperCase();
      if (statusUpper != null && statusUpper.isNotEmpty) {
        apiTab = null;
        if (statusUpper == 'INACTIVE' || statusUpper == 'LOST') {
          apiStatus = 'INACTIVE';
        } else if (statusUpper == 'ACTIVE' || statusUpper == 'LIVE') {
          apiStatus = 'LIVE';
        } else if (statusUpper == 'TRANSITION') {
          apiStatus = 'TRANSITION';
        } else if (statusUpper == 'SPECIAL') {
          // Web: GET /sites?status=SPECIAL
          apiStatus = 'SPECIAL';
        } else {
          apiStatus = statusUpper;
        }
      } else {
        switch (tab) {
          case 'Lost':
            apiTab = null;
            apiStatus = 'INACTIVE';
            break;
          case 'LIVE':
            apiTab = null;
            apiStatus = 'LIVE';
            break;
          case 'Special':
            // Match web Special Attention: status=SPECIAL (not tab=Special).
            apiTab = null;
            apiStatus = 'SPECIAL';
            break;
          case 'All':
          default:
            apiTab = null;
            apiStatus = null;
            break;
        }
      }

      final response = await dataSource.getSites(
        offset: offset,
        limit: limit,
        zoneId: zoneId,
        clusterId: clusterId,
        clientType: clientType,
        mode: mode,
        status: apiStatus,
        search: searchQuery,
        tab: apiTab,
        transition: transition,
        industryTypeId: industryTypeId,
      );

      emit(SitesLoaded(
        response: response,
        selectedTab: tab,
        selectedZoneId: zoneId,
        selectedClusterId: clusterId,
        selectedStatus: status,
        selectedClientType: clientType,
        selectedMode: mode,
        selectedTransition: transition,
        selectedIndustryTypeId: industryTypeId,
        searchQuery: searchQuery,
        currentPage: page,
        pageSize: limit,
        isLoadingPage: false,
      ));
    } catch (e) {
      emit(SitesError(e.toString().replaceAll('Exception: ', '')));
    }
  }

  /// Map dashboard / entry args → metric tab + Status filter (kept for UI).
  (String tab, String? status) _resolveTabAndStatus({
    String? tab,
    String? status,
  }) {
    final rawStatus = status?.trim();
    final rawTab = tab?.trim();
    final statusUpper = rawStatus?.toUpperCase();

    // Keep status so Filter sheet / chips show "applied".
    if (statusUpper == 'LIVE' || statusUpper == 'ACTIVE') {
      return ('LIVE', 'LIVE');
    }
    if (statusUpper == 'INACTIVE' || statusUpper == 'LOST') {
      return ('Lost', 'INACTIVE');
    }
    if (statusUpper == 'TRANSITION') {
      return ('All', 'TRANSITION');
    }
    if (statusUpper == 'SPECIAL') {
      return ('Special', 'SPECIAL');
    }
    if (rawTab != null && rawTab.isNotEmpty) {
      final tabUpper = rawTab.toUpperCase();
      if (tabUpper == 'LOST') return ('Lost', 'INACTIVE');
      if (tabUpper == 'LIVE') return ('LIVE', 'LIVE');
      if (tabUpper == 'SPECIAL') return ('Special', 'SPECIAL');
      return (rawTab, rawStatus);
    }
    return ('All', rawStatus);
  }

  Future<void> _onLoadSites(LoadSites event, Emitter<SitesState> emit) async {
    MetaService.instance.fetchMetadata().catchError((_) => MetaService.instance.meta);
    IndustryTypeService.instance.fetch().catchError((_) => IndustryTypeService.instance.items);
    final current = state;
    if (current is SitesLoaded) {
      // Soft refresh: keep current tab/filters (Special count + flag icons).
      emit(current.copyWith(isLoadingPage: true));
      final resolved = _resolveTabAndStatus(
        tab: event.initialTab ?? current.selectedTab,
        status: event.initialStatus ?? current.selectedStatus,
      );
      await _fetchAndEmit(
        emit: emit,
        page: event.isRefresh ? 1 : current.currentPage,
        tab: resolved.$1,
        zoneId: event.initialZoneId ?? current.selectedZoneId,
        clusterId: event.initialClusterId ?? current.selectedClusterId,
        status: resolved.$2,
        clientType: current.selectedClientType,
        mode: current.selectedMode,
        transition: current.selectedTransition,
        industryTypeId: current.selectedIndustryTypeId,
        searchQuery: current.searchQuery,
      );
    } else {
      emit(const SitesLoading());
      final resolved = _resolveTabAndStatus(
        tab: event.initialTab,
        status: event.initialStatus,
      );
      await _fetchAndEmit(
        emit: emit,
        page: 1,
        tab: resolved.$1,
        zoneId: event.initialZoneId,
        clusterId: event.initialClusterId,
        status: resolved.$2,
      );
    }
  }

  Future<void> _onChangeSitesTab(ChangeSitesTab event, Emitter<SitesState> emit) async {
    final current = state;
    if (current is SitesLoaded) {
      // Metric card → matching Status filter (shows Filter as applied).
      String? status;
      switch (event.tab) {
        case 'LIVE':
          status = 'LIVE';
          break;
        case 'Lost':
          status = 'INACTIVE';
          break;
        case 'Special':
          status = 'SPECIAL';
          break;
        case 'All':
        default:
          status = null;
          break;
      }

      emit(current.copyWith(
        selectedTab: event.tab,
        selectedStatus: () => status,
        currentPage: 1,
        isLoadingPage: true,
      ));
      await _fetchAndEmit(
        emit: emit,
        page: 1,
        tab: event.tab,
        zoneId: current.selectedZoneId,
        clusterId: current.selectedClusterId,
        status: status,
        clientType: current.selectedClientType,
        mode: current.selectedMode,
        transition: current.selectedTransition,
        industryTypeId: current.selectedIndustryTypeId,
        searchQuery: current.searchQuery,
      );
    }
  }

  Future<void> _onChangeZoneFilter(ChangeZoneFilter event, Emitter<SitesState> emit) async {
    final current = state;
    if (current is SitesLoaded) {
      emit(current.copyWith(
        selectedZoneId: () => event.zoneId,
        selectedClusterId: () => null,
        currentPage: 1,
        isLoadingPage: true,
      ));
      await _fetchAndEmit(
        emit: emit,
        page: 1,
        tab: current.selectedTab,
        zoneId: event.zoneId,
        clusterId: null,
        status: current.selectedStatus,
        clientType: current.selectedClientType,
        mode: current.selectedMode,
        transition: current.selectedTransition,
        industryTypeId: current.selectedIndustryTypeId,
        searchQuery: current.searchQuery,
      );
    }
  }

  Future<void> _onChangeClusterFilter(ChangeClusterFilter event, Emitter<SitesState> emit) async {
    final current = state;
    if (current is SitesLoaded) {
      emit(current.copyWith(
        selectedClusterId: () => event.clusterId,
        currentPage: 1,
        isLoadingPage: true,
      ));
      await _fetchAndEmit(
        emit: emit,
        page: 1,
        tab: current.selectedTab,
        zoneId: current.selectedZoneId,
        clusterId: event.clusterId,
        status: current.selectedStatus,
        clientType: current.selectedClientType,
        mode: current.selectedMode,
        transition: current.selectedTransition,
        industryTypeId: current.selectedIndustryTypeId,
        searchQuery: current.searchQuery,
      );
    }
  }

  Future<void> _onChangeStatusFilter(ChangeStatusFilter event, Emitter<SitesState> emit) async {
    final current = state;
    if (current is SitesLoaded) {
      var tab = current.selectedTab;
      final statusUpper = event.status?.trim().toUpperCase();
      if (statusUpper == 'LIVE' || statusUpper == 'ACTIVE') {
        tab = 'LIVE';
      } else if (statusUpper == 'INACTIVE' || statusUpper == 'LOST') {
        tab = 'Lost';
      } else if (statusUpper == 'SPECIAL') {
        tab = 'Special';
      } else if (statusUpper == 'TRANSITION') {
        tab = 'All';
      } else if (event.status == null) {
        // Cleared status chip → All with no status param.
        tab = 'All';
      }

      emit(current.copyWith(
        selectedTab: tab,
        selectedStatus: () => event.status,
        currentPage: 1,
        isLoadingPage: true,
      ));
      await _fetchAndEmit(
        emit: emit,
        page: 1,
        tab: tab,
        zoneId: current.selectedZoneId,
        clusterId: current.selectedClusterId,
        status: event.status,
        clientType: current.selectedClientType,
        mode: current.selectedMode,
        transition: current.selectedTransition,
        industryTypeId: current.selectedIndustryTypeId,
        searchQuery: current.searchQuery,
      );
    }
  }

  Future<void> _onChangeClientTypeFilter(ChangeClientTypeFilter event, Emitter<SitesState> emit) async {
    final current = state;
    if (current is SitesLoaded) {
      emit(current.copyWith(
        selectedClientType: () => event.clientType,
        currentPage: 1,
        isLoadingPage: true,
      ));
      await _fetchAndEmit(
        emit: emit,
        page: 1,
        tab: current.selectedTab,
        zoneId: current.selectedZoneId,
        clusterId: current.selectedClusterId,
        status: current.selectedStatus,
        clientType: event.clientType,
        mode: current.selectedMode,
        transition: current.selectedTransition,
        industryTypeId: current.selectedIndustryTypeId,
        searchQuery: current.searchQuery,
      );
    }
  }

  Future<void> _onChangeModeFilter(ChangeModeFilter event, Emitter<SitesState> emit) async {
    final current = state;
    if (current is SitesLoaded) {
      emit(current.copyWith(
        selectedMode: () => event.mode,
        currentPage: 1,
        isLoadingPage: true,
      ));
      await _fetchAndEmit(
        emit: emit,
        page: 1,
        tab: current.selectedTab,
        zoneId: current.selectedZoneId,
        clusterId: current.selectedClusterId,
        status: current.selectedStatus,
        clientType: current.selectedClientType,
        mode: event.mode,
        transition: current.selectedTransition,
        industryTypeId: current.selectedIndustryTypeId,
        searchQuery: current.searchQuery,
      );
    }
  }

  Future<void> _onChangeTransitionFilter(
    ChangeTransitionFilter event,
    Emitter<SitesState> emit,
  ) async {
    final current = state;
    if (current is SitesLoaded) {
      emit(current.copyWith(
        selectedTransition: () => event.transition,
        currentPage: 1,
        isLoadingPage: true,
      ));
      await _fetchAndEmit(
        emit: emit,
        page: 1,
        tab: current.selectedTab,
        zoneId: current.selectedZoneId,
        clusterId: current.selectedClusterId,
        status: current.selectedStatus,
        clientType: current.selectedClientType,
        mode: current.selectedMode,
        transition: event.transition,
        industryTypeId: current.selectedIndustryTypeId,
        searchQuery: current.searchQuery,
      );
    }
  }

  Future<void> _onChangeIndustryTypeFilter(
    ChangeIndustryTypeFilter event,
    Emitter<SitesState> emit,
  ) async {
    final current = state;
    if (current is SitesLoaded) {
      emit(current.copyWith(
        selectedIndustryTypeId: () => event.industryTypeId,
        currentPage: 1,
        isLoadingPage: true,
      ));
      await _fetchAndEmit(
        emit: emit,
        page: 1,
        tab: current.selectedTab,
        zoneId: current.selectedZoneId,
        clusterId: current.selectedClusterId,
        status: current.selectedStatus,
        clientType: current.selectedClientType,
        mode: current.selectedMode,
        transition: current.selectedTransition,
        industryTypeId: event.industryTypeId,
        searchQuery: current.searchQuery,
      );
    }
  }

  Future<void> _onSearchQueryChanged(
    SearchQueryChanged event,
    Emitter<SitesState> emit,
  ) async {
    final current = state;
    if (current is! SitesLoaded) return;
    final query = event.query.trim();
    if (query == current.searchQuery.trim()) return;
    // Keep list visible while searching — full-page shimmer steals TextField focus.
    emit(current.copyWith(
      searchQuery: query,
      currentPage: 1,
    ));
    await _fetchAndEmit(
      emit: emit,
      page: 1,
      tab: current.selectedTab,
      zoneId: current.selectedZoneId,
      clusterId: current.selectedClusterId,
      status: current.selectedStatus,
      clientType: current.selectedClientType,
      mode: current.selectedMode,
      transition: current.selectedTransition,
      industryTypeId: current.selectedIndustryTypeId,
      searchQuery: query,
    );
  }

  Future<void> _onApplySitesFilters(
    ApplySitesFilters event,
    Emitter<SitesState> emit,
  ) async {
    final current = state;
    if (current is! SitesLoaded) return;

    // Keep filter values for UI (chips / Filter button color).
    // API gets the same status/zone/transition/etc. — no client-side list filtering.
    var tab = current.selectedTab;
    String? status = event.status;
    final statusUpper = status?.trim().toUpperCase();
    if (statusUpper == 'LIVE' || statusUpper == 'ACTIVE') {
      tab = 'LIVE';
      status = 'LIVE';
    } else if (statusUpper == 'INACTIVE' || statusUpper == 'LOST') {
      tab = 'Lost';
      status = 'INACTIVE';
    } else if (statusUpper == 'TRANSITION') {
      tab = 'All';
      status = 'TRANSITION';
    } else if (statusUpper != null && statusUpper.isNotEmpty) {
      tab = 'All';
    }

    emit(current.copyWith(
      selectedTab: tab,
      selectedZoneId: () => event.zoneId,
      selectedClusterId: () => event.clusterId,
      selectedStatus: () => status,
      selectedClientType: () => event.clientType,
      selectedMode: () => event.mode,
      selectedTransition: () => event.transition,
      selectedIndustryTypeId: () => event.industryTypeId,
      currentPage: 1,
      isLoadingPage: true,
    ));

    await _fetchAndEmit(
      emit: emit,
      page: 1,
      tab: tab,
      zoneId: event.zoneId,
      clusterId: event.clusterId,
      status: status,
      clientType: event.clientType,
      mode: event.mode,
      transition: event.transition,
      industryTypeId: event.industryTypeId,
      searchQuery: current.searchQuery,
    );
  }

  Future<void> _onChangeSitesPage(ChangeSitesPage event, Emitter<SitesState> emit) async {
    final current = state;
    if (current is SitesLoaded && event.page != current.currentPage) {
      emit(current.copyWith(currentPage: event.page, isLoadingPage: true));
      await _fetchAndEmit(
        emit: emit,
        page: event.page,
        tab: current.selectedTab,
        zoneId: current.selectedZoneId,
        clusterId: current.selectedClusterId,
        status: current.selectedStatus,
        clientType: current.selectedClientType,
        mode: current.selectedMode,
        transition: current.selectedTransition,
        industryTypeId: current.selectedIndustryTypeId,
        searchQuery: current.searchQuery,
      );
    }
  }
}
