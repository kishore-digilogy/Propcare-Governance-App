import 'package:equatable/equatable.dart';

import '../../data/models/dashboard_model.dart';

abstract class DashboardState extends Equatable {
  const DashboardState();
  @override
  List<Object?> get props => [];
}

class DashboardInitial extends DashboardState {
  const DashboardInitial();
}

class DashboardLoading extends DashboardState {
  final DashboardModel? previousData;
  final String? selectedZoneId;
  final String? selectedClusterId;
  final String? selectedRole;
  final String? selectedDueFrom;
  final String? selectedDueTo;
  final bool isFiltering;

  const DashboardLoading({
    this.previousData,
    this.selectedZoneId,
    this.selectedClusterId,
    this.selectedRole,
    this.selectedDueFrom,
    this.selectedDueTo,
    this.isFiltering = false,
  });

  @override
  List<Object?> get props => [
        previousData,
        selectedZoneId,
        selectedClusterId,
        selectedRole,
        selectedDueFrom,
        selectedDueTo,
        isFiltering,
      ];
}

class DashboardLoaded extends DashboardState {
  final DashboardModel data;
  final String? selectedZoneId;
  final String? selectedClusterId;
  final String? selectedRole;
  final String? selectedDueFrom;
  final String? selectedDueTo;
  final String? categoryError;
  final bool isOverviewRestricted;

  const DashboardLoaded(
    this.data, {
    this.selectedZoneId,
    this.selectedClusterId,
    this.selectedRole,
    this.selectedDueFrom,
    this.selectedDueTo,
    this.categoryError,
    this.isOverviewRestricted = false,
  });

  @override
  List<Object?> get props => [
        data,
        selectedZoneId,
        selectedClusterId,
        selectedRole,
        selectedDueFrom,
        selectedDueTo,
        categoryError,
        isOverviewRestricted,
      ];
}

class DashboardError extends DashboardState {
  final String message;
  const DashboardError(this.message);
  @override
  List<Object?> get props => [message];
}

