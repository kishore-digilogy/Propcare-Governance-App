import 'package:equatable/equatable.dart';

import '../../data/models/site_detail_model.dart';

abstract class SiteDetailState extends Equatable {
  const SiteDetailState();

  @override
  List<Object?> get props => [];
}

class SiteDetailInitial extends SiteDetailState {
  const SiteDetailInitial();
}

class SiteDetailLoading extends SiteDetailState {
  const SiteDetailLoading();
}

/// Which action button is running an API call.
abstract class SiteDetailSubmitAction {
  static const specialAttention = 'specialAttention';
  static const classification = 'classification';
  static const lifecycle = 'lifecycle';
}

class SiteDetailLoaded extends SiteDetailState {
  final SiteDetailResponseModel detail;
  /// `specialAttention` | `classification` | `lifecycle` while that button loads.
  final String? submittingAction;
  /// True while PATCH manpower + site-detail refresh are in flight.
  final bool isUpdatingManpower;
  final String? successMessage;
  final String? errorMessage;

  const SiteDetailLoaded({
    required this.detail,
    this.submittingAction,
    this.isUpdatingManpower = false,
    this.successMessage,
    this.errorMessage,
  });

  bool get isSubmitting => submittingAction != null;

  SiteDetailLoaded copyWith({
    SiteDetailResponseModel? detail,
    String? Function()? submittingAction,
    bool? isUpdatingManpower,
    String? successMessage,
    String? errorMessage,
  }) {
    return SiteDetailLoaded(
      detail: detail ?? this.detail,
      submittingAction:
          submittingAction != null ? submittingAction() : this.submittingAction,
      isUpdatingManpower: isUpdatingManpower ?? this.isUpdatingManpower,
      successMessage: successMessage,
      errorMessage: errorMessage,
    );
  }

  @override
  List<Object?> get props => [
        detail,
        submittingAction,
        isUpdatingManpower,
        successMessage,
        errorMessage,
      ];
}

class SiteDetailError extends SiteDetailState {
  final String message;

  const SiteDetailError(this.message);

  @override
  List<Object?> get props => [message];
}
