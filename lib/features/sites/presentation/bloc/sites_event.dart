import 'package:equatable/equatable.dart';

abstract class SitesEvent extends Equatable {
  const SitesEvent();

  @override
  List<Object?> get props => [];
}

class LoadSites extends SitesEvent {
  final bool isRefresh;
  final String? initialZoneId;
  final String? initialClusterId;
  final String? initialStatus;
  final String? initialTab;

  const LoadSites({
    this.isRefresh = false,
    this.initialZoneId,
    this.initialClusterId,
    this.initialStatus,
    this.initialTab,
  });

  @override
  List<Object?> get props =>
      [isRefresh, initialZoneId, initialClusterId, initialStatus, initialTab];
}

class ChangeSitesTab extends SitesEvent {
  final String tab;

  const ChangeSitesTab(this.tab);

  @override
  List<Object?> get props => [tab];
}

class ChangeZoneFilter extends SitesEvent {
  final String? zoneId;

  const ChangeZoneFilter(this.zoneId);

  @override
  List<Object?> get props => [zoneId];
}

class ChangeClusterFilter extends SitesEvent {
  final String? clusterId;

  const ChangeClusterFilter(this.clusterId);

  @override
  List<Object?> get props => [clusterId];
}

class ChangeStatusFilter extends SitesEvent {
  final String? status;

  const ChangeStatusFilter(this.status);

  @override
  List<Object?> get props => [status];
}

class ChangeClientTypeFilter extends SitesEvent {
  final String? clientType;

  const ChangeClientTypeFilter(this.clientType);

  @override
  List<Object?> get props => [clientType];
}

class ChangeModeFilter extends SitesEvent {
  final String? mode;

  const ChangeModeFilter(this.mode);

  @override
  List<Object?> get props => [mode];
}

class SearchQueryChanged extends SitesEvent {
  final String query;

  const SearchQueryChanged(this.query);

  @override
  List<Object?> get props => [query];
}

class ChangeSitesPage extends SitesEvent {
  final int page;

  const ChangeSitesPage(this.page);

  @override
  List<Object?> get props => [page];
}

class ResetSitesFilters extends SitesEvent {
  const ResetSitesFilters();
}

/// Apply Filter sheet values in one shot and reload matching sites.
class ApplySitesFilters extends SitesEvent {
  final String? zoneId;
  final String? clusterId;
  final String? status;
  final String? clientType;
  final String? mode;
  /// API transition: PENDING | COMPLETE
  final String? transition;
  final String? industryTypeId;

  const ApplySitesFilters({
    this.zoneId,
    this.clusterId,
    this.status,
    this.clientType,
    this.mode,
    this.transition,
    this.industryTypeId,
  });

  @override
  List<Object?> get props => [
        zoneId,
        clusterId,
        status,
        clientType,
        mode,
        transition,
        industryTypeId,
      ];
}

class ChangeTransitionFilter extends SitesEvent {
  final String? transition;

  const ChangeTransitionFilter(this.transition);

  @override
  List<Object?> get props => [transition];
}

class ChangeIndustryTypeFilter extends SitesEvent {
  final String? industryTypeId;

  const ChangeIndustryTypeFilter(this.industryTypeId);

  @override
  List<Object?> get props => [industryTypeId];
}

/// Instantly update one site card (manpower / special flag) before API refresh.
class ApplySiteStatsPatch extends SitesEvent {
  final String siteId;
  final int? manpowerRequired;
  final int? manpowerDeployed;
  final bool? specialAttention;

  const ApplySiteStatsPatch({
    required this.siteId,
    this.manpowerRequired,
    this.manpowerDeployed,
    this.specialAttention,
  });

  @override
  List<Object?> get props =>
      [siteId, manpowerRequired, manpowerDeployed, specialAttention];
}

