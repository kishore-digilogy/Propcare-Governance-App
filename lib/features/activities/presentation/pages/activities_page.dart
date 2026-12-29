import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/models/meta_model.dart';
import '../../../../core/services/dashboard_period_store.dart';
import '../../../../core/services/meta_service.dart';
import '../../../../core/storage/hive_storage.dart';
import '../../../../core/utils/safe_nav.dart';
import '../../../../core/widgets/custom_dropdown_button2.dart';
import '../../../../core/widgets/connected_nodes_loader.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../../../core/widgets/period_preset_chips.dart';
import '../../data/datasources/activities_remote_datasource.dart';
import '../../data/models/activity_site_summary_model.dart';
import '../../data/models/site_activity_item_model.dart';
import '../bloc/activities_bloc.dart';
import '../bloc/activities_event.dart';
import '../bloc/activities_state.dart';
import '../governance_role_filter.dart';
import '../widgets/activity_execution_view.dart';
import '../widgets/site_activities_detail_view.dart';
import '../../../mom/presentation/mom_list_refresh.dart';

class ActivitiesPage extends StatefulWidget {
  final bool isTeam;
  /// When true, loads `view=overall` (Overall Governance tab).
  final bool isOverall;
  final ActivitiesBloc? bloc;
  /// Optional status bucket: pending | upcoming | completed | due (null = all)
  final String? initialStatus;
  /// Web Operations / Site Visits filter (`ops=1`).
  final bool initialOps;
  /// Web Governance Compliance taps (`includeTraining=1`).
  final bool initialIncludeTraining;
  /// Optional role filter (e.g. HR, EHS, CRRM).
  final String? initialRole;
  /// Optional kind filter (e.g. MIS,MMR / RR / TRAINING).
  final String? initialKind;
  final String? initialDueFrom;
  final String? initialDueTo;
  final String? initialZoneId;
  final String? initialClusterId;
  /// When true, omit `view` query (Training Activities web parity).
  final bool omitView;
  /// Open activity detail as read-only (Training for L&D Head).
  final bool viewOnlyDetail;
  final String? titleOverride;
  final String? subtitleOverride;
  /// When true (e.g. pushed from dashboard), always show Back even if this
  /// page is also embedded in bottom nav without a back affordance.
  final bool showBackButton;
  /// Shell IndexedStack: keep MOM list in sync when this Governance tab is shown.
  final bool isActive;

  const ActivitiesPage({
    super.key,
    required this.isTeam,
    this.isOverall = false,
    this.bloc,
    this.initialStatus,
    this.initialOps = false,
    this.initialIncludeTraining = false,
    this.initialRole,
    this.initialKind,
    this.initialDueFrom,
    this.initialDueTo,
    this.initialZoneId,
    this.initialClusterId,
    this.omitView = false,
    this.viewOnlyDetail = false,
    this.titleOverride,
    this.subtitleOverride,
    this.showBackButton = false,
    this.isActive = true,
  });

  @override
  State<ActivitiesPage> createState() => _ActivitiesPageState();
}

class _ActivitiesPageState extends State<ActivitiesPage> {
  late final ActivitiesBloc _bloc;
  late final TextEditingController _searchController;
  final bool _ownsBloc = false;
  bool _isRoleChipsExpanded = false;
  /// True when opened from dashboard with a status — hides the 4 count cards.
  late bool _fromDashboardStatus;
  NestedBackController? _shellBackController;
  ShellHideBottomNav? _shellHideBottomNav;
  ActivitiesState? _lastActivitiesState;

  String? get _view {
    if (widget.omitView) return null;
    if (widget.isOverall) return 'overall';
    return widget.isTeam ? 'below' : 'mine';
  }

  bool get _isTrainingKind =>
      (widget.initialKind ?? '').toUpperCase().contains('TRAINING');

  /// Governance visits feed MOM Completed/Pending counts.
  bool get _shouldSyncMomList => !_isTrainingKind && !widget.omitView;

  /// Same metric / filter UI for Overall, My, and Team Governance.
  bool get _summaryStyle => true;

  /// Role filter is for Overall and Team only. My Governance has no role picker.
  bool get _showRoleFilter => widget.isOverall || widget.isTeam;

  /// Pushed from dashboard with a filter snapshot — don't sync/write store.
  bool get _isolateFromDashboard => widget.showBackButton;

  (String? from, String? to) _resolvedPeriod() {
    if (_isolateFromDashboard) {
      // Snapshot only (Overall = both null — do not force This Month).
      final from = widget.initialDueFrom?.trim();
      final to = widget.initialDueTo?.trim();
      return (
        (from != null && from.isNotEmpty) ? from : null,
        (to != null && to.isNotEmpty) ? to : null,
      );
    }
    final store = DashboardPeriodStore.instance;
    store.ensureDefaultThisMonth();
    final from = (widget.initialDueFrom != null &&
            widget.initialDueFrom!.trim().isNotEmpty)
        ? widget.initialDueFrom
        : store.dueFrom;
    final to = (widget.initialDueTo != null &&
            widget.initialDueTo!.trim().isNotEmpty)
        ? widget.initialDueTo
        : store.dueTo;
    return (from, to);
  }

  void _onDashboardPeriodChanged() {
    if (!mounted || _isolateFromDashboard) return;
    final store = DashboardPeriodStore.instance;
    final from = store.dueFrom;
    final to = store.dueTo;
    final cur = _bloc.state;
    if (cur is! ActivitiesLoaded) return;
    if (cur.dueFrom == from && cur.dueTo == to) return;
    _bloc.add(ApplyActivitiesFilters(
      siteId: cur.selectedSiteId,
      zoneId: cur.selectedZoneId,
      clusterId: cur.selectedClusterId,
      status: cur.selectedStatus,
      role: _showRoleFilter ? cur.selectedRole : null,
      clientType: cur.selectedClientType,
      dueFrom: from,
      dueTo: to,
    ));
  }

  @override
  void initState() {
    super.initState();
    _bloc = widget.bloc ??
        ActivitiesBloc(
          remoteDataSource: ActivitiesRemoteDataSourceImpl(),
        );
    _searchController = TextEditingController();

    final status = widget.initialStatus?.trim().isEmpty == true
        ? null
        : widget.initialStatus?.toLowerCase();
    final role = !_showRoleFilter || widget.initialRole?.trim().isEmpty == true
        ? null
        : widget.initialRole;
    final kind = widget.initialKind?.trim().isEmpty == true
        ? null
        : widget.initialKind;
    final zoneId = widget.initialZoneId?.trim().isEmpty == true
        ? null
        : widget.initialZoneId;
    final clusterId = widget.initialClusterId?.trim().isEmpty == true
        ? null
        : widget.initialClusterId;
    // Banner ("Showing: …") only for dashboard-pushed filter snapshots.
    // Shell tabs (e.g. Training Activities with initialKind) keep metric cards.
    _fromDashboardStatus = status != null ||
        widget.initialOps ||
        role != null ||
        zoneId != null ||
        clusterId != null ||
        widget.initialIncludeTraining ||
        (_isolateFromDashboard && kind != null);

    final period = _resolvedPeriod();
    if (!_isolateFromDashboard) {
      DashboardPeriodStore.instance.addListener(_onDashboardPeriodChanged);
    }

    _bloc.add(LoadActivities(
      view: _view,
      status: status,
      role: role,
      kind: kind,
      ops: widget.initialOps,
      includeTraining: widget.initialIncludeTraining,
      zoneId: zoneId,
      clusterId: clusterId,
      dueFrom: period.$1,
      dueTo: period.$2,
    ));
  }

