import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/constants/app_assets.dart';
import '../../../../core/services/dashboard_period_store.dart';
import '../../../../core/services/meta_service.dart';
import '../../../../core/storage/hive_storage.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/logout_helper.dart';
import '../../../../core/widgets/state_avatar.dart';
import '../../../../core/widgets/app_shimmer.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../../../core/widgets/app_top_header.dart';
import '../../../activities/presentation/pages/activities_page.dart';
import '../../../activities/presentation/pages/activity_execution_page.dart';
import '../../../activities/presentation/pages/checklist_report_page.dart';
import '../../../activities/presentation/pages/mmr_mis_page.dart';
import '../../../activities/presentation/pages/rr_page.dart';
import '../../../attendance/presentation/pages/attendance_page.dart';
import '../../../governance_matrix/presentation/pages/governance_matrix_page.dart';
import '../../../issues/presentation/pages/issues_page.dart';
import '../../../reports/presentation/pages/reports_page.dart';
import '../../../role_access/presentation/pages/role_access_page.dart';
import '../../../sites/presentation/pages/all_sites_page.dart';
import '../../../sites/presentation/pages/renewal_sites_page.dart';
import '../../../sites/presentation/pages/site_detail_page.dart';
import '../../../sites/presentation/pages/transition_sites_page.dart';
import '../../../sites/presentation/pages/transition_site_detail_page.dart';
import '../../../sites/services/site_stats_sync.dart';
import '../../data/datasources/dashboard_remote_datasource.dart';
import '../../data/models/dashboard_model.dart';
import '../bloc/dashboard_bloc.dart';
import '../bloc/dashboard_event.dart';
import '../bloc/dashboard_state.dart';
import 'placeholder_page_view.dart';
import 'upcoming_activities_page.dart';
import '../../../tracking/presentation/widgets/dashboard_tracking_header.dart';
import '../../../notifications/presentation/pages/notifications_page.dart';
import '../../../mom/presentation/pages/mom_page.dart';
import '../../../training/presentation/pages/ld_training_moms_page.dart';

// ─── colour helpers ───────────────────────────────────────────────────────────
const _kBlue = Color(0xFF1A73E8);
const _kGreen = Color(0xFF22C55E);
const _kSlate = Color(0xFF64748B);
const _kBorder = Color(0xFFE8EDF2);
const _kBg = Colors.white;

// ─────────────────────────────────────────────────────────────────────────────
// Entry widget
// ─────────────────────────────────────────────────────────────────────────────

class DashboardPage extends StatelessWidget {
  final DashboardBloc? bloc;
  const DashboardPage({super.key, this.bloc});

  @visibleForTesting
  static Widget testableStatGrid({required DashboardModel data}) =>
      _StatGrid(data: data);

