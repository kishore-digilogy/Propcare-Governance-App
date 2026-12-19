import 'package:equatable/equatable.dart';

import '../../data/models/mom_activity_model.dart';
import '../../data/models/mom_by_site_model.dart';

abstract class MomEvent extends Equatable {
  const MomEvent();

  @override
  List<Object?> get props => [];
}

class LoadMomBySite extends MomEvent {
  final bool isRefresh;
  /// Optional bootstrap filters (e.g. from dashboard period).
  final String? initialFromDate;
  final String? initialToDate;
  /// 0 = All, 1 = Pending, 2 = Completed
  final int? initialTabIndex;
  /// Department filters from dashboard cards (web: ops=1, role=…).
  final bool? initialOps;
  final String? initialRole;
  final String? initialKind;
  const LoadMomBySite({
    this.isRefresh = false,
    this.initialFromDate,
    this.initialToDate,
    this.initialTabIndex,
    this.initialOps,
    this.initialRole,
    this.initialKind,
  });

  @override
  List<Object?> get props => [
        isRefresh,
        initialFromDate,
        initialToDate,
        initialTabIndex,
        initialOps,
        initialRole,
        initialKind,
      ];
}

class ChangeMomTab extends MomEvent {
  final int tabIndex; // 0: All, 1: Pending, 2: Completed
  const ChangeMomTab(this.tabIndex);

  @override
  List<Object?> get props => [tabIndex];
}

/// 1-based page change for `/activities/mom?limit=&offset=`.
class ChangeMomPage extends MomEvent {
  final int page;
  const ChangeMomPage(this.page);

  @override
  List<Object?> get props => [page];
}

class SearchMomQueryChanged extends MomEvent {
  final String query;
  const SearchMomQueryChanged(this.query);

  @override
  List<Object?> get props => [query];
}

class ApplyMomFilters extends MomEvent {
  final String? zoneId;
  final String? clusterId;
  final String? siteId;
  final String? datePreset;
  final String? fromDate;
  final String? toDate;
  final bool? ops;
  final String? role;
  final String? kind;

  const ApplyMomFilters({
    this.zoneId,
    this.clusterId,
    this.siteId,
    this.datePreset,
    this.fromDate,
    this.toDate,
    this.ops,
    this.role,
    this.kind,
  });

  @override
  List<Object?> get props =>
      [zoneId, clusterId, siteId, datePreset, fromDate, toDate, ops, role, kind];
}

class SelectMomSite extends MomEvent {
  final MomSiteItemModel site;
  const SelectMomSite(this.site);

  @override
  List<Object?> get props => [site];
}

class SelectMomActivityDirectly extends MomEvent {
  final MomActivityModel activity;
  const SelectMomActivityDirectly(this.activity);

  @override
  List<Object?> get props => [activity];
}

class BackToMomSitesList extends MomEvent {
  const BackToMomSitesList();
}

class SelectMomActivity extends MomEvent {
  final MomActivityModel activity;
  const SelectMomActivity(this.activity);

  @override
  List<Object?> get props => [activity];
}

class SelectMomRole extends MomEvent {
  final String role;
  const SelectMomRole(this.role);

  @override
  List<Object?> get props => [role];
}

class SendMomEmailAction extends MomEvent {
  final String activityId;
  final Map<String, dynamic> payload;

  const SendMomEmailAction({
    required this.activityId,
    required this.payload,
  });

  @override
  List<Object?> get props => [activityId, payload];
}

class UpdateMomPointStatusAction extends MomEvent {
  final String activityId;
  final String pointId;
  final String status; // 'OPEN' or 'DONE'

  const UpdateMomPointStatusAction({
    required this.activityId,
    required this.pointId,
    required this.status,
  });

  @override
  List<Object?> get props => [activityId, pointId, status];
}