  void _resetToNormalUi() {
    _searchController.clear();
    _bloc.add(const ResetActivitiesFilters());
    if (_fromDashboardStatus) {
      setState(() => _fromDashboardStatus = false);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextController = ShellBackScope.maybeOf(
      context,
    )?.controllerFor(isTeam: widget.isTeam, isOverall: widget.isOverall);
    if (_shellBackController != nextController) {
      if (_shellBackController?.handleBack == _handleNestedBack) {
        _shellBackController?.handleBack = null;
      }
      _shellBackController = nextController;
    }
    _shellBackController?.handleBack = _handleNestedBack;
  }

  bool _handleNestedBack() {
    final cur = _bloc.state;
    if (cur is! ActivitiesLoaded) return false;
    if (cur.selectedActivityDetail != null || cur.isLoadingActivity) {
      _bloc.add(const CloseActivityDetail());
      return true;
    }
    if (cur.selectedSite != null) {
      _bloc.add(const CloseSiteActivitiesDetail());
      return true;
    }
    return false;
  }

  @override
  void didUpdateWidget(covariant ActivitiesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_shouldSyncMomList && !oldWidget.isActive && widget.isActive) {
      MomListRefresh.request();
    }
    if (oldWidget.isTeam != widget.isTeam || oldWidget.isOverall != widget.isOverall) {
      if (_shellBackController?.handleBack == _handleNestedBack) {
        _shellBackController?.handleBack = null;
      }
      _shellBackController = ShellBackScope.maybeOf(
        context,
      )?.controllerFor(isTeam: widget.isTeam, isOverall: widget.isOverall);
      _shellBackController?.handleBack = _handleNestedBack;
      final period = _resolvedPeriod();
      _bloc.add(LoadActivities(
        view: _view,
        kind: widget.initialKind,
        ops: widget.initialOps,
        includeTraining: widget.initialIncludeTraining,
        dueFrom: period.$1,
        dueTo: period.$2,
      ));
    }
  }

  String get _shellHideOwner =>
      'activities-${widget.isOverall ? 'overall' : widget.isTeam ? 'team' : 'my'}';

  void _syncShellBottomNav(ActivitiesState state) {
    final hide = state is ActivitiesLoaded &&
        (state.selectedActivityDetail != null ||
            state.isLoadingActivity ||
            state.selectedSite != null);
    _shellHideBottomNav?.set(_shellHideOwner, hide);
  }

  @override
  void dispose() {
    DashboardPeriodStore.instance.removeListener(_onDashboardPeriodChanged);
    if (_shellBackController?.handleBack == _handleNestedBack) {
      _shellBackController?.handleBack = null;
    }
    _shellHideBottomNav?.clear(_shellHideOwner);
    _searchController.dispose();
    if (_ownsBloc) {
      _bloc.close();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _shellHideBottomNav ??= ShellBackScope.maybeOf(context)?.hideBottomNav;
    final scaffold = Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: BlocConsumer<ActivitiesBloc, ActivitiesState>(
            listener: (context, state) {
              _syncShellBottomNav(state);
              final becameLoaded = state is ActivitiesLoaded &&
                  _lastActivitiesState is! ActivitiesLoaded;
              _lastActivitiesState = state;
              if (_shouldSyncMomList && becameLoaded) {
                MomListRefresh.request();
              }
              if (state is ActivitiesLoaded) {
                final success = state.actionSuccessMessage ?? '';
                if (_shouldSyncMomList &&
                    (success.toLowerCase().contains('mom') ||
                        success.toLowerCase().contains('email sent'))) {
                  MomListRefresh.request();
                }
                if (state.actionSuccessMessage != null) {
                  AppSnackBar.success(
                    context,
                    message: state.actionSuccessMessage!,
                  );
                } else if (state.actionErrorMessage != null) {
                  AppSnackBar.error(
                    context,
                    title: 'Action Failed',
                    message: state.actionErrorMessage!,
                  );
                }
              }
            },
            builder: (context, state) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _syncShellBottomNav(state);
            });
            if (state is ActivitiesLoading || state is ActivitiesInitial) {
              return const ConnectedNodesLoader(
                message: 'Connecting Your Workspace...',
              );
            }

            if (state is ActivitiesError) {
              return AppErrorView(
                error: state.message,
                customTitle: 'Failed To Load Activities',
                onRetry: () {
                  final period = _resolvedPeriod();
                  final cur = _bloc.state;
                  final loaded = cur is ActivitiesLoaded ? cur : null;
                  _bloc.add(LoadActivities(
                    view: _view,
                    kind: loaded?.kind ?? widget.initialKind,
                    status: loaded?.selectedStatus ?? widget.initialStatus,
                    ops: loaded?.ops ?? widget.initialOps,
                    includeTraining:
                        loaded?.includeTraining ?? widget.initialIncludeTraining,
                    dueFrom: loaded?.dueFrom ?? period.$1,
                    dueTo: loaded?.dueTo ?? period.$2,
                    isRefresh: true,
                  ));
                },
              );
            }

            if (state is ActivitiesLoaded) {
              // 1. If an individual activity is selected for detail/execution
              if (state.selectedActivityDetail != null || state.isLoadingActivity) {
                if (state.isLoadingActivity) {
                  return const ConnectedNodesLoader(
                    message: 'Connecting Your Workspace...',
                  );
                }
                final detail = state.selectedActivityDetail!;
                final listStatus = _listCardStatusForActivity(
                  state,
                  detail.activity.id,
                );
                return ActivityExecutionView(
                  activityDetail: detail,
                  isSubmittingVisit: state.isSubmittingVisit,
                  isSendingMom: state.isSendingMom,
                  updatingMomPointId: state.updatingMomPointId,
                  viewOnly: widget.viewOnlyDetail,
                  listStatusLabel: listStatus,
                  bloc: _bloc,
                  onBack: () {
                    _bloc.add(const CloseActivityDetail());
                  },
                );
              }

              // 2. If a site is selected, show detail view
              if (state.selectedSite != null) {
                return SiteActivitiesDetailView(
                  site: state.selectedSite!,
                  response: state.selectedSiteActivities,
                  isLoading: state.isLoadingDetail,
                  myRoleLabel: state.response.myRoleLabel,
                  bloc: _bloc,
                  onBack: () {
                    _bloc.add(const CloseSiteActivitiesDetail());
                  },
                );
              }

              // Otherwise show Main Activities list (or sites list if legacy fallback)
              return LayoutBuilder(
                builder: (context, constraints) {
                  final isNarrow = constraints.maxWidth < 640;
                  final showSitesFallback =
                      state.activitiesResponse.items.isEmpty && state.response.items.isNotEmpty;

                  return RefreshIndicator(
                    onRefresh: () async {
                      _bloc.add(ApplyActivitiesFilters(
                        siteId: state.selectedSiteId,
                        zoneId: state.selectedZoneId,
                        clusterId: state.selectedClusterId,
                        status: state.selectedStatus,
                        role: _showRoleFilter ? state.selectedRole : null,
                        clientType: state.selectedClientType,
                        dueFrom: state.dueFrom,
                        dueTo: state.dueTo,
                      ));
                    },
                    child: SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.symmetric(
                        horizontal: isNarrow ? 12 : 20,
                        vertical: isNarrow ? 14 : 20,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildHeader(state),
                          const SizedBox(height: 16),
                          // From dashboard with a status: skip the 4 count cards
                          // until Reset all restores the normal UI.
                          if (!showSitesFallback && !_fromDashboardStatus) ...[
                            _buildTopStatCards(state),
                            const SizedBox(height: 16),
                          ],
                          if (_fromDashboardStatus) ...[
                            _buildSelectedStatusBanner(state),
                            const SizedBox(height: 12),
                          ],
                          _buildFiltersBar(context, state),
                          if (!HiveStorage.isClusterExecutive &&
                              widget.isTeam &&
                              (state.activitiesResponse.belowRoles.isNotEmpty ||
                                  state.response.belowRoles.isNotEmpty)) ...[
                            const SizedBox(height: 12),
                            _buildRoleFilterChips(state),
                          ],
                          const SizedBox(height: 20),
                          if (showSitesFallback) ...[
                            _buildSitesSectionHeader(state),
                            const SizedBox(height: 12),
                            _buildSitesList(state),
                          ] else ...[
                            _buildActivitiesSectionHeader(state),
                            const SizedBox(height: 12),
                            _buildActivitiesContent(context, state),
                            if (!state.isLoadingActivities)
                              _buildPaginationBar(state),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              );
            }

            return const SizedBox.shrink();
          },
        ),
          ),
        ),
      );

    // Inside AppShell, AppShell owns the single PopScope and delegates to _shellBackController.
    if (_shellBackController != null) {
      return BlocProvider.value(value: _bloc, child: scaffold);
    }