  @override
  Widget build(BuildContext context) {
    if (bloc != null) {
      return BlocProvider.value(
        value: bloc!,
        child: const _DashboardView(),
      );
    }
    return BlocProvider(
      create: (_) =>
          DashboardBloc(dataSource: DashboardRemoteDataSourceImpl())
            ..add(const LoadDashboard()),
      child: const _DashboardView(),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Scaffold (No AppBar - Custom Left-Aligned Header)
// ─────────────────────────────────────────────────────────────────────────────

class _DashboardView extends StatefulWidget {
  const _DashboardView();

  @override
  State<_DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends State<_DashboardView> {
  int _lastStatsTick = SiteStatsSync.tick.value;

  @override
  void initState() {
    super.initState();
    SiteStatsSync.tick.addListener(_onSiteStatsChanged);
  }

  @override
  void dispose() {
    SiteStatsSync.tick.removeListener(_onSiteStatsChanged);
    super.dispose();
  }

  void _onSiteStatsChanged() {
    if (!mounted) return;
    if (_lastStatsTick == SiteStatsSync.tick.value) return;
    _lastStatsTick = SiteStatsSync.tick.value;
    final state = context.read<DashboardBloc>().state;
    String? zoneId;
    String? clusterId;
    String? role;
    String? dueFrom;
    String? dueTo;
    if (state is DashboardLoaded) {
      zoneId = state.selectedZoneId;
      clusterId = state.selectedClusterId;
      role = state.selectedRole;
      dueFrom = state.selectedDueFrom;
      dueTo = state.selectedDueTo;
    } else if (state is DashboardLoading) {
      zoneId = state.selectedZoneId;
      clusterId = state.selectedClusterId;
      role = state.selectedRole;
      dueFrom = state.selectedDueFrom;
      dueTo = state.selectedDueTo;
    }
    final overall = (dueFrom == null || dueFrom.isEmpty) &&
        (dueTo == null || dueTo.isEmpty);
    context.read<DashboardBloc>().add(LoadDashboard(
          zoneId: zoneId,
          clusterId: clusterId,
          role: role,
          dueFrom: dueFrom,
          dueTo: dueTo,
          noDateFilter: overall,
        ));
  }

  @override
  Widget build(BuildContext context) {
    final initials = _initials(
      HiveStorage.userName ?? 'PropCare Administrator',
    );

    return Scaffold(
      backgroundColor: _kBg,
      body: SafeArea(
        child: Column(
          children: [
            _CustomHeader(initials: initials),
            Expanded(
              child: BlocBuilder<DashboardBloc, DashboardState>(
                builder: (context, state) {
                  if (state is DashboardLoading) {
                    if (state.previousData != null) {
                      return _Body(
                        data: state.previousData!,
                        selectedZoneId: state.selectedZoneId,
                        selectedClusterId: state.selectedClusterId,
                        selectedRole: state.selectedRole,
                        selectedDueFrom: state.selectedDueFrom,
                        selectedDueTo: state.selectedDueTo,
                        isFiltering: true,
                      );
                    }
                    return const ShimmerDashboardLoading();
                  }
                  if (state is DashboardInitial) {
                    return const ShimmerDashboardLoading();
                  }
                  if (state is DashboardError) {
                    final isRestricted = state.message.toLowerCase().contains('403') ||
                        state.message.toLowerCase().contains('forbidden');
                    return _Body(
                      data: DashboardModel.empty,
                      categoryError: state.message,
                      isOverviewRestricted: isRestricted,
                      isFiltering: false,
                    );
                  }
                  if (state is DashboardLoaded) {
                    return _Body(
                      data: state.data,
                      selectedZoneId: state.selectedZoneId,
                      selectedClusterId: state.selectedClusterId,
                      selectedRole: state.selectedRole,
                      selectedDueFrom: state.selectedDueFrom,
                      selectedDueTo: state.selectedDueTo,
                      categoryError: state.categoryError,
                      isOverviewRestricted: state.isOverviewRestricted,
                      isFiltering: false,
                    );
                  }
                  return const SizedBox.shrink();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length >= 2 && parts[0].isNotEmpty && parts[1].isNotEmpty) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    if (name.isNotEmpty) {
      return name.substring(0, math.min(2, name.length)).toUpperCase();
    }
    return 'PA';
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Custom Header (Logo at Left + Notification Bell + Profile Pill with Dropdown)
// ─────────────────────────────────────────────────────────────────────────────

class _CustomHeader extends StatelessWidget {
  final String initials;

  const _CustomHeader({required this.initials});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: _kBg,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(
        children: [
          // Logo strictly aligned at left
          Image.asset(
            AppAssets.appIconLight,
            height: 38,
            fit: BoxFit.contain,
          ),
          const Spacer(),
          const NotificationBellButton(),
          const SizedBox(width: 6),
          // Profile Pill with Popup Menu
          _ProfileDropdownPill(initials: initials),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Profile Dropdown Pill with "View Profile" & "Log Out" Dialog
// ─────────────────────────────────────────────────────────────────────────────

class _ProfileDropdownPill extends StatelessWidget {
  final String initials;

  const _ProfileDropdownPill({required this.initials});

  @override
  Widget build(BuildContext context) {
    final userName = HiveStorage.userName ?? 'PropCare Administrator';
    final userEmail = HiveStorage.userEmail ?? 'admin@casagrandepropcare.com';
    final userRole = HiveStorage.displayRole;

    return PopupMenuButton<String>(
      tooltip: 'Account Menu',
      offset: const Offset(0, 48),
      elevation: 4,
      shadowColor: Colors.black.withValues(alpha: 0.12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      onSelected: (value) {
        if (value == 'profile') {
          _showProfileBottomSheet(
            context,
            userName,
            userEmail,
            userRole,
            initials,
          );
        } else if (value == 'logout') {
          _showLogoutDialog(context);
        }
      },
      itemBuilder: (context) => [
        // Header account info tile
        PopupMenuItem<String>(
          enabled: false,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: _kBlue.withValues(alpha: 0.12),
                child: Text(
                  initials,
                  style: GoogleFonts.outfit(
                    color: _kBlue,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      userName,
                      style: GoogleFonts.outfit(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.secondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      userEmail,
                      style: GoogleFonts.outfit(fontSize: 11, color: _kSlate),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        // Clean subtle separator
        const PopupMenuItem<String>(
          enabled: false,
          height: 1,
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
        ),
        // View Profile option
        PopupMenuItem<String>(
          value: 'profile',
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: _kBlue.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.person_outline_rounded,
                  color: _kBlue,
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'View Profile',
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.secondary,
                ),
              ),
            ],
          ),
        ),
        // Log Out option
        PopupMenuItem<String>(
          value: 'logout',
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: const BoxDecoration(
                  color: Color(0xFFFFF1F2),
                  borderRadius: BorderRadius.all(Radius.circular(8)),
                ),
                child: const Icon(
                  Icons.logout_rounded,
                  color: Color(0xFFEF4444),
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Log Out',
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFEF4444),
                ),
              ),
            ],
          ),
        ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: _kBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 14,
              backgroundColor: _kBlue,
              child: Text(
                initials,
                style: GoogleFonts.outfit(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                ),
              ),
            ),
            const SizedBox(width: 6),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: _kSlate,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }

  void _showProfileBottomSheet(
    BuildContext context,
    String name,
    String email,
    String role,
    String initials,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final screenHeight = MediaQuery.of(ctx).size.height;
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          constraints: BoxConstraints(
            maxHeight: screenHeight * 0.85,
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Drag handle
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2E8F0),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 14),
                  // Avatar
                  CircleAvatar(
                    radius: 36,
                    backgroundColor: _kBlue.withValues(alpha: 0.12),
                    child: Text(
                      initials,
                      style: GoogleFonts.outfit(
                        color: _kBlue,
                        fontWeight: FontWeight.w800,
                        fontSize: 24,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    name,
                    style: GoogleFonts.outfit(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppColors.secondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFBFDBFE)),
                    ),
                    child: Text(
                      (role.toUpperCase() == 'CRRM' ||
                              role.toUpperCase().contains('ADMIN'))
                          ? 'CRRM / Super Admin'
                          : role,
                      style: GoogleFonts.outfit(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _kBlue,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Divider(color: Color(0xFFE2E8F0)),
                  const SizedBox(height: 8),
                  // Details rows
                  _ProfileInfoTile(
                    icon: Icons.email_outlined,
                    label: 'Email Address',
                    value: email,
                  ),
                  _ProfileInfoTile(
                    icon: Icons.shield_outlined,
                    label: 'Account Role',
                    value:
                        (role.toUpperCase() == 'CRRM' ||
                            role.toUpperCase().contains('ADMIN'))
                        ? 'CRRM / Super Admin'
                        : role,
                  ),
                  const _ProfileInfoTile(
                    icon: Icons.business_outlined,
                    label: 'Organization',
                    value: 'Casa Grande PropCare',
                  ),
                  _ProfileInfoTile(
                    icon: Icons.verified_user_outlined,
                    label: 'Account Status',
                    value: 'Active',
                    valueColor: _kGreen,
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        side: const BorderSide(color: Color(0xFFE2E8F0)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        'Close',
                        style: GoogleFonts.outfit(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: _kSlate,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _showLogoutDialog(BuildContext context) {
    LogoutHelper.showLogoutDialog(context);
  }
}

class _ProfileInfoTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;

  const _ProfileInfoTile({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: _kSlate),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: GoogleFonts.outfit(
                  fontSize: 11,
                  color: const Color(0xFF94A3B8),
                  fontWeight: FontWeight.w500,
                ),
              ),
              Text(
                value,
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: valueColor ?? AppColors.secondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Scrollable body
// ─────────────────────────────────────────────────────────────────────────────

class _Body extends StatefulWidget {
  final DashboardModel data;
  final String? selectedZoneId;
  final String? selectedClusterId;
  final String? selectedRole;
  final String? selectedDueFrom;
  final String? selectedDueTo;
  final bool isFiltering;
  final String? categoryError;
  final bool isOverviewRestricted;

  const _Body({
    required this.data,
    this.selectedZoneId,
    this.selectedClusterId,
    this.selectedRole,
    this.selectedDueFrom,
    this.selectedDueTo,
    this.isFiltering = false,
    this.categoryError,
    this.isOverviewRestricted = false,
  });

  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  late final PageController _pageController;
  final ScrollController _scrollController = ScrollController();
  late int _activeToggle; // 0: Governance Overview, 1: Quick Actions
  final ValueNotifier<double> _scrollOffset = ValueNotifier<double>(0.0);

  /// How far the page must scroll before the welcome card is fully collapsed.
  static const double _maxWelcomeCollapseOffset = 180.0;

  @override
  void initState() {
    super.initState();
    _activeToggle = widget.isOverviewRestricted ? 1 : 0;
    _pageController = PageController(initialPage: _activeToggle);
    HiveStorage.ldAccessNotifier.addListener(_onLdAccessChanged);
  }

  void _onLdAccessChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant _Body oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isFiltering && widget.isFiltering) {
      _scrollToTop();
    }
  }

  @override
  void dispose() {
    HiveStorage.ldAccessNotifier.removeListener(_onLdAccessChanged);
    _pageController.dispose();
    _scrollController.dispose();
    _scrollOffset.dispose();
    super.dispose();
  }

  void _scrollToTop() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
    _scrollOffset.value = 0.0;
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    final clamped =
        notification.metrics.pixels.clamp(0.0, _maxWelcomeCollapseOffset);
    if (_scrollOffset.value != clamped) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scrollOffset.value != clamped) {
          _scrollOffset.value = clamped;
        }
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final isTabletOrDesktop = media.size.shortestSide >= 700 || media.size.width >= 900;

    final data = widget.data;

    return Column(
      children: [
        // Welcome card collapses as content scrolls; tabs move up to fill the space.
        ValueListenableBuilder<double>(
          valueListenable: _scrollOffset,
          builder: (context, offset, child) {
            final progress =
                (offset / _maxWelcomeCollapseOffset).clamp(0.0, 1.0);
            // Keep a tiny factor so DashboardTrackingHeader stays mounted when
            // fully collapsed. Returning SizedBox.shrink() disposed it and
            // remounted with a loading Clock In CTA + tracking/mine refetch.
            final heightFactor = (1.0 - progress).clamp(0.001, 1.0);
            return IgnorePointer(
              ignoring: heightFactor < 0.2,
              child: ClipRect(
                child: Align(
                  alignment: Alignment.topCenter,
                  heightFactor: heightFactor,
                  child: Opacity(
                    opacity: heightFactor <= 0.01
                        ? 0.0
                        : heightFactor.clamp(0.0, 1.0),
                    child: child,
                  ),
                ),
              ),
            );
          },
          child: const Padding(
            padding: EdgeInsets.fromLTRB(16, 2, 16, 6),
            child: DashboardTrackingHeader(),
          ),
        ),

        if (isTabletOrDesktop)
          // On tablets, no need for quick actions because all items are in the sidebar drawer
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScrollNotification,
              child: _buildGovernanceOverviewPage(data),
            ),
          )
        else ...[
          // Toggle Bar (Capsule design matching new Dashboard layout)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: _DashboardToggleBar(
              selectedIndex: _activeToggle,
              onSelect: (idx) {
                setState(() => _activeToggle = idx);
                _pageController.animateToPage(
                  idx,
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeInOutCubic,
                );
              },
            ),
          ),

          // PageView: Page 0 = Governance Overview, Page 1 = Quick Actions
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScrollNotification,
              child: PageView(
                controller: _pageController,
                physics: const BouncingScrollPhysics(),
                onPageChanged: (idx) {
                  setState(() => _activeToggle = idx);
                },
                children: [
                  // Page 0: Governance Overview
                  _buildGovernanceOverviewPage(data),

                  // Page 1: Quick Actions
                  _buildQuickActionsPage(data),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  bool _isMachineTechnicianScope(DashboardModel data) {
    final selected = widget.selectedRole
        ?.split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (selected != null && selected.isNotEmpty) {
      return selected.every(HiveStorage.isMachineTechnicianRole);
    }
    final apiRole = data.overview.selectedRole.trim();
    if (apiRole.isNotEmpty && apiRole.toUpperCase() != 'OVERALL') {
      return HiveStorage.isMachineTechnicianRole(apiRole);
    }
    return HiveStorage.isMachineTechnician;
  }

  Widget _buildGovernanceOverviewPage(DashboardModel data) {
    final hideRenewalsAndSurveys = _isMachineTechnicianScope(data);
    return LayoutBuilder(
      builder: (context, constraints) {
        // final isWide = constraints.maxWidth >= 720;

        return RefreshIndicator(
          color: _kBlue,
          onRefresh: () async {
            // Flip Check in / Open from GET /attendance/active (not only KPI cards).
            DutyUiSync.requestServerRefresh();
            final overall = (widget.selectedDueFrom == null ||
                    widget.selectedDueFrom!.isEmpty) &&
                (widget.selectedDueTo == null ||
                    widget.selectedDueTo!.isEmpty);
            context.read<DashboardBloc>().add(LoadDashboard(
                  zoneId: widget.selectedZoneId,
                  clusterId: widget.selectedClusterId,
                  role: widget.selectedRole,
                  dueFrom: widget.selectedDueFrom,
                  dueTo: widget.selectedDueTo,
                  noDateFilter: overall,
                ));
          },
          child: ListView(
            controller: _scrollController,
            key: const PageStorageKey('governance_overview_page'),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              // ── Interactive Filters Bar (Zone, Cluster, Role, Period)
              _DashboardFilterBar(
                data: data,
                selectedZoneId: widget.selectedZoneId,
                selectedClusterId: widget.selectedClusterId,
                selectedRole: widget.selectedRole,
                selectedDueFrom: widget.selectedDueFrom,
                selectedDueTo: widget.selectedDueTo,
                onFilterChanged:
                    (zoneId, clusterId, role, [dueFrom, dueTo, noDateFilter = false]) {
                  _scrollToTop();
                  context.read<DashboardBloc>().add(LoadDashboard(
                        zoneId: zoneId,
                        clusterId: clusterId,
                        role: role,
                        dueFrom: dueFrom,
                        dueTo: dueTo,
                        noDateFilter: noDateFilter,
                      ));
                },
              ),
              const SizedBox(height: 14),

              if (widget.isFiltering)
                const _DashboardBelowFilterShimmer()
              else if (widget.isOverviewRestricted) ...[
                _buildOverviewRestrictedCard(context),
              ] else if (widget.categoryError != null && data.counts.sites == 0) ...[
                _buildCategoryErrorCard(context, widget.categoryError!),
              ] else ...[
                // ── Top 4 Site Stat Cards (Total Sites: 15, Live Sites: 9, Lost Sites: 6, Special Attention: 0)
                _WebTopStatCards(
                  data: data,
                  zoneId: widget.selectedZoneId,
                  clusterId: widget.selectedClusterId,
                ),
                const SizedBox(height: 14),

                if (!hideRenewalsAndSurveys) ...[
                  // ── Due sites bar (Calendar icon + 30d/60d/90d dot stats)
                  _DueSitesBar(renewals: data.renewals),
                  const SizedBox(height: 14),
                ],

                // ── Governance Compliance Donut Card (with % On Track + Breakdown)
                Builder(
                  builder: (context) {
                    final zoneId = widget.selectedZoneId?.trim();
                    final clusterId = widget.selectedClusterId?.trim();
                    final roleCode = widget.selectedRole?.trim();

                    String? zoneLabel;
                    if (zoneId != null && zoneId.isNotEmpty) {
                      zoneLabel = data.workspace.zones
                              .where((z) => z.id == zoneId)
                              .firstOrNull
                              ?.name ??
                          zoneId;
                    }

                    String? clusterLabel;
                    if (clusterId != null && clusterId.isNotEmpty) {
                      clusterLabel = data.workspace.clusters
                              .where((c) => c.id == clusterId)
                              .firstOrNull
                              ?.name ??
                          clusterId;
                    }

                    // Role badge only for a non-default applied role
                    // (hidden on first visit with own role / OVERALL).
                    String? roleLabel;
                    if (roleCode != null && roleCode.isNotEmpty) {
                      final parts = roleCode
                          .split(',')
                          .map((e) => e.trim())
                          .where((e) => e.isNotEmpty);
                      final mine =
                          HiveStorage.userRole?.trim().toUpperCase() ?? '';
                      final active = parts.where((r) {
                        final u = r.toUpperCase();
                        if (u == 'OVERALL' || u == 'ALL') return false;
                        if (u == 'CRRM' ||
                            u == 'SUPER_ADMIN' ||
                            u == 'SUPERADMIN' ||
                            u == 'ADMIN') {
                          return false;
                        }
                        if (mine.isNotEmpty && u == mine) return false;
                        return true;
                      });
                      if (active.isNotEmpty) {
                        final first = active.first;
                        roleLabel = HiveStorage.knownRoles[first.toUpperCase()] ??
                            first;
                      }
                    }

                    return _GovernanceCard(
                      overview: data.overview,
                      selectedRoleLabel: roleLabel,
                      selectedZoneLabel: zoneLabel,
                      selectedClusterLabel: clusterLabel,
                    );
                  },
                ),
                const SizedBox(height: 14),

                if (!hideRenewalsAndSurveys) ...[
                  // ── Surveys Card matching Web design
                  _WebSurveysCard(surveys: data.overview.surveys),
                  const SizedBox(height: 14),
                ],

                // ── Governance Parameters Grid matching Web design
                if (data.overview.governanceParams.isNotEmpty) ...[
                  _WebGovernanceParamsGrid(
                    params: data.overview.governanceParams,
                    dueFrom: widget.selectedDueFrom,
                    dueTo: widget.selectedDueTo,
                    zoneId: widget.selectedZoneId,
                    clusterId: widget.selectedClusterId,
                    role: widget.selectedRole,
                  ),
                  const SizedBox(height: 14),
                ],

                // ── Key Alerts & Upcoming Activities matching Web design
                _WebAlertsAndUpcomingCard(
                  alerts: data.overview.alerts,
                  upcoming: data.overview.upcoming,
                ),
                const SizedBox(height: 14),

                // ── Adaptive Analytics Section (commented out as of now)
                // if (isWide) ...[
                //   Row(
                //     crossAxisAlignment: CrossAxisAlignment.start,
                //     children: [
                //       Expanded(
                //         child: _SitesByZoneCard(
                //           geography: data.geography,
                //           zones: data.workspace.zones,
                //         ),
                //       ),
                //       const SizedBox(width: 14),
                //       Expanded(child: _ZonesCard(zones: data.workspace.zones)),
                //     ],
                //   ),
                //   const SizedBox(height: 14),
                //   _ClustersCard(clusters: data.workspace.clusters),
                //   const SizedBox(height: 14),
                // ] else ...[
                //   // ── Sites By Zone (Teal Progress Bars & View All)
                //   _SitesByZoneCard(
                //     geography: data.geography,
                //     zones: data.workspace.zones,
                //   ),
                //   const SizedBox(height: 14),
                //
                //   // ── Zones table
                //   _ZonesCard(zones: data.workspace.zones),
                //   const SizedBox(height: 14),
                //
                //   // ── Clusters table
                //   _ClustersCard(clusters: data.workspace.clusters),
                //   const SizedBox(height: 14),
                // ],
                const SizedBox(height: 10),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildQuickActionsPage(DashboardModel data) {
    return RefreshIndicator(
      color: _kBlue,
      onRefresh: () async {
        DutyUiSync.requestServerRefresh();
        context.read<DashboardBloc>().add(const LoadDashboard());
      },
      child: ListView(
        key: const PageStorageKey('quick_actions_page'),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: const [_QuickActionsGridView()],
      ),
    );
  }

  Widget _buildOverviewRestrictedCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFFFEE2E2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.shield_outlined,
                  color: Color(0xFFEF4444),
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Governance Analytics Restricted',
                      style: GoogleFonts.outfit(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Executive overview view is not permitted for your account role',
                      style: GoogleFonts.outfit(
                        fontSize: 12,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Your account does not have permission to view executive analytics. You can still manage all your assigned activities, attendance, and sites below:',
            style: GoogleFonts.outfit(
              fontSize: 13,
              color: const Color(0xFF334155),
              height: 1.45,
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: () {
                  setState(() => _activeToggle = 1);
                  _pageController.animateToPage(
                    1,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeInOut,
                  );
                },
                icon: const Icon(Icons.bolt_rounded, size: 16),
                label: const Text('View Quick Actions'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _kBlue,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              // Governance + Attendance are bottom-nav only — not duplicated here.
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryErrorCard(BuildContext context, String error) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFED7AA)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF7ED),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.cloud_off_rounded,
                  color: Color(0xFFEA580C),
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Unable to Load Governance Analytics',
                      style: GoogleFonts.outfit(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Temporary server issue loading this category',
                      style: GoogleFonts.outfit(
                        fontSize: 12,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'We could not load the governance overview charts from the server. Your other categories, quick actions, and assigned visits are still available.',
            style: GoogleFonts.outfit(
              fontSize: 13,
              color: const Color(0xFF475569),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              ElevatedButton.icon(
                onPressed: () {
                  final overall = (widget.selectedDueFrom == null ||
                          widget.selectedDueFrom!.isEmpty) &&
                      (widget.selectedDueTo == null ||
                          widget.selectedDueTo!.isEmpty);
                  context.read<DashboardBloc>().add(LoadDashboard(
                        zoneId: widget.selectedZoneId,
                        clusterId: widget.selectedClusterId,
                        role: widget.selectedRole,
                        dueFrom: widget.selectedDueFrom,
                        dueTo: widget.selectedDueTo,
                        noDateFilter: overall,
                      ));
                },
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Retry Overview'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _kBlue,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () {
                  setState(() => _activeToggle = 1);
                  _pageController.animateToPage(
                    1,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeInOut,
                  );
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF0F172A),
                  side: const BorderSide(color: Color(0xFFCBD5E1)),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text('Go to Quick Actions'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Dashboard Toggle Bar (Capsule Pill Segmented Design from Image 2)
// ─────────────────────────────────────────────────────────────────────────────

class _DashboardToggleBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  const _DashboardToggleBar({
    required this.selectedIndex,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9), // Light grey capsule background
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          // Governance Overview Tab
          Expanded(
            child: _ToggleTabItem(
              title: 'Governance Overview',
              icon: Icons.shield_outlined,
              isSelected: selectedIndex == 0,
              onTap: () => onSelect(0),
            ),
          ),
          // Quick Actions Tab
          Expanded(
            child: _ToggleTabItem(
              title: 'Quick Actions',
              icon: Icons.bolt_rounded,
              isSelected: selectedIndex == 1,
              onTap: () => onSelect(1),
            ),
          ),
        ],
      ),
    );
  }
}

class _ToggleTabItem extends StatelessWidget {
  final String title;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _ToggleTabItem({
    required this.title,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
        height: 40,
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(22),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 4,
                    offset: const Offset(0, 1.5),
                  ),
                ]
              : null,
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 17,
                  color: isSelected
                      ? const Color(0xFF0F172A)
                      : const Color(0xFF64748B),
                ),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    title,
                    style: GoogleFonts.outfit(
                      fontSize: 13,
                      fontWeight: isSelected
                          ? FontWeight.w700
                          : FontWeight.w600,
                      color: isSelected
                          ? const Color(0xFF0F172A)
                          : const Color(0xFF64748B),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            if (isSelected)
              Positioned(
                bottom: 0,
                child: Container(
                  height: 3,
                  width: 64,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Quick Actions Grid (Shown when Quick Actions pill is active)
// ─────────────────────────────────────────────────────────────────────────────

typedef QuickActionsGridView = _QuickActionsGridView;

class _QuickActionsGridView extends StatelessWidget {
  const _QuickActionsGridView();

  static const _mmrItem = (
    title: 'MMR / MIS',
    subtitle: 'Monthly review & MIS preparation governance',
    icon: Icons.fact_check_outlined,
    iconColor: Color(0xFF2563EB),
    bgColor: Color(0xFFEFF6FF),
  );

  static const _rrItem = (
    title: 'R&R',
    subtitle: 'Recognition and reward governance visits',
    icon: Icons.workspace_premium_outlined,
    iconColor: Color(0xFF2563EB),
    bgColor: Color(0xFFEFF6FF),
  );

  @override
  Widget build(BuildContext context) {
    final isLd = HiveStorage.isLdRole;
    final isClusterLead = HiveStorage.isClusterLead;
    final isSuperAdmin = HiveStorage.isSuperAdminOrCoo;

    // Prefer dashboard API for MMR; R&R is role-gated only:
    //   MMR → CRRM / COO / Cluster Lead
    //   R&R → CRRM / COO / CEO / Zonal Head (EHS excluded; Zonal Head edits)
    final dash = context.watch<DashboardBloc>().state;
    final params = switch (dash) {
      DashboardLoaded(:final data) => data.overview.governanceParams,
      DashboardLoading(:final previousData) =>
        previousData?.overview.governanceParams ?? const <GovernanceParamModel>[],
      _ => const <GovernanceParamModel>[],
    };
    final apiHasMmr = params.any(_WebGovernanceParamsGrid._isMmrParam);
    final showMmr = apiHasMmr || HiveStorage.canAccessMmrMis;
    final showRr = HiveStorage.canAccessRr;

    // Role-based Quick Actions:
    // 1. L&D Team: Training, Role & Access, Issues.
    // 2. Cluster Lead: MMR / MIS, Issues, Checklist Report.
    // 3. CRRM / Super Admin / COO: MMR / MIS, R&R, Issues, Governance Matrix, Checklist Report.
    // 4. Others (HR, Operations, EHS, Zonal Head, etc.): Issues, R&R (role), Checklist Report.
    // (Note: Reports is provided by default in the bottom nav & sidebar).
    final List<
      ({
        String title,
        String subtitle,
        IconData icon,
        Color iconColor,
        Color bgColor,
      })
    >
    items;

    if (isLd) {
      items = [
        (
          title: 'Reports',
          subtitle: 'Governance visits, metrics & performance exports',
          icon: Icons.bar_chart_rounded,
          iconColor: const Color(0xFF059669),
          bgColor: const Color(0xFFECFDF5),
        ),
        (
          title: 'Issues',
          subtitle: 'Site incidents, complaints & escalations',
          icon: Icons.warning_amber_rounded,
          iconColor: const Color(0xFFEF4444),
          bgColor: const Color(0xFFFEF2F2),
        ),
        if (HiveStorage.ldTrainingAccess)
          (
            title: 'Training',
            subtitle: 'Training modules, sessions & certifications',
            icon: Icons.school_outlined,
            iconColor: const Color(0xFF2563EB),
            bgColor: const Color(0xFFEFF6FF),
          ),
        (
          title: 'Role & Access',
          subtitle: 'User roles, permissions & site scope',
          icon: Icons.badge_outlined,
          iconColor: const Color(0xFF7C3AED),
          bgColor: const Color(0xFFF5F3FF),
        ),
        if (showMmr) _mmrItem,
        if (showRr) _rrItem,
      ];
    } else if (isClusterLead) {
      items = [
        (
          title: 'Reports',
          subtitle: 'Governance visits, metrics & performance exports',
          icon: Icons.bar_chart_rounded,
          iconColor: const Color(0xFF059669),
          bgColor: const Color(0xFFECFDF5),
        ),
        (
          title: 'Checklist Report',
          subtitle: 'Update walkaround pending lines to completed',
          icon: Icons.assignment_turned_in_outlined,
          iconColor: const Color(0xFF2563EB),
          bgColor: const Color(0xFFEFF6FF),
        ),
        if (showMmr) _mmrItem,
        if (showRr) _rrItem,
        (
          title: 'Issues',
          subtitle: 'Site incidents, complaints & escalations',
          icon: Icons.warning_amber_rounded,
          iconColor: const Color(0xFFEF4444),
          bgColor: const Color(0xFFFEF2F2),
        ),
      ];
    } else if (isSuperAdmin) {
      items = [
        (
          title: 'Reports',
          subtitle: 'Governance visits, metrics & performance exports',
          icon: Icons.bar_chart_rounded,
          iconColor: const Color(0xFF059669),
          bgColor: const Color(0xFFECFDF5),
        ),
        (
          title: 'Checklist Report',
          subtitle: 'Update walkaround pending lines to completed',
          icon: Icons.assignment_turned_in_outlined,
          iconColor: const Color(0xFF2563EB),
          bgColor: const Color(0xFFEFF6FF),
        ),
        if (showMmr) _mmrItem,
        if (showRr) _rrItem,
        (
          title: 'Issues',
          subtitle: 'Site incidents, complaints & escalations',
          icon: Icons.warning_amber_rounded,
          iconColor: const Color(0xFFEF4444),
          bgColor: const Color(0xFFFEF2F2),
        ),
        (
          title: 'Governance Matrix',
          subtitle: 'Compliance matrix, standards & audit rules',
          icon: Icons.grid_view_rounded,
          iconColor: const Color(0xFF7C3AED),
          bgColor: const Color(0xFFF5F3FF),
        ),
      ];
    } else {
      // Others (HR, Operations, EHS, Zonal Head, etc.)
      // Governance + Attendance live in bottom nav only — omit from Quick Actions.
      items = [
        (
          title: 'Reports',
          subtitle: 'Governance visits, metrics & performance exports',
          icon: Icons.bar_chart_rounded,
          iconColor: const Color(0xFF059669),
          bgColor: const Color(0xFFECFDF5),
        ),
        (
          title: 'Checklist Report',
          subtitle: 'Update walkaround pending lines to completed',
          icon: Icons.assignment_turned_in_outlined,
          iconColor: const Color(0xFF2563EB),
          bgColor: const Color(0xFFEFF6FF),
        ),
        if (showMmr) _mmrItem,
        if (showRr) _rrItem,
        (
          title: 'Issues',
          subtitle: 'Site incidents, complaints & escalations',
          icon: Icons.warning_amber_rounded,
          iconColor: const Color(0xFFEF4444),
          bgColor: const Color(0xFFFEF2F2),
        ),
      ];
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth >= 900
            ? 4
            : (constraints.maxWidth >= 550 ? 3 : 2);
        final aspectRatio = constraints.maxWidth >= 900
            ? 1.5
            : (constraints.maxWidth >= 550 ? 1.45 : 1.38);

        return GridView.builder(
          physics: const NeverScrollableScrollPhysics(),
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: aspectRatio,
          ),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return _QuickActionGridCard(
              title: item.title,
              subtitle: item.subtitle,
              icon: item.icon,
              iconColor: item.iconColor,
              bgColor: item.bgColor,
              onTap: () => _handleQuickActionTap(context, item.title),
            );
          },
        );
      },
    );
  }

  void _handleQuickActionTap(BuildContext context, String title) {
    final dash = context.read<DashboardBloc>().state;
    final String? zoneId = switch (dash) {
      DashboardLoaded(:final selectedZoneId) => selectedZoneId,
      DashboardLoading(:final selectedZoneId) => selectedZoneId,
      _ => null,
    };
    final String? clusterId = switch (dash) {
      DashboardLoaded(:final selectedClusterId) => selectedClusterId,
      DashboardLoading(:final selectedClusterId) => selectedClusterId,
      _ => null,
    };
    final String? dueFrom = switch (dash) {
      DashboardLoaded(:final selectedDueFrom) => selectedDueFrom,
      DashboardLoading(:final selectedDueFrom) => selectedDueFrom,
      _ => null,
    };
    final String? dueTo = switch (dash) {
      DashboardLoaded(:final selectedDueTo) => selectedDueTo,
      DashboardLoading(:final selectedDueTo) => selectedDueTo,
      _ => null,
    };

    if (title == 'My Governance') {
      // My Governance → view=mine (no role). Role only from Site Visit Performance.
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ActivitiesPage(
            isTeam: false,
            showBackButton: true,
            initialZoneId: zoneId,
            initialClusterId: clusterId,
            initialDueFrom: dueFrom,
            initialDueTo: dueTo,
          ),
        ),
      );
      return;
    }

    if (title == 'Attendance') {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const AttendancePage()),
      );
      return;
    }

    if (title == 'All Sites' || title == 'Sites') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => AllSitesPage(
            initialZoneId: zoneId,
            initialClusterId: clusterId,
          ),
        ),
      );
      return;
    }

    if (title == 'Checklist Report') {
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const ChecklistReportPage()));
      return;
    }

    if (title == 'MMR / MIS' || title == 'MMR/MIS') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MmrMisPage(
            initialDueFrom: dueFrom,
            initialDueTo: dueTo,
          ),
        ),
      );
      return;
    }

    if (title == 'R&R' || title == 'RR' || title == 'R & R') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RrPage(
            initialDueFrom: dueFrom,
            initialDueTo: dueTo,
          ),
        ),
      );
      return;
    }

    if (title == 'Training') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const PlaceholderPageView(
            title: 'Training',
            parentTitle: 'Training module is coming soon',
            icon: Icons.school_outlined,
          ),
        ),
      );
      return;
    }

    if (title == 'Role & Access' || title == 'Roles') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const RoleAccessPage(showBackButton: true),
        ),
      );
      return;
    }

    if (title == 'Issues') {
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const IssuesPage()));
      return;
    }

    if (title == 'Governance Matrix') {
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const GovernanceMatrixPage()));
      return;
    }

    if (title == 'Reports' || title == 'Reports & Export') {
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const ReportsPage()));
      return;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                title,
                style: GoogleFonts.outfit(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '$title module is available for Super Admin management.',
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  color: const Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1A73E8),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    'Close',
                    style: GoogleFonts.outfit(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickActionGridCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color iconColor;
  final Color bgColor;
  final VoidCallback onTap;

  const _QuickActionGridCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.iconColor,
    required this.bgColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF1F5F9)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Icon Box (chips removed as requested)
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: iconColor, size: 20),
                ),
                const SizedBox(height: 8),
                // Title
                Text(
                  title,
                  style: GoogleFonts.outfit(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF0F172A),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                // Subtitle
                Text(
                  subtitle,
                  style: GoogleFonts.outfit(
                    fontSize: 10.5,
                    color: const Color(0xFF64748B),
                    height: 1.25,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// White card wrapper with smooth radius 16 & gentle shadow
// ─────────────────────────────────────────────────────────────────────────────

class _WCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const _WCard({required this.child, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF1F5F9)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: child,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Staggered Stat Grid (Professional Lightweight Pastel Design)
// ─────────────────────────────────────────────────────────────────────────────

class _StatGrid extends StatelessWidget {
  final DashboardModel data;
  const _StatGrid({required this.data});

  @override
  Widget build(BuildContext context) {
    final ov = data.overview;

    return Column(
      children: [
        // ── TOP ROW: Overall Sites (Pill) + Live Sites (Compact Card) ──
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              flex: 12,
              child: _OverallSitesCard(
                sitesCount: ov.sites,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const AllSitesPage()),
                  );
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 8,
              child: _LiveSitesCard(
                liveCount: ov.live,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          const AllSitesPage(initialStatus: 'LIVE'),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // ── BOTTOM SECTION: Staggered Layout ──
        // Left Column: Transition Sites (Tall Vertical Card with Dashed Border)
        // Right Column: Users (Top Pill) + [R&R Pending + Survey Count] (Bottom Row)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Transition Sites (Vertical Card)
              Expanded(
                flex: 6,
                child: _TransitionSitesCard(
                  transitionCount: ov.transition,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            const AllSitesPage(initialStatus: 'TRANSITION'),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),

              // Right Group: Users Pill + 2 Mini Cards
              Expanded(
                flex: 14,
                child: Column(
                  children: [
                    // Users Card (Pill)
                    _UsersCard(
                      usersCount: ov.users,
                      onTap: () {
                        // Action/Feedback
                      },
                    ),
                    const SizedBox(height: 10),

                    // Bottom Row: R&R Pending + Survey Count
                    Row(
                      children: [
                        Expanded(
                          child: _PendingCard(
                            pendingCount: 0,
                            onTap: () {
                              // Optional action
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _SurveyCard(
                            surveyCount: 0,
                            onTap: () {
                              // Optional action
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 1. Overall Sites Card (Pill Shape with Colorful Dynamic Sparkline)
// ─────────────────────────────────────────────────────────────────────────────

class _OverallSitesCard extends StatelessWidget {
  final int sitesCount;
  final VoidCallback onTap;

  const _OverallSitesCard({required this.sitesCount, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(26),
      child: Container(
        height: 80,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFE4EBFC), Color(0xFFD6E3FC)],
          ),
          border: Border.all(color: const Color(0xFFC7D8FA), width: 1.0),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF2D5BFF).withValues(alpha: 0.05),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: Stack(
            children: [
              // Vibrant multi-color flowing sparkline chart on right
              const Positioned(
                right: 6,
                bottom: 4,
                width: 78,
                height: 38,
                child: CustomPaint(painter: _SparklinePainter()),
              ),

              // Left circular badge & text
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    // Concentric circle icon
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF2D5BFF).withValues(alpha: 0.12),
                      ),
                      child: Center(
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0xFF2D5BFF),
                          ),
                          child: const Icon(
                            Icons.domain_rounded,
                            color: Colors.white,
                            size: 16,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),

                    // Label & Count
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Overall Sites',
                          style: GoogleFonts.outfit(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1E293B),
                          ),
                        ),
                        Text(
                          '$sitesCount',
                          style: GoogleFonts.outfit(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF0F172A),
                            height: 1.05,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 2. Live Sites Card (Compact Pastel Mint with Verified Badge & No Empty Gaps)
// ─────────────────────────────────────────────────────────────────────────────

class _LiveSitesCard extends StatelessWidget {
  final int liveCount;
  final VoidCallback onTap;

  const _LiveSitesCard({required this.liveCount, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        height: 80,
        decoration: BoxDecoration(
          color: const Color(0xFFE8F6EE),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFFCEEFDB), width: 1.0),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF16A34A).withValues(alpha: 0.04),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Stack(
            children: [
              // Dot matrix background pattern on right
              Positioned(
                top: 0,
                right: 0,
                bottom: 0,
                width: 36,
                child: const CustomPaint(
                  painter: _DotMatrixPainter(
                    color: Color(0x1F16A34A),
                    rows: 4,
                    cols: 3,
                    spacing: 7.5,
                  ),
                ),
              ),

              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 22,
                          height: 22,
                          decoration: const BoxDecoration(
                            color: Color(0xFF15803D),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.verified_rounded,
                            color: Colors.white,
                            size: 13,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Live Sites',
                          style: GoogleFonts.outfit(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1E293B),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text(
                          '$liveCount',
                          style: GoogleFonts.outfit(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF0F172A),
                            height: 1.0,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFC8F0D6),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 5,
                                height: 5,
                                decoration: const BoxDecoration(
                                  color: Color(0xFF16A34A),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 3.5),
                              Text(
                                'Active',
                                style: GoogleFonts.outfit(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF15803D),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 3. Transition Sites Card (Clean Vertical, No Unnecessary Arrow)
// ─────────────────────────────────────────────────────────────────────────────

class _TransitionSitesCard extends StatelessWidget {
  final int transitionCount;
  final VoidCallback onTap;

  const _TransitionSitesCard({
    required this.transitionCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: CustomPaint(
        painter: const _DashedBorderPainter(
          color: Color(0xFFD8B4FE),
          strokeWidth: 1.2,
          radius: 20,
          dashWidth: 4.5,
          dashSpace: 3.5,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFF7F4FD),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                children: [
                  Text(
                    'Transition\nSites',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.outfit(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF1E293B),
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '$transitionCount',
                    style: GoogleFonts.outfit(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF0F172A),
                    ),
                  ),
                ],
              ),
              // Swap icon badge (no arrow button)
              Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(
                  color: Color(0xFFEDE9FE),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.swap_horiz_rounded,
                  color: Color(0xFF7C3AED),
                  size: 20,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 4. Users Card (Clean Background Without Circle Containers, No Arrow)
// ─────────────────────────────────────────────────────────────────────────────

class _UsersCard extends StatelessWidget {
  final int usersCount;
  final VoidCallback onTap;

  const _UsersCard({required this.usersCount, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(26),
      child: Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF2E6),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: const Color(0xFFFFDEC2), width: 1.0),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFEA580C).withValues(alpha: 0.03),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            // Donut chart ring around users icon
            CustomPaint(
              painter: const _DonutRingPainter(),
              child: Container(
                width: 38,
                height: 38,
                padding: const EdgeInsets.all(4),
                child: Container(
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.groups_rounded,
                    color: Color(0xFF334155),
                    size: 17,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),

            // Label & Value
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Users',
                  style: GoogleFonts.outfit(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF1E293B),
                  ),
                ),
                Text(
                  '$usersCount',
                  style: GoogleFonts.outfit(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF0F172A),
                    height: 1.05,
                  ),
                ),
              ],
            ),
            const Spacer(),

            // Active Now badge (clean, without arrow)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
              decoration: BoxDecoration(
                color: const Color(0xFFFFE6D1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 5,
                    height: 5,
                    decoration: const BoxDecoration(
                      color: Color(0xFF16A34A),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Active Now',
                    style: GoogleFonts.outfit(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF7C2D12),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 5. R&R Pending Card
// ─────────────────────────────────────────────────────────────────────────────

class _PendingCard extends StatelessWidget {
  final int pendingCount;
  final VoidCallback onTap;

  const _PendingCard({required this.pendingCount, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        height: 74,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF9C3),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFFDE68A), width: 1.0),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFD97706).withValues(alpha: 0.03),
              blurRadius: 5,
              offset: const Offset(0, 1.5),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Top row: Label + Sync icon
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'R&R Pending',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.outfit(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF1E293B),
                    ),
                  ),
                ),
                Container(
                  width: 17,
                  height: 17,
                  decoration: const BoxDecoration(
                    color: Color(0xFFFDE68A),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.sync_rounded,
                    color: Color(0xFFB45309),
                    size: 11,
                  ),
                ),
              ],
            ),

            // Bottom row: Hourglass badge + count
            Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: const BoxDecoration(
                    color: Color(0xFFFDE68A),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.hourglass_top_rounded,
                    color: Color(0xFFB45309),
                    size: 15,
                  ),
                ),
                const SizedBox(width: 7),
                Text(
                  '$pendingCount',
                  style: GoogleFonts.outfit(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF78350F),
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 6. Survey Count Card (Fixed clipping issue, No right arrow)
// ─────────────────────────────────────────────────────────────────────────────

class _SurveyCard extends StatelessWidget {
  final int surveyCount;
  final VoidCallback onTap;

  const _SurveyCard({required this.surveyCount, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        height: 74,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFCBD5E1), width: 1.0),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.025),
              blurRadius: 5,
              offset: const Offset(0, 1.5),
            ),
          ],
        ),
        child: Stack(
          children: [
            // Dot matrix background on right
            Positioned(
              top: 0,
              right: 0,
              bottom: 0,
              width: 32,
              child: const CustomPaint(
                painter: _DotMatrixPainter(
                  color: Color(0x1F475569),
                  rows: 4,
                  cols: 3,
                  spacing: 6.5,
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Survey Count',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.outfit(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF1E293B),
                    ),
                  ),
                  Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: const BoxDecoration(
                          color: Color(0xFFCBD5E1),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.bar_chart_rounded,
                          color: Color(0xFF334155),
                          size: 16,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Text(
                        '$surveyCount',
                        style: GoogleFonts.outfit(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF0F172A),
                          height: 1.1,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Custom Painters for Staggered Stat Cards
// ─────────────────────────────────────────────────────────────────────────────

class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;
  final double radius;
  final double dashWidth;
  final double dashSpace;

  const _DashedBorderPainter({
    required this.color,
    this.strokeWidth = 1.2,
    this.radius = 22,
    this.dashWidth = 5.0,
    this.dashSpace = 3.5,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;

    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            strokeWidth / 2,
            strokeWidth / 2,
            size.width - strokeWidth,
            size.height - strokeWidth,
          ),
          Radius.circular(radius),
        ),
      );

    final dashedPath = Path();
    for (final metric in path.computeMetrics()) {
      double distance = 0.0;
      while (distance < metric.length) {
        final length = (distance + dashWidth < metric.length)
            ? dashWidth
            : metric.length - distance;
        dashedPath.addPath(
          metric.extractPath(distance, distance + length),
          Offset.zero,
        );
        distance += dashWidth + dashSpace;
      }
    }
    canvas.drawPath(dashedPath, paint);
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.radius != radius;
}

class _SparklinePainter extends CustomPainter {
  const _SparklinePainter();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final w = size.width;
    final h = size.height;

    // Smooth flowing dynamic trend curve
    final path = Path();
    path.moveTo(0, h * 0.75);
    path.cubicTo(w * 0.22, h * 0.85, w * 0.35, h * 0.32, w * 0.55, h * 0.55);
    path.cubicTo(w * 0.70, h * 0.70, w * 0.82, h * 0.15, w * 0.95, h * 0.20);

    // Multi-color Area Fill underneath (Pink/Purple/Blue glow)
    final fillPath = Path.from(path)
      ..lineTo(w * 0.95, h)
      ..lineTo(0, h)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFFF43F5E).withValues(alpha: 0.28),
          const Color(0xFF8B5CF6).withValues(alpha: 0.14),
          const Color(0xFF06B6D4).withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h))
      ..style = PaintingStyle.fill;
    canvas.drawPath(fillPath, fillPaint);

    // Secondary subtle turquoise-purple shadow line for depth
    final shadowPath = Path();
    shadowPath.moveTo(0, h * 0.85);
    shadowPath.cubicTo(
      w * 0.25,
      h * 0.92,
      w * 0.40,
      h * 0.55,
      w * 0.60,
      h * 0.72,
    );
    shadowPath.cubicTo(
      w * 0.75,
      h * 0.85,
      w * 0.85,
      h * 0.40,
      w * 0.95,
      h * 0.38,
    );

    final shadowPaint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF38BDF8), Color(0xFFA855F7)],
      ).createShader(Rect.fromLTWH(0, 0, w, h))
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(shadowPath, shadowPaint);

    // Main Vibrant Gradient Curve (Cyan -> Royal Blue -> Purple -> Coral)
    final strokePaint = Paint()
      ..shader = const LinearGradient(
        colors: [
          Color(0xFF06B6D4), // Cyan
          Color(0xFF3B82F6), // Royal Blue
          Color(0xFF8B5CF6), // Purple
          Color(0xFFF43F5E), // Coral / Hot Pink
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h))
      ..strokeWidth = 2.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, strokePaint);

    // Glowing endpoint node
    final endPoint = Offset(w * 0.95, h * 0.20);

    // Outer glow
    final glowPaint = Paint()
      ..color = const Color(0xFFF43F5E).withValues(alpha: 0.35);
    canvas.drawCircle(endPoint, 6.0, glowPaint);

    // Middle solid coral circle
    final dotPaint = Paint()..color = const Color(0xFFF43F5E);
    canvas.drawCircle(endPoint, 3.5, dotPaint);

    // Inner bright white center
    final innerDotPaint = Paint()..color = Colors.white;
    canvas.drawCircle(endPoint, 1.8, innerDotPaint);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) => false;
}

class _DonutRingPainter extends CustomPainter {
  const _DonutRingPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 2;
    const strokeWidth = 2.6;

    final rect = Rect.fromCircle(center: center, radius: radius);

    // 4 segments: Blue, Amber, Emerald, Rose
    final segments = [
      (const Color(0xFF3B82F6), -1.5, 1.3),
      (const Color(0xFFF59E0B), -0.1, 1.2),
      (const Color(0xFF10B981), 1.2, 1.4),
      (const Color(0xFFF43F5E), 2.7, 1.0),
    ];

    for (final seg in segments) {
      final paint = Paint()
        ..color = seg.$1
        ..strokeWidth = strokeWidth
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, seg.$2, seg.$3, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DonutRingPainter oldDelegate) => false;
}

class _DotMatrixPainter extends CustomPainter {
  final Color color;
  final int rows;
  final int cols;
  final double spacing;

  const _DotMatrixPainter({
    required this.color,
    this.rows = 4,
    this.cols = 4,
    this.spacing = 8.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        canvas.drawCircle(
          Offset(size.width - (c * spacing) - 8, (r * spacing) + 8),
          1.2,
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotMatrixPainter oldDelegate) =>
      oldDelegate.color != color;
}

// ─────────────────────────────────────────────────────────────────────────────
// Interactive Web-Style Dashboard Filter Bar (Zone, Cluster, Role)
// ─────────────────────────────────────────────────────────────────────────────

typedef DashboardFilterBar = _DashboardFilterBar;
typedef WebTopStatCards = _WebTopStatCards;
typedef WebSurveysCard = _WebSurveysCard;
typedef WebGovernanceParamsGrid = _WebGovernanceParamsGrid;
typedef WebAlertsAndUpcomingCard = _WebAlertsAndUpcomingCard;
typedef DashboardBelowFilterShimmer = _DashboardBelowFilterShimmer;

// ─────────────────────────────────────────────────────────────────────────────
// Below-Filter Shimmer Loading View
// ─────────────────────────────────────────────────────────────────────────────

class _ShimmerBox extends StatefulWidget {
  final double? width;
  final double height;
  final double borderRadius;

  const _ShimmerBox({
    this.width,
    required this.height,
    this.borderRadius = 12,
  });

  @override
  State<_ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<_ShimmerBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1300),
    )..repeat();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animController,
      builder: (context, _) {
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            gradient: LinearGradient(
              begin: Alignment(-1.5 + 3.0 * _animController.value, -0.3),
              end: Alignment(-0.5 + 3.0 * _animController.value, 0.3),
              colors: const [
                Color(0xFFF1F5F9),
                Color(0xFFFFFFFF),
                Color(0xFFF1F5F9),
              ],
              stops: const [0.0, 0.5, 1.0],
            ),
          ),
        );
      },
    );
  }
}

class _DashboardBelowFilterShimmer extends StatelessWidget {
  const _DashboardBelowFilterShimmer();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Top 4 Stat Cards Shimmer
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    _ShimmerBox(width: 70, height: 12, borderRadius: 4),
                    SizedBox(height: 10),
                    _ShimmerBox(width: 40, height: 22, borderRadius: 6),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    _ShimmerBox(width: 70, height: 12, borderRadius: 4),
                    SizedBox(height: 10),
                    _ShimmerBox(width: 40, height: 22, borderRadius: 6),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    _ShimmerBox(width: 70, height: 12, borderRadius: 4),
                    SizedBox(height: 10),
                    _ShimmerBox(width: 40, height: 22, borderRadius: 6),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    _ShimmerBox(width: 70, height: 12, borderRadius: 4),
                    SizedBox(height: 10),
                    _ShimmerBox(width: 40, height: 22, borderRadius: 6),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // 2. Renewal Watch Card Shimmer
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: const [
                  _ShimmerBox(width: 32, height: 32, borderRadius: 16),
                  SizedBox(width: 10),
                  _ShimmerBox(width: 120, height: 16, borderRadius: 6),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: const [
                  Expanded(child: _ShimmerBox(height: 60, borderRadius: 14)),
                  SizedBox(width: 10),
                  Expanded(child: _ShimmerBox(height: 60, borderRadius: 14)),
                  SizedBox(width: 10),
                  Expanded(child: _ShimmerBox(height: 60, borderRadius: 14)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 3. Governance Compliance & Surveys Shimmer
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: const [
                  _ShimmerBox(width: 32, height: 32, borderRadius: 16),
                  SizedBox(width: 10),
                  _ShimmerBox(width: 180, height: 16, borderRadius: 6),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const _ShimmerBox(width: 80, height: 80, borderRadius: 40),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        _ShimmerBox(height: 14, borderRadius: 6),
                        SizedBox(height: 10),
                        _ShimmerBox(height: 14, borderRadius: 6),
                        SizedBox(height: 10),
                        _ShimmerBox(height: 14, borderRadius: 6),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 4. Governance Parameters 2-column Grid Shimmer
        Row(
          children: const [
            Expanded(child: _ShimmerBox(height: 130, borderRadius: 16)),
            SizedBox(width: 12),
            Expanded(child: _ShimmerBox(height: 130, borderRadius: 16)),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: const [
            Expanded(child: _ShimmerBox(height: 130, borderRadius: 16)),
            SizedBox(width: 12),
            Expanded(child: _ShimmerBox(height: 130, borderRadius: 16)),
          ],
        ),
        const SizedBox(height: 16),

        // 5. Key Alerts / Upcoming Activities Shimmer
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              _ShimmerBox(width: 160, height: 20, borderRadius: 6),
              SizedBox(height: 14),
              _ShimmerBox(height: 60, borderRadius: 12),
              SizedBox(height: 10),
              _ShimmerBox(height: 60, borderRadius: 12),
            ],
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _DashboardFilterBar extends StatefulWidget {
  final DashboardModel data;
  final String? selectedZoneId;
  final String? selectedClusterId;
  final String? selectedRole;
  final String? selectedDueFrom;
  final String? selectedDueTo;
  final void Function(
    String? zoneId,
    String? clusterId,
    String? role, [
    String? dueFrom,
    String? dueTo,
    bool noDateFilter,
  ]) onFilterChanged;

  const _DashboardFilterBar({
    required this.data,
    required this.selectedZoneId,
    required this.selectedClusterId,
    required this.selectedRole,
    this.selectedDueFrom,
    this.selectedDueTo,
    required this.onFilterChanged,
  });

  @override
  State<_DashboardFilterBar> createState() => _DashboardFilterBarState();
}

class _DashboardFilterBarState extends State<_DashboardFilterBar> {
  bool get _isOverallPeriod {
    final from = widget.selectedDueFrom;
    final to = widget.selectedDueTo;
    return (from == null || from.isEmpty) && (to == null || to.isEmpty);
  }

  void _emitFilter(String? zoneId, String? clusterId, String? role) {
    widget.onFilterChanged(
      zoneId,
      clusterId,
      role,
      widget.selectedDueFrom,
      widget.selectedDueTo,
      _isOverallPeriod,
    );
  }

  /// Locked once from the first dashboard payload so later role picks
  /// don't rewrite what counts as the default/current role.
  String? _sessionBaselineRole;

  /// True after the user taps Apply with any non-default filter.
  /// First dashboard visit stays false so Period stays un-highlighted.
  bool _userAppliedFilters = false;

  /// Default / current-role scope from API or logged-in user.
  /// Applied for data, but must not count as a user-applied filter.
  String? get _baselineRole {
    if (_sessionBaselineRole != null) return _sessionBaselineRole;

    final mine = HiveStorage.userRole?.trim();
    final fromApi = widget.data.overview.selectedRole.trim();
    final mineUpper = mine?.toUpperCase();

    // Elevated roles start from OVERALL — never lock baseline to a picked API role.
    if (mineUpper == 'CRRM' ||
        mineUpper == 'SUPER_ADMIN' ||
        mineUpper == 'SUPERADMIN' ||
        mineUpper == 'ADMIN' ||
        mineUpper == 'CEO' ||
        mineUpper == 'COO') {
      _sessionBaselineRole = 'OVERALL';
    } else if (mine != null && mine.isNotEmpty) {
      _sessionBaselineRole = mine;
    } else {
      _sessionBaselineRole =
          (fromApi.isNotEmpty && fromApi.toUpperCase() != 'OVERALL')
              ? fromApi
              : 'OVERALL';
    }
    return _sessionBaselineRole;
  }

  bool _isDefaultRole(String? role) {
    if (role == null || role.trim().isEmpty) return true;
    final u = role.trim().toUpperCase();
    if (u == 'OVERALL' ||
        u == 'ALL' ||
        u == 'CRRM' ||
        u == 'SUPER_ADMIN' ||
        u == 'SUPERADMIN' ||
        u == 'ADMIN') {
      return true;
    }
    final baseline = _baselineRole?.trim().toUpperCase();
    if (baseline != null &&
        baseline.isNotEmpty &&
        baseline != 'OVERALL' &&
        u == baseline) {
      return true;
    }
    final mine = HiveStorage.userRole?.trim().toUpperCase();
    if (mine != null && mine.isNotEmpty && u == mine) return true;
    return false;
  }

  /// True only when the user picked a role different from current/default.
  bool get _isRoleFilterActive {
    final roles = _splitCsv(widget.selectedRole);
    if (roles.isEmpty) return false;
    if (roles.length == 1 && _isDefaultRole(roles.first)) return false;
    return roles.any((r) => !_isDefaultRole(r));
  }

  bool _isDefaultThisMonthDates(String? from, String? to) {
    if ((from == null || from.isEmpty) && (to == null || to.isEmpty)) {
      return false; // Overall
    }
    if (from == null || to == null || from.isEmpty || to.isEmpty) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    String api(DateTime d) {
      final y = d.year.toString().padLeft(4, '0');
      final m = d.month.toString().padLeft(2, '0');
      final day = d.day.toString().padLeft(2, '0');
      return '$y-$m-$day';
    }
    final monthFrom = api(DateTime(today.year, today.month, 1));
    final monthTo = api(DateTime(today.year, today.month + 1, 0));
    return from == monthFrom && to == monthTo;
  }

  List<String> _splitCsv(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    return raw
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  String? _joinCsv(Iterable<String> ids) {
    final list = ids.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (list.isEmpty) return null;
    return list.join(',');
  }

  Widget _buildModalOptionItem({
    required IconData icon,
    required String title,
    required bool isSelected,
    required VoidCallback onTap,
    List<String>? subtitlePills,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: isSelected ? const Color(0xFFEFF6FF) : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isSelected ? const Color(0xFFBFDBFE) : Colors.transparent,
                width: 1.2,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: isSelected ? const Color(0xFFDBEAFE) : const Color(0xFFF1F5F9),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    size: 16.5,
                    color: isSelected ? const Color(0xFF1A73E8) : const Color(0xFF64748B),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: GoogleFonts.outfit(
                          fontSize: 14,
                          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                          color: isSelected ? const Color(0xFF1A73E8) : const Color(0xFF0F172A),
                        ),
                      ),
                      if (subtitlePills != null && subtitlePills.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: subtitlePills.map((pill) {
                            return Container(
                              margin: const EdgeInsets.only(right: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                pill,
                                style: GoogleFonts.outfit(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF475569),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ],
                  ),
                ),
                if (isSelected)
                  const Icon(
                    Icons.check_circle_rounded,
                    color: Color(0xFF1A73E8),
                    size: 20,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showZonePicker(BuildContext context) {
    final zones = widget.data.workspace.zones;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      builder: (ctx) {
        String query = '';
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            final filtered = zones
                .where((z) => z.name.toLowerCase().contains(query.toLowerCase()))
                .toList();

            return DraggableScrollableSheet(
              initialChildSize: 0.65,
              minChildSize: 0.4,
              maxChildSize: 0.88,
              expand: false,
              builder: (_, scrollController) {
                return Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0xFFFFFFFF),
                        Color(0xFFF9FBFE),
                        Color(0xFFF0F6FD),
                      ],
                    ),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                    boxShadow: [
                      BoxShadow(
                        color: Color(0x140F172A),
                        blurRadius: 16,
                        offset: Offset(0, -4),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4.5,
                          margin: const EdgeInsets.only(top: 10, bottom: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFCBD5E1),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                        child: Row(
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(Icons.location_city_rounded, color: Color(0xFF1A73E8), size: 18),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'Select Zone',
                              style: GoogleFonts.outfit(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF0F172A),
                              ),
                            ),
                            const Spacer(),
                            if (widget.selectedZoneId != null)
                              TextButton(
                                onPressed: () {
                                  Navigator.of(ctx).pop();
                                  _emitFilter(null, null, widget.selectedRole);
                                },
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  visualDensity: VisualDensity.compact,
                                ),
                                child: Text(
                                  'Clear',
                                  style: GoogleFonts.outfit(
                                    color: const Color(0xFFDC2626),
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x060F172A),
                                blurRadius: 6,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                          child: TextField(
                            style: GoogleFonts.outfit(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF0F172A),
                            ),
                            decoration: InputDecoration(
                              hintText: 'Search zone...',
                              hintStyle: GoogleFonts.outfit(
                                fontSize: 14,
                                color: const Color(0xFF94A3B8),
                              ),
                              prefixIcon: const Icon(Icons.search_rounded, size: 19, color: Color(0xFF64748B)),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            ),
                            onChanged: (val) => setModalState(() => query = val),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: ListView(
                          controller: scrollController,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          children: [
                            _buildModalOptionItem(
                              icon: Icons.public_rounded,
                              title: 'All Zones',
                              isSelected: widget.selectedZoneId == null,
                              onTap: () {
                                Navigator.of(ctx).pop();
                                _emitFilter(null, null, widget.selectedRole);
                              },
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 4),
                              child: Divider(height: 1, color: Color(0xFFE2E8F0)),
                            ),
                            for (final zone in filtered)
                              _buildModalOptionItem(
                                icon: Icons.location_city_rounded,
                                title: zone.name,
                                isSelected: widget.selectedZoneId == zone.id,
                                subtitlePills: [
                                  '${zone.sites} Sites',
                                  '${zone.clusters} Clusters',
                                ],
                                onTap: () {
                                  Navigator.of(ctx).pop();
                                  _emitFilter(zone.id, null, widget.selectedRole);
                                },
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _showClusterPicker(BuildContext context) {
    final selectedZone = widget.data.workspace.zones
        .where((z) => z.id == widget.selectedZoneId)
        .firstOrNull;

    final clusters = selectedZone != null
        ? widget.data.workspace.clusters
            .where((c) => c.zoneName.toLowerCase() == selectedZone.name.toLowerCase())
            .toList()
        : widget.data.workspace.clusters;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      builder: (ctx) {
        String query = '';
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            final filtered = clusters
                .where((c) => c.name.toLowerCase().contains(query.toLowerCase()))
                .toList();

            return DraggableScrollableSheet(
              initialChildSize: 0.65,
              minChildSize: 0.4,
              maxChildSize: 0.88,
              expand: false,
              builder: (_, scrollController) {
                return Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0xFFFFFFFF),
                        Color(0xFFF9FBFE),
                        Color(0xFFF0F6FD),
                      ],
                    ),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                    boxShadow: [
                      BoxShadow(
                        color: Color(0x140F172A),
                        blurRadius: 16,
                        offset: Offset(0, -4),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4.5,
                          margin: const EdgeInsets.only(top: 10, bottom: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFCBD5E1),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                        child: Row(
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(Icons.apartment_rounded, color: Color(0xFF1A73E8), size: 18),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'Select Cluster',
                              style: GoogleFonts.outfit(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF0F172A),
                              ),
                            ),
                            const Spacer(),
                            if (widget.selectedClusterId != null)
                              TextButton(
                                onPressed: () {
                                  Navigator.of(ctx).pop();
                                  _emitFilter(widget.selectedZoneId, null, widget.selectedRole);
                                },
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  visualDensity: VisualDensity.compact,
                                ),
                                child: Text(
                                  'Clear',
                                  style: GoogleFonts.outfit(
                                    color: const Color(0xFFDC2626),
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x060F172A),
                                blurRadius: 6,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                          child: TextField(
                            style: GoogleFonts.outfit(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF0F172A),
                            ),
                            decoration: InputDecoration(
                              hintText: 'Search cluster...',
                              hintStyle: GoogleFonts.outfit(
                                fontSize: 14,
                                color: const Color(0xFF94A3B8),
                              ),
                              prefixIcon: const Icon(Icons.search_rounded, size: 19, color: Color(0xFF64748B)),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            ),
                            onChanged: (val) => setModalState(() => query = val),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: ListView(
                          controller: scrollController,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          children: [
                            _buildModalOptionItem(
                              icon: Icons.hub_outlined,
                              title: 'All Clusters',
                              isSelected: widget.selectedClusterId == null,
                              onTap: () {
                                Navigator.of(ctx).pop();
                                _emitFilter(widget.selectedZoneId, null, widget.selectedRole);
                              },
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 4),
                              child: Divider(height: 1, color: Color(0xFFE2E8F0)),
                            ),
                            for (final cluster in filtered)
                              _buildModalOptionItem(
                                icon: Icons.apartment_rounded,
                                title: cluster.name,
                                isSelected: widget.selectedClusterId == cluster.id,
                                subtitlePills: [
                                  cluster.zoneName,
                                  '${cluster.sites} Sites',
                                ],
                                onTap: () {
                                  Navigator.of(ctx).pop();
                                  _emitFilter(widget.selectedZoneId, cluster.id, widget.selectedRole);
                                },
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _showRolePicker(BuildContext context) {
    final roles = widget.data.overview.roleFilterRoles.isNotEmpty
        ? widget.data.overview.roleFilterRoles
        : widget.data.workspace.roles;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.55,
          minChildSize: 0.35,
          maxChildSize: 0.8,
          expand: false,
          builder: (_, scrollController) {
            return Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFFFFFFFF),
                    Color(0xFFF9FBFE),
                    Color(0xFFF0F6FD),
                  ],
                ),
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                boxShadow: [
                  BoxShadow(
                    color: Color(0x140F172A),
                    blurRadius: 16,
                    offset: Offset(0, -4),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4.5,
                      margin: const EdgeInsets.only(top: 10, bottom: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFCBD5E1),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.badge_outlined, color: Color(0xFF1A73E8), size: 18),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'Select Role Filter',
                          style: GoogleFonts.outfit(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Divider(height: 1, color: Color(0xFFE2E8F0)),
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: ListView(
                      controller: scrollController,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      children: [
                        for (final role in roles)
                          _buildModalOptionItem(
                            icon: Icons.person_outline_rounded,
                            title: role.label,
                            isSelected: widget.selectedRole == role.role ||
                                (_isDefaultRole(widget.selectedRole) &&
                                    _isDefaultRole(role.role)),
                            onTap: () {
                              Navigator.of(ctx).pop();
                              _emitFilter(
                                widget.selectedZoneId,
                                widget.selectedClusterId,
                                role.role,
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  String _periodChipLabel() {
    final from = widget.selectedDueFrom;
    final to = widget.selectedDueTo;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    String api(DateTime d) {
      final y = d.year.toString().padLeft(4, '0');
      final m = d.month.toString().padLeft(2, '0');
      final day = d.day.toString().padLeft(2, '0');
      return '$y-$m-$day';
    }

    String short(String? iso) {
      if (iso == null || iso.isEmpty) return '';
      final d = DateTime.tryParse(iso);
      if (d == null) return iso;
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
      ];
      return '${d.day} ${months[d.month - 1]}';
    }

    // Empty dates = Overall (no date filter on API)
    if ((from == null || from.isEmpty) && (to == null || to.isEmpty)) {
      return 'Overall';
    }

    final thisWeekFrom = today.subtract(Duration(days: today.weekday - 1));
    final thisWeekTo = thisWeekFrom.add(const Duration(days: 6));
    final last7From = today.subtract(const Duration(days: 6));
    final monthFrom = DateTime(today.year, today.month, 1);
    final monthTo = DateTime(today.year, today.month + 1, 0);
    final lastMonthFrom = DateTime(today.year, today.month - 1, 1);
    final lastMonthTo = DateTime(today.year, today.month, 0);

    if (from == api(thisWeekFrom) && to == api(thisWeekTo)) return 'This Week';
    if (from == api(last7From) && to == api(today)) return 'Last 7 Days';
    if (from == api(monthFrom) && to == api(monthTo)) return 'This Month';
    if (from == api(lastMonthFrom) && to == api(lastMonthTo)) {
      return 'Last Month';
    }

    final a = short(from);
    final b = short(to);
    if (a.isNotEmpty && b.isNotEmpty) return '$a – $b';
    if (a.isNotEmpty) return 'From $a';
    if (b.isNotEmpty) return 'Until $b';
    return 'Overall';
  }

  @override
  Widget build(BuildContext context) {
    final selectedZoneIds = _splitCsv(widget.selectedZoneId);
    final selectedClusterIds = _splitCsv(widget.selectedClusterId);

    final roles = widget.data.overview.roleFilterRoles.isNotEmpty
        ? widget.data.overview.roleFilterRoles
        : widget.data.workspace.roles;

    final bool hasRoleFilter =
        !HiveStorage.isClusterExecutive && roles.isNotEmpty;

    // This Month is the default period — alone it does not count as "active".
    // After the user Applies any non-default filter (role/zone/cluster/period),
    // Period container stays highlighted even if period remains This Month.
    final periodLabel = _periodChipLabel();
    final isDefaultThisMonth = periodLabel == 'This Month';
    final hasNonDefaultDateFilter =
        periodLabel == 'Overall' ||
            (((widget.selectedDueFrom?.isNotEmpty ?? false) ||
                    (widget.selectedDueTo?.isNotEmpty ?? false)) &&
                !isDefaultThisMonth);
    final activeFilterCount = (selectedZoneIds.isNotEmpty ? 1 : 0) +
        (selectedClusterIds.isNotEmpty ? 1 : 0) +
        (hasRoleFilter && _isRoleFilterActive ? 1 : 0) +
        (hasNonDefaultDateFilter ? 1 : 0);
    final filterActive = _userAppliedFilters || activeFilterCount > 0;

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Site overview',
                style: GoogleFonts.outfit(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0F172A),
                ),
              ),
              Text(
                hasRoleFilter
                    ? 'Zone, cluster, role & period'
                    : 'Zone, cluster & period',
                style: GoogleFonts.outfit(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF94A3B8),
                ),
              ),
            ],
          ),
        ),
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _openFiltersSheet(
              context,
              hasRoleFilter: hasRoleFilter,
              activeFilterCount: activeFilterCount,
              roles: roles,
            ),
            borderRadius: BorderRadius.circular(14),
            child: Ink(
              padding: const EdgeInsets.fromLTRB(10, 7, 8, 7),
              decoration: BoxDecoration(
                color: filterActive
                    ? const Color(0xFFEFF6FF)
                    : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: filterActive
                      ? const Color(0xFFBFDBFE)
                      : const Color(0xFFE2E8F0),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Period',
                        style: GoogleFonts.outfit(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3,
                          color: const Color(0xFF94A3B8),
                        ),
                      ),
                      Text(
                        periodLabel,
                        style: GoogleFonts.outfit(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: filterActive
                              ? const Color(0xFF1A73E8)
                              : const Color(0xFF0F172A),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 1,
                    height: 22,
                    color: filterActive
                        ? const Color(0xFFBFDBFE)
                        : const Color(0xFFE2E8F0),
                  ),
                  const SizedBox(width: 8),
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        size: 20,
                        color: filterActive
                            ? const Color(0xFF1A73E8)
                            : const Color(0xFF64748B),
                      ),
                      if (filterActive)
                        Positioned(
                          top: -2,
                          right: -2,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: Color(0xFFDC2626),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openFiltersSheet(
    BuildContext context, {
    required bool hasRoleFilter,
    required int activeFilterCount,
    required List<RoleOptionModel> roles,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return _DashboardFiltersSheet(
          data: widget.data,
          hasRoleFilter: hasRoleFilter,
          roles: roles,
          initialZoneIds: _splitCsv(widget.selectedZoneId),
          initialClusterIds: _splitCsv(widget.selectedClusterId),
          initialRoleCodes: _splitCsv(widget.selectedRole),
          initialDueFrom: widget.selectedDueFrom,
          initialDueTo: widget.selectedDueTo,
          baselineRole: _baselineRole,
          onApply: (zoneIds, clusterIds, roleCodes, dueFrom, dueTo) {
            Navigator.of(sheetCtx).pop();
            final overall = (dueFrom == null || dueFrom.isEmpty) &&
                (dueTo == null || dueTo.isEmpty);
            final roleParam =
                roleCodes.isEmpty ? _baselineRole : _joinCsv(roleCodes);
            final roleActive = _splitCsv(roleParam).any((r) => !_isDefaultRole(r));
            final applied = zoneIds.isNotEmpty ||
                clusterIds.isNotEmpty ||
                roleActive ||
                overall ||
                !_isDefaultThisMonthDates(dueFrom, dueTo);
            setState(() => _userAppliedFilters = applied);
            widget.onFilterChanged(
              _joinCsv(zoneIds),
              _joinCsv(clusterIds),
              roleParam,
              dueFrom,
              dueTo,
              overall,
            );
          },
        );
      },
    );
  }
}

/// Owns search controllers so they dispose only after the sheet unmounts.
class _DashboardFiltersSheet extends StatefulWidget {
  final DashboardModel data;
  final bool hasRoleFilter;
  final List<RoleOptionModel> roles;
  final List<String> initialZoneIds;
  final List<String> initialClusterIds;
  final List<String> initialRoleCodes;
  final String? initialDueFrom;
  final String? initialDueTo;
  final String? baselineRole;
  final void Function(
    Set<String> zoneIds,
    Set<String> clusterIds,
    Set<String> roleCodes,
    String? dueFrom,
    String? dueTo,
  ) onApply;

  const _DashboardFiltersSheet({
    required this.data,
    required this.hasRoleFilter,
    required this.roles,
    required this.initialZoneIds,
    required this.initialClusterIds,
    required this.initialRoleCodes,
    this.initialDueFrom,
    this.initialDueTo,
    required this.baselineRole,
    required this.onApply,
  });

  @override
  State<_DashboardFiltersSheet> createState() => _DashboardFiltersSheetState();
}

class _DashboardFiltersSheetState extends State<_DashboardFiltersSheet> {
  late final Set<String> _draftZones;
  late final Set<String> _draftClusters;
  late final Set<String> _draftRoles;
  late final TextEditingController _zoneSearchCtrl;
  late final TextEditingController _clusterSearchCtrl;
  late final TextEditingController _roleSearchCtrl;
  String? _draftDueFrom;
  String? _draftDueTo;
  String _periodKey = 'custom';
  bool _expandZone = true;
  bool _expandCluster = false;
  bool _expandRole = false;

  String _toApiDate(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  String _formatDisplayDate(String? iso) {
    if (iso == null || iso.isEmpty) return 'Select';
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  bool _isDefaultRole(String? role) {
    if (role == null || role.trim().isEmpty) return true;
    final u = role.trim().toUpperCase();
    if (u == 'OVERALL' ||
        u == 'ALL' ||
        u == 'CRRM' ||
        u == 'SUPER_ADMIN' ||
        u == 'SUPERADMIN' ||
        u == 'ADMIN') {
      return true;
    }
    final baseline = widget.baselineRole?.trim().toUpperCase();
    if (baseline != null &&
        baseline.isNotEmpty &&
        baseline != 'OVERALL' &&
        u == baseline) {
      return true;
    }
    final mine = HiveStorage.userRole?.trim().toUpperCase();
    if (mine != null && mine.isNotEmpty && u == mine) return true;
    return false;
  }

  /// Reset is useful only after a zone, cluster, role, or period leaves defaults.
  bool get _canResetFilters {
    if (_draftZones.isNotEmpty || _draftClusters.isNotEmpty) return true;
    if (widget.hasRoleFilter &&
        _draftRoles.any((role) => !_isDefaultRole(role))) {
      return true;
    }
    return _periodKey != 'this_month';
  }

  /// Defaults → Apply (API) → close sheet.
  void _resetFiltersAndApply() {
    _draftZones.clear();
    _draftClusters.clear();
    _draftRoles.clear();
    if (widget.baselineRole != null) {
      _draftRoles.add(widget.baselineRole!);
    }
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, 1);
    final to = DateTime(now.year, now.month + 1, 0);
    _periodKey = 'this_month';
    _draftDueFrom = _toApiDate(from);
    _draftDueTo = _toApiDate(to);
    _zoneSearchCtrl.clear();
    _clusterSearchCtrl.clear();
    _roleSearchCtrl.clear();
    widget.onApply(
      _draftZones,
      _draftClusters,
      _draftRoles,
      _draftDueFrom,
      _draftDueTo,
    );
  }

  void _applyPeriodPreset(String key) {
    if (key == 'overall') {
      setState(() {
        _periodKey = 'overall';
        _draftDueFrom = null;
        _draftDueTo = null;
      });
      return;
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    late DateTime from;
    late DateTime to;
    switch (key) {
      case 'this_week':
        final weekday = today.weekday; // Mon=1
        from = today.subtract(Duration(days: weekday - 1));
        to = from.add(const Duration(days: 6));
        break;
      case 'last_7':
        to = today;
        from = today.subtract(const Duration(days: 6));
        break;
      case 'this_month':
        from = DateTime(today.year, today.month, 1);
        to = DateTime(today.year, today.month + 1, 0);
        break;
      case 'last_month':
        from = DateTime(today.year, today.month - 1, 1);
        to = DateTime(today.year, today.month, 0);
        break;
      default:
        return;
    }
    setState(() {
      _periodKey = key;
      _draftDueFrom = _toApiDate(from);
      _draftDueTo = _toApiDate(to);
    });
  }

  String _detectPeriodKey(String? from, String? to) {
    if ((from == null || from.isEmpty) && (to == null || to.isEmpty)) {
      return 'overall';
    }
    if (from == null || to == null) return 'custom';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final monthFrom = _toApiDate(DateTime(today.year, today.month, 1));
    final monthTo = _toApiDate(DateTime(today.year, today.month + 1, 0));
    if (from == monthFrom && to == monthTo) return 'this_month';
    return 'custom';
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final absoluteFirst = DateTime(2020);
    final absoluteLast = DateTime(2035);
    final fromDate = DateTime.tryParse(_draftDueFrom ?? '');
    final toDate = DateTime.tryParse(_draftDueTo ?? '');

    // To-date: disable days before From; open calendar on From by default.
    final firstDate = (!isFrom && fromDate != null) ? fromDate : absoluteFirst;
    final lastDate = absoluteLast;

    var initial = isFrom
        ? (fromDate ?? DateTime.now())
        : (fromDate ?? toDate ?? DateTime.now());
    if (!isFrom && toDate != null && !toDate.isBefore(firstDate)) {
      initial = toDate;
    }
    if (initial.isBefore(firstDate)) initial = firstDate;
    if (initial.isAfter(lastDate)) initial = lastDate;

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: lastDate,
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: Color(0xFFEA580C),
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
    setState(() {
      _periodKey = 'custom';
      if (isFrom) {
        _draftDueFrom = _toApiDate(picked);
        // Keep range valid if From moves past current To
        final currentTo = DateTime.tryParse(_draftDueTo ?? '');
        if (currentTo != null && picked.isAfter(currentTo)) {
          _draftDueTo = _toApiDate(picked);
        }
      } else {
        _draftDueTo = _toApiDate(picked);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _draftZones = widget.initialZoneIds.toSet();
    _draftClusters = widget.initialClusterIds.toSet();
    _draftRoles = widget.initialRoleCodes.toSet();
    if (_draftRoles.isEmpty && widget.baselineRole != null) {
      _draftRoles.add(widget.baselineRole!);
    }
    _draftDueFrom = widget.initialDueFrom;
    _draftDueTo = widget.initialDueTo;
    _periodKey = _detectPeriodKey(_draftDueFrom, _draftDueTo);
    // Keep Overall when both dates empty; otherwise leave detected preset.
    _zoneSearchCtrl = TextEditingController();
    _clusterSearchCtrl = TextEditingController();
    _roleSearchCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _zoneSearchCtrl.dispose();
    _clusterSearchCtrl.dispose();
    _roleSearchCtrl.dispose();
    super.dispose();
  }

  Widget _filterHighlightChip({
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
    bool accent = false,
  }) {
    final fg = accent
        ? const Color(0xFFEA580C)
        : active
            ? const Color(0xFF1D4ED8)
            : const Color(0xFF64748B);
    final bg = accent
        ? const Color(0xFFFFF7ED)
        : active
            ? const Color(0xFFEFF6FF)
            : const Color(0xFFF8FAFC);
    final border = accent
        ? const Color(0xFFFDBA74)
        : active
            ? const Color(0xFFBFDBFE)
            : const Color(0xFFE2E8F0);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: fg),
              const SizedBox(width: 5),
              Text(
                label,
                style: GoogleFonts.outfit(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final zones = widget.data.workspace.zones;
    final clusters = widget.data.workspace.clusters;
    final roles = widget.roles;
    final qZone = _zoneSearchCtrl.text.trim().toLowerCase();
    final qCluster = _clusterSearchCtrl.text.trim().toLowerCase();
    final qRole = _roleSearchCtrl.text.trim().toLowerCase();
    final filteredZones = qZone.isEmpty
        ? zones
        : zones.where((z) => z.name.toLowerCase().contains(qZone)).toList();
    final filteredClusters = qCluster.isEmpty
        ? clusters
        : clusters
            .where((c) => c.name.toLowerCase().contains(qCluster))
            .toList();
    final filteredRoles = qRole.isEmpty
        ? roles
        : roles
            .where((r) =>
                r.label.toLowerCase().contains(qRole) ||
                r.role.toLowerCase().contains(qRole))
            .toList();

    String zoneLabel() {
      if (_draftZones.isEmpty) return 'All Zones';
      if (_draftZones.length == 1) {
        return zones.where((z) => z.id == _draftZones.first).firstOrNull?.name ??
            '1 zone';
      }
      return '${_draftZones.length} zones selected';
    }

    String clusterLabel() {
      if (_draftClusters.isEmpty) return 'All Clusters';
      if (_draftClusters.length == 1) {
        return clusters
                .where((c) => c.id == _draftClusters.first)
                .firstOrNull
                ?.name ??
            '1 cluster';
      }
      return '${_draftClusters.length} clusters selected';
    }

    String roleLabel() {
      if (_draftRoles.isEmpty) return 'All Roles';
      if (_draftRoles.length == 1) {
        final code = _draftRoles.first;
        final match = roles.where((r) => r.role == code).firstOrNull;
        return match?.label ?? (HiveStorage.knownRoles[code] ?? code);
      }
      return '${_draftRoles.length} roles selected';
    }

    Widget searchField({
      required String hint,
      required TextEditingController controller,
    }) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
        child: TextField(
          controller: controller,
          onChanged: (_) => setState(() {}),
          style: GoogleFonts.outfit(
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF0F172A),
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: GoogleFonts.outfit(
              fontSize: 13,
              color: const Color(0xFF94A3B8),
            ),
            prefixIcon: const Icon(
              Icons.search_rounded,
              size: 18,
              color: Color(0xFF94A3B8),
            ),
            suffixIcon: controller.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close_rounded, size: 16),
                    onPressed: () {
                      controller.clear();
                      setState(() {});
                    },
                  ),
            isDense: true,
            filled: true,
            fillColor: const Color(0xFFF8FAFC),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 10,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: Color(0xFF93C5FD)),
            ),
          ),
        ),
      );
    }

    Widget section({
      required String category,
      required IconData icon,
      required String summary,
      required bool expanded,
      required VoidCallback onToggle,
      required Widget search,
      required List<Widget> children,
      bool highlighted = false,
      bool accent = false,
    }) {
      final borderColor = accent
          ? const Color(0xFFFDBA74)
          : highlighted
              ? const Color(0xFF93C5FD)
              : const Color(0xFFE2E8F0);
      final iconBg = accent
          ? const Color(0xFFFFF7ED)
          : highlighted
              ? const Color(0xFFEFF6FF)
              : const Color(0xFFF1F5F9);
      final iconFg = accent
          ? const Color(0xFFEA580C)
          : highlighted
              ? const Color(0xFF1D4ED8)
              : const Color(0xFF64748B);
      final labelFg = accent
          ? const Color(0xFFEA580C)
          : highlighted
              ? const Color(0xFF1D4ED8)
              : const Color(0xFF94A3B8);

      return Container(
        decoration: BoxDecoration(
          color: accent
              ? const Color(0xFFFFFBF5)
              : highlighted
                  ? const Color(0xFFF8FBFF)
                  : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor, width: (highlighted || accent) ? 1.4 : 1),
        ),
        child: Column(
          children: [
            InkWell(
              onTap: onToggle,
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: iconBg,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, size: 18, color: iconFg),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            category.toUpperCase(),
                            style: GoogleFonts.outfit(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                              color: labelFg,
                            ),
                          ),
                          Text(
                            summary,
                            style: GoogleFonts.outfit(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: accent
                                  ? const Color(0xFFC2410C)
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: iconFg,
                    ),
                  ],
                ),
              ),
            ),
            if (expanded) ...[
              const Divider(height: 1, color: Color(0xFFE2E8F0)),
              search,
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 180),
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  children: children,
                ),
              ),
            ],
          ],
        ),
      );
    }

    Widget checkRow({
      required String title,
      required bool checked,
      required VoidCallback onTap,
    }) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            children: [
              Icon(
                checked
                    ? Icons.check_box_rounded
                    : Icons.check_box_outline_blank_rounded,
                size: 22,
                color: checked
                    ? const Color(0xFF1A73E8)
                    : const Color(0xFF94A3B8),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.outfit(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF0F172A),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.82,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 24,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: const Color(0xFFCBD5E1),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Row(
              children: [
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => Navigator.of(context).pop(),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: const Icon(
                        Icons.arrow_back_rounded,
                        color: Color(0xFF334155),
                        size: 18,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Dashboard Filters',
                        style: GoogleFonts.outfit(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                      Text(
                        'Choose filters, then Apply',
                        style: GoogleFonts.outfit(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: _canResetFilters ? _resetFiltersAndApply : null,
                  icon: Icon(
                    Icons.refresh_rounded,
                    size: 16,
                    color: _canResetFilters
                        ? const Color(0xFFEA580C)
                        : const Color(0xFFCBD5E1),
                  ),
                  label: Text(
                    'Reset',
                    style: GoogleFonts.outfit(
                      fontWeight: FontWeight.w700,
                      color: _canResetFilters
                          ? const Color(0xFFEA580C)
                          : const Color(0xFFCBD5E1),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Sticky applied-filter highlights (stay visible while scrolling)
            SizedBox(
              height: 34,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  _filterHighlightChip(
                    icon: Icons.location_city_rounded,
                    label: zoneLabel(),
                    active: _draftZones.isNotEmpty,
                    onTap: () => setState(() {
                      _expandZone = true;
                      _expandCluster = false;
                      _expandRole = false;
                    }),
                  ),
                  const SizedBox(width: 8),
                  _filterHighlightChip(
                    icon: Icons.apartment_rounded,
                    label: clusterLabel(),
                    active: _draftClusters.isNotEmpty,
                    onTap: () => setState(() {
                      _expandCluster = true;
                      _expandZone = false;
                      _expandRole = false;
                    }),
                  ),
                  if (widget.hasRoleFilter) ...[
                    const SizedBox(width: 8),
                    _filterHighlightChip(
                      icon: Icons.badge_outlined,
                      label: roleLabel(),
                      active: _draftRoles.isNotEmpty,
                      accent: true,
                      onTap: () => setState(() {
                        _expandRole = true;
                        _expandZone = false;
                        _expandCluster = false;
                      }),
                    ),
                  ],
                  const SizedBox(width: 8),
                  _filterHighlightChip(
                    icon: Icons.calendar_month_rounded,
                    label: switch (_periodKey) {
                      'overall' => 'Overall',
                      'this_month' => 'This Month',
                      'this_week' => 'This Week',
                      'last_7' => 'Last 7 Days',
                      'last_month' => 'Last Month',
                      _ => _draftDueFrom != null && _draftDueTo != null
                          ? '${_formatDisplayDate(_draftDueFrom)} – ${_formatDisplayDate(_draftDueTo)}'
                          : 'Period',
                    },
                    active: _periodKey != 'this_month',
                    onTap: () {},
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    section(
                      category: 'Zone',
                      icon: Icons.location_city_rounded,
                      summary: zoneLabel(),
                      expanded: _expandZone,
                      highlighted: _draftZones.isNotEmpty,
                      onToggle: () =>
                          setState(() => _expandZone = !_expandZone),
                      search: searchField(
                        hint: 'Search zones',
                        controller: _zoneSearchCtrl,
                      ),
                      children: [
                        if (qZone.isEmpty)
                          checkRow(
                            title: 'All Zones',
                            checked: _draftZones.isEmpty,
                            onTap: () => setState(() {
                              _draftZones.clear();
                              _draftClusters.clear();
                            }),
                          ),
                        if (filteredZones.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(
                              'No zones found',
                              style: GoogleFonts.outfit(
                                fontSize: 13,
                                color: const Color(0xFF94A3B8),
                              ),
                            ),
                          ),
                        ...filteredZones.map(
                          (z) => checkRow(
                            title: z.name,
                            checked: _draftZones.contains(z.id),
                            onTap: () => setState(() {
                              if (_draftZones.contains(z.id)) {
                                _draftZones.remove(z.id);
                              } else {
                                _draftZones.add(z.id);
                              }
                            }),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    section(
                      category: 'Cluster',
                      icon: Icons.apartment_rounded,
                      summary: clusterLabel(),
                      expanded: _expandCluster,
                      highlighted: _draftClusters.isNotEmpty,
                      onToggle: () =>
                          setState(() => _expandCluster = !_expandCluster),
                      search: searchField(
                        hint: 'Search clusters',
                        controller: _clusterSearchCtrl,
                      ),
                      children: [
                        if (qCluster.isEmpty)
                          checkRow(
                            title: 'All Clusters',
                            checked: _draftClusters.isEmpty,
                            onTap: () => setState(() {
                              _draftClusters.clear();
                            }),
                          ),
                        if (filteredClusters.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(
                              'No clusters found',
                              style: GoogleFonts.outfit(
                                fontSize: 13,
                                color: const Color(0xFF94A3B8),
                              ),
                            ),
                          ),
                        ...filteredClusters.map(
                          (c) => checkRow(
                            title: c.name,
                            checked: _draftClusters.contains(c.id),
                            onTap: () => setState(() {
                              if (_draftClusters.contains(c.id)) {
                                _draftClusters.remove(c.id);
                              } else {
                                _draftClusters.add(c.id);
                              }
                            }),
                          ),
                        ),
                      ],
                    ),
                    if (widget.hasRoleFilter) ...[
                      const SizedBox(height: 10),
                      section(
                        category: 'Role',
                        icon: Icons.badge_outlined,
                        summary: roleLabel(),
                        expanded: _expandRole,
                        accent: _draftRoles.isNotEmpty,
                        onToggle: () =>
                            setState(() => _expandRole = !_expandRole),
                        search: searchField(
                          hint: 'Search roles',
                          controller: _roleSearchCtrl,
                        ),
                        children: [
                          if (filteredRoles.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(
                                'No roles found',
                                style: GoogleFonts.outfit(
                                  fontSize: 13,
                                  color: const Color(0xFF94A3B8),
                                ),
                              ),
                            ),
                          ...filteredRoles.map(
                            (r) => checkRow(
                              title: r.label,
                              checked: _draftRoles.contains(r.role),
                              onTap: () => setState(() {
                                // Single-select role (matches web OVERALL dropdown)
                                _draftRoles
                                  ..clear()
                                  ..add(r.role);
                              }),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.calendar_month_rounded,
                                size: 16,
                                color: Color(0xFFEA580C),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Period',
                                style: GoogleFonts.outfit(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF334155),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final entry in const [
                                ('overall', 'Overall'),
                                ('this_month', 'This Month'),
                                ('this_week', 'This Week'),
                                ('last_7', 'Last 7 Days'),
                                ('last_month', 'Last Month'),
                              ])
                                ChoiceChip(
                                  label: Text(
                                    entry.$2,
                                    style: GoogleFonts.outfit(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  selected: _periodKey == entry.$1,
                                  onSelected: (_) =>
                                      _applyPeriodPreset(entry.$1),
                                  selectedColor: const Color(0xFFFFEDD5),
                                  backgroundColor: Colors.white,
                                  side: BorderSide(
                                    color: _periodKey == entry.$1
                                        ? const Color(0xFFFDBA74)
                                        : const Color(0xFFE2E8F0),
                                  ),
                                  labelStyle: TextStyle(
                                    color: _periodKey == entry.$1
                                        ? const Color(0xFFC2410C)
                                        : const Color(0xFF475569),
                                  ),
                                  showCheckmark: false,
                                  visualDensity: VisualDensity.compact,
                                ),
                            ],
                          ),
                          if (_periodKey != 'overall') ...[
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: InkWell(
                                    onTap: () => _pickDate(isFrom: true),
                                    borderRadius: BorderRadius.circular(10),
                                    child: Container(
                                      height: 42,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: const Color(0xFFE2E8F0),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(
                                            Icons.calendar_today_rounded,
                                            size: 14,
                                            color: Color(0xFFEA580C),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              _formatDisplayDate(_draftDueFrom),
                                              style: GoogleFonts.outfit(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w600,
                                                color: const Color(0xFF0F172A),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: InkWell(
                                    onTap: () => _pickDate(isFrom: false),
                                    borderRadius: BorderRadius.circular(10),
                                    child: Container(
                                      height: 42,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: const Color(0xFFE2E8F0),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(
                                            Icons.calendar_today_rounded,
                                            size: 14,
                                            color: Color(0xFFEA580C),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              _formatDisplayDate(_draftDueTo),
                                              style: GoogleFonts.outfit(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w600,
                                                color: const Color(0xFF0F172A),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ] else ...[
                            const SizedBox(height: 10),
                            Text(
                              'No date filter — showing overall data.',
                              style: GoogleFonts.outfit(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                onPressed: () => widget.onApply(
                  _draftZones,
                  _draftClusters,
                  _draftRoles,
                  _draftDueFrom,
                  _draftDueTo,
                ),
                icon: const Icon(Icons.check_rounded, size: 18),
                label: Text(
                  'Apply',
                  style: GoogleFonts.outfit(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEA580C),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterSelectorChip extends StatelessWidget {
  final String category;
  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback? onClear;
  final bool isExpanded;

  const _FilterSelectorChip({
    required this.category,
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.onClear,
    this.isExpanded = false,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          constraints: isExpanded ? null : const BoxConstraints(minWidth: 142),
          padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
          decoration: BoxDecoration(
            gradient: isSelected
                ? const LinearGradient(
                    colors: [Color(0xFFEFF6FF), Color(0xFFE0F2FE)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : const LinearGradient(
                    colors: [Colors.white, Color(0xFFF9FBFE)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: isSelected ? const Color(0xFF1A73E8) : const Color(0xFFE2E8F0),
              width: isSelected ? 1.4 : 1.0,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: const Color(0xFF1A73E8).withValues(alpha: 0.08),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : const [
                    BoxShadow(
                      color: Color(0x060F172A),
                      blurRadius: 4,
                      offset: Offset(0, 1),
                    ),
                  ],
          ),
          child: Row(
            mainAxisSize: isExpanded ? MainAxisSize.max : MainAxisSize.min,
            children: [
              // Icon Container
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: isSelected ? const Color(0xFFDBEAFE) : Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isSelected ? const Color(0xFFBFDBFE) : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Icon(
                  icon,
                  size: 15.5,
                  color: isSelected ? const Color(0xFF1D4ED8) : const Color(0xFF64748B),
                ),
              ),
              const SizedBox(width: 8),

              // Category & Value Column
              Expanded(
                flex: isExpanded ? 1 : 0,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          category.toUpperCase(),
                          style: GoogleFonts.outfit(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                            color: isSelected ? const Color(0xFF2563EB) : const Color(0xFF94A3B8),
                          ),
                        ),
                        if (isSelected) ...[
                          const SizedBox(width: 4),
                          Container(
                            width: 4.5,
                            height: 4.5,
                            decoration: const BoxDecoration(
                              color: Color(0xFF2563EB),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 1.5),
                    if (isExpanded)
                      Text(
                        label,
                        style: GoogleFonts.outfit(
                          fontSize: 12.5,
                          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                          color: isSelected ? const Color(0xFF0F172A) : const Color(0xFF334155),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 120),
                        child: Text(
                          label,
                          style: GoogleFonts.outfit(
                            fontSize: 12.5,
                            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                            color: isSelected ? const Color(0xFF0F172A) : const Color(0xFF334155),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),

              // Quick-clear button or Dropdown Arrow
              if (isSelected && onClear != null)
                GestureDetector(
                  onTap: onClear,
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: const BoxDecoration(
                      color: Color(0xFFDBEAFE),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.close_rounded,
                      size: 12,
                      color: Color(0xFF1D4ED8),
                    ),
                  ),
                )
              else
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 17,
                  color: isSelected ? const Color(0xFF2563EB) : const Color(0xFF94A3B8),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Web Top 4 Stat Cards: Total Sites, Live Sites, Lost Sites, Special Attention
// ─────────────────────────────────────────────────────────────────────────────

class _WebTopStatCards extends StatelessWidget {
  final DashboardModel data;
  final String? zoneId;
  final String? clusterId;

  const _WebTopStatCards({
    required this.data,
    this.zoneId,
    this.clusterId,
  });

  AllSitesPage _sitesPage({String? initialStatus, String? initialTab}) {
    return AllSitesPage(
      initialStatus: initialStatus,
      initialTab: initialTab,
      initialZoneId: zoneId,
      initialClusterId: clusterId,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ov = data.overview;
    // Total = API `counts.sites` (live + inactive + …), not `active`/`live`.
    final totalSites =
        data.counts.sites > 0 ? data.counts.sites : ov.sites;
    final liveSites = data.counts.live > 0 ? data.counts.live : ov.live;
    final lostSites = data.counts.inactive > 0
        ? data.counts.inactive
        : ov.inactive;
    final specialAttention =
        data.counts.special > 0 ? data.counts.special : ov.special;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _WebStatTile(
                iconAsset: 'assets/icons/dashboard/total_sites.png',
                title: 'Total Sites',
                value: '$totalSites',
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => _sitesPage()),
                  );
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _WebStatTile(
                iconAsset: 'assets/icons/dashboard/live_sites.png',
                title: 'Live Sites',
                value: '$liveSites',
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => _sitesPage(initialStatus: 'LIVE'),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _WebStatTile(
                iconAsset: 'assets/icons/dashboard/special_attention.png',
                title: 'Special Attention',
                value: '$specialAttention',
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          _sitesPage(initialStatus: 'SPECIAL'),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _WebStatTile(
                iconAsset: 'assets/icons/dashboard/lost_sites.png',
                title: 'Lost Sites',
                value: '$lostSites',
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          _sitesPage(initialStatus: 'INACTIVE'),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _WebStatTile extends StatelessWidget {
  final String iconAsset;
  final String title;
  final String value;
  final VoidCallback onTap;

  const _WebStatTile({
    required this.iconAsset,
    required this.title,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFE8EEF5)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F172A).withValues(alpha: 0.04),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF64748B),
                      height: 1.2,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    value,
                    style: GoogleFonts.outfit(
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF0F172A),
                      height: 1.05,
                      letterSpacing: -0.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 40,
              height: 40,
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(
                color: Color(0xFFF1F5F9),
                shape: BoxShape.circle,
              ),
              child: Image.asset(
                iconAsset,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.image_not_supported_outlined,
                  size: 20,
                  color: Color(0xFF94A3B8),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Web Surveys Card (Assigned, Completed, Pending)
// ─────────────────────────────────────────────────────────────────────────────

class _WebSurveysCard extends StatelessWidget {
  final SurveysSummaryModel surveys;
  const _WebSurveysCard({required this.surveys});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          AppSnackBar.info(
            context,
            title: 'Mobile view',
            message:
                'On mobile we show counts only. Open the web app for a better detailed view.',
          );
        },
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFE2E8F0).withValues(alpha: 0.6),width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.025),
                blurRadius: 30,
                offset: const Offset(10, 10),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row( 
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFDBEAFE)),
                    ),
                    child: const Icon(
                      Icons.assignment_turned_in_outlined,
                      size: 18,
                      color: Color(0xFF2563EB),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Surveys',
                    style: GoogleFonts.outfit(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF0F172A),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _SurveyMetricColumn(
                        icon: Icons.person_outline_rounded,
                        iconColor: const Color(0xFF2563EB),
                        label: 'Assigned',
                        value: '${surveys.assigned}',
                      ),
                    ),
                    Container(
                        width: 1, height: 32, color: const Color(0xFFE2E8F0)),
                    Expanded(
                      child: _SurveyMetricColumn(
                        icon: Icons.check_circle_outline_rounded,
                        iconColor: const Color(0xFF059669),
                        label: 'Completed',
                        value: '${surveys.completed}',
                      ),
                    ),
                    Container(
                        width: 1, height: 32, color: const Color(0xFFE2E8F0)),
                    Expanded(
                      child: _SurveyMetricColumn(
                        icon: Icons.hourglass_empty_rounded,
                        iconColor: const Color(0xFFD97706),
                        label: 'Pending',
                        value: '${surveys.pending}',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SurveyMetricColumn extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;

  const _SurveyMetricColumn({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 13, color: iconColor),
            const SizedBox(width: 4),
            Text(
              label,
              style: GoogleFonts.outfit(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF64748B),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: GoogleFonts.outfit(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: const Color(0xFF0F172A),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Web Governance Parameters Grid (Site Visits, MIS/MMR, EHS, HR, R&R)
// ─────────────────────────────────────────────────────────────────────────────

class _WebGovernanceParamsGrid extends StatelessWidget {
  final List<GovernanceParamModel> params;
  final String? dueFrom;
  final String? dueTo;
  final String? zoneId;
  final String? clusterId;
  final String? role;

  const _WebGovernanceParamsGrid({
    required this.params,
    this.dueFrom,
    this.dueTo,
    this.zoneId,
    this.clusterId,
    this.role,
  });

  static bool _isMmrParam(GovernanceParamModel p) {
    final key = p.key.toLowerCase();
    final label = p.label.toLowerCase();
    return key == 'mismmr' ||
        key == 'mis' ||
        key == 'mmr' ||
        key.contains('mis') ||
        key.contains('mmr') ||
        label.contains('mmr') ||
        label.contains('mis');
  }

  static bool _isRrParam(GovernanceParamModel p) {
    final key = p.key.toLowerCase();
    final label = p.label.toLowerCase();
    return key == 'rr' ||
        label == 'r&r' ||
        label.contains('r&r') ||
        label.contains('r & r');
  }

  static bool _isBottomParam(GovernanceParamModel p) =>
      _isMmrParam(p) || _isRrParam(p);

  @override
  Widget build(BuildContext context) {
    if (params.isEmpty) return const SizedBox.shrink();

    final mainParams = params.where((p) => !_isBottomParam(p)).toList();
    final bottomParams = params.where((p) {
      if (!_isBottomParam(p)) return false;
      // Hide R&R from roles without access (e.g. EHS).
      if (_isRrParam(p) && !HiveStorage.canAccessRr) return false;
      return true;
    }).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final isTablet = constraints.maxWidth >= 600;
        final crossAxisCount = isTablet ? 3 : 2;

        Widget wrapCards(List<GovernanceParamModel> list) {
          return LayoutBuilder(
            builder: (context, gridConstraints) {
              const gap = 10.0;
              final totalWidth = gridConstraints.maxWidth;
              final cols = crossAxisCount;
              final cardWidth =
                  (totalWidth - gap * (cols - 1)) / cols;
              // Last incomplete row stretches so no empty gap (e.g. 1 of 2 → full width)
              final rem = list.length % cols;
              final lastRowStart =
                  rem == 0 ? list.length : list.length - rem;

              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (var i = 0; i < list.length; i++)
                    SizedBox(
                      width: (rem != 0 && i >= lastRowStart)
                          ? (totalWidth - gap * (rem - 1)) / rem
                          : cardWidth,
                      child: _GovernanceParamCard(
                        param: list[i],
                        dueFrom: dueFrom,
                        dueTo: dueTo,
                        zoneId: zoneId,
                        clusterId: clusterId,
                        role: role,
                      ),
                    ),
                ],
              );
            },
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Site visit performance dashboard - department',
              style: GoogleFonts.outfit(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: const Color(0xFF64748B),
              ),
            ),
            if (mainParams.isNotEmpty) ...[
              const SizedBox(height: 10),
              wrapCards(mainParams),
            ],
            if (bottomParams.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                () {
                  final hasMmr =
                      bottomParams.any(_WebGovernanceParamsGrid._isMmrParam);
                  final hasRr =
                      bottomParams.any(_WebGovernanceParamsGrid._isRrParam);
                  if (hasMmr && hasRr) return 'MMR / MIS · R&R';
                  if (hasRr) return 'R&R';
                  return 'MMR / MIS';
                }(),
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 8),
              wrapCards(bottomParams),
            ],
          ],
        );
      },
    );
  }
}

IconData _governanceParamIcon(String key) {
  return switch (key) {
    'siteVisits' => Icons.location_on_outlined,
    'misMmr' => Icons.description_outlined,
    'crrm' => Icons.verified_user_outlined,
    'ehs' => Icons.health_and_safety_outlined,
    'hr' => Icons.groups_outlined,
    'ld' => Icons.school_outlined,
    'machine' => Icons.precision_manufacturing_outlined,
    'rr' => Icons.card_giftcard_outlined,
    _ => Icons.assignment_outlined,
  };
}

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

(String from, String to) _thisMonthDueRange() {
  final now = DateTime.now();
  final from = DateTime(now.year, now.month, 1);
  final to = DateTime(now.year, now.month + 1, 0);
  return (_ymd(from), _ymd(to));
}

/// Maps department performance cards → list query filters.
/// Only L&D uses [kind]=TRAINING; all other departments use [role] or [ops].
({bool ops, String? role, String? kind}) _governanceDeptApiFilter(
  GovernanceParamModel param,
) {
  final key = param.key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  final label = param.label.toLowerCase();

  if (key == 'sitevisits' ||
      label.contains('site visit') ||
      label.contains('operation')) {
    return (ops: true, role: null, kind: null);
  }
  if (key == 'mismmr' ||
      key.contains('mis') ||
      key.contains('mmr') ||
      label.contains('mmr') ||
      label.contains('mis')) {
    return (ops: false, role: null, kind: 'MIS,MMR');
  }
  if (key == 'rr' || label.contains('r&r') || label.contains('r & r')) {
    return (ops: false, role: null, kind: 'RR');
  }
  // L&D only → kind=TRAINING (web /ld-training-activities).
  if (key == 'ld' ||
      key.contains('training') ||
      label.contains('l&d') ||
      label.contains('training')) {
    return (ops: false, role: null, kind: 'TRAINING');
  }
  // Everyone else → role codes (never kind=TRAINING).
  if (key == 'ehs' || label.contains('ehs')) {
    return (ops: false, role: 'EHS', kind: null);
  }
  if (key == 'hr' || label == 'hr') {
    return (ops: false, role: 'HR', kind: null);
  }
  if (key == 'crrm' || label.contains('crrm')) {
    return (ops: false, role: 'CRRM', kind: null);
  }
  if (key == 'machine' ||
      key.contains('machinetech') ||
      label.contains('machine')) {
    return (ops: false, role: 'MACHINE_TECHNICIAN', kind: null);
  }
  if (key.contains('clusterhead') || label.contains('cluster head')) {
    return (ops: false, role: 'CLUSTER_HEAD', kind: null);
  }
  if (key.contains('clusterlead') || label.contains('cluster lead')) {
    return (ops: false, role: 'CLUSTER_LEAD', kind: null);
  }
  if (key.contains('groupcluster') || label.contains('group cluster')) {
    return (ops: false, role: 'GROUP_CLUSTER_HEAD', kind: null);
  }
  if (key.contains('facility') ||
      key == 'fgs' ||
      label.contains('facility')) {
    return (ops: false, role: 'FACILITY_MANAGER', kind: null);
  }
  return (ops: false, role: null, kind: null);
}

/// Dashboard role filter suitable for activities API (skip OVERALL / empty).
String? _dashboardRoleForActivities(String? raw) {
  if (raw == null) return null;
  final parts = raw
      .split(',')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .where((e) {
        final u = e.toUpperCase();
        return u != 'OVERALL' && u != 'ALL';
      })
      .toList();
  if (parts.isEmpty) return null;
  return parts.join(',');
}

/// Opens dedicated MMR/MIS or R&R list with optional status + dashboard dates.
void _openMmrOrRrDedicatedPage(
  BuildContext context, {
  required GovernanceParamModel param,
  String? status,
  String? dueFrom,
  String? dueTo,
}) {
  final store = DashboardPeriodStore.instance;
  final from = (dueFrom != null && dueFrom.trim().isNotEmpty)
      ? dueFrom.trim()
      : store.dueFrom;
  final to = (dueTo != null && dueTo.trim().isNotEmpty)
      ? dueTo.trim()
      : store.dueTo;
  final statusBucket =
      (status != null && status.trim().isNotEmpty) ? status.trim() : null;

  if (_WebGovernanceParamsGrid._isRrParam(param)) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RrPage(
          initialDueFrom: from,
          initialDueTo: to,
          initialStatus: statusBucket,
        ),
      ),
    );
    return;
  }
  if (_WebGovernanceParamsGrid._isMmrParam(param)) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MmrMisPage(
          initialDueFrom: from,
          initialDueTo: to,
          initialStatus: statusBucket,
        ),
      ),
    );
  }
}

void _openOverallGovernanceFiltered(
  BuildContext context, {
  required GovernanceParamModel param,
  String? statusBucket,
  String? dueFrom,
  String? dueTo,
  String? zoneId,
  String? clusterId,
  String? role, // dashboard role — used with Operations (ops=1) only
}) {
  final dept = _governanceDeptApiFilter(param);
  // Pass dashboard period as-is (Overall = null dates). Do not force This Month.
  final from =
      (dueFrom != null && dueFrom.trim().isNotEmpty) ? dueFrom.trim() : null;
  final to = (dueTo != null && dueTo.trim().isNotEmpty) ? dueTo.trim() : null;

  // Query rules (match web):
  // - L&D → kind=TRAINING (training activities; no role / no view=overall)
  // - Operations → ops=1 + dashboard role (e.g. CLUSTER_HEAD)
  // - Other dept cards → that card's role / kind only
  final isLdTraining =
      (dept.kind ?? '').toUpperCase().contains('TRAINING');
  final String? listRole;
  if (isLdTraining) {
    listRole = null;
  } else if (dept.ops) {
    listRole = _dashboardRoleForActivities(role);
  } else {
    listRole = dept.role;
  }

  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => ActivitiesPage(
        isTeam: false,
        isOverall: !isLdTraining,
        omitView: isLdTraining,
        showBackButton: true,
        initialStatus: statusBucket,
        initialOps: dept.ops,
        initialRole: listRole,
        initialKind: dept.kind,
        initialZoneId: zoneId,
        initialClusterId: clusterId,
        initialDueFrom: from,
        initialDueTo: to,
        titleOverride: isLdTraining ? 'Training Activities' : null,
        subtitleOverride: isLdTraining
            ? 'Training Governance For Sites In Your Zone And Cluster.'
            : null,
      ),
    ),
  );
}

class _GovernanceParamCard extends StatelessWidget {
  final GovernanceParamModel param;
  final String? dueFrom;
  final String? dueTo;
  final String? zoneId;
  final String? clusterId;
  final String? role;

  const _GovernanceParamCard({
    required this.param,
    this.dueFrom,
    this.dueTo,
    this.zoneId,
    this.clusterId,
    this.role,
  });

  @override
  Widget build(BuildContext context) {
    const orange = Color(0xFFEA580C);
    const ink = Color(0xFF0F172A);
    const muted = Color(0xFF94A3B8);
    final icon = _governanceParamIcon(param.key);

    // Planned = target, Completed = completed,
    // Upcoming = pending (not yet due), Overdue = due (past due).
    final planned = param.target;
    final completed = param.completed;
    final upcoming = param.pending;
    final overdue = param.due;
    final momDone = param.momCompleted;
    final momPend = param.momPending;
    // MMR / R&R have no MOM metrics on the dashboard card.
    final showMomRows = !_WebGovernanceParamsGrid._isMmrParam(param) &&
        !_WebGovernanceParamsGrid._isRrParam(param);

    Widget metricRow({
      required IconData leading,
      required String label,
      required int value,
      required Color color,
      VoidCallback? onTap,
      bool circled = false,
      bool isLast = false,
    }) {
      final tappable = onTap != null;
      final row = Padding(
        padding: EdgeInsets.fromLTRB(0, 2, 0, isLast ? 2 : 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (circled)
              Container(
                width: 15,
                height: 15,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  border: Border.all(color: muted, width: 1.2),
                ),
                child: Icon(leading, size: 9, color: muted),
              )
            else
              Icon(leading, size: 15, color: muted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: ink,
                ),
              ),
            ),
            Text(
              '$value',
              style: GoogleFonts.outfit(
                fontSize: 13.5,
                fontWeight: FontWeight.w400,
                color: color,
              ),
            ),
            if (tappable) ...[
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: muted.withValues(alpha: 0.7),
              ),
            ],
          ],
        ),
      );

      if (!tappable) return row;

      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: row,
        ),
      );
    }

    void open({String? status}) {
      // MMR / R&R → dedicated pages (same as before); others → Overall Governance.
      if (_WebGovernanceParamsGrid._isMmrParam(param) ||
          _WebGovernanceParamsGrid._isRrParam(param)) {
        _openMmrOrRrDedicatedPage(
          context,
          param: param,
          status: status,
          dueFrom: dueFrom,
          dueTo: dueTo,
        );
        return;
      }
      _openOverallGovernanceFiltered(
        context,
        param: param,
        statusBucket: status,
        dueFrom: dueFrom,
        dueTo: dueTo,
        zoneId: zoneId,
        clusterId: clusterId,
        role: role,
      );
    }

    void openMom({required int tabIndex}) {
      final from =
          (dueFrom != null && dueFrom!.trim().isNotEmpty) ? dueFrom!.trim() : null;
      final to =
          (dueTo != null && dueTo!.trim().isNotEmpty) ? dueTo!.trim() : null;
      // Match web MOM query (same as activities for that card):
      // - Operations → ops=1 + dashboard role
      // - L&D → kind=TRAINING
      // - Other depts → that card's role / kind only
      final dept = _governanceDeptApiFilter(param);
      final bool isLdTraining =
          (dept.kind ?? '').toUpperCase().contains('TRAINING');
      final String? momRole;
      if (isLdTraining) {
        momRole = null;
      } else if (dept.ops) {
        momRole = _dashboardRoleForActivities(role);
      } else {
        momRole = dept.role;
      }
      final isLdMom =
          HiveStorage.isLdRole && !HiveStorage.isSuperAdminOrCoo;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => isLdMom
              ? LdTrainingMomsPage(
                  showBackButton: true,
                  initialTabIndex: tabIndex,
                )
              : MomPage(
                  showBackButton: true,
                  fromDashboard: true,
                  initialTabIndex: tabIndex,
                  initialFromDate: from,
                  initialToDate: to,
                  initialOps: dept.ops ? true : null,
                  initialRole: momRole,
                  initialKind: dept.kind,
                ),
        ),
      );
    }

    // Flush grey header (no top/left/right padding on card)
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFEEF2F7)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.05),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            color: const Color(0xFFF1F5F9),
            child: InkWell(
              onTap: () => open(),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (param.key == 'siteVisits' ||
                              param.label.toLowerCase().contains('site visit'))
                          ? 'Operations'
                          : param.label,
                      style: GoogleFonts.outfit(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: ink,
                        height: 1.15,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(icon, size: 22, color: muted),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Planned',
                                style: GoogleFonts.outfit(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w400,
                                  color: muted,
                                ),
                              ),
                              Text(
                                '$planned',
                                style: GoogleFonts.outfit(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w600,
                                  color: orange,
                                  height: 1.05,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Column(
              children: [
                metricRow(
                  leading: Icons.check_rounded,
                  label: 'Completed',
                  value: completed,
                  color: ink,
                  circled: true,
                  onTap: () => open(status: 'completed'),
                ),
                metricRow(
                  leading: Icons.schedule_rounded,
                  label: 'Upcoming',
                  value: upcoming,
                  color: ink,
                  onTap: () => open(status: 'pending'),
                ),
                metricRow(
                  leading: Icons.warning_amber_rounded,
                  label: 'Overdue',
                  value: overdue,
                  color: overdue > 0 ? const Color(0xFFDC2626) : ink,
                  onTap: () => open(status: 'due'),
                  isLast: !showMomRows,
                ),
                if (showMomRows) ...[
                  metricRow(
                    leading: Icons.mail_outline_rounded,
                    label: 'MOM Done',
                    value: momDone,
                    color: ink,
                    onTap: () => openMom(tabIndex: 2),
                  ),
                  metricRow(
                    leading: Icons.mark_email_unread_outlined,
                    label: 'MOM Pend',
                    value: momPend,
                    color: ink,
                    onTap: () => openMom(tabIndex: 1),
                    isLast: true,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Web Key Alerts & Upcoming Activities Card
// ─────────────────────────────────────────────────────────────────────────────

class _WebAlertsAndUpcomingCard extends StatelessWidget {
  final List<KeyAlertModel> alerts;
  final List<UpcomingActivityModel> upcoming;

  const _WebAlertsAndUpcomingCard({
    required this.alerts,
    required this.upcoming,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Key Alerts (no outer wrapper container)
        InkWell(
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const NotificationsPage(),
              ),
            );
          },
          borderRadius: BorderRadius.circular(10),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFFDBEAFE)),
                ),
                child: const Icon(
                  Icons.notifications_none_rounded,
                  size: 17,
                  color: Color(0xFF0284C7),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'Key Alerts',
                style: GoogleFonts.outfit(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0F172A),
                ),
              ),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFE0F2FE),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${alerts.length}',
                  style: GoogleFonts.outfit(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF0284C7),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (alerts.isEmpty)
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No Critical Alerts In Your Allocation.',
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF94A3B8),
                ),
              ),
            ),
          )
        else
          for (final a in alerts) _KeyAlertItemCard(alert: a),
        const SizedBox(height: 14),

        // ── Upcoming Activities
        _UpcomingActivitiesSection(upcoming: upcoming),
      ],
    );
  }
}

class _UpcomingActivitiesSection extends StatefulWidget {
  final List<UpcomingActivityModel> upcoming;

  const _UpcomingActivitiesSection({required this.upcoming});

  @override
  State<_UpcomingActivitiesSection> createState() =>
      _UpcomingActivitiesSectionState();
}

class _UpcomingActivitiesSectionState
    extends State<_UpcomingActivitiesSection> {
  static const int _previewCount = 5;

  void _openAllUpcomingPage(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => UpcomingActivitiesPage(upcoming: widget.upcoming),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final upcoming = widget.upcoming;
    final itemsToDisplay = upcoming.take(_previewCount).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Upcoming Activities (no outer wrapper container)
        Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFDBEAFE)),
              ),
              child: const Icon(
                Icons.calendar_month_outlined,
                size: 17,
                color: Color(0xFF2563EB),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              'Upcoming Activities',
              style: GoogleFonts.outfit(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF0F172A),
              ),
            ),
            if (upcoming.isNotEmpty) ...[
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${upcoming.length}',
                  style: GoogleFonts.outfit(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF2563EB),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        if (upcoming.isEmpty)
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No Upcoming Visits In Your Allocation. New Dates Will Appear Here.',
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF94A3B8),
                ),
              ),
            ),
          )
        else ...[
          for (final u in itemsToDisplay)
            UpcomingActivityItemCard(activity: u),
          if (upcoming.length > _previewCount) ...[
            const SizedBox(height: 6),
            InkWell(
              onTap: () => _openAllUpcomingPage(context),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFDBEAFE)),
                ),
                alignment: Alignment.center,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'View All',
                      style: GoogleFonts.outfit(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF2563EB),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.arrow_forward_rounded,
                      size: 16,
                      color: Color(0xFF2563EB),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _KeyAlertItemCard extends StatelessWidget {
  final KeyAlertModel alert;
  const _KeyAlertItemCard({required this.alert});

  void _openAlertTarget(BuildContext context) {
    final href = alert.href;
    final store = DashboardPeriodStore.instance;
    final dueStatus =
        href.contains('statusBucket=due') ? 'due' : null;
    final isLd = HiveStorage.isLdRole && !HiveStorage.isSuperAdminOrCoo;

    // L&D overdue alert → kind=TRAINING&statusBucket=due (no view).
    // Others → view=below&statusBucket=due (Team Governance).
    ActivitiesPage ldTrainingPage({String? status}) => ActivitiesPage(
          isTeam: false,
          omitView: true,
          showBackButton: true,
          initialKind: 'TRAINING',
          initialStatus: status,
          initialDueFrom: store.dueFrom,
          initialDueTo: store.dueTo,
          titleOverride: 'Training Activities',
          subtitleOverride:
              'Training Governance For Sites In Your Zone And Cluster.',
        );
    ActivitiesPage teamPage({String? status}) => ActivitiesPage(
          isTeam: true,
          showBackButton: true,
          initialStatus: status,
          initialDueFrom: store.dueFrom,
          initialDueTo: store.dueTo,
        );
    if (href.contains('statusBucket=due') || href.contains('activities')) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => isLd
              ? ldTrainingPage(status: dueStatus)
              : teamPage(status: dueStatus),
        ),
      );
    } else if (href.contains('renewals')) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const RenewalSitesPage()),
      );
    } else if (href.contains('issues')) {
      // Open-issues key alert → land on Issues with Open filter applied.
      final wantsOpen = alert.title.toLowerCase().contains('open') ||
          href.toLowerCase().contains('status=open') ||
          href.toLowerCase().contains('status=OPEN') ||
          href.toLowerCase().contains('open');
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => IssuesPage(
            initialStatus: wantsOpen ? 'OPEN' : null,
          ),
        ),
      );
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => teamPage()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tone = alert.tone.toLowerCase();
    final isRed = tone == 'red' || alert.title.toLowerCase().contains('overdue');
    final isOrange = tone == 'orange' ||
        tone == 'amber' ||
        alert.title.toLowerCase().contains('renew');

    final avatarBg = isRed
        ? const Color(0xFFDC6B6B)
        : (isOrange ? const Color(0xFFE59A4C) : const Color(0xFF5B9BD5));

    String avatarTag = 'OPEN';
    if (isRed) {
      avatarTag = 'DUE';
    } else if (isOrange) {
      final m = RegExp(r'(\d+)').firstMatch(alert.title);
      avatarTag = m != null ? '${m.group(1)}D' : '30D';
    }

    final timeLabel = alert.time?.trim();
    final hasTime = timeLabel != null && timeLabel.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: () => _openAlertTarget(context),
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 14,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Soft solid coral/amber/blue squircle avatar matching reference design
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: avatarBg,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    avatarTag,
                    style: GoogleFonts.outfit(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                // Alert title, optional time, and message
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              alert.title,
                              style: GoogleFonts.outfit(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF111827),
                                height: 1.2,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (hasTime) ...[
                            const SizedBox(width: 8),
                            Text(
                              timeLabel,
                              style: GoogleFonts.outfit(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (alert.detail.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          alert.detail,
                          style: GoogleFonts.outfit(
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                            color: const Color(0xFF525866),
                            height: 1.35,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Unique & Attractive Divider between Stat Cards and Due Sites
// ─────────────────────────────────────────────────────────────────────────────

class _DueSitesDivider extends StatelessWidget {
  const _DueSitesDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          // Left gradient line fading from transparent to sky blue
          Expanded(
            child: Container(
              height: 1.5,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.transparent,
                    Color(0xFFE2E8F0),
                    Color(0xFF93C5FD),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),

          // Left diamond accent
          Container(
            width: 4,
            height: 4,
            transform: Matrix4.rotationZ(0.785398),
            decoration: const BoxDecoration(color: Color(0xFF60A5FA)),
          ),
          const SizedBox(width: 8),

          // Center unique decorative capsule
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4.5),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFE2E8F0), width: 1.0),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF3B82F6).withValues(alpha: 0.08),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Glowing pulsating status beacon
                Container(
                  width: 6.5,
                  height: 6.5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [Color(0xFFF97316), Color(0xFFEF4444)],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.55),
                        blurRadius: 4,
                        spreadRadius: 0.5,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6.5),
                Text(
                  'RENEWAL WATCH',
                  style: GoogleFonts.outfit(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: const Color(0xFF334155),
                  ),
                ),
                const SizedBox(width: 5),
                const Icon(
                  Icons.auto_awesome,
                  size: 11,
                  color: Color(0xFFF59E0B),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),

          // Right diamond accent
          Container(
            width: 4,
            height: 4,
            transform: Matrix4.rotationZ(0.785398),
            decoration: const BoxDecoration(color: Color(0xFF60A5FA)),
          ),
          const SizedBox(width: 8),

          // Right gradient line fading from sky blue to transparent
          Expanded(
            child: Container(
              height: 1.5,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0xFF93C5FD),
                    Color(0xFFE2E8F0),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Due sites bar (Calendar icon + Due Sites + 30/60/90 Cards)
// ─────────────────────────────────────────────────────────────────────────────

typedef DueSitesBar = _DueSitesBar;

class _DueSitesBar extends StatefulWidget {
  final RenewalCountsModel renewals;
  const _DueSitesBar({required this.renewals});

  @override
  State<_DueSitesBar> createState() => _DueSitesBarState();
}

class _DueSitesBarState extends State<_DueSitesBar> {
  /// '30' | '60' | '90' | 'pending' | null
  String? _selectedBucket;

  List<RenewalItemModel> _itemsForBucket(RenewalCountsModel r, String bucket) {
    switch (bucket) {
      case '30':
        return r.items30;
      case '60':
        return r.items60;
      case '90':
        return r.items90;
      case 'pending':
        return r.itemsPending;
      default:
        return const [];
    }
  }

  int _countForBucket(RenewalCountsModel r, String bucket) {
    switch (bucket) {
      case '30':
        return r.d30;
      case '60':
        return r.d60;
      case '90':
        return r.d90;
      case 'pending':
        return r.pending;
      default:
        return 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.renewals;

    Widget card({
      required String bucket,
      required String label,
      required int count,
      required Color lightColor,
      required Color darkColor,
      required IconData icon,
    }) {
      return Expanded(
        child: _DueSiteIntervalCard(
          label: label,
          count: count,
          lightColor: lightColor,
          darkColor: darkColor,
          icon: icon,
          isSelected: _selectedBucket == bucket,
          onTap: () {
            setState(() {
              _selectedBucket = _selectedBucket == bucket ? null : bucket;
            });
          },
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0xFFDCE7F6), width: 0),
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFC7DBFA).withValues(alpha: 0.4),
            blurRadius: 18,
            offset: const Offset(0, 5),
            spreadRadius: 0,
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const RenewalSitesPage()),
              );
            },
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Image.asset(
                    'assets/icons/dashboard/due_sites_calendar.png',
                    width: 28,
                    height: 28,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Icon(
                      Icons.warning_amber_rounded,
                      color: Color(0xFFEF384F),
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Clients under Renewal',
                      softWrap: true,
                      style: GoogleFonts.outfit(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF0C2340),
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: Color(0xFF94A3B8),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              card(
                bucket: '30',
                label: '30 Days',
                count: r.d30,
                lightColor: const Color(0xFFFFE4E8),
                darkColor: const Color(0xFFD32F45),
                icon: Icons.calendar_month_rounded,
              ),
              const SizedBox(width: 6),
              card(
                bucket: '60',
                label: '60 Days',
                count: r.d60,
                lightColor: const Color(0xFFFFF0D6),
                darkColor: const Color(0xFFE07000),
                icon: Icons.calendar_month_rounded,
              ),
              const SizedBox(width: 6),
              card(
                bucket: '90',
                label: '90 Days',
                count: r.d90,
                lightColor: const Color(0xFFDCEBFF),
                darkColor: const Color(0xFF1565C0),
                icon: Icons.calendar_month_rounded,
              ),
              const SizedBox(width: 6),
              card(
                bucket: 'pending',
                label: 'Pending',
                count: r.pending,
                lightColor: const Color(0xFFE8EEFF),
                darkColor: const Color(0xFF4F7CFF),
                icon: Icons.pending_actions_rounded,
              ),
            ],
          ),
          if (_selectedBucket != null) ...[
            const SizedBox(height: 12),
            _RenewalDetailsList(
              bucket: _selectedBucket!,
              items: _itemsForBucket(r, _selectedBucket!),
              totalCount: _countForBucket(r, _selectedBucket!),
              onClose: () => setState(() => _selectedBucket = null),
            ),
          ],
        ],
      ),
    );
  }
}

class _DueSiteIntervalCard extends StatelessWidget {
  final String label;
  final int count;
  final Color lightColor;
  final Color darkColor;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _DueSiteIntervalCard({
    required this.label,
    required this.count,
    required this.lightColor,
    required this.darkColor,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: SizedBox(
          height: 86,
          child: Stack(
            alignment: Alignment.topCenter,
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                top: 12,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.fromLTRB(2, 20, 2, 6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: isSelected ? darkColor : const Color(0xFFE2E8F0),
                      width: isSelected ? 1.5 : 0.8,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: isSelected
                            ? darkColor.withValues(alpha: 0.18)
                            : Colors.black.withValues(alpha: 0.04),
                        blurRadius: isSelected ? 8 : 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.outfit(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF486581),
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$count',
                        style: GoogleFonts.outfit(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          color: const Color(0xFF0A2540),
                          height: 1.0,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: lightColor,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                      boxShadow: [
                        BoxShadow(
                          color: darkColor.withValues(alpha: 0.12),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                    child: Icon(icon, size: 14, color: darkColor),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RenewalDetailsList extends StatelessWidget {
  final String bucket;
  final List<RenewalItemModel> items;
  final int totalCount;
  final VoidCallback onClose;

  static const int _previewLimit = 5;

  const _RenewalDetailsList({
    required this.bucket,
    required this.items,
    required this.totalCount,
    required this.onClose,
  });

  String get _title {
    final n = totalCount > 0 ? totalCount : items.length;
    if (bucket == 'pending') return 'Renewal Pending ($n)';
    return 'Due in $bucket Days ($n)';
  }

  void _openRenewalsPage(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RenewalSitesPage(initialWindow: bucket),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final preview = items.take(_previewLimit).toList();
    final showViewAll =
        totalCount > _previewLimit || items.length > _previewLimit;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _title,
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.secondary,
                  ),
                ),
              ),
              GestureDetector(
                onTap: onClose,
                child: const Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: _kSlate,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (items.isEmpty)
            Text(
              'No sites in this interval.',
              style: GoogleFonts.outfit(fontSize: 11, color: _kSlate),
            )
          else
            ...preview.map(
              (item) => InkWell(
                onTap: item.id.isEmpty
                    ? null
                    : () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => SiteDetailPage(siteId: item.id),
                          ),
                        );
                      },
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.apartment_rounded,
                        size: 14,
                        color: _kBlue,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              style: GoogleFonts.outfit(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.secondary,
                              ),
                            ),
                            Text(
                              '${item.clusterName} · ${item.zoneName}',
                              style: GoogleFonts.outfit(
                                fontSize: 10,
                                color: _kSlate,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Text(
                          '${item.daysRemaining}d left',
                          style: GoogleFonts.outfit(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: item.daysRemaining <= 7
                                ? const Color(0xFFEF4444)
                                : const Color(0xFFF59E0B),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (showViewAll) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => _openRenewalsPage(context),
                style: TextButton.styleFrom(
                  foregroundColor: _kBlue,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  'View All',
                  style: GoogleFonts.outfit(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Sites By Zone — Teal Capsule Progress Bars + View All
// ─────────────────────────────────────────────────────────────────────────────

class SitesByZoneCard extends StatelessWidget {
  final List<GeographyItemModel> geography;
  final List<ZoneModel> zones;
  const SitesByZoneCard({
    super.key,
    required this.geography,
    required this.zones,
  });

  @override
  Widget build(BuildContext context) {
    // Prefer geography if available; otherwise fallback to zones
    final displayItems = geography.isNotEmpty
        ? geography.map((g) => (name: g.name, sites: g.sites)).toList()
        : zones.map((z) => (name: z.name, sites: z.sites)).toList();

    final hasSites = displayItems.any((g) => g.sites > 0);
    final maxSites = displayItems.fold<int>(
      1,
      (m, g) => g.sites > m ? g.sites : m,
    );

    return _WCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.location_on_rounded,
                color: Color(0xFF2563EB),
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                'Sites By Zone',
                style: GoogleFonts.outfit(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0F172A),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (displayItems.isEmpty || !hasSites)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
              alignment: Alignment.center,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(
                      color: Color(0xFFF1F5F9),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.domain_disabled_rounded,
                      color: Color(0xFF94A3B8),
                      size: 22,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'No sites allocated yet',
                    style: GoogleFonts.outfit(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Sites allocated to your zones will appear here',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            )
          else
            ...displayItems.map((g) {
              final frac = maxSites == 0 ? 0.0 : g.sites / maxSites;
              return InkWell(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const AllSitesPage()),
                  );
                },
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    children: [
                      StateAvatar(name: g.name, size: 22),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 85,
                        child: Text(
                          g.name,
                          style: GoogleFonts.outfit(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF0F172A),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Stack(
                          children: [
                            Container(
                              height: 10,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            FractionallySizedBox(
                              widthFactor: frac.clamp(0.06, 1.0),
                              child: Container(
                                height: 10,
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [
                                      Color(0xFF0D9488),
                                      Color(0xFF14B8A6),
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      SizedBox(
                        width: 20,
                        child: Text(
                          '${g.sites}',
                          textAlign: TextAlign.end,
                          style: GoogleFonts.outfit(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF0F172A),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}

typedef _SitesByZoneCard = SitesByZoneCard;

// ─────────────────────────────────────────────────────────────────────────────
// Governance Overview (3D segmented ring + bullets)
// ─────────────────────────────────────────────────────────────────────────────

class GovernanceCard extends StatefulWidget {
  final OverviewModel overview;
  final String? selectedRoleLabel;
  final String? selectedZoneLabel;
  final String? selectedClusterLabel;

  const GovernanceCard({
    super.key,
    required this.overview,
    this.selectedRoleLabel,
    this.selectedZoneLabel,
    this.selectedClusterLabel,
  });

  @override
  State<GovernanceCard> createState() => _GovernanceCardState();
}

typedef _RingCategoryLayout = ({
  String status,
  String label,
  int count,
  Color color,
  Color accentColor,
  double start,
  double end,
  int blocksInCat,
  int heightLayers,
});

class _GovernanceCardState extends State<GovernanceCard> {
  // Planned / Upcoming / Completed / Overdue (Pending removed)
  static const _plannedColor = Color(0xFFFF8F70);
  static const _upcomingColor = Color(0xFFF59E0B);
  static const _completedColor = Color(0xFF7BDB8A);
  static const _overdueColor = Color(0xFFEF4444);

  String? _highlightedStatus;

  bool get _isLdUser =>
      HiveStorage.isLdRole && !HiveStorage.isSuperAdminOrCoo;

  void _openActivities(BuildContext context, {String? status}) {
    // L&D → Training Activities (kind=TRAINING).
    // Others → overall + includeTraining + same role/dates as /api/dashboard.
    final dash = context.read<DashboardBloc>().state;
    final String? dueFrom = switch (dash) {
      DashboardLoaded(:final selectedDueFrom) => selectedDueFrom,
      DashboardLoading(:final selectedDueFrom) => selectedDueFrom,
      _ => DashboardPeriodStore.instance.dueFrom,
    };
    final String? dueTo = switch (dash) {
      DashboardLoaded(:final selectedDueTo) => selectedDueTo,
      DashboardLoading(:final selectedDueTo) => selectedDueTo,
      _ => DashboardPeriodStore.instance.dueTo,
    };
    // Same filters as /api/dashboard?role=&dueFrom=&dueTo=
    final String? selectedRole = switch (dash) {
      DashboardLoaded(:final selectedRole) => selectedRole,
      DashboardLoading(:final selectedRole) => selectedRole,
      _ => null,
    };
    final String? selectedZoneId = switch (dash) {
      DashboardLoaded(:final selectedZoneId) => selectedZoneId,
      DashboardLoading(:final selectedZoneId) => selectedZoneId,
      _ => null,
    };
    final String? selectedClusterId = switch (dash) {
      DashboardLoaded(:final selectedClusterId) => selectedClusterId,
      DashboardLoading(:final selectedClusterId) => selectedClusterId,
      _ => null,
    };
    final store = DashboardPeriodStore.instance;
    final from = (dueFrom != null && dueFrom.trim().isNotEmpty)
        ? dueFrom.trim()
        : store.dueFrom;
    final to = (dueTo != null && dueTo.trim().isNotEmpty)
        ? dueTo.trim()
        : store.dueTo;
    final chartRole = _dashboardRoleForActivities(selectedRole);

    if (_isLdUser) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ActivitiesPage(
            isTeam: false,
            omitView: true,
            showBackButton: true,
            initialKind: 'TRAINING',
            initialStatus: status,
            initialZoneId: selectedZoneId,
            initialClusterId: selectedClusterId,
            initialDueFrom: from,
            initialDueTo: to,
            titleOverride: 'Training Activities',
            subtitleOverride:
                'Training Governance For Sites In Your Zone And Cluster.',
          ),
        ),
      );
      return;
    }

    // Chart tap → same role + dates as dashboard overview request.
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ActivitiesPage(
          isTeam: false,
          isOverall: true,
          showBackButton: true,
          initialStatus: status,
          initialIncludeTraining: true,
          initialRole: chartRole,
          initialZoneId: selectedZoneId,
          initialClusterId: selectedClusterId,
          initialDueFrom: from,
          initialDueTo: to,
        ),
      ),
    );
  }

  static List<_RingCategoryLayout> _computeCategories({
    required int planned,
    required int upcoming,
    required int completed,
    required int overdue,
    required int total,
  }) {
    if (total <= 0) return const [];
    const ringSpan = math.pi * 2;
    const ringStart = -math.pi / 2;
    const categoryGap = 0.04;
    final maxCount = [
      planned,
      upcoming,
      completed,
      overdue,
    ].fold<int>(1, (a, b) => math.max(a, b));

    final raw = <({
      String status,
      String label,
      int count,
      Color color,
      Color accentColor,
    })>[
      (
        status: 'planned',
        label: 'Planned',
        count: planned,
        color: _plannedColor,
        accentColor: const Color(0xFFEA580C),
      ),
      (
        status: 'pending',
        label: 'Upcoming',
        count: upcoming,
        color: _upcomingColor,
        accentColor: const Color(0xFFD97706),
      ),
      (
        status: 'completed',
        label: 'Completed',
        count: completed,
        color: _completedColor,
        accentColor: const Color(0xFF059669),
      ),
      (
        status: 'due',
        label: 'Overdue',
        count: overdue,
        color: _overdueColor,
        accentColor: const Color(0xFFDC2626),
      ),
    ].where((c) => c.count > 0).toList();

    if (raw.isEmpty) return const [];

    final usableRing = ringSpan - (categoryGap * raw.length);
    final result = <_RingCategoryLayout>[];
    var cursor = ringStart;

    for (final cat in raw) {
      final share = cat.count / total;
      final sweep = (usableRing * share).clamp(0.06, usableRing);
      final blocksInCat = math.max(2, (share * 12).round().clamp(2, 16));
      final heightLayers = 3 + ((cat.count / maxCount) * 7).round();
      result.add((
        status: cat.status,
        label: cat.label,
        count: cat.count,
        color: cat.color,
        accentColor: cat.accentColor,
        start: cursor,
        end: cursor + sweep,
        blocksInCat: blocksInCat,
        heightLayers: heightLayers,
      ));
      cursor += sweep + categoryGap;
    }
    return result;
  }

  void _selectSegmentAt(
    Offset localPosition,
    Size size,
    List<_RingCategoryLayout> categories, {
    bool toggleIfSame = false,
  }) {
    if (categories.isEmpty) return;
    final center = Offset(size.width * 0.50, size.height * 0.48);
    final dx = localPosition.dx - center.dx;
    final dy = localPosition.dy - center.dy;

    var angle = math.atan2(dy, dx);
    const ringStart = -math.pi / 2;
    while (angle < ringStart) {
      angle += math.pi * 2;
    }
    while (angle >= ringStart + math.pi * 2) {
      angle -= math.pi * 2;
    }

    _RingCategoryLayout? matched;
    for (final cat in categories) {
      if (angle >= cat.start && angle <= cat.end) {
        matched = cat;
        break;
      }
    }

    // Snap to closest category if press landed inside a small category gap
    if (matched == null) {
      var bestDist = double.infinity;
      for (final cat in categories) {
        final mid = (cat.start + cat.end) / 2;
        final d = (angle - mid).abs();
        if (d < bestDist) {
          bestDist = d;
          matched = cat;
        }
      }
    }

    if (matched == null) return;
    if (toggleIfSame && _highlightedStatus == matched.status) {
      setState(() => _highlightedStatus = null);
    } else if (_highlightedStatus != matched.status) {
      setState(() => _highlightedStatus = matched!.status);
    }
  }

  @override
  Widget build(BuildContext context) {
    final upcoming = widget.overview.governancePending;
    final completed = widget.overview.governanceCompleted;
    final overdue = widget.overview.governanceDue;
    // Planned = Upcoming + Completed + Overdue (Pending removed).
    final planned = upcoming + completed + overdue;
    // Ring breakdown excludes Planned (it's the total of the other three).
    final ringTotal = upcoming + completed + overdue;
    final categories = _computeCategories(
      planned: 0,
      upcoming: upcoming,
      completed: completed,
      overdue: overdue,
      total: ringTotal,
    );
    final compliancePct = widget.overview.compliancePct;
    final roleLabel = widget.selectedRoleLabel?.trim();
    final zoneLabel = widget.selectedZoneLabel?.trim();
    final clusterLabel = widget.selectedClusterLabel?.trim();
    final hasRoleHighlight =
        roleLabel != null && roleLabel.isNotEmpty;
    final hasZoneHighlight =
        zoneLabel != null && zoneLabel.isNotEmpty;
    final hasClusterHighlight =
        clusterLabel != null && clusterLabel.isNotEmpty;
    final hasFilterHighlights =
        hasRoleHighlight || hasZoneHighlight || hasClusterHighlight;

    Widget filterChip({
      required IconData icon,
      required String label,
      required Color fg,
      required Color bg,
      required Color border,
    }) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 5),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 110),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.outfit(
                  fontWeight: FontWeight.w700,
                  fontSize: 11.5,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
      );
    }

    _RingCategoryLayout? highlightedCat;
    if (_highlightedStatus != null) {
      for (final c in categories) {
        if (c.status == _highlightedStatus) {
          highlightedCat = c;
          break;
        }
      }
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: _highlightedStatus != null
          ? () => setState(() => _highlightedStatus = null)
          : null,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(18, 18, 16, 18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: const Color(0xFFE8EEF5)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF94A3B8).withValues(alpha: 0.22),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFFEFF6FF), Color(0xFFE0E7FF)],
                    ),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFDBEAFE)),
                  ),
                  child: const Icon(
                    Icons.pie_chart_rounded,
                    color: Color(0xFF3B66F5),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Governance Visit Performance',
                        style: GoogleFonts.outfit(
                          fontWeight: FontWeight.w700,
                          fontSize: 16.5,
                          color: const Color(0xFF0F172A),
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        'Planned · Upcoming · Completed · Overdue',
                        style: GoogleFonts.outfit(
                          fontWeight: FontWeight.w500,
                          fontSize: 11.5,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                if (hasFilterHighlights)
                  Flexible(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        reverse: true,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (hasZoneHighlight) ...[
                              filterChip(
                                icon: Icons.location_city_rounded,
                                label: zoneLabel!,
                                fg: const Color(0xFF1D4ED8),
                                bg: const Color(0xFFEFF6FF),
                                border: const Color(0xFFBFDBFE),
                              ),
                              const SizedBox(width: 6),
                            ],
                            if (hasClusterHighlight) ...[
                              filterChip(
                                icon: Icons.apartment_rounded,
                                label: clusterLabel!,
                                fg: const Color(0xFF0F766E),
                                bg: const Color(0xFFF0FDFA),
                                border: const Color(0xFF99F6E4),
                              ),
                              const SizedBox(width: 6),
                            ],
                            if (hasRoleHighlight)
                              filterChip(
                                icon: Icons.person_outline_rounded,
                                label: roleLabel!,
                                fg: const Color(0xFFEA580C),
                                bg: const Color(0xFFFFF7ED),
                                border: const Color(0xFFFDBA74),
                              ),
                          ],
                        ),
                      ),
                    ),
                  )
                else if (compliancePct > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFA7F3D0)),
                    ),
                    child: Text(
                      '${compliancePct.round()}% on track',
                      style: GoogleFonts.outfit(
                        fontWeight: FontWeight.w700,
                        fontSize: 11.5,
                        color: const Color(0xFF059669),
                      ),
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFFF0F5FF), Color(0xFFE0ECFF)],
                      ),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFBFDBFE)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Total',
                          style: GoogleFonts.outfit(
                            fontWeight: FontWeight.w600,
                            fontSize: 11.5,
                            color: const Color(0xFF3B82F6),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '$planned',
                          style: GoogleFonts.outfit(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            color: const Color(0xFF1E3A8A),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Container(height: 1, color: const Color(0xFFF1F5F9)),
            const SizedBox(height: 16),
            if (planned == 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text(
                    'No governance activities yet',
                    style: GoogleFonts.outfit(
                      fontSize: 13,
                      color: const Color(0xFF94A3B8),
                    ),
                  ),
                ),
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    flex: 6,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _GovStatusTile(
                          color: _plannedColor,
                          bgColor: const Color(0xFFFFF4F0),
                          borderColor: const Color(0xFFFED7CA),
                          accentColor: const Color(0xFFEA580C),
                          icon: Icons.flag_rounded,
                          count: planned,
                          label: 'Planned',
                          isHighlighted: _highlightedStatus == 'planned',
                          onTap: () =>
                              _openActivities(context, status: 'planned'),
                        ),
                        const SizedBox(height: 7),
                        _GovStatusTile(
                          color: _upcomingColor,
                          bgColor: const Color(0xFFFFFBEB),
                          borderColor: const Color(0xFFFDE68A),
                          accentColor: const Color(0xFFD97706),
                          icon: Icons.schedule_rounded,
                          count: upcoming,
                          label: 'Upcoming',
                          isHighlighted: _highlightedStatus == 'pending',
                          onTap: () =>
                              _openActivities(context, status: 'pending'),
                        ),
                        const SizedBox(height: 7),
                        _GovStatusTile(
                          color: _completedColor,
                          bgColor: const Color(0xFFECFDF5),
                          borderColor: const Color(0xFFBBF7D0),
                          accentColor: const Color(0xFF059669),
                          icon: Icons.check_circle_rounded,
                          count: completed,
                          label: 'Completed',
                          isHighlighted: _highlightedStatus == 'completed',
                          onTap: () =>
                              _openActivities(context, status: 'completed'),
                        ),
                        const SizedBox(height: 7),
                        _GovStatusTile(
                          color: _overdueColor,
                          bgColor: const Color(0xFFFEF2F2),
                          borderColor: const Color(0xFFFECACA),
                          accentColor: const Color(0xFFDC2626),
                          icon: Icons.warning_amber_rounded,
                          count: overdue,
                          label: 'Overdue',
                          isHighlighted: _highlightedStatus == 'due',
                          onTap: () =>
                              _openActivities(context, status: 'due'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 5,
                    child: LayoutBuilder(
                      builder: (context, chartConstraints) {
                        const chartHeight = 196.0;
                        final chartSize = Size(
                          chartConstraints.maxWidth,
                          chartHeight,
                        );
                        final ringPctBase =
                            ringTotal > 0 ? ringTotal : planned;
                        return SizedBox(
                          height: chartHeight,
                          child: Stack(
                            clipBehavior: Clip.none,
                            alignment: Alignment.center,
                            children: [
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTapUp: (details) => _selectSegmentAt(
                                  details.localPosition,
                                  chartSize,
                                  categories,
                                  toggleIfSame: true,
                                ),
                                child: SizedBox.expand(
                                  child: CustomPaint(
                                    painter: _Segmented3DRingPainter(
                                      categories: categories,
                                      total: ringPctBase,
                                      highlightedStatus: _highlightedStatus,
                                    ),
                                  ),
                                ),
                              ),
                              if (highlightedCat != null)
                                Positioned(
                                  top: -4,
                                  child: IgnorePointer(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0F172A),
                                        borderRadius: BorderRadius.circular(12),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black
                                                .withValues(alpha: 0.18),
                                            blurRadius: 10,
                                            offset: const Offset(0, 3),
                                          ),
                                        ],
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            width: 8,
                                            height: 8,
                                            decoration: BoxDecoration(
                                              color: highlightedCat.color,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            '${highlightedCat.label} · ${highlightedCat.count}',
                                            style: GoogleFonts.outfit(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: Colors.white,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            '(${ringPctBase > 0 ? ((highlightedCat.count / ringPctBase) * 100).round() : 0}%)',
                                            style: GoogleFonts.outfit(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w500,
                                              color: const Color(0xFFCBD5E1),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

typedef _GovernanceCard = GovernanceCard;

class _GovStatusTile extends StatelessWidget {
  final Color color;
  final Color bgColor;
  final Color borderColor;
  final Color accentColor;
  final IconData icon;
  final int count;
  final String label;
  final bool isHighlighted;
  final VoidCallback onTap;

  const _GovStatusTile({
    required this.color,
    required this.bgColor,
    required this.borderColor,
    required this.accentColor,
    required this.icon,
    required this.count,
    required this.label,
    this.isHighlighted = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: isHighlighted ? Colors.white : bgColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isHighlighted ? accentColor : borderColor,
              width: isHighlighted ? 1.8 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: (isHighlighted ? accentColor : color).withValues(
                  alpha: isHighlighted ? 0.22 : 0.08,
                ),
                blurRadius: isHighlighted ? 12 : 8,
                offset: Offset(0, isHighlighted ? 3 : 2),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: isHighlighted ? bgColor : Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isHighlighted ? accentColor : borderColor,
                  ),
                ),
                child: Icon(icon, size: 14, color: accentColor),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: isHighlighted ? FontWeight.w700 : FontWeight.w600,
                    color: isHighlighted ? accentColor : const Color(0xFF1E293B),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                decoration: BoxDecoration(
                  color: isHighlighted ? accentColor : Colors.white,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: isHighlighted ? accentColor : borderColor,
                  ),
                ),
                child: Text(
                  '$count',
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: isHighlighted ? Colors.white : accentColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Glassy 3D segmented ring: arc width = share of total, height = relative count.
class _Segmented3DRingPainter extends CustomPainter {
  final List<_RingCategoryLayout> categories;
  final int total;
  final String? highlightedStatus;

  const _Segmented3DRingPainter({
    required this.categories,
    required this.total,
    this.highlightedStatus,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (total <= 0 || categories.isEmpty) return;

    final center = Offset(size.width * 0.50, size.height * 0.48);
    final radius = math.min(size.width, size.height) * 0.33;
    const blockGap = 0.022;

    // Soft oval shadow under the ring
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(center.dx - 2, center.dy + radius * 0.55),
        width: radius * 1.9,
        height: radius * 0.42,
      ),
      Paint()
        ..color = const Color(0xFF64748B).withValues(alpha: 0.16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );

    // Build discrete blocks: wider categories get more blocks
    final blocks = <({
      double start,
      double sweep,
      Color color,
      int layers,
      bool isDimmed,
      bool isHighlighted,
    })>[];
    for (final cat in categories) {
      final sweep = cat.end - cat.start;
      final blocksInCat = cat.blocksInCat;
      final gapsInside = blockGap * (blocksInCat - 1);
      final usable = (sweep - gapsInside).clamp(0.05, sweep);
      final each = usable / blocksInCat;
      var cursor = cat.start;
      final isCatHighlighted = highlightedStatus == cat.status;
      final isCatDimmed = highlightedStatus != null && !isCatHighlighted;

      for (var i = 0; i < blocksInCat; i++) {
        final stepDown = ((blocksInCat - 1 - i) * 0.25).round();
        blocks.add((
          start: cursor,
          sweep: each.clamp(0.035, sweep),
          color: cat.color,
          layers: (cat.heightLayers - stepDown).clamp(3, 10),
          isDimmed: isCatDimmed,
          isHighlighted: isCatHighlighted,
        ));
        cursor += each + (i < blocksInCat - 1 ? blockGap : 0);
      }
    }

    // Draw back-to-front roughly by angle, keeping highlighted segments on top
    final ordered = [...blocks]..sort((a, b) {
      if (a.isHighlighted != b.isHighlighted) {
        return a.isHighlighted ? 1 : -1;
      }
      final ay = math.sin(a.start + a.sweep / 2);
      final by = math.sin(b.start + b.sweep / 2);
      return ay.compareTo(by);
    });

    for (final b in ordered) {
      _drawGlassyBlock(
        canvas: canvas,
        center: center,
        radius: radius,
        start: b.start,
        sweep: b.sweep,
        color: b.color,
        layers: b.layers,
        isDimmed: b.isDimmed,
        isHighlighted: b.isHighlighted,
      );
    }
  }

  void _drawGlassyBlock({
    required Canvas canvas,
    required Offset center,
    required double radius,
    required double start,
    required double sweep,
    required Color color,
    required int layers,
    required bool isDimmed,
    required bool isHighlighted,
  }) {
    final stroke = isHighlighted ? 21.5 : 18.0;
    final opacityScale = isDimmed ? 0.28 : 1.0;

    if (isHighlighted) {
      final glow = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke + 6
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        sweep,
        false,
        glow,
      );
    }

    // Vertical extrusion (side faces)
    for (var d = layers; d >= 1; d--) {
      final y = d * 1.55;
      final side = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt
        ..color = Color.lerp(
          color,
          const Color(0xFF1E293B),
          0.12 + d * 0.045,
        )!
            .withValues(alpha: 0.72 * opacityScale);
      canvas.drawArc(
        Rect.fromCircle(center: Offset(center.dx, center.dy + y), radius: radius),
        start,
        sweep,
        false,
        side,
      );
    }

    // Top face with glassy gradient
    final topRect = Rect.fromCircle(center: center, radius: radius);
    final top = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt
      ..shader = SweepGradient(
        startAngle: start,
        endAngle: start + sweep,
        colors: [
          Color.lerp(color, Colors.white, 0.45)!.withValues(alpha: opacityScale),
          Color.lerp(color, Colors.white, 0.15)!.withValues(alpha: opacityScale),
          color.withValues(alpha: opacityScale),
          Color.lerp(color, const Color(0xFF64748B), 0.18)!
              .withValues(alpha: opacityScale),
        ],
        stops: const [0.0, 0.25, 0.6, 1.0],
        transform: GradientRotation(start),
      ).createShader(topRect);
    canvas.drawArc(topRect, start, sweep, false, top);

    // Crystal highlight on outer rim
    final hi = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: 0.42 * opacityScale);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius + stroke * 0.22),
      start + sweep * 0.12,
      sweep * 0.4,
      false,
      hi,
    );

    // Inner rim light
    final inner = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: 0.22 * opacityScale);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius - stroke * 0.28),
      start + sweep * 0.05,
      sweep * 0.75,
      false,
      inner,
    );
  }

  @override
  bool shouldRepaint(_Segmented3DRingPainter old) =>
      old.categories != categories ||
      old.total != total ||
      old.highlightedStatus != highlightedStatus;
}

// ─────────────────────────────────────────────────────────────────────────────
// Zones table
// ─────────────────────────────────────────────────────────────────────────────

typedef _ZonesCard = ZonesCard;

class ZonesCard extends StatefulWidget {
  final List<ZoneModel> zones;
  const ZonesCard({super.key, required this.zones});

  @override
  State<ZonesCard> createState() => _ZonesCardState();
}

class _ZonesCardState extends State<ZonesCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final displayedZones = _expanded
        ? widget.zones
        : widget.zones.take(5).toList();

    return _WCard(
      padding: const EdgeInsets.all(0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                const Icon(Icons.location_on_outlined, size: 16, color: _kBlue),
                const SizedBox(width: 6),
                Text(
                  'Zones',
                  style: GoogleFonts.outfit(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: AppColors.secondary,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${widget.zones.length}',
                    style: GoogleFonts.outfit(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: _kBlue,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Content
          if (widget.zones.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
              child: Center(
                child: Text(
                  'No zones allocated yet',
                  style: GoogleFonts.outfit(fontSize: 13, color: _kSlate),
                ),
              ),
            )
          else ...[
            // Column headers
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(child: _TH('Name')),
                  _TH('Sites', width: 48),
                  _TH('Live', width: 48),
                  _TH('Transition', width: 72),
                ],
              ),
            ),
            const Divider(height: 1, color: _kBorder),
            // Rows (first 5 by default)
            ...displayedZones.map((z) => _ZoneRow(zone: z)),
          ],
          // View all at bottom
          if (widget.zones.length > 5) ...[
            const Divider(height: 1, color: _kBorder),
            InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(14),
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                alignment: Alignment.center,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      _expanded
                          ? 'Show less'
                          : 'View all zones (${widget.zones.length})',
                      style: GoogleFonts.outfit(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _kBlue,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: _kBlue,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ZoneRow extends StatelessWidget {
  final ZoneModel zone;
  const _ZoneRow({required this.zone});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () {
              final meta = MetaService.instance.meta;
              final resolvedZoneId = zone.id.isNotEmpty
                  ? zone.id
                  : (meta.zones
                            .where(
                              (z) =>
                                  z.name.trim().toLowerCase() ==
                                  zone.name.trim().toLowerCase(),
                            )
                            .firstOrNull
                            ?.id ??
                        '');

              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => AllSitesPage(
                    initialZoneId: resolvedZoneId.isNotEmpty
                        ? resolvedZoneId
                        : null,
                  ),
                ),
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  StateAvatar(name: zone.name, size: 28),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      zone.name,
                      style: GoogleFonts.outfit(
                        fontSize: 13,
                        color: AppColors.secondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  _TC('${zone.sites}', width: 48),
                  _TC(
                    '${zone.live}',
                    width: 48,
                    color: zone.live > 0 ? _kBlue : _kSlate,
                  ),
                  _TC(
                    '${zone.transition}',
                    width: 72,
                    color: zone.transition > 0 ? _kBlue : _kSlate,
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: Color(0xFF94A3B8),
                  ),
                ],
              ),
            ),
          ),
        ),
        const Divider(
          height: 1,
          color: Color(0xFFF1F5F9),
          indent: 16,
          endIndent: 16,
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Clusters table
// ─────────────────────────────────────────────────────────────────────────────

typedef _ClustersCard = ClustersCard;

class ClustersCard extends StatefulWidget {
  final List<ClusterModel> clusters;
  const ClustersCard({super.key, required this.clusters});

  @override
  State<ClustersCard> createState() => _ClustersCardState();
}

class _ClustersCardState extends State<ClustersCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final displayedClusters = _expanded
        ? widget.clusters
        : widget.clusters.take(5).toList();

    return _WCard(
      padding: const EdgeInsets.all(0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                const Icon(Icons.workspaces_outlined, size: 16, color: _kBlue),
                const SizedBox(width: 6),
                Text(
                  'Clusters',
                  style: GoogleFonts.outfit(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: AppColors.secondary,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${widget.clusters.length}',
                    style: GoogleFonts.outfit(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: _kBlue,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Content
          if (widget.clusters.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
              child: Center(
                child: Text(
                  'No clusters allocated yet',
                  style: GoogleFonts.outfit(fontSize: 13, color: _kSlate),
                ),
              ),
            )
          else ...[
            // Column headers
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(child: _TH('Name\nRegion')),
                  _TH('Sites', width: 44),
                  _TH('Live', width: 44),
                  _TH('Transition', width: 66),
                  const SizedBox(width: 24),
                ],
              ),
            ),
            const Divider(height: 1, color: _kBorder),
            // Rows (first 5 by default)
            ...displayedClusters.map((c) => _ClusterRow(cluster: c)),
          ],
          // View all at bottom
          if (widget.clusters.length > 5) ...[
            const Divider(height: 1, color: _kBorder),
            InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(14),
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                alignment: Alignment.center,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      _expanded
                          ? 'Show less'
                          : 'View all clusters (${widget.clusters.length})',
                      style: GoogleFonts.outfit(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _kBlue,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: _kBlue,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ClusterRow extends StatelessWidget {
  final ClusterModel cluster;
  const _ClusterRow({required this.cluster});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () {
              final meta = MetaService.instance.meta;
              final resolvedClusterId = cluster.id.isNotEmpty
                  ? cluster.id
                  : (meta.clusters
                            .where(
                              (c) =>
                                  c.name.trim().toLowerCase() ==
                                  cluster.name.trim().toLowerCase(),
                            )
                            .firstOrNull
                            ?.id ??
                        '');

              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => AllSitesPage(
                    initialClusterId: resolvedClusterId.isNotEmpty
                        ? resolvedClusterId
                        : null,
                  ),
                ),
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              child: Row(
                children: [
                  StateAvatar(
                    name: cluster.zoneName.isNotEmpty
                        ? cluster.zoneName
                        : cluster.name,
                    size: 28,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          cluster.name,
                          style: GoogleFonts.outfit(
                            fontSize: 13,
                            color: AppColors.secondary,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          cluster.zoneName,
                          style: GoogleFonts.outfit(
                            fontSize: 11,
                            color: _kSlate,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _TC('${cluster.sites}', width: 44),
                  _TC(
                    '${cluster.live}',
                    width: 44,
                    color: cluster.live > 0 ? _kBlue : _kSlate,
                  ),
                  _TC(
                    '${cluster.transition}',
                    width: 66,
                    color: cluster.transition > 0 ? _kBlue : _kSlate,
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: Color(0xFF94A3B8),
                    size: 16,
                  ),
                ],
              ),
            ),
          ),
        ),
        const Divider(
          height: 1,
          color: Color(0xFFF1F5F9),
          indent: 16,
          endIndent: 16,
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Recent Governance Activity / Upcoming L&D Work
// ─────────────────────────────────────────────────────────────────────────────

class RecentGovernanceCard extends StatelessWidget {
  final List<GovernanceListItemModel> items;
  const RecentGovernanceCard({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    final isLd = HiveStorage.isLdRole;
    return _WCard(
      padding: const EdgeInsets.all(0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Icon(
                  isLd
                      ? Icons.calendar_today_rounded
                      : Icons.assignment_outlined,
                  size: 16,
                  color: _kBlue,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isLd ? 'Upcoming L&D Work' : 'Recent Governance Activity',
                    style: GoogleFonts.outfit(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: AppColors.secondary,
                    ),
                  ),
                ),
                if (isLd)
                  InkWell(
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const TransitionSitesPage(),
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: const Color(0xFFBFDBFE),
                          width: 1,
                        ),
                      ),
                      child: Text(
                        'View All',
                        style: GoogleFonts.outfit(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _kBlue,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: Text(
                  isLd ? 'No upcoming L&D work' : 'No recent activities',
                  style: GoogleFonts.outfit(fontSize: 13, color: _kSlate),
                ),
              ),
            )
          else
            ...items.map((i) => GovActivityRow(item: i, isLd: isLd)),
        ],
      ),
    );
  }
}

class _ParsedDate {
  final String month;
  final String day;
  final String weekday;
  const _ParsedDate({
    required this.month,
    required this.day,
    required this.weekday,
  });
}

class GovActivityRow extends StatelessWidget {
  final GovernanceListItemModel item;
  final bool isLd;

  const GovActivityRow({super.key, required this.item, this.isLd = false});

  _ParsedDate _parseDate(String dateStr) {
    if (dateStr.trim().isEmpty) {
      return const _ParsedDate(month: 'L&D', day: '•', weekday: '');
    }
    final dt = DateTime.tryParse(dateStr.trim());
    if (dt != null) {
      const months = [
        'JAN',
        'FEB',
        'MAR',
        'APR',
        'MAY',
        'JUN',
        'JUL',
        'AUG',
        'SEP',
        'OCT',
        'NOV',
        'DEC',
      ];
      const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      return _ParsedDate(
        month: months[dt.month - 1],
        day: '${dt.day}',
        weekday: days[dt.weekday - 1],
      );
    }
    final parts = dateStr
        .replaceAll(',', ' ')
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList();
    String? weekday;
    String? month;
    String? day;

    const weekDaysMap = {
      'mon': 'Mon',
      'tue': 'Tue',
      'wed': 'Wed',
      'thu': 'Thu',
      'fri': 'Fri',
      'sat': 'Sat',
      'sun': 'Sun',
    };
    const monthsList = [
      'jan',
      'feb',
      'mar',
      'apr',
      'may',
      'jun',
      'jul',
      'aug',
      'sep',
      'oct',
      'nov',
      'dec',
    ];

    for (final p in parts) {
      final lower = p.toLowerCase();
      final three = lower.length >= 3 ? lower.substring(0, 3) : lower;
      if (int.tryParse(p) != null) {
        day = p;
      } else if (monthsList.contains(three)) {
        month = three.toUpperCase();
      } else if (weekDaysMap.containsKey(three)) {
        weekday = weekDaysMap[three];
      }
    }

    return _ParsedDate(
      month: month ?? 'OCT',
      day: day ?? '•',
      weekday: weekday ?? '',
    );
  }

  Widget _buildStateBadge(String state) {
    final s = state.trim().toLowerCase();
    Color bg;
    Color text;
    Color border;

    if (s == 'verified' || s == 'completed' || s == 'done' || s == 'closed') {
      bg = const Color(0xFFF0FDF4);
      text = const Color(0xFF16A34A);
      border = const Color(0xFFBBF7D0);
    } else if (s == 'wip' || s == 'in progress' || s == 'pending') {
      bg = const Color(0xFFFEF3C7);
      text = const Color(0xFFD97706);
      border = const Color(0xFFFDE68A);
    } else if (s == 'overdue' || s == 'due') {
      bg = const Color(0xFFFEF2F2);
      text = const Color(0xFFEF4444);
      border = const Color(0xFFFECACA);
    } else {
      bg = const Color(0xFFEFF6FF);
      text = const Color(0xFF1A73E8);
      border = const Color(0xFFBFDBFE);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border, width: 1),
      ),
      child: Text(
        state.isNotEmpty ? state : 'Verified',
        style: GoogleFonts.outfit(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: text,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLdItem = isLd || HiveStorage.isLdRole;
    final parsedDate = _parseDate(item.dueDate);

    return Column(
      children: [
        const Divider(height: 1, color: _kBorder),
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () async {
              // Check if item points to an L&D Transition page
              final href = item.href ?? '';
              String? siteId;
              if (href.isNotEmpty &&
                  (href.contains('ld-transition') ||
                      href.contains('transition'))) {
                siteId = href.split('/').where((s) => s.isNotEmpty).last;
              } else if (isLdItem || item.id.startsWith('ld-rev-')) {
                // Try extracting UUID from id: ld-rev-{siteId}-...
                final match = RegExp(
                  r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}',
                ).firstMatch(item.id);
                if (match != null) {
                  siteId = match.group(0);
                }
              }

              if (siteId != null && siteId.isNotEmpty) {
                final result = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => TransitionSiteDetailPage(siteId: siteId!),
                  ),
                );
                if (result == true && context.mounted) {
                  context.read<DashboardBloc>().add(const LoadDashboard());
                }
                return;
              }

              if (item.id.isNotEmpty) {
                final result = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => ActivityExecutionPage(
                      activityId: item.id,
                      siteName: item.siteName.isNotEmpty ? item.siteName : null,
                    ),
                  ),
                );
                if (result == true && context.mounted) {
                  context.read<DashboardBloc>().add(const LoadDashboard());
                }
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (isLdItem) ...[
                    // Blue calendar date container (matching web image)
                    Container(
                      width: 46,
                      padding: const EdgeInsets.symmetric(
                        vertical: 4,
                        horizontal: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E40AF),
                        borderRadius: BorderRadius.circular(8),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(
                              0xFF1E40AF,
                            ).withValues(alpha: 0.2),
                            blurRadius: 4,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            parsedDate.month,
                            style: GoogleFonts.outfit(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.5,
                            ),
                          ),
                          Text(
                            parsedDate.day,
                            style: GoogleFonts.outfit(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              height: 1.1,
                            ),
                          ),
                          if (parsedDate.weekday.isNotEmpty)
                            Text(
                              parsedDate.weekday,
                              style: GoogleFonts.outfit(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontSize: 9,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title.isNotEmpty
                              ? item.title
                              : (item.activityLabel ?? ''),
                          style: GoogleFonts.outfit(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: AppColors.secondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isLdItem
                              ? (item.siteName.isNotEmpty
                                    ? item.siteName
                                    : 'DIGILOGY-DEV')
                              : '${item.siteName}  ·  ${item.roleLabel}',
                          style: GoogleFonts.outfit(
                            fontSize: 11,
                            fontWeight: isLdItem
                                ? FontWeight.w500
                                : FontWeight.w400,
                            color: _kBlue,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (isLdItem) ...[
                          if (item.dueDate.isNotEmpty) ...[
                            const SizedBox(height: 1),
                            Text(
                              item.dueDate,
                              style: GoogleFonts.outfit(
                                fontSize: 11,
                                color: _kSlate,
                              ),
                            ),
                          ],
                        ] else ...[
                          Text(
                            'Assignee: ${item.assigneeName}  ·  Due: ${item.dueDate}',
                            style: GoogleFonts.outfit(
                              fontSize: 11,
                              color: _kSlate,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _buildStateBadge(item.state),
                  const SizedBox(width: 6),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: Color(0xFF94A3B8),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Shared table helpers
// ─────────────────────────────────────────────────────────────────────────────

class _TH extends StatelessWidget {
  final String text;
  final double? width;
  const _TH(this.text, {this.width});

  @override
  Widget build(BuildContext context) {
    Widget child = Text(
      text,
      style: GoogleFonts.outfit(
        fontSize: 11,
        color: const Color(0xFF94A3B8),
        fontWeight: FontWeight.w600,
      ),
      maxLines: 2,
    );
    return width != null ? SizedBox(width: width, child: child) : child;
  }
}

class _TC extends StatelessWidget {
  final String value;
  final double? width;
  final Color? color;
  const _TC(this.value, {this.width, this.color});

  @override
  Widget build(BuildContext context) {
    Widget child = Text(
      value,
      textAlign: TextAlign.center,
      style: GoogleFonts.outfit(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: color ?? _kSlate,
      ),
    );
    return width != null
        ? SizedBox(
            width: width,
            child: Center(child: child),
          )
        : child;
  }
}


