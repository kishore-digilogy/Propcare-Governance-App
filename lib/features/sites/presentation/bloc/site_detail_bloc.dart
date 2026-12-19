import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/datasources/sites_remote_datasource.dart';
import '../../services/site_stats_sync.dart';
import 'site_detail_event.dart';
import 'site_detail_state.dart';

String _apiErrorMessage(Object e, {required String fallback}) {
  if (e is DioException) {
    final data = e.response?.data;
    if (data is Map) {
      final msg = data['message'] ?? data['error'] ?? data['detail'];
      if (msg != null && msg.toString().trim().isNotEmpty) {
        return msg.toString().trim();
      }
      final errors = data['errors'];
      if (errors is Map && errors.isNotEmpty) {
        final first = errors.values.first;
        if (first is List && first.isNotEmpty) {
          return first.first.toString();
        }
        return first.toString();
      }
    }
    if (e.response?.statusCode == 422) {
      return 'Validation failed. Check reason (min 5 characters) and dates.';
    }
  }
  final raw = e.toString();
  if (raw.contains('DioException')) {
    return fallback;
  }
  return raw;
}

class SiteDetailBloc extends Bloc<SiteDetailEvent, SiteDetailState> {
  final SitesRemoteDataSource dataSource;

  SiteDetailBloc({required this.dataSource}) : super(const SiteDetailInitial()) {
    on<LoadSiteDetail>(_onLoadDetail);
    on<SubmitSpecialAttention>(_onSubmitSpecialAttention);
    on<SubmitClassification>(_onSubmitClassification);
    on<SubmitLifecycle>(_onSubmitLifecycle);
    on<SubmitManpower>(_onSubmitManpower);
  }

  Future<void> _onLoadDetail(
    LoadSiteDetail event,
    Emitter<SiteDetailState> emit,
  ) async {
    final current = state;
    // If the site details are already loaded for this site, don't show full-page loading spinner
    final bool alreadyLoaded = current is SiteDetailLoaded && current.detail.site.id == event.siteId;
    if (!alreadyLoaded) {
      emit(const SiteDetailLoading());
    }
    try {
      final detail = await dataSource.getSiteDetail(event.siteId);
      emit(SiteDetailLoaded(detail: detail));
    } catch (e) {
      if (!alreadyLoaded) {
        emit(SiteDetailError('Failed to load site details: $e'));
      }
    }
  }

  Future<void> _onSubmitSpecialAttention(
    SubmitSpecialAttention event,
    Emitter<SiteDetailState> emit,
  ) async {
    final current = state;
    if (current is! SiteDetailLoaded) return;

    emit(current.copyWith(
      submittingAction: () => SiteDetailSubmitAction.specialAttention,
      successMessage: null,
      errorMessage: null,
    ));
    try {
      await dataSource.updateSpecialAttention(
        event.siteId,
        enabled: event.enabled,
        fromDate: event.fromDate,
        toDate: event.toDate,
        reason: event.reason,
      );
      final refreshed = await dataSource.getSiteDetail(event.siteId);
      // Refresh All Sites counts/icons + dashboard Special Attention tile.
      SiteStatsSync.notifySpecialAttention(
        siteId: event.siteId,
        enabled: event.enabled,
      );
      emit(SiteDetailLoaded(
        detail: refreshed,
        successMessage: event.enabled
            ? 'Special attention marked successfully'
            : 'Special attention removed successfully',
      ));
    } catch (e) {
      emit(current.copyWith(
        submittingAction: () => null,
        errorMessage: _apiErrorMessage(
          e,
          fallback: 'Failed to update special attention',
        ),
      ));
    }
  }

  Future<void> _onSubmitClassification(
    SubmitClassification event,
    Emitter<SiteDetailState> emit,
  ) async {
    final current = state;
    if (current is! SiteDetailLoaded) return;

    emit(current.copyWith(
      submittingAction: () => SiteDetailSubmitAction.classification,
      successMessage: null,
      errorMessage: null,
    ));
    try {
      await dataSource.updateClassification(
        event.siteId,
        clientType: event.clientType,
        effectiveDate: event.effectiveDate,
        reason: event.reason,
      );
      final refreshed = await dataSource.getSiteDetail(event.siteId);
      emit(SiteDetailLoaded(
        detail: refreshed,
        successMessage: 'Client type updated to ${event.clientType}',
      ));
    } catch (e) {
      emit(current.copyWith(
        submittingAction: () => null,
        errorMessage: _apiErrorMessage(
          e,
          fallback: 'Failed to update client classification',
        ),
      ));
    }
  }

  Future<void> _onSubmitLifecycle(
    SubmitLifecycle event,
    Emitter<SiteDetailState> emit,
  ) async {
    final current = state;
    if (current is! SiteDetailLoaded) return;

    emit(current.copyWith(
      submittingAction: () => SiteDetailSubmitAction.lifecycle,
      successMessage: null,
      errorMessage: null,
    ));
    try {
      await dataSource.updateLifecycle(
        event.siteId,
        action: event.action,
        reason: event.reason,
      );
      final refreshed = await dataSource.getSiteDetail(event.siteId);
      SiteStatsSync.notifyChanged();
      emit(SiteDetailLoaded(
        detail: refreshed,
        successMessage: event.action.toLowerCase() == 'reactivate'
            ? 'Site marked as active'
            : 'Site marked as inactive',
      ));
    } catch (e) {
      emit(current.copyWith(
        submittingAction: () => null,
        errorMessage: _apiErrorMessage(
          e,
          fallback: 'Failed to update lifecycle',
        ),
      ));
    }
  }

  Future<void> _onSubmitManpower(
    SubmitManpower event,
    Emitter<SiteDetailState> emit,
  ) async {
    final current = state;
    if (current is! SiteDetailLoaded) return;

    // Only manpower card loader — do not set isSubmitting (that spins action buttons).
    emit(current.copyWith(
      isUpdatingManpower: true,
      successMessage: null,
      errorMessage: null,
    ));
    try {
      await dataSource.updateManpower(
        event.siteId,
        manpowerRequired: event.manpowerRequired,
        manpowerDeployed: event.manpowerDeployed,
      );
      // Reload site detail so Manpower card shows fresh numbers.
      final refreshed = await dataSource.getSiteDetail(event.siteId);
      // Patch All Sites cards immediately, then re-fetch list.
      SiteStatsSync.notifyManpower(
        siteId: event.siteId,
        manpowerRequired: event.manpowerRequired,
        manpowerDeployed: event.manpowerDeployed,
      );
      emit(SiteDetailLoaded(
        detail: refreshed,
        isUpdatingManpower: false,
        successMessage: 'Manpower updated successfully',
      ));
    } catch (e) {
      emit(current.copyWith(
        isUpdatingManpower: false,
        errorMessage: _apiErrorMessage(
          e,
          fallback: 'Failed to update manpower',
        ),
      ));
    }
  }
}