    // Standalone pushed route handles nested sub-view system back directly.
    return BlocProvider.value(
      value: _bloc,
      child: BlocSelector<ActivitiesBloc, ActivitiesState, bool>(
        bloc: _bloc,
        selector: (state) {
          if (state is! ActivitiesLoaded) return false;
          return state.selectedActivityDetail != null ||
              state.isLoadingActivity ||
              state.selectedSite != null;
        },
        builder: (context, hasOpenDetail) {
          return PopScope(
            canPop: !hasOpenDetail,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop || !hasOpenDetail) return;
              _handleNestedBack();
            },
            child: scaffold,
          );
        },
      ),
    );
  }

  Widget _buildHeader(ActivitiesLoaded state) {
    final roleLabel = state.activitiesResponse.myRoleLabel.isNotEmpty
        ? state.activitiesResponse.myRoleLabel
        : (state.response.myRoleLabel.isNotEmpty
            ? state.response.myRoleLabel
            : 'CRRM / Super Admin');
    final title = widget.titleOverride ??
        (widget.isOverall
            ? 'Overall Governance'
            : (widget.isTeam ? 'Team Governance' : 'My Governance'));
    final subtitle = widget.subtitleOverride ??
        (widget.isOverall
            ? 'Site Visits: My + Team In Your Allocation'
            : '$roleLabel · Governance Activities');
    final canPop = SafeNav.canPopRoute(context);
    final showBack = widget.showBackButton || canPop;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (showBack) ...[
              InkWell(
                onTap: () {
                  if (canPop) {
                    SafeNav.popIfCurrent(context);
                  } else {
                    Navigator.of(context).maybePop();
                  }
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.arrow_back_rounded,
                          size: 16, color: AppColors.primary),
                      const SizedBox(width: 4),
                      Text(
                        'Back',
                        style: GoogleFonts.outfit(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.outfit(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0F172A),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Padding(
          padding: EdgeInsets.only(left: showBack ? 0 : 0),
          child: Text(
            subtitle,
            style: GoogleFonts.outfit(
              fontSize: 13,
              color: const Color(0xFF64748B),
            ),
          ),
        ),
      ],
    );
  }

  bool _isStatusSelected(String? selected, String? target) {
    if (target == null) return selected == null || selected!.isEmpty;
    return selected?.toLowerCase() == target.toLowerCase();
  }

  void _applyStatusFilter(String? status) {
    _bloc.add(ChangeActivitiesStatusFilter(status));
  }

  String _statusLabel(String? status) {
    switch ((status ?? '').toLowerCase()) {
      case 'planned':
        return 'Planned';
      case 'pending':
        return _summaryStyle ? 'Upcoming' : 'Pending';
      case 'pending,due':
        return 'Pending';
      case 'upcoming':
        return 'Upcoming';
      case 'completed':
        return 'Completed';
      case 'due':
      case 'overdue':
        return _summaryStyle ? 'Overdue' : 'Due';
      default:
        return status?.isNotEmpty == true ? status! : 'All';
    }
  }

  /// Same text as the list/card pill for [activityId] (header must match).
  String _listCardStatusForActivity(ActivitiesLoaded state, String activityId) {
    SiteActivityItemModel? match;
    for (final a in state.filteredActivities) {
      if (a.id == activityId) {
        match = a;
        break;
      }
    }
    if (match == null) {
      final siteItems = state.selectedSiteActivities?.items;
      if (siteItems != null) {
        for (final a in siteItems) {
          if (a.id == activityId) {
            match = a;
            break;
          }
        }
      }
    }
    if (match == null) {
      for (final a in state.activitiesResponse.items) {
        if (a.id == activityId) {
          match = a;
          break;
        }
      }
    }
    if (match == null) {
      return state.selectedActivityDetail?.activity.displayStatusLabel ??
          'Pending';
    }
    final key = match.displayStatusKey;
    if (_summaryStyle) {
      if (key == 'COMPLETED') return 'Completed';
      if (key == 'OVERDUE') return 'Overdue';
      return 'Upcoming';
    }
    return match.displayStatusLabel;
  }

  Color _statusAccent(String? status) {
    switch ((status ?? '').toLowerCase()) {
      case 'planned':
        return const Color(0xFFEA580C);
      case 'pending':
      case 'upcoming':
        return const Color(0xFFD97706);
      case 'pending,due':
        return const Color(0xFF2563EB);
      case 'completed':
        return const Color(0xFF16A34A);
      case 'due':
      case 'overdue':
        return const Color(0xFFDC2626);
      default:
        return AppColors.primary;
    }
  }

  String? _normalizeStatusBucket(String? status) {
    if (status == null || status.isEmpty) return null;
    final s = status.toLowerCase();
    if (s == 'overdue') return 'due';
    // Overall "Upcoming" uses API statusBucket=pending (not upcoming).
    if (_summaryStyle && s == 'upcoming') return 'pending';
    // Compliance Pending → pending,due (keep comma bucket).
    return s;
  }

  Widget _buildSelectedStatusBanner(ActivitiesLoaded state) {
    final status = state.selectedStatus ?? widget.initialStatus;
    final label = _statusLabel(status);
    final accent = _statusAccent(status);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Showing: $label',
              style: GoogleFonts.outfit(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF0F172A),
              ),
            ),
          ),
          Text(
            // API overall total for the active filters (not current page size).
            '${state.activitiesResponse.total}',
            style: GoogleFonts.outfit(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF0F172A),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopStatCards(ActivitiesLoaded state) {
    final counts = state.activitiesResponse.counts;
    // Match web My / Team / Overall: use summary* (incl. 0). Do not fall back
    // to upcoming/overdue when summaryPending/summaryOverdue are 0.
    final int total;
    final int pending;
    final int due;
    final completed = counts.completed;
    if (_summaryStyle) {
      total = counts.summaryTotal;
      pending = counts.summaryPending;
      due = counts.summaryOverdue;
    } else {
      total = state.activitiesResponse.total;
      pending = counts.hasSummaryCounts
          ? counts.summaryPending
          : (counts.summaryPending > 0
              ? counts.summaryPending
              : (counts.scheduled + counts.assigned));
      due = counts.hasSummaryCounts
          ? counts.summaryOverdue
          : (counts.summaryOverdue > 0
              ? counts.summaryOverdue
              : counts.overdue);
    }
    // Upcoming → API statusBucket=pending; Overdue → due
    final upcomingBucket = 'pending';
    final overdueBucket = 'due';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 640;

        final cardTotal = _buildCountCard(
          title: _isTrainingKind ? 'Total' : 'Total Sites',
          count: total,
          subtitle: 'In Your Allocation',
          icon: Icons.apartment_outlined,
          iconColor: const Color(0xFF2563EB),
          iconBgColor: const Color(0xFFDBEAFE),
          bgTint: Colors.white,
          borderColor: const Color(0xFFE2E8F0),
          isCompact: isNarrow,
          // Total never shows a selected border highlight.
          isSelected: false,
          onTap: () => _applyStatusFilter(null),
        );

        final cardCompleted = _buildCountCard(
          title: 'Completed',
          count: completed,
          subtitle: _isTrainingKind ? 'Visit Completed' : 'MOM Sent · Closed',
          icon: Icons.check_circle_outline_rounded,
          iconColor: const Color(0xFF16A34A),
          iconBgColor: const Color(0xFFDCFCE7),
          bgTint: const Color(0xFFF0FDF4),
          borderColor: const Color(0xFFBBF7D0),
          isCompact: isNarrow,
          isSelected: _isStatusSelected(state.selectedStatus, 'completed'),
          onTap: () => _applyStatusFilter(
            _isStatusSelected(state.selectedStatus, 'completed')
                ? null
                : 'completed',
          ),
        );

        final cardPending = _buildCountCard(
          title: _summaryStyle ? 'Upcoming' : 'Pending',
          count: pending,
          subtitle: _summaryStyle ? 'Scheduled Ahead' : 'Need Visit / MOM',
          icon: Icons.access_time_rounded,
          iconColor: const Color(0xFFD97706),
          iconBgColor: const Color(0xFFFEF3C7),
          bgTint: const Color(0xFFFFFDF5),
          borderColor: const Color(0xFFFDE68A),
          isCompact: isNarrow,
          isSelected: _isStatusSelected(state.selectedStatus, upcomingBucket) ||
              _isStatusSelected(state.selectedStatus, 'upcoming'),
          onTap: () => _applyStatusFilter(
            _isStatusSelected(state.selectedStatus, upcomingBucket) ||
                    _isStatusSelected(state.selectedStatus, 'upcoming')
                ? null
                : upcomingBucket,
          ),
        );

        final cardDue = _buildCountCard(
          title: _summaryStyle ? 'Overdue' : 'Due',
          count: due,
          subtitle: 'Past Due Date',
          icon: Icons.error_outline_rounded,
          iconColor: const Color(0xFFDC2626),
          iconBgColor: const Color(0xFFFEE2E2),
          bgTint: due > 0 ? const Color(0xFFFEF2F2) : Colors.white,
          borderColor: due > 0 ? const Color(0xFFFECACA) : const Color(0xFFE2E8F0),
          isAlert: due > 0,
          isCompact: isNarrow,
          isSelected: _isStatusSelected(state.selectedStatus, overdueBucket) ||
              _isStatusSelected(state.selectedStatus, 'overdue'),
          onTap: () => _applyStatusFilter(
            _isStatusSelected(state.selectedStatus, overdueBucket) ||
                    _isStatusSelected(state.selectedStatus, 'overdue')
                ? null
                : overdueBucket,
          ),
        );

        if (isNarrow) {
          return Column(
            children: [
              Row(
                children: [
                  Expanded(child: cardTotal),
                  const SizedBox(width: 8),
                  Expanded(child: cardCompleted),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: cardPending),
                  const SizedBox(width: 8),
                  Expanded(child: cardDue),
                ],
              ),
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: cardTotal),
            const SizedBox(width: 12),
            Expanded(child: cardCompleted),
            const SizedBox(width: 12),
            Expanded(child: cardPending),
            const SizedBox(width: 12),
            Expanded(child: cardDue),
          ],
        );
      },
    );
  }

  Widget _buildCountCard({
    required String title,
    required int count,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required Color iconBgColor,
    required Color bgTint,
    required Color borderColor,
    bool isAlert = false,
    bool isCompact = false,
    bool isSelected = false,
    VoidCallback? onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: EdgeInsets.symmetric(
            horizontal: isCompact ? 10 : 16,
            vertical: isCompact ? 10 : 14,
          ),
          decoration: BoxDecoration(
            color: bgTint,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? iconColor : borderColor,
              width: isSelected ? 1.6 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: isSelected
                    ? iconColor.withValues(alpha: 0.18)
                    : const Color(0x04000000),
                blurRadius: isSelected ? 6 : 3,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.outfit(
                        fontSize: isCompact ? 12 : 13,
                        fontWeight: FontWeight.w600,
                        color: isAlert
                            ? const Color(0xFFB91C1C)
                            : const Color(0xFF64748B),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Container(
                    width: isCompact ? 28 : 32,
                    height: isCompact ? 28 : 32,
                    decoration: BoxDecoration(
                      color: iconBgColor,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      icon,
                      size: isCompact ? 15 : 17,
                      color: iconColor,
                    ),
                  ),
                ],
              ),
              SizedBox(height: isCompact ? 4 : 8),
              Text(
                '$count',
                style: GoogleFonts.outfit(
                  fontSize: isCompact ? 22 : 26,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF0F172A),
                  height: 1.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  int _activeActivitiesFiltersCount(ActivitiesLoaded state) {
    int count = 0;
    if (state.selectedSiteId != null) count++;
    if (state.selectedZoneId != null) count++;
    if (state.selectedClusterId != null) count++;
    if (state.selectedStatus != null) count++;
    if (_showRoleFilter &&
        state.selectedRole != null &&
        state.selectedRole!.isNotEmpty &&
        state.selectedRole != 'ALL') {
      count++;
    }
    if (state.selectedClientType != null) count++;
    if (state.dueFrom != null) count++;
    if (state.dueTo != null) count++;
    return count;
  }

  String _formatDueLabel(String? iso) {
    if (iso == null || iso.isEmpty) return '';
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  String _toApiDate(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  void _reapplyFilters(ActivitiesLoaded state, {
    String? Function()? siteId,
    String? Function()? zoneId,
    String? Function()? clusterId,
    String? Function()? status,
    String? Function()? role,
    String? Function()? clientType,
    String? Function()? dueFrom,
    String? Function()? dueTo,
  }) {
    _bloc.add(ApplyActivitiesFilters(
      siteId: siteId != null ? siteId() : state.selectedSiteId,
      zoneId: zoneId != null ? zoneId() : state.selectedZoneId,
      clusterId: clusterId != null ? clusterId() : state.selectedClusterId,
      status: status != null ? status() : state.selectedStatus,
      role: !_showRoleFilter
          ? null
          : (role != null ? role() : state.selectedRole),
      clientType: clientType != null ? clientType() : state.selectedClientType,
      dueFrom: dueFrom != null ? dueFrom() : state.dueFrom,
      dueTo: dueTo != null ? dueTo() : state.dueTo,
    ));
  }

  Widget _buildFiltersBar(BuildContext context, ActivitiesLoaded state) {
    final meta = MetaService.instance.meta;
    final activeCount = _activeActivitiesFiltersCount(state);

    final searchField = Container(
      height: 40,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: TextField(
        controller: _searchController,
        onChanged: (val) {
          _bloc.add(SearchActivitiesQueryChanged(val));
        },
        style: GoogleFonts.outfit(fontSize: 13, color: const Color(0xFF1E293B)),
        decoration: InputDecoration(
          isDense: true,
          filled: false,
          hintText: 'Site, SF...',
          hintStyle: GoogleFonts.outfit(fontSize: 13, color: const Color(0xFF94A3B8)),
          prefixIcon: const Icon(Icons.search_rounded, size: 18, color: Color(0xFF94A3B8)),
          suffixIcon: _searchController.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear_rounded, size: 16, color: Color(0xFF94A3B8)),
                  onPressed: () {
                    _searchController.clear();
                    _bloc.add(const SearchActivitiesQueryChanged(''));
                  },
                )
              : null,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
        ),
      ),
    );

    final filterButton = InkWell(
      onTap: () => _openFilterBottomSheet(context, state, meta),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: activeCount > 0 ? const Color(0xFFEFF6FF) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: activeCount > 0 ? AppColors.primary : const Color(0xFFCBD5E1),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.tune_rounded,
              size: 16,
              color: activeCount > 0 ? AppColors.primary : const Color(0xFF334155),
            ),
            const SizedBox(width: 6),
            Text(
              'Filter',
              style: GoogleFonts.outfit(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: activeCount > 0 ? AppColors.primary : const Color(0xFF334155),
              ),
            ),
            if (activeCount > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$activeCount',
                  style: GoogleFonts.outfit(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );

    final hasPeriod = state.dueFrom != null || state.dueTo != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: searchField),
            const SizedBox(width: 8),
            filterButton,
          ],
        ),
        const SizedBox(height: 10),
        PeriodPresetChips(
          dueFrom: state.dueFrom,
          dueTo: state.dueTo,
          onPeriodSelected: (from, to) {
            _reapplyFilters(
              state,
              dueFrom: () => from,
              dueTo: () => to,
            );
          },
        ),
        if (activeCount > 0 || hasPeriod)
          _buildActiveFilterChips(context, state, meta, activeCount),
      ],
    );
  }

  Widget _buildActiveFilterChips(
    BuildContext context,
    ActivitiesLoaded state,
    MetaDataModel meta,
    int activeCount,
  ) {
    final chips = <Widget>[];

    if (state.selectedSiteId != null) {
      final siteName = state.knownSites
              .where((s) => s.siteId == state.selectedSiteId)
              .firstOrNull
              ?.siteName ??
          'Site';
      chips.add(_buildFilterChip(
        label: 'Site: $siteName',
        onClear: () => _reapplyFilters(state, siteId: () => null),
      ));
    }

    if (_showRoleFilter &&
        state.selectedRole != null &&
        state.selectedRole!.isNotEmpty &&
        state.selectedRole != 'ALL') {
      final matched = state.activitiesResponse.belowRoles
          .where((r) => r.role.toUpperCase() == state.selectedRole!.toUpperCase())
          .firstOrNull;
      final roleLabel = governanceRoleFilterLabel(
        role: state.selectedRole,
        fallbackLabel: matched?.label ??
            meta.roles[state.selectedRole!] ??
            state.selectedRole,
      );
      chips.add(_buildFilterChip(
        label: 'Role: $roleLabel',
        onClear: () => _reapplyFilters(state, role: () => null),
      ));
    }

    if (state.selectedZoneId != null) {
      final zoneName = meta.zones
              .where((z) => z.id == state.selectedZoneId)
              .firstOrNull
              ?.name ??
          'Zone';
      chips.add(_buildFilterChip(
        label: zoneName,
        onClear: () => _reapplyFilters(
          state,
          zoneId: () => null,
          clusterId: () => null,
        ),
      ));
    }

    if (state.selectedClusterId != null) {
      final clusterName = meta.clusters
              .where((c) => c.id == state.selectedClusterId)
              .firstOrNull
              ?.name ??
          'Cluster';
      chips.add(_buildFilterChip(
        label: clusterName,
        onClear: () => _reapplyFilters(state, clusterId: () => null),
      ));
    }

    if (state.selectedClientType != null) {
      chips.add(_buildFilterChip(
        label: 'Class: ${state.selectedClientType}',
        onClear: () => _reapplyFilters(state, clientType: () => null),
      ));
    }

    if (state.selectedStatus != null) {
      chips.add(_buildFilterChip(
        label: 'Status: ${_statusLabel(state.selectedStatus)}',
        onClear: () {
          if (_fromDashboardStatus) {
            setState(() => _fromDashboardStatus = false);
          }
          _reapplyFilters(state, status: () => null);
        },
      ));
    }

    if (state.dueFrom != null) {
      chips.add(_buildFilterChip(
        label: 'From: ${_formatDueLabel(state.dueFrom)}',
        onClear: () => _reapplyFilters(state, dueFrom: () => null),
      ));
    }
    if (state.dueTo != null) {
      chips.add(_buildFilterChip(
        label: 'To: ${_formatDueLabel(state.dueTo)}',
        onClear: () => _reapplyFilters(state, dueTo: () => null),
      ));
    }

    if (chips.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ...chips,
          if (activeCount > 0)
            InkWell(
              onTap: _resetToNormalUi,
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text(
                  'Reset All',
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.redAccent,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    VoidCallback? onClear,
    bool clearable = true,
  }) {
    final showClear = clearable && onClear != null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFBFDBFE)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: GoogleFonts.outfit(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.primary,
            ),
          ),
          if (showClear) ...[
            const SizedBox(width: 6),
            InkWell(
              onTap: onClear,
              borderRadius: BorderRadius.circular(10),
              child: const Icon(
                Icons.close_rounded,
                size: 14,
                color: AppColors.primary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _filterFieldLabel(String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        label,
        style: GoogleFonts.outfit(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF475569),
        ),
      ),
    );
  }

  Widget _dateFilterTile({
    required BuildContext context,
    required String label,
    required String? value,
    required VoidCallback onTap,
    required VoidCallback onClear,
  }) {
    final hasValue = value != null && value.isNotEmpty;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: hasValue ? const Color(0xFFEFF6FF) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: hasValue
                ? AppColors.primary.withValues(alpha: 0.45)
                : const Color(0xFFE2E8F0),
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.calendar_today_rounded,
              size: 16,
              color: hasValue ? AppColors.primary : const Color(0xFF94A3B8),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                hasValue ? _formatDueLabel(value) : label,
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: hasValue ? FontWeight.w600 : FontWeight.w500,
                  color: hasValue
                      ? const Color(0xFF0F172A)
                      : const Color(0xFF94A3B8),
                ),
              ),
            ),
            if (hasValue)
              InkWell(
                onTap: onClear,
                borderRadius: BorderRadius.circular(10),
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: Color(0xFF64748B),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _openFilterBottomSheet(
    BuildContext context,
    ActivitiesLoaded state,
    MetaDataModel meta,
  ) {
    String? draftZoneId = state.selectedZoneId;
    String? draftClusterId = state.selectedClusterId;
    String? draftStatus = _normalizeStatusBucket(state.selectedStatus);
    String? draftRole = !_showRoleFilter || state.selectedRole == 'ALL'
        ? null
        : state.selectedRole;
    String? draftClientType = state.selectedClientType;
    String? draftDueFrom = state.dueFrom;
    String? draftDueTo = state.dueTo;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            int draftActiveCount = 0;
            if (draftZoneId != null) draftActiveCount++;
            if (draftClusterId != null) draftActiveCount++;
            if (draftStatus != null) draftActiveCount++;
            if (_showRoleFilter && draftRole != null) draftActiveCount++;
            if (draftClientType != null) draftActiveCount++;
            if (draftDueFrom != null) draftActiveCount++;
            if (draftDueTo != null) draftActiveCount++;

            Future<void> pickDueDate({required bool isFrom}) async {
              final absoluteFirst = DateTime(2020);
              final absoluteLast = DateTime(2035);
              final fromDate = DateTime.tryParse(draftDueFrom ?? '');
              final toDate = DateTime.tryParse(draftDueTo ?? '');
              // To-date: disable everything before From; open calendar on From.
              final firstDate =
                  (!isFrom && fromDate != null) ? fromDate : absoluteFirst;
              var initial = isFrom
                  ? (fromDate ?? DateTime.now())
                  : (fromDate ?? toDate ?? DateTime.now());
              if (!isFrom && toDate != null && !toDate.isBefore(firstDate)) {
                initial = toDate;
              }
              if (initial.isBefore(firstDate)) initial = firstDate;
              if (initial.isAfter(absoluteLast)) initial = absoluteLast;

              final picked = await showDatePicker(
                context: ctx,
                initialDate: initial,
                firstDate: firstDate,
                lastDate: absoluteLast,
                builder: (context, child) {
                  return Theme(
                    data: Theme.of(context).copyWith(
                      colorScheme: const ColorScheme.light(
                        primary: AppColors.primary,
                        onPrimary: Colors.white,
                        surface: Colors.white,
                        onSurface: Color(0xFF0F172A),
                      ),
                    ),
                    child: child!,
                  );
                },
              );
              if (picked == null) return;
              setSheetState(() {
                if (isFrom) {
                  draftDueFrom = _toApiDate(picked);
                  final currentTo = DateTime.tryParse(draftDueTo ?? '');
                  if (currentTo != null && picked.isAfter(currentTo)) {
                    draftDueTo = _toApiDate(picked);
                  }
                } else {
                  draftDueTo = _toApiDate(picked);
                }
              });
            }

            final zoneOptions = <DropdownItemOption<String?>>[
              const DropdownItemOption(value: null, label: 'All Zones'),
            ];
            if (meta.zones.isNotEmpty) {
              zoneOptions.addAll(
                meta.zones.map((z) => DropdownItemOption(value: z.id, label: z.name)),
              );
            } else {
              final distinctZones = <String, String>{};
              for (final a in state.activitiesResponse.items) {
                if (a.zoneName.isNotEmpty) {
                  distinctZones[a.zoneName] = a.zoneName;
                }
              }
              for (final s in state.response.items) {
                if (s.zoneId != null && s.zoneName.isNotEmpty) {
                  distinctZones[s.zoneId!] = s.zoneName;
                }
              }
              zoneOptions.addAll(
                distinctZones.entries
                    .map((e) => DropdownItemOption(value: e.key, label: e.value)),
              );
            }

            final clusterOptions = <DropdownItemOption<String?>>[
              const DropdownItemOption(value: null, label: 'All Clusters'),
            ];
            if (meta.clusters.isNotEmpty) {
              clusterOptions.addAll(
                meta
                    .clustersForZone(draftZoneId)
                    .map((c) => DropdownItemOption(value: c.id, label: c.name)),
              );
            } else {
              final distinctClusters = <String, String>{};
              for (final s in state.response.items) {
                if (s.clusterId != null && s.clusterName.isNotEmpty) {
                  if (draftZoneId == null || s.zoneId == draftZoneId) {
                    distinctClusters[s.clusterId!] = s.clusterName;
                  }
                }
              }
              clusterOptions.addAll(
                distinctClusters.entries
                    .map((e) => DropdownItemOption(value: e.key, label: e.value)),
              );
            }

            final roleOptions = <DropdownItemOption<String?>>[
              const DropdownItemOption(value: null, label: 'All Roles'),
            ];
            final sourceRoles = <({String role, String label})>[];
            if (state.activitiesResponse.belowRoles.isNotEmpty) {
              sourceRoles.addAll(
                state.activitiesResponse.belowRoles.map(
                  (r) => (role: r.role, label: r.label),
                ),
              );
            } else if (meta.roles.isNotEmpty) {
              final entries = meta.roles.entries.toList()
                ..sort((a, b) => a.value.compareTo(b.value));
              sourceRoles.addAll(
                entries.map((e) => (role: e.key, label: e.value)),
              );
            }
            roleOptions.addAll(
              mapGovernanceRoleOptions(sourceRoles).map(
                (r) => DropdownItemOption(value: r.role, label: r.label),
              ),
            );

            final clientTypes = <String>{};
            for (final a in state.activitiesResponse.items) {
              if (a.clientType.trim().isNotEmpty) {
                clientTypes.add(a.clientType.trim());
              }
            }
            // Keep common classifications available even on first empty filter result
            for (final t in const ['A+', 'A', 'B', 'C']) {
              clientTypes.add(t);
            }
            final sortedTypes = clientTypes.toList()
              ..sort((a, b) => a.compareTo(b));
            final classificationOptions = <DropdownItemOption<String?>>[
              const DropdownItemOption(value: null, label: 'All Classifications'),
              ...sortedTypes.map((t) => DropdownItemOption(value: t, label: t)),
            ];

            // Same status buckets for Overall / My / Team.
            const statusOptions = <DropdownItemOption<String?>>[
              DropdownItemOption(value: null, label: 'All Statuses'),
              DropdownItemOption(value: 'pending', label: 'Upcoming'),
              DropdownItemOption(value: 'completed', label: 'Completed'),
              DropdownItemOption(value: 'due', label: 'Overdue'),
            ];

            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.88,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              padding: EdgeInsets.fromLTRB(
                20,
                12,
                20,
                MediaQuery.viewInsetsOf(ctx).bottom + 16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFCBD5E1),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.tune_rounded,
                          size: 18,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.isOverall
                                  ? 'Filter Overall Governance'
                                  : (widget.isTeam
                                      ? 'Filter Team Governance'
                                      : 'Filter My Governance'),
                              style: GoogleFonts.outfit(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF0F172A),
                              ),
                            ),
                            Text(
                              'Choose Filters, Then Apply',
                              style: GoogleFonts.outfit(
                                fontSize: 12,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (draftActiveCount > 0)
                        TextButton(
                          onPressed: () {
                            setSheetState(() {
                              draftZoneId = null;
                              draftClusterId = null;
                              draftStatus = null;
                              draftRole = null;
                              draftClientType = null;
                            });
                            Navigator.of(ctx).pop();
                            _resetToNormalUi();
                          },
                          child: Text(
                            'Clear All',
                            style: GoogleFonts.outfit(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.redAccent,
                            ),
                          ),
                        )
                      else
                        IconButton(
                          icon: const Icon(Icons.close_rounded, size: 20),
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_showRoleFilter) ...[
                            _filterFieldLabel('Role'),
                            CustomDropdownButton2<String?>(
                              selectedValue: draftRole,
                              options: roleOptions,
                              placeholder: 'All Roles',
                              buttonHeight: 42,
                              maxHeight: 260,
                              enableSearch: true,
                              searchHint: 'Search Role...',
                              onSelect: (val) {
                                setSheetState(() => draftRole = val);
                              },
                            ),
                            const SizedBox(height: 14),
                          ],
                          _filterFieldLabel('Zone'),
                          CustomDropdownButton2<String?>(
                            selectedValue: draftZoneId,
                            options: zoneOptions,
                            placeholder: 'All Zones',
                            buttonHeight: 42,
                            maxHeight: 260,
                            enableSearch: true,
                            searchHint: 'Search Zone...',
                            onSelect: (val) {
                              setSheetState(() {
                                draftZoneId = val;
                                draftClusterId = null;
                              });
                            },
                          ),
                          const SizedBox(height: 14),
                          _filterFieldLabel('Cluster'),
                          CustomDropdownButton2<String?>(
                            selectedValue: draftClusterId,
                            options: clusterOptions,
                            placeholder: 'All Clusters',
                            buttonHeight: 42,
                            maxHeight: 260,
                            enableSearch: true,
                            searchHint: 'Search Cluster...',
                            onSelect: (val) {
                              setSheetState(() => draftClusterId = val);
                            },
                          ),
                          const SizedBox(height: 14),
                          _filterFieldLabel('Classification'),
                          CustomDropdownButton2<String?>(
                            selectedValue: draftClientType,
                            options: classificationOptions,
                            placeholder: 'All Classifications',
                            buttonHeight: 42,
                            maxHeight: 220,
                            enableSearch: false,
                            onSelect: (val) {
                              setSheetState(() => draftClientType = val);
                            },
                          ),
                          const SizedBox(height: 14),
                          _filterFieldLabel('Status'),
                          CustomDropdownButton2<String?>(
                            selectedValue: draftStatus,
                            options: statusOptions,
                            placeholder: 'All Statuses',
                            buttonHeight: 42,
                            maxHeight: 260,
                            enableSearch: false,
                            onSelect: (val) {
                              setSheetState(() => draftStatus = val);
                            },
                          ),
                          const SizedBox(height: 14),
                          PeriodPresetChips(
                            dueFrom: draftDueFrom,
                            dueTo: draftDueTo,
                            onPeriodSelected: (from, to) {
                              setSheetState(() {
                                draftDueFrom = from;
                                draftDueTo = to;
                              });
                            },
                          ),
                          const SizedBox(height: 14),
                          _filterFieldLabel('Due Date Range'),
                          Row(
                            children: [
                              Expanded(
                                child: _dateFilterTile(
                                  context: ctx,
                                  label: 'Due From',
                                  value: draftDueFrom,
                                  onTap: () => pickDueDate(isFrom: true),
                                  onClear: () {
                                    setSheetState(() => draftDueFrom = null);
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _dateFilterTile(
                                  context: ctx,
                                  label: 'Due To',
                                  value: draftDueTo,
                                  onTap: () => pickDueDate(isFrom: false),
                                  onClear: () {
                                    setSheetState(() => draftDueTo = null);
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 46,
                          child: OutlinedButton(
                            onPressed: () {
                              // Page-local reset — do not mutate dashboard period store.
                              final snap = _resolvedPeriod();
                              setSheetState(() {
                                draftZoneId = _isolateFromDashboard
                                    ? widget.initialZoneId
                                    : null;
                                draftClusterId = _isolateFromDashboard
                                    ? widget.initialClusterId
                                    : null;
                                draftStatus = null;
                                draftRole = _isolateFromDashboard
                                    ? widget.initialRole
                                    : null;
                                draftClientType = null;
                                draftDueFrom = snap.$1;
                                draftDueTo = snap.$2;
                              });
                            },
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Color(0xFFE2E8F0)),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(
                              'Reset',
                              style: GoogleFonts.outfit(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF334155),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: SizedBox(
                          height: 46,
                          child: ElevatedButton(
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              final noFilters = draftStatus == null &&
                                  draftZoneId == null &&
                                  draftClusterId == null &&
                                  (!_showRoleFilter || draftRole == null) &&
                                  draftClientType == null &&
                                  draftDueFrom == null &&
                                  draftDueTo == null;
                              if (noFilters && _fromDashboardStatus) {
                                _resetToNormalUi();
                                return;
                              }
                              if (_fromDashboardStatus && draftStatus == null) {
                                setState(() => _fromDashboardStatus = false);
                              }
                              // Local governance dates only — do not write dashboard period.
                              _bloc.add(ApplyActivitiesFilters(
                                siteId: null,
                                zoneId: draftZoneId,
                                clusterId: draftClusterId,
                                status: draftStatus,
                                role: _showRoleFilter ? draftRole : null,
                                clientType: draftClientType,
                                dueFrom: draftDueFrom,
                                dueTo: draftDueTo,
                              ));
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(
                              draftActiveCount > 0
                                  ? 'Apply Filters ($draftActiveCount)'
                                  : 'Apply Filters',
                              style: GoogleFonts.outfit(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildRoleFilterChips(ActivitiesLoaded state) {
    if (HiveStorage.isClusterExecutive) return const SizedBox.shrink();
    final rawRoles = state.activitiesResponse.belowRoles.isNotEmpty
        ? state.activitiesResponse.belowRoles
            .map((r) => RoleOptionModel(role: r.role, label: r.label))
            .toList()
        : state.response.belowRoles;
    final roles = mapGovernanceRoleOptions(
      rawRoles.map((r) => (role: r.role, label: r.label)),
    )
        .map((r) => RoleOptionModel(role: r.role, label: r.label))
        .toList();
    final isAllSelected = state.selectedRole == null ||
        state.selectedRole == 'ALL' ||
        state.selectedRole!.isEmpty;

    final allChips = <_ActivityRoleChipData>[
      _ActivityRoleChipData(label: 'All', role: null, isSelected: isAllSelected),
      ...roles.map((r) => _ActivityRoleChipData(
            label: r.label,
            role: r.role,
            isSelected: state.selectedRole?.toUpperCase() == r.role.toUpperCase(),
          )),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;
        if (availableWidth <= 0) return const SizedBox.shrink();

        // Measure each chip's approximate width including padding & spacing
        final chipWidths = <double>[];
        for (final chip in allChips) {
          final tp = TextPainter(
            text: TextSpan(
              text: chip.label,
              style: GoogleFonts.outfit(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          // 28 padding (14 left + 14 right) + 8 spacing between chips
          chipWidths.add(tp.width + 28 + 8);
        }

        const viewMoreWidth = 115.0; // Room for 'View more (+N)' + icon
        const spacing = 8.0;

        // Calculate how many chips fit in 2 lines
        int visibleCount = allChips.length;
        bool exceedsTwoLines = false;

        double currentLineWidth = 0;
        int currentLine = 1;

        for (int i = 0; i < allChips.length; i++) {
          final w = chipWidths[i];
          if (currentLineWidth + w - spacing <= availableWidth) {
            currentLineWidth += w;
          } else {
            currentLine++;
            if (currentLine > 2) {
              exceedsTwoLines = true;
              break;
            }
            currentLineWidth = w;
          }
        }

        if (exceedsTwoLines && !_isRoleChipsExpanded) {
          // Recalculate leaving room for 'View more' on line 2
          currentLineWidth = 0;
          currentLine = 1;
          visibleCount = 0;

          for (int i = 0; i < allChips.length; i++) {
            final w = chipWidths[i];
            if (currentLine == 1) {
              if (currentLineWidth + w - spacing <= availableWidth) {
                currentLineWidth += w;
                visibleCount++;
              } else {
                currentLine = 2;
                currentLineWidth = w;
                visibleCount++;
              }
            } else if (currentLine == 2) {
              final isLastItem = (i == allChips.length - 1);
              final neededWidth = isLastItem
                  ? (currentLineWidth + w - spacing)
                  : (currentLineWidth + w + viewMoreWidth);

              if (neededWidth <= availableWidth) {
                currentLineWidth += w;
                visibleCount++;
              } else {
                break;
              }
            }
          }
          if (visibleCount == 0 && allChips.isNotEmpty) {
            visibleCount = 1;
          }
        }

        final displayedChips = _isRoleChipsExpanded
            ? allChips
            : allChips.take(visibleCount).toList();

        final hiddenCount = allChips.length - displayedChips.length;

        return Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ...displayedChips.map((c) => _buildRoleChip(
                  label: c.label,
                  isSelected: c.isSelected,
                  onTap: () {
                    if (state.isLoadingDetail) return;
                    if (c.role == null) {
                      _bloc.add(const ChangeActivitiesRoleFilter(null));
                    } else {
                      _bloc.add(ChangeActivitiesRoleFilter(c.isSelected ? null : c.role));
                    }
                  },
                )),
            if (exceedsTwoLines || _isRoleChipsExpanded)
              _buildViewMoreChip(
                isExpanded: _isRoleChipsExpanded,
                hiddenCount: hiddenCount,
                onTap: () {
                  setState(() {
                    _isRoleChipsExpanded = !_isRoleChipsExpanded;
                  });
                },
              ),
          ],
        );
      },
    );
  }

  Widget _buildViewMoreChip({
    required bool isExpanded,
    required int hiddenCount,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xFFEFF6FF),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFBFDBFE)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              isExpanded
                  ? 'Show Less'
                  : (hiddenCount > 0 ? 'View More (+$hiddenCount)' : 'View More'),
              style: GoogleFonts.outfit(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              isExpanded
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: AppColors.primary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRoleChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? AppColors.primary : const Color(0xFFE2E8F0),
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x04000000),
              blurRadius: 2,
              offset: Offset(0, 1),
            ),
          ],
        ),
        child: Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            color: isSelected ? Colors.white : const Color(0xFF475569),
          ),
        ),
      ),
    );
  }

  Widget _buildActivitiesSectionHeader(ActivitiesLoaded state) {
    final count = state.filteredActivities.length;
    return Row(
      children: [
        const Icon(Icons.assignment_outlined, size: 20, color: Color(0xFF334155)),
        const SizedBox(width: 8),
        Text(
          'Activities',
          style: GoogleFonts.outfit(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF0F172A),
          ),
        ),
        const SizedBox(width: 8),
        
      ],
    );
  }

  Widget _buildActivitiesContent(BuildContext context, ActivitiesLoaded state) {
    if (state.isLoadingActivities) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(
              width: 36,
              height: 36,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Loading Activities...',
              style: GoogleFonts.outfit(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF64748B),
              ),
            ),
          ],
        ),
      );
    }

    final activities = state.filteredActivities;

    if (activities.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          children: [
            const Icon(Icons.assignment_outlined, size: 48, color: Color(0xFF94A3B8)),
            const SizedBox(height: 12),
            Text(
              'No Activities Found',
              style: GoogleFonts.outfit(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF334155),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Try Adjusting Your Search Or Filters.',
              style: GoogleFonts.outfit(
                fontSize: 13,
                color: const Color(0xFF64748B),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: activities
          .map((activity) => _buildActivityCard(context, activity, state))
          .toList(),
    );
  }

  Widget _buildActivityCard(BuildContext context, SiteActivityItemModel activity, ActivitiesLoaded state) {
    return InkWell(
      onTap: () => _bloc.add(SelectActivityForDetail(activity.id)),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x04000000),
              blurRadius: 3,
              offset: Offset(0, 1),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Row 1: Status pill & Scheduled date
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildStatusPill(
                  activity.displayStatusKey,
                  activity.displayStatusLabel,
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.calendar_today_outlined, size: 13, color: Color(0xFF64748B)),
                    const SizedBox(width: 4),
                    Text(
                      activity.formattedDate,
                      style: GoogleFonts.outfit(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF334155),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Site name as heading (smaller / less bold)
            Text(
              activity.siteName.isNotEmpty
                  ? activity.siteName
                  : 'Unknown Site',
              style: GoogleFonts.outfit(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF0F172A),
                height: 1.25,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),

            // Metadata chips: Visit title, Role, Frequency, Assigned SPOC, Priority
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _buildMetaBadge(
                  icon: Icons.assignment_outlined,
                  label: activity.title.isNotEmpty
                      ? activity.title
                      : '${activity.roleLabel.isNotEmpty ? activity.roleLabel : "CRRM"} Visit',
                  color: const Color(0xFF1D4ED8),
                  bgColor: const Color(0xFFEFF6FF),
                ),
                if (activity.roleLabel.isNotEmpty || activity.role.isNotEmpty)
                  _buildMetaBadge(
                    icon: Icons.badge_outlined,
                    label: activity.roleLabel.isNotEmpty ? activity.roleLabel : activity.role,
                    color: const Color(0xFF475569),
                    bgColor: const Color(0xFFF1F5F9),
                  ),
                if (activity.frequencyLabel.isNotEmpty)
                  _buildMetaBadge(
                    icon: Icons.repeat_rounded,
                    label: activity.frequencyLabel,
                    color: const Color(0xFF0369A1),
                    bgColor: const Color(0xFFF0F9FF),
                  ),
                if (activity.assignedToName != null && activity.assignedToName!.isNotEmpty)
                  _buildMetaBadge(
                    icon: Icons.person_outline_rounded,
                    label: activity.assignedToName!,
                    color: const Color(0xFF15803D),
                    bgColor: const Color(0xFFF0FDF4),
                  ),
                if (activity.priority.isNotEmpty)
                  _buildMetaBadge(
                    icon: Icons.flag_outlined,
                    label: activity.priority,
                    color: const Color(0xFFB45309),
                    bgColor: const Color(0xFFFFFBEB),
                  ),
              ],
            ),

            const SizedBox(height: 10),
            const Divider(height: 1, color: Color(0xFFF1F5F9)),
            const SizedBox(height: 8),

            // Footer: City + Code badge
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      const Icon(Icons.location_on_outlined, size: 14, color: Color(0xFF94A3B8)),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          activity.siteCity.isNotEmpty ? activity.siteCity : 'NA',
                          style: GoogleFonts.outfit(
                            fontSize: 12,
                            color: const Color(0xFF64748B),
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                if (activity.code.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Text(
                      activity.code,
                      style: GoogleFonts.outfit(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF475569),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusPill(String status, String label) {
    Color bg;
    Color border;
    Color text;
    Color dot;

    final statusUpper = status.toUpperCase();
    final labelLower = label.toLowerCase();
    final isCompleted =
        statusUpper == 'COMPLETED' || labelLower.contains('completed');
    final isOverdue = statusUpper == 'OVERDUE' ||
        statusUpper == 'DUE' ||
        labelLower.contains('overdue') ||
        labelLower == 'due';

    late final String displayLabel;
    if (_summaryStyle) {
      // Governance (Overall / My / Team): API pending → UI "Upcoming".
      if (isCompleted) {
        displayLabel = 'Completed';
        bg = const Color(0xFFF0FDF4);
        border = const Color(0xFFBBF7D0);
        text = const Color(0xFF16A34A);
        dot = const Color(0xFF22C55E);
      } else if (isOverdue) {
        displayLabel = 'Overdue';
        bg = const Color(0xFFFEF2F2);
        border = const Color(0xFFFECACA);
        text = const Color(0xFFDC2626);
        dot = const Color(0xFFEF4444);
      } else {
        displayLabel = 'Upcoming';
        bg = const Color(0xFFFFFDF5);
        border = const Color(0xFFFDE68A);
        text = const Color(0xFFD97706);
        dot = const Color(0xFFF59E0B);
      }
    } else if (isCompleted) {
      displayLabel = label.isNotEmpty ? label : status;
      bg = const Color(0xFFF0FDF4);
      border = const Color(0xFFBBF7D0);
      text = const Color(0xFF16A34A);
      dot = const Color(0xFF22C55E);
    } else if (isOverdue) {
      displayLabel = label.isNotEmpty ? label : status;
      bg = const Color(0xFFFEF2F2);
      border = const Color(0xFFFECACA);
      text = const Color(0xFFDC2626);
      dot = const Color(0xFFEF4444);
    } else if (statusUpper == 'ASSIGNED') {
      displayLabel = label.isNotEmpty ? label : status;
      bg = const Color(0xFFEFF6FF);
      border = const Color(0xFFBFDBFE);
      text = const Color(0xFF2563EB);
      dot = const Color(0xFF3B82F6);
    } else {
      displayLabel = label.isNotEmpty ? label : status;
      bg = const Color(0xFFFFFDF5);
      border = const Color(0xFFFDE68A);
      text = const Color(0xFFD97706);
      dot = const Color(0xFFF59E0B);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: dot,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            displayLabel,
            style: GoogleFonts.outfit(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: text,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetaBadge({
    required IconData icon,
    required String label,
    required Color color,
    required Color bgColor,
  }) {
    // Keep long titles (e.g. "Training · …") inside the card width.
    final maxBadgeWidth = MediaQuery.sizeOf(context).width - 56;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxBadgeWidth),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.outfit(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPaginationBar(ActivitiesLoaded state) {
    if (state.isLoadingActivities) return const SizedBox.shrink();
    final res = state.activitiesResponse;
    if (res.total <= 0) return const SizedBox.shrink();

    final start = res.total == 0 ? 0 : res.offset + 1;
    final end = (res.offset + res.limit).clamp(0, res.total);
    final hasPrev = res.offset > 0;
    final hasNext = end < res.total;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              // Same for Overall / My / Team — range + API total.
              'Showing $start–$end Of ${res.total}',
              style: GoogleFonts.outfit(
                fontSize: 12.5,
                color: const Color(0xFF64748B),
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (res.total > res.limit)
            Row(
              children: [
                OutlinedButton(
                  onPressed: hasPrev
                      ? () {
                          final prevOffset =
                              (res.offset - res.limit).clamp(0, res.total);
                          _bloc.add(LoadActivitiesPage(
                            offset: prevOffset,
                            limit: res.limit,
                          ));
                        }
                      : null,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    side: const BorderSide(color: Color(0xFFCBD5E1)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: Text(
                    'Previous',
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: hasNext
                      ? () {
                          _bloc.add(LoadActivitiesPage(
                            offset: res.offset + res.limit,
                            limit: res.limit,
                          ));
                        }
                      : null,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    side: const BorderSide(color: Color(0xFFCBD5E1)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: Text(
                    'Next',
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildSitesSectionHeader(ActivitiesLoaded state) {
    return Row(
      children: [
        const Icon(Icons.apartment_outlined, size: 20, color: Color(0xFF334155)),
        const SizedBox(width: 8),
        Text(
          'Sites',
          style: GoogleFonts.outfit(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF0F172A),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xFFEFF6FF),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '${state.filteredSites.length}',
            style: GoogleFonts.outfit(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSitesList(ActivitiesLoaded state) {
    if (state.isLoadingDetail) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(
              width: 36,
              height: 36,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Loading Activities...',
              style: GoogleFonts.outfit(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF64748B),
              ),
            ),
          ],
        ),
      );
    }

    final sites = state.filteredSites;

    if (sites.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          children: [
            const Icon(Icons.search_off_rounded, size: 48, color: Color(0xFF94A3B8)),
            const SizedBox(height: 12),
            Text(
              'No Sites Found',
              style: GoogleFonts.outfit(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF334155),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Try Adjusting Your Search Or Filters.',
              style: GoogleFonts.outfit(
                fontSize: 13,
                color: const Color(0xFF64748B),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: sites.map((site) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _buildSiteCard(site),
        );
      }).toList(),
    );
  }

  Widget _buildSiteCard(ActivitySiteItemModel site) {
    final percent = site.completionPercent;

    Color badgeBg;
    Color badgeBorder;
    Color badgeText;

    if (percent == 100) {
      badgeBg = const Color(0xFFF0FDF4);
      badgeBorder = const Color(0xFFBBF7D0);
      badgeText = const Color(0xFF16A34A);
    } else if (percent >= 50) {
      badgeBg = const Color(0xFFFFFBEB);
      badgeBorder = const Color(0xFFFDE68A);
      badgeText = const Color(0xFFD97706);
    } else {
      badgeBg = const Color(0xFFFEF2F2);
      badgeBorder = const Color(0xFFFECACA);
      badgeText = const Color(0xFFDC2626);
    }

    return LayoutBuilder(
      builder: (ctx, constraints) {
        final screenWidth = MediaQuery.sizeOf(ctx).width;
        final isNarrow = constraints.maxWidth < 768 || screenWidth < 768;

        final siteInfo = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              site.siteName,
              style: GoogleFonts.outfit(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              site.subtitleDisplay,
              style: GoogleFonts.outfit(
                fontSize: 12,
                color: const Color(0xFF64748B),
              ),
            ),
          ],
        );

        final percentPill = Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: badgeBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: badgeBorder),
          ),
          child: Text(
            '$percent%',
            style: GoogleFonts.outfit(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: badgeText,
            ),
          ),
        );

        Widget metricsRow;
        if (isNarrow) {
          metricsRow = Row(
            children: [
              percentPill,
              const SizedBox(width: 10),
              Expanded(
                child: _buildMiniMetric(
                  label: 'Total',
                  value: '${site.total}',
                  color: const Color(0xFF0F172A),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildMiniMetric(
                  label: 'Completed',
                  value: '${site.completed}',
                  color: const Color(0xFF16A34A),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildMiniMetric(
                  label: 'Pending',
                  value: '${site.pending}',
                  color: const Color(0xFFD97706),
                ),
              ),
            ],
          );
        } else {
          metricsRow = Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              percentPill,
              const SizedBox(width: 14),
              _buildMiniMetric(
                label: 'Total',
                value: '${site.total}',
                color: const Color(0xFF0F172A),
                fixedWidth: 70,
              ),
              const SizedBox(width: 10),
              _buildMiniMetric(
                label: 'Completed',
                value: '${site.completed}',
                color: const Color(0xFF16A34A),
                fixedWidth: 75,
              ),
              const SizedBox(width: 10),
              _buildMiniMetric(
                label: 'Pending',
                value: '${site.pending}',
                color: const Color(0xFFD97706),
                fixedWidth: 65,
              ),
            ],
          );
        }

        return InkWell(
          onTap: () {
            _bloc.add(SelectSiteForActivities(site));
          },
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: EdgeInsets.all(isNarrow ? 12 : 16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x04000000),
                  blurRadius: 3,
                  offset: Offset(0, 1),
                ),
              ],
            ),
            child: isNarrow
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      siteInfo,
                      const SizedBox(height: 10),
                      const Divider(height: 1, color: Color(0xFFF1F5F9)),
                      const SizedBox(height: 10),
                      metricsRow,
                    ],
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(child: siteInfo),
                      metricsRow,
                    ],
                  ),
          ),
        );
      },
    );
  }

  Widget _buildMiniMetric({
    required String label,
    required String value,
    required Color color,
    double? fixedWidth,
  }) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 10,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF94A3B8),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: GoogleFonts.outfit(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );

    if (fixedWidth != null) {
      return SizedBox(
        width: fixedWidth,
        child: content,
      );
    }
    return content;
  }
}

class _ActivityRoleChipData {
  final String label;
  final String? role;
  final bool isSelected;

  const _ActivityRoleChipData({
    required this.label,
    required this.role,
    required this.isSelected,
  });
}
