import 'package:equatable/equatable.dart';

import '../../data/models/mom_activity_model.dart';
import '../../data/models/mom_by_site_model.dart';

abstract class MomState extends Equatable {
  const MomState();

  @override
  List<Object?> get props => [];
}

class MomInitial extends MomState {
  const MomInitial();
}

class MomLoading extends MomState {
  const MomLoading();
}

class MomLoaded extends MomState {
  static const int defaultPageSize = 10;

  final MomBySiteModel data;
  final List<MomActivityModel> allActivities;
  final List<MomActivityModel> baseActivities;
  final int selectedTabIndex; // 0 = All, 1 = Pending, 2 = Completed
  final String searchQuery;
  final String? selectedZoneId;
  final String? selectedClusterId;
  final String? selectedSiteId;
  final String? selectedDatePreset;
  final String? fromDate;
  final String? toDate;
  /// Dashboard department filters (web: ops / role / kind on /activities/mom).
  final bool? filterOps;
  final String? filterRole;
  final String? filterKind;
  final bool isFiltering;

  /// Server pagination for `/activities/mom` (matches web limit=10).
  final int currentPage; // 1-based
  final int pageSize;
  /// `filteredTotal` / list scope total for the current query.
  final int listTotal;
  final bool isLoadingPage;

  // Selected site and activities
  final MomSiteItemModel? selectedSite;
  final bool isSiteActivitiesLoading;
  final List<MomActivityModel> siteActivities;
  final MomActivityModel? selectedActivity;

  // Sending MOM status
  final bool isSendingMom;
  final bool momSendSuccess;
  final String? actionMessage;
  final String? actionError;
  /// Point id while Pending/Completed status API is in flight.
  final String? updatingMomPointId;

  const MomLoaded({
    required this.data,
    this.allActivities = const [],
    this.baseActivities = const [],
    this.selectedTabIndex = 0,
    this.searchQuery = '',
    this.selectedZoneId,
    this.selectedClusterId,
    this.selectedSiteId,
    this.selectedDatePreset,
    this.fromDate,
    this.toDate,
    this.filterOps,
    this.filterRole,
    this.filterKind,
    this.isFiltering = false,
    this.currentPage = 1,
    this.pageSize = defaultPageSize,
    this.listTotal = 0,
    this.isLoadingPage = false,
    this.selectedSite,
    this.isSiteActivitiesLoading = false,
    this.siteActivities = const [],
    this.selectedActivity,
    this.isSendingMom = false,
    this.momSendSuccess = false,
    this.actionMessage,
    this.actionError,
    this.updatingMomPointId,
  });

  int get totalPages {
    if (listTotal <= 0) return 1;
    return ((listTotal + pageSize - 1) ~/ pageSize).clamp(1, 999999);
  }

  bool get showPagination => listTotal > pageSize;

  bool get hasActiveFilters => activeFilterCount > 0;

  int get activeFilterCount {
    int count = 0;
    if (selectedZoneId != null && selectedZoneId!.isNotEmpty) count++;
    if (selectedClusterId != null && selectedClusterId!.isNotEmpty) count++;
    if (selectedSiteId != null && selectedSiteId!.isNotEmpty) count++;
    if ((fromDate != null && fromDate!.isNotEmpty) ||
        (toDate != null && toDate!.isNotEmpty) ||
        (selectedDatePreset != null &&
            selectedDatePreset!.isNotEmpty &&
            selectedDatePreset != 'all')) {
      count++;
    }
    return count;
  }

  /// Unfiltered MOM list used to populate Site/Zone/Cluster filter choices
  /// so irrelevant or random sites outside the current list are never shown.
  List<MomActivityModel> get filterSourceActivities {
    final source = baseActivities.isNotEmpty ? baseActivities : allActivities;
    if (selectedTabIndex == 1) {
      final pending = source.where((a) => a.isPending).toList();
      if (pending.isNotEmpty) return pending;
    } else if (selectedTabIndex == 2) {
      final completed = source.where((a) => a.isSent).toList();
      if (completed.isNotEmpty) return completed;
    }
    return source;
  }

