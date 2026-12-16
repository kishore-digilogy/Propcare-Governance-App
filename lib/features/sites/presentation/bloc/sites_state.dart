import 'package:equatable/equatable.dart';

import '../../data/models/site_model.dart';

abstract class SitesState extends Equatable {
  const SitesState();

  @override
  List<Object?> get props => [];
}

class SitesInitial extends SitesState {
  const SitesInitial();
}

class SitesLoading extends SitesState {
  const SitesLoading();
}

class SitesLoaded extends SitesState {
  final SitesResponseModel response;
  final String selectedTab; // 'All', 'LIVE', 'Transition', 'Special', 'Lost'
  final String? selectedZoneId;
  final String? selectedClusterId;
  final String? selectedStatus;
  final String? selectedClientType;
  final String? selectedMode;
  /// API `transition` filter: PENDING | COMPLETE
  final String? selectedTransition;
  /// API `industryTypeId` filter
  final String? selectedIndustryTypeId;
  final String searchQuery;
  final int currentPage;
  final int pageSize;
  final bool isLoadingPage;

  const SitesLoaded({
    required this.response,
    this.selectedTab = 'All',
    this.selectedZoneId,
    this.selectedClusterId,
    this.selectedStatus,
    this.selectedClientType,
    this.selectedMode,
    this.selectedTransition,
    this.selectedIndustryTypeId,
    this.searchQuery = '',
    this.currentPage = 1,
    this.pageSize = 20,
    this.isLoadingPage = false,
  });

  SitesLoaded copyWith({
    SitesResponseModel? response,
    String? selectedTab,
    String? Function()? selectedZoneId,
    String? Function()? selectedClusterId,
    String? Function()? selectedStatus,
    String? Function()? selectedClientType,
    String? Function()? selectedMode,
    String? Function()? selectedTransition,
    String? Function()? selectedIndustryTypeId,
    String? searchQuery,
    int? currentPage,
    int? pageSize,
    bool? isLoadingPage,
  }) {
    return SitesLoaded(
      response: response ?? this.response,
      selectedTab: selectedTab ?? this.selectedTab,
      selectedZoneId: selectedZoneId != null ? selectedZoneId() : this.selectedZoneId,
      selectedClusterId: selectedClusterId != null ? selectedClusterId() : this.selectedClusterId,
      selectedStatus: selectedStatus != null ? selectedStatus() : this.selectedStatus,
      selectedClientType: selectedClientType != null ? selectedClientType() : this.selectedClientType,
      selectedMode: selectedMode != null ? selectedMode() : this.selectedMode,
      selectedTransition:
          selectedTransition != null ? selectedTransition() : this.selectedTransition,
      selectedIndustryTypeId: selectedIndustryTypeId != null
          ? selectedIndustryTypeId()
          : this.selectedIndustryTypeId,
      searchQuery: searchQuery ?? this.searchQuery,
      currentPage: currentPage ?? this.currentPage,
      pageSize: pageSize ?? this.pageSize,
      isLoadingPage: isLoadingPage ?? this.isLoadingPage,
    );
  }

  /// Pagination count — always from API `total` for the current request.
  int get totalCount => response.total;

  int get totalPages {
    if (totalCount <= 0) return 1;
    return (totalCount / pageSize).ceil();
  }

  /// List rows from API; also filter locally so search works even if API
  /// ignores `search` (matches name, code, client, city).
  List<SiteItemModel> get displayItems {
    final q = searchQuery.trim().toLowerCase();
    if (q.isEmpty) return response.items;
    return response.items.where((s) {
      return s.name.toLowerCase().contains(q) ||
          s.code.toLowerCase().contains(q) ||
          s.clientName.toLowerCase().contains(q) ||
          (s.city?.toLowerCase().contains(q) ?? false) ||
          (s.location?.toLowerCase().contains(q) ?? false) ||
          s.zoneName.toLowerCase().contains(q) ||
          s.clusterName.toLowerCase().contains(q);
    }).toList();
  }

  @override
  List<Object?> get props => [
        response,
        selectedTab,
        selectedZoneId,
        selectedClusterId,
        selectedStatus,
        selectedClientType,
        selectedMode,
        selectedTransition,
        selectedIndustryTypeId,
        searchQuery,
        currentPage,
        pageSize,
        isLoadingPage,
      ];
}

class SitesError extends SitesState {
  final String message;

  const SitesError(this.message);

  @override
  List<Object?> get props => [message];
}