  /// Total count — prefer API `pending+completed` / filtered totals when set.
  int get allCount {
    final serverTotal = data.pending + data.completed;
    if (hasActiveFilters || allActivities.isNotEmpty) {
      if (serverTotal > 0) return serverTotal;
      return allActivities.length;
    }
    if (serverTotal > 0) return serverTotal;
    return data.items.fold(0, (sum, item) => sum + item.total);
  }

  /// Pending count (where MOM is pending / not sent)
  int get pendingCount {
    if (data.pending > 0) return data.pending;
    if (allActivities.isNotEmpty || hasActiveFilters) {
      return allActivities.where((a) => a.isPending).length;
    }
    return data.items.fold(0, (sum, item) => sum + item.pending);
  }

  /// Completed count (where MOM is sent)
  int get completedCount {
    if (data.completed > 0) return data.completed;
    if (allActivities.isNotEmpty || hasActiveFilters) {
      return allActivities.where((a) => a.isSent).length;
    }
    return data.items.fold(0, (sum, item) => sum + item.completed);
  }

  /// Site roles available for the selected site
  List<String> get siteRoles {
    final roles = <String>{};
    for (final act in siteActivities) {
      final r = act.role.isNotEmpty ? act.role : act.roleLabel;
      if (r.isNotEmpty) roles.add(r);
    }
    return roles.toList();
  }

  /// True when list was loaded with server tab/dept filters (dashboard deep-link).
  bool get hasServerTabScope =>
      filterOps == true ||
      (filterRole != null && filterRole!.trim().isNotEmpty) ||
      (filterKind != null && filterKind!.trim().isNotEmpty) ||
      hasActiveFilters;

  /// Filtered activities list for the main table (Image 9)
  List<MomActivityModel> get filteredActivities {
    final query = searchQuery.trim().toLowerCase();
    // Server already applied tab=pending|completed — don't drop rows client-side.
    final trustServerTab = hasServerTabScope && selectedTabIndex != 0;

    return allActivities.where((act) {
      // 1. Tab filter: 0 = All, 1 = Pending, 2 = Completed
      if (!trustServerTab) {
        if (selectedTabIndex == 1 && !act.isPending) return false;
        if (selectedTabIndex == 2 && !act.isSent) return false;
      }

      // 2. Search query filter
      if (query.isEmpty) return true;

      return act.siteName.toLowerCase().contains(query) ||
          act.siteCode.toLowerCase().contains(query) ||
          act.title.toLowerCase().contains(query) ||
          act.role.toLowerCase().contains(query) ||
          act.roleLabel.toLowerCase().contains(query) ||
          act.clusterName.toLowerCase().contains(query) ||
          act.zoneName.toLowerCase().contains(query);
    }).toList();
  }

  /// Filtered sites list fallback if activities aren't loaded individually
  List<MomSiteItemModel> get filteredItems {
    if (hasActiveFilters) return const [];
    final query = searchQuery.trim().toLowerCase();

    return data.items.where((item) {
      if (selectedTabIndex == 1 && item.pending <= 0) return false;
      if (selectedTabIndex == 2 && item.completed <= 0) return false;

      if (query.isEmpty) return true;

      return item.siteName.toLowerCase().contains(query) ||
          item.siteCode.toLowerCase().contains(query) ||
          item.clusterName.toLowerCase().contains(query) ||
          item.zoneName.toLowerCase().contains(query) ||
          item.siteCity.toLowerCase().contains(query);
    }).toList();
  }

  /// Site activities filtered by current tab (or all for the site)
  List<MomActivityModel> get currentTabActivities {
    if (selectedTabIndex == 1) {
      return siteActivities.where((a) => a.isPending).toList();
    } else if (selectedTabIndex == 2) {
      return siteActivities.where((a) => a.isSent).toList();
    }
    return siteActivities;
  }

  MomLoaded copyWith({
    MomBySiteModel? data,
    List<MomActivityModel>? allActivities,
    List<MomActivityModel>? baseActivities,
    int? selectedTabIndex,
    String? searchQuery,
    String? Function()? selectedZoneId,
    String? Function()? selectedClusterId,
    String? Function()? selectedSiteId,
    String? Function()? selectedDatePreset,
    String? Function()? fromDate,
    String? Function()? toDate,
    bool? Function()? filterOps,
    String? Function()? filterRole,
    String? Function()? filterKind,
    bool? isFiltering,
    int? currentPage,
    int? pageSize,
    int? listTotal,
    bool? isLoadingPage,
    MomSiteItemModel? Function()? selectedSite,
    bool? isSiteActivitiesLoading,
    List<MomActivityModel>? siteActivities,
    MomActivityModel? Function()? selectedActivity,
    bool? isSendingMom,
    bool? momSendSuccess,
    String? Function()? actionMessage,
    String? Function()? actionError,
    String? Function()? updatingMomPointId,
  }) {
    return MomLoaded(
      data: data ?? this.data,
      allActivities: allActivities ?? this.allActivities,
      baseActivities: baseActivities ?? this.baseActivities,
      selectedTabIndex: selectedTabIndex ?? this.selectedTabIndex,
      searchQuery: searchQuery ?? this.searchQuery,
      selectedZoneId:
          selectedZoneId != null ? selectedZoneId() : this.selectedZoneId,
      selectedClusterId: selectedClusterId != null
          ? selectedClusterId()
          : this.selectedClusterId,
      selectedSiteId:
          selectedSiteId != null ? selectedSiteId() : this.selectedSiteId,
      selectedDatePreset: selectedDatePreset != null
          ? selectedDatePreset()
          : this.selectedDatePreset,
      fromDate: fromDate != null ? fromDate() : this.fromDate,
      toDate: toDate != null ? toDate() : this.toDate,
      filterOps: filterOps != null ? filterOps() : this.filterOps,
      filterRole: filterRole != null ? filterRole() : this.filterRole,
      filterKind: filterKind != null ? filterKind() : this.filterKind,
      isFiltering: isFiltering ?? this.isFiltering,
      currentPage: currentPage ?? this.currentPage,
      pageSize: pageSize ?? this.pageSize,
      listTotal: listTotal ?? this.listTotal,
      isLoadingPage: isLoadingPage ?? this.isLoadingPage,
      selectedSite:
          selectedSite != null ? selectedSite() : this.selectedSite,
      isSiteActivitiesLoading:
          isSiteActivitiesLoading ?? this.isSiteActivitiesLoading,
      siteActivities: siteActivities ?? this.siteActivities,
      selectedActivity:
          selectedActivity != null ? selectedActivity() : this.selectedActivity,
      isSendingMom: isSendingMom ?? this.isSendingMom,
      momSendSuccess: momSendSuccess ?? this.momSendSuccess,
      actionMessage:
          actionMessage != null ? actionMessage() : this.actionMessage,
      actionError:
          actionError != null ? actionError() : this.actionError,
      updatingMomPointId: updatingMomPointId != null
          ? updatingMomPointId()
          : this.updatingMomPointId,
    );
  }

  @override
  List<Object?> get props => [
        data,
        allActivities,
        baseActivities,
        selectedTabIndex,
        searchQuery,
        selectedZoneId,
        selectedClusterId,
        selectedSiteId,
        selectedDatePreset,
        fromDate,
        toDate,
        filterOps,
        filterRole,
        filterKind,
        isFiltering,
        currentPage,
        pageSize,
        listTotal,
        isLoadingPage,
        selectedSite,
        isSiteActivitiesLoading,
        siteActivities,
        selectedActivity,
        isSendingMom,
        momSendSuccess,
        actionMessage,
        updatingMomPointId,
        actionError,
      ];
}

class MomError extends MomState {
  final String message;
  const MomError(this.message);

  @override
  List<Object?> get props => [message];
}
