import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/services/ld_access_service.dart';
import '../../../../core/storage/hive_storage.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/safe_nav.dart';
import '../../../activities/presentation/pages/activities_page.dart';
import '../../../activities/presentation/pages/checklist_report_page.dart';
import '../../../activities/presentation/pages/mmr_mis_page.dart';
import '../../../activities/presentation/pages/rr_page.dart';
import '../../../tracking/presentation/pages/location_tracking_page.dart';
import '../../../tracking/presentation/widgets/dashboard_tracking_header.dart';
import '../../../issues/presentation/pages/issues_page.dart';
import '../../../mom/presentation/pages/mom_page.dart';
import '../../../reports/presentation/pages/report_viewer_page.dart';
import '../../../reports/presentation/pages/reports_page.dart';
import '../../../sites/presentation/pages/all_sites_page.dart';
import '../../../sites/presentation/pages/renewal_sites_page.dart';
import '../../../sites/presentation/pages/transition_sites_page.dart';
import '../../../role_access/presentation/pages/role_access_page.dart';
import '../../../training/presentation/pages/ld_training_moms_page.dart';
import '../../../training/presentation/pages/training_module_mom_page.dart';
import '../../../training/presentation/pages/training_observation_page.dart';
import '../../../training/presentation/pages/training_reports_page.dart';
import 'dashboard_page.dart';
import 'placeholder_page_view.dart';

enum NavMenuState {
  main,
  sites,
  governance,
  training,
}

class NavItemData {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool isSelected;
  final bool isBack;

  const NavItemData({
    required this.label,
    required this.icon,
    required this.onTap,
    this.isSelected = false,
    this.isBack = false,
  });
}

class AppShell extends StatefulWidget {
  final List<Widget>? pages;
  final int initialPageIndex;
  const AppShell({super.key, this.pages, this.initialPageIndex = 0});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with SingleTickerProviderStateMixin {
  NavMenuState _menuState = NavMenuState.main;
  late int _activePageIndex;
  bool _isSidebarCollapsed = false;
  bool _sitesExpanded = true;
  bool _governanceExpanded = true;
  bool _trainingExpanded = true;
  bool _reportsExpanded = true;
  final NestedBackController _myGovBack = NestedBackController();
  final NestedBackController _teamGovBack = NestedBackController();
  final NestedBackController _overallGovBack = NestedBackController();
  final ShellHideBottomNav _hideBottomNav = ShellHideBottomNav();

  @override
  void initState() {
    super.initState();
    _activePageIndex = widget.initialPageIndex;
    HiveStorage.roleNotifier.addListener(_onRoleOrAccessChanged);
    HiveStorage.ldAccessNotifier.addListener(_onRoleOrAccessChanged);
    // Session restore / cold start: refresh L&D Transition+Training gates.
    LdAccessService.refreshIfNeeded();
  }

  @override
  void dispose() {
    HiveStorage.roleNotifier.removeListener(_onRoleOrAccessChanged);
    HiveStorage.ldAccessNotifier.removeListener(_onRoleOrAccessChanged);
    _hideBottomNav.dispose();
    super.dispose();
  }

  void _onRoleOrAccessChanged() {
    if (!mounted) return;
    final isLd = HiveStorage.isLdRole && !HiveStorage.isSuperAdminOrCoo;
    final canTransition = !isLd || HiveStorage.ldTransitionAccess;
    final canTraining = !isLd || HiveStorage.ldTrainingAccess;
    final isMachineTech = HiveStorage.isMachineTechnician;
    setState(() {
      if ((!isLd || !canTraining) && _menuState == NavMenuState.training) {
        _menuState = NavMenuState.main;
      }
      if ((!isLd || !canTraining) &&
          (_activePageIndex == 11 ||
              _activePageIndex == 16 ||
              _activePageIndex == 17 ||
              _activePageIndex == 27 ||
              _activePageIndex == 28)) {
        _activePageIndex = 0;
      }
      if (isLd && !canTransition && _activePageIndex == 4) {
        _activePageIndex = 0;
      }
      if (isLd && _activePageIndex == 12) {
        _activePageIndex = 0;
      }
      // Machine Technician: Overall / Team Governance are not available.
      if (isMachineTech &&
          (_activePageIndex == 5 ||
              _activePageIndex == 7 ||
              _menuState == NavMenuState.governance)) {
        _activePageIndex = 6;
        _menuState = NavMenuState.main;
      }
    });
  }

  /// Governance page indexes available for the current role.
  /// Machine Technician: My Governance only.
  List<int> get _governancePageIndexes {
    if (HiveStorage.isMachineTechnician) return const [6];
    return const [5, 6, 7];
  }

  // Pages index mapping:
  // 0: Dashboard
  // 1: All Sites
  // 2: Renewal Sites
  // 3: Lost Sites (AllSitesPage(initialTab: 'Lost'))
  // 4: Transition & Start-Up
  // 5: Overall Governance (ActivitiesPage(isOverall: true))
  // 6: My Governance (ActivitiesPage(isTeam: false))
  // 7: Team Governance (ActivitiesPage(isTeam: true))
  // 8: Attendance
  // 9: Reports
  // 10: MOM & Email
  // 11: Training Activities
  // 12: Checklist Report
  // 13: MMR / MIS
  // 14: R&R
  // 15: Issues
  // 16: Site Observation Report
  // 17: Training Report Generator
  // 18: Role & Access
  // 19: Approvals
  // 20–26: Report viewers
  // 27: Training Team Activities
  // 28: Training Module MOM

  /// Tabs that open an in-place detail (card → second page) and may hide nav.
  bool _tabCanHideBottomNav(int index) {
    switch (index) {
      case 5: // Overall Governance
      case 6: // My Governance
      case 7: // Team Governance
      case 10: // MOM & Email
      case 11: // Training Activities
      case 13: // MMR / MIS
      case 14: // R&R
      case 27: // Training Team Activities
      case 28: // Training Module MOM
        return true;
      default:
        return false;
    }
  }

  void _openDashboard() {
    setState(() => _activePageIndex = 0);
    // IndexedStack keeps header mounted — refresh Check in / Open from /active.
    DutyUiSync.requestServerRefresh();
  }

  void _onSelectMainItem(int itemIndex) {
    final isSuperAdminOrCoo = HiveStorage.isSuperAdminOrCoo;
    final isLd = HiveStorage.isLdRole && !isSuperAdminOrCoo;

    if (itemIndex == 0) {
      _openDashboard();
    } else if (itemIndex == 1) {
      if (isLd) {
        setState(() => _activePageIndex = 1);
      } else {
        setState(() {
          _menuState = NavMenuState.sites;
          _activePageIndex = 1;
        });
      }
    } else if (itemIndex == 2) {
      if (isLd) {
        setState(() => _activePageIndex = 4); // Transition
      } else if (_governancePageIndexes.length == 1) {
        // Only one governance tab (e.g. Machine Technician → My) — open it
        // directly; skip Back / Overall / Team submenu.
        setState(() {
          _menuState = NavMenuState.main;
          _activePageIndex = _governancePageIndexes.first;
        });
      } else {
        setState(() {
          _menuState = NavMenuState.governance;
          _activePageIndex = 6; // My Governance default
        });
      }
    } else if (itemIndex == 3) {
      if (isLd) {
        setState(() {
          _menuState = NavMenuState.training;
          _activePageIndex = 11; // Training Activities
        });
      } else {
        setState(() => _activePageIndex = 8); // Attendance
      }
    } else if (itemIndex == 4) {
      setState(() => _activePageIndex = 10); // MOM & Email
    }
  }

  void _onBackToMain() {
    setState(() {
      _menuState = NavMenuState.main;
    });
  }

  List<NavItemData> _buildCurrentNavItems() {
    final isSuperAdminOrCoo = HiveStorage.isSuperAdminOrCoo;
    final isLd = HiveStorage.isLdRole && !isSuperAdminOrCoo;

    switch (_menuState) {
      case NavMenuState.main:
        if (isLd) {
          final canTransition = HiveStorage.ldTransitionAccess;
          final canTraining = HiveStorage.ldTrainingAccess;
          return [
            NavItemData(
              label: 'Dashboard',
              icon: Icons.dashboard_rounded,
              isSelected: _activePageIndex == 0,
              onTap: _openDashboard,
            ),
            NavItemData(
              label: 'Sites',
              icon: Icons.apartment_rounded,
              isSelected: _activePageIndex == 1,
              onTap: () => setState(() => _activePageIndex = 1),
            ),
            if (canTransition)
              NavItemData(
                label: 'Transition',
                icon: Icons.assignment_outlined,
                isSelected: _activePageIndex == 4,
                onTap: () => setState(() => _activePageIndex = 4),
              ),
            if (canTraining)
              NavItemData(
                label: 'Training',
                icon: Icons.school_outlined,
                isSelected: _activePageIndex == 11 ||
                    _activePageIndex == 16 ||
                    _activePageIndex == 17 ||
                    _activePageIndex == 27 ||
                    _activePageIndex == 28,
                onTap: () => setState(() {
                  _menuState = NavMenuState.training;
                  _activePageIndex = 11;
                }),
              ),
            NavItemData(
              label: 'MOM & Email',
              icon: Icons.mail_outline_rounded,
              isSelected: _activePageIndex == 10,
              onTap: () => setState(() => _activePageIndex = 10),
            ),
          ];
        }

        return [
          NavItemData(
            label: 'Dashboard',
            icon: Icons.dashboard_rounded,
            isSelected: _activePageIndex == 0,
            onTap: () => _onSelectMainItem(0),
          ),
          NavItemData(
            label: 'Sites',
            icon: Icons.apartment_rounded,
            // Sites pages: 1 All, 2 Renewal, 3 Lost, 4 Transition
            isSelected: _activePageIndex >= 1 && _activePageIndex <= 4,
            onTap: () => _onSelectMainItem(1),
          ),
          NavItemData(
            label: 'Governance',
            icon: Icons.verified_outlined,
            // Governance pages: 5 Overall, 6 My, 7 Team
            isSelected: _activePageIndex == 5 ||
                _activePageIndex == 6 ||
                _activePageIndex == 7,
            onTap: () => _onSelectMainItem(2),
          ),
          NavItemData(
            label: 'Attendance',
            icon: Icons.calendar_today_rounded,
            isSelected: _activePageIndex == 8,
            onTap: () => _onSelectMainItem(3),
          ),
          NavItemData(
            label: 'MOM & Email',
            icon: Icons.mail_outline_rounded,
            isSelected: _activePageIndex == 10,
            onTap: () => _onSelectMainItem(4),
          ),
        ];

      case NavMenuState.sites:
        if (isLd) {
          return [
            NavItemData(
              label: 'Back',
              icon: Icons.arrow_back_rounded,
              isBack: true,
              isSelected: false,
              onTap: _onBackToMain,
            ),
            NavItemData(
              label: 'All Sites',
              icon: Icons.domain_rounded,
              isSelected: _activePageIndex == 1,
              onTap: () => setState(() => _activePageIndex = 1),
            ),
          ];
        }

        return [
          NavItemData(
            label: 'Back',
            icon: Icons.arrow_back_rounded,
            isBack: true,
            isSelected: false,
            onTap: _onBackToMain,
          ),
          NavItemData(
            label: 'All Sites',
            icon: Icons.domain_rounded,
            isSelected: _activePageIndex == 1,
            onTap: () => setState(() => _activePageIndex = 1),
          ),
          NavItemData(
            label: 'Renewals',
            icon: Icons.history_rounded,
            isSelected: _activePageIndex == 2,
            onTap: () => setState(() => _activePageIndex = 2),
          ),
          if (isSuperAdminOrCoo) ...[
            NavItemData(
              label: 'Lost Sites',
              icon: Icons.block_rounded,
              isSelected: _activePageIndex == 3,
              onTap: () => setState(() => _activePageIndex = 3),
            ),
            NavItemData(
              label: 'Transition',
              icon: Icons.swap_horiz_rounded,
              isSelected: _activePageIndex == 4,
              onTap: () => setState(() => _activePageIndex = 4),
            ),
          ],
        ];

      case NavMenuState.governance:
        // If only one governance page is allowed, never show this submenu —
        // jump straight to that page on the main nav.
        final pages = _governancePageIndexes;
        if (pages.length == 1) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (_menuState == NavMenuState.governance &&
                _governancePageIndexes.length == 1) {
              setState(() {
                _menuState = NavMenuState.main;
                _activePageIndex = _governancePageIndexes.first;
              });
            }
          });
        }
        return [
          NavItemData(
            label: 'Back',
            icon: Icons.arrow_back_rounded,
            isBack: true,
            isSelected: false,
            onTap: _onBackToMain,
          ),
          if (pages.contains(5))
            NavItemData(
              label: 'Overall Governance',
              icon: Icons.account_tree_outlined,
              isSelected: _activePageIndex == 5,
              onTap: () => setState(() => _activePageIndex = 5),
            ),
          if (pages.contains(6))
            NavItemData(
              label: 'My Governance',
              icon: Icons.person_outline_rounded,
              isSelected: _activePageIndex == 6,
              onTap: () => setState(() => _activePageIndex = 6),
            ),
          if (pages.contains(7))
            NavItemData(
              label: 'Team Governance',
              icon: Icons.groups_rounded,
              isSelected: _activePageIndex == 7,
              onTap: () => setState(() => _activePageIndex = 7),
            ),
        ];

      case NavMenuState.training:
        return [
          NavItemData(
            label: 'Back',
            icon: Icons.arrow_back_rounded,
            isBack: true,
            isSelected: false,
            onTap: _onBackToMain,
          ),
          NavItemData(
            label: 'Activities',
            icon: Icons.school_outlined,
            isSelected: _activePageIndex == 11,
            onTap: () => setState(() => _activePageIndex = 11),
          ),
          // Team tab hidden in Training bottom nav for now.
          NavItemData(
            label: 'Observations',
            icon: Icons.find_in_page_outlined,
            isSelected: _activePageIndex == 16,
            onTap: () => setState(() => _activePageIndex = 16),
          ),
          NavItemData(
            label: 'Reports',
            icon: Icons.analytics_outlined,
            isSelected: _activePageIndex == 17,
            onTap: () => setState(() => _activePageIndex = 17),
          ),
          NavItemData(
            label: 'MOM',
            icon: Icons.mail_outline_rounded,
            isSelected: _activePageIndex == 28,
            onTap: () => setState(() => _activePageIndex = 28),
          ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final isTabletOrDesktop = media.size.shortestSide >= 700 || media.size.width >= 900;

    final pageChildren = widget.pages ??
        [
          const DashboardPage(), // 0
          const AllSitesPage(), // 1
          const RenewalSitesPage(), // 2
          const AllSitesPage(initialTab: 'Lost'), // 3
          const TransitionSitesPage(), // 4
          ActivitiesPage(
            isTeam: false,
            isOverall: true,
            isActive: _activePageIndex == 5,
          ), // 5 Overall Governance
          ActivitiesPage(
            isTeam: false,
            isActive: _activePageIndex == 6,
          ), // 6
          ActivitiesPage(
            isTeam: true,
            isActive: _activePageIndex == 7,
          ), // 7
          LocationTrackingPage(
            isActive: _activePageIndex == 8,
          ), // 8 Attendance / Location Tracking
          const ReportsPage(), // 9
          (HiveStorage.isLdRole && !HiveStorage.isSuperAdminOrCoo)
              ? LdTrainingMomsPage(
                  isActive: _activePageIndex == 10,
                )
              : MomPage(
                  isActive: _activePageIndex == 10,
                ), // 10
          const ActivitiesPage( // 11 Training Activities
            isTeam: false,
            omitView: true,
            // Assignee can edit; non-assignees are locked inside ActivityExecutionView.
            viewOnlyDetail: false,
            initialKind: 'TRAINING',
            titleOverride: 'Training Activities',
            subtitleOverride:
                'Training Governance For Sites In Your Zone And Cluster.',
          ),
          const ChecklistReportPage(), // 12
          const MmrMisPage(), // 13
          const RrPage(), // 14
          const IssuesPage(), // 15
          const TrainingObservationPage(), // 16
          const TrainingReportsPage(), // 17
          RoleAccessPage(
            showBackButton: false,
            isActive: _activePageIndex == 18,
          ), // 18
          const PlaceholderPageView( // 19
            title: 'Approvals',
            parentTitle: 'Governance',
            icon: Icons.verified_user_outlined,
          ),
          ReportViewerPage(
            title: 'Site Report',
            exportKind: 'sites',
            showBackButton: false,
            isActive: _activePageIndex == 20,
          ), // 20
          ReportViewerPage(
            title: 'Governance & Visits',
            exportKind: 'governance',
            showBackButton: false,
            isActive: _activePageIndex == 21,
          ), // 21
          ReportViewerPage(
            title: 'Issue Report',
            exportKind: 'issues',
            showBackButton: false,
            isActive: _activePageIndex == 22,
          ), // 22
          ReportViewerPage(
            title: 'Transition / L&D',
            exportKind: 'transition',
            showBackButton: false,
            isActive: _activePageIndex == 23,
          ), // 23
          ReportViewerPage(
            title: 'EHS Report',
            exportKind: 'ehs',
            showBackButton: false,
            isActive: _activePageIndex == 24,
          ), // 24
          ReportViewerPage(
            title: 'HR Report',
            exportKind: 'hr',
            showBackButton: false,
            isActive: _activePageIndex == 25,
          ), // 25
          ReportViewerPage(
            title: 'Machine Report',
            exportKind: 'machines',
            showBackButton: false,
            isActive: _activePageIndex == 26,
          ), // 26
          const ActivitiesPage( // 27 Training Team Activities
            isTeam: true,
            viewOnlyDetail: true,
            initialKind: 'TRAINING',
            titleOverride: 'Team Activities',
            subtitleOverride:
                'Training activities for roles below you.',
          ),
          const TrainingModuleMomPage(), // 28
        ];

    final safeIndex = _activePageIndex < pageChildren.length ? _activePageIndex : 0;
    final isAtDashboard = safeIndex == 0 && _menuState == NavMenuState.main;

    final pagesWidget = ShellBackScope(
      myGovBack: _myGovBack,
      teamGovBack: _teamGovBack,
      overallGovBack: _overallGovBack,
      hideBottomNav: _hideBottomNav,
      child: IndexedStack(
        index: safeIndex,
        children: pageChildren,
      ),
    );

    final Widget shellScaffold;
    if (isTabletOrDesktop) {
      shellScaffold = Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        body: SafeArea(
          child: Row(
            children: [
              _buildTabletSidebar(),
              const VerticalDivider(width: 1, thickness: 1, color: Color(0xFFE2E8F0)),
              Expanded(child: pagesWidget),
            ],
          ),
        ),
      );
    } else {
      final navItems = _buildCurrentNavItems();

      shellScaffold = ValueListenableBuilder<bool>(
        valueListenable: _hideBottomNav.notifier,
        builder: (context, hideRequested, _) {
          // Only hide on tabs that embed card/detail; other tabs keep the bar.
          final hideNav = hideRequested && _tabCanHideBottomNav(safeIndex);
          return Scaffold(
            body: pagesWidget,
            bottomNavigationBar: hideNav
                ? null
                : Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: const Border(
                        top: BorderSide(color: Color(0xFFE8EDF2), width: 1),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 10,
                          offset: const Offset(0, -3),
                        ),
                      ],
                    ),
                    child: SafeArea(
                      top: false,
                      child: SizedBox(
                        height: media.orientation == Orientation.landscape
                            ? 54
                            : 64,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 320),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder:
                              (Widget child, Animation<double> animation) {
                            final offsetAnimation = Tween<Offset>(
                              begin: const Offset(0.0, 0.25),
                              end: Offset.zero,
                            ).animate(animation);
                            return SlideTransition(
                              position: offsetAnimation,
                              child: FadeTransition(
                                opacity: animation,
                                child: child,
                              ),
                            );
                          },
                          child: Row(
                            key: ValueKey<NavMenuState>(_menuState),
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: navItems.map((item) {
                              return Expanded(
                                child: _BottomNavItemWidget(
                                  item: item,
                                  isInSubMenu: _menuState != NavMenuState.main,
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                    ),
                  ),
          );
        },
      );
    }

    return PopScope(
      canPop: isAtDashboard,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || isAtDashboard) return;
        if (safeIndex == 5 &&
            (_overallGovBack.handleBack?.call() ?? false)) {
          return;
        }
        if (safeIndex == 6 && (_myGovBack.handleBack?.call() ?? false)) return;
        if (safeIndex == 7 && (_teamGovBack.handleBack?.call() ?? false)) {
          return;
        }
        setState(() {
          _activePageIndex = 0;
          _menuState = NavMenuState.main;
        });
        DutyUiSync.requestServerRefresh();
      },
      child: shellScaffold,
    );
  }

  // ── iPad / Tablet Sidebar Navigation ───────────────────────────────────────
  Widget _buildTabletSidebar() {
    final isSuperAdminOrCoo = HiveStorage.isSuperAdminOrCoo;
    final isLd = HiveStorage.isLdRole && !isSuperAdminOrCoo;
    final width = _isSidebarCollapsed ? 76.0 : 252.0;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
      width: width,
      color: Colors.white,
      child: Column(
        children: [
          // Sidebar Header
          Container(
            height: 68,
            padding: EdgeInsets.symmetric(horizontal: _isSidebarCollapsed ? 8 : 16),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9), width: 1)),
            ),
            child: _isSidebarCollapsed
                ? Center(
                    child: InkWell(
                      onTap: () {
                        setState(() {
                          _isSidebarCollapsed = false;
                        });
                      },
                      borderRadius: BorderRadius.circular(10),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.asset(
                          'assets/icons/gov_icon_light.png',
                          width: 44,
                          height: 28,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.apartment_rounded,
                            color: Color(0xFFC9A227),
                            size: 22,
                          ),
                        ),
                      ),
                    ),
                  )
                : Row(
                    children: [
                      Image.asset(
                        'assets/icons/gov_icon_light.png',
                        height: 36,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const Icon(
                          Icons.apartment_rounded,
                          color: Color(0xFFC9A227),
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'PropCare',
                              style: GoogleFonts.outfit(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFF0F172A),
                                height: 1.1,
                              ),
                            ),
                            Text(
                              'Governance',
                              style: GoogleFonts.outfit(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF64748B),
                                height: 1.1,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.keyboard_double_arrow_left_rounded,
                          color: Color(0xFF94A3B8),
                          size: 20,
                        ),
                        tooltip: 'Collapse sidebar',
                        onPressed: () {
                          setState(() {
                            _isSidebarCollapsed = true;
                          });
                        },
                      ),
                    ],
                  ),
          ),

          // Scrollable Sidebar Menu Items
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
              children: [
                if (isLd) ...[
                  // ─── L&D Role Sidebar (Image 2) ───────────────────────────
                  Builder(
                    builder: (context) {
                      final canTransition = HiveStorage.ldTransitionAccess;
                      final canTraining = HiveStorage.ldTrainingAccess;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildSidebarTile(
                            icon: Icons.grid_view_rounded,
                            label: 'Dashboard',
                            pageIndex: 0,
                          ),
                          const SizedBox(height: 4),
                          _buildSidebarGroup(
                            label: 'Sites',
                            icon: Icons.apartment_rounded,
                            isExpanded: _sitesExpanded,
                            onToggle: () =>
                                setState(() => _sitesExpanded = !_sitesExpanded),
                            children: [
                              _buildSidebarChildTile(
                                label: 'All Sites',
                                pageIndex: 1,
                              ),
                            ],
                          ),
                          if (canTransition) ...[
                            const SizedBox(height: 4),
                            _buildSidebarTile(
                              icon: Icons.assignment_outlined,
                              label: 'Transition',
                              pageIndex: 4,
                            ),
                          ],
                          if (canTraining) ...[
                            const SizedBox(height: 4),
                            _buildSidebarGroup(
                              label: 'Training',
                              icon: Icons.school_outlined,
                              isExpanded: _trainingExpanded,
                              onToggle: () => setState(
                                () => _trainingExpanded = !_trainingExpanded,
                              ),
                              children: [
                                _buildSidebarChildTile(
                                  label: 'Training Activities',
                                  pageIndex: 11,
                                ),
                                _buildSidebarChildTile(
                                  label: 'Team Activities',
                                  pageIndex: 27,
                                ),
                                _buildSidebarChildTile(
                                  label: 'Site Observation Report',
                                  pageIndex: 16,
                                ),
                                _buildSidebarChildTile(
                                  label: 'Training Report Generator',
                                  pageIndex: 17,
                                ),
                                _buildSidebarChildTile(
                                  label: 'MOM',
                                  pageIndex: 28,
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 4),
                          _buildSidebarTile(
                            icon: Icons.mail_outline_rounded,
                            label: 'MOM & Email',
                            pageIndex: 10,
                          ),
                          const SizedBox(height: 4),
                          _buildSidebarTile(
                            icon: Icons.badge_outlined,
                            label: 'Role & Access',
                            pageIndex: 18,
                          ),
                          const SizedBox(height: 4),
                          _buildSidebarTile(
                            icon: Icons.warning_amber_rounded,
                            label: 'Issues',
                            pageIndex: 15,
                          ),
                          if (canTransition) ...[
                            const SizedBox(height: 4),
                            _buildSidebarGroup(
                              label: 'Reports & Export',
                              icon: Icons.bar_chart_rounded,
                              isExpanded: _reportsExpanded,
                              onToggle: () => setState(
                                () => _reportsExpanded = !_reportsExpanded,
                              ),
                              children: [
                                _buildSidebarChildTile(
                                  label: 'Transition / L&D',
                                  pageIndex: 23,
                                ),
                              ],
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ] else if (!isSuperAdminOrCoo) ...[
                  // ─── Others Sidebar (Image 1: Machine Technician, Clusters, etc.) ────
                  _buildSidebarTile(
                    icon: Icons.grid_view_rounded,
                    label: 'Dashboard',
                    pageIndex: 0,
                  ),
                  const SizedBox(height: 4),

                  // Sites Expandable Group
                  _buildSidebarGroup(
                    label: 'Sites',
                    icon: Icons.apartment_rounded,
                    isExpanded: _sitesExpanded,
                    onToggle: () => setState(() => _sitesExpanded = !_sitesExpanded),
                    children: [
                      _buildSidebarChildTile(label: 'All Sites', pageIndex: 1),
                      _buildSidebarChildTile(
                        label: 'Renewal Sites',
                        pageIndex: 2,
                        badge: '5',
                        badgeColor: const Color(0xFFFEF3C7),
                        badgeTextColor: const Color(0xFFD97706),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),

                  // Governance Expandable Group
                  _buildSidebarGroup(
                    label: 'Governance',
                    icon: Icons.assignment_outlined,
                    isExpanded: _governanceExpanded,
                    onToggle: () => setState(() => _governanceExpanded = !_governanceExpanded),
                    children: [
                      if (!HiveStorage.isMachineTechnician)
                        _buildSidebarChildTile(
                          label: 'Overall Governance',
                          pageIndex: 5,
                        ),
                      _buildSidebarChildTile(
                        label: 'My Governance',
                        pageIndex: 6,
                        badge: '10',
                        badgeColor: const Color(0xFFDBEAFE),
                        badgeTextColor: const Color(0xFF2563EB),
                      ),
                      if (!HiveStorage.isMachineTechnician)
                        _buildSidebarChildTile(
                          label: 'Team Governance',
                          pageIndex: 7,
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),

                  _buildSidebarTile(
                    icon: Icons.calendar_month_outlined,
                    label: 'Attendance',
                    pageIndex: 8,
                  ),
                  const SizedBox(height: 4),

                  _buildSidebarTile(
                    icon: Icons.mail_outline_rounded,
                    label: 'MOM & Email',
                    pageIndex: 10,
                    badge: '1',
                    badgeColor: const Color(0xFFFEE2E2),
                    badgeTextColor: const Color(0xFFDC2626),
                  ),
                  const SizedBox(height: 4),

                  _buildSidebarTile(
                    icon: Icons.fact_check_outlined,
                    label: 'Checklist Report',
                    pageIndex: 12,
                  ),
                  if (HiveStorage.canAccessRr) ...[
                    const SizedBox(height: 4),
                    _buildSidebarTile(
                      icon: Icons.military_tech_outlined,
                      label: 'R&R',
                      pageIndex: 14,
                    ),
                  ],
                  const SizedBox(height: 4),

                  _buildSidebarTile(
                    icon: Icons.warning_amber_rounded,
                    label: 'Issues',
                    pageIndex: 15,
                  ),
                  const SizedBox(height: 4),

                  // Reports & Export Expandable Group
                  _buildSidebarGroup(
                    label: 'Reports & Export',
                    icon: Icons.bar_chart_rounded,
                    isExpanded: _reportsExpanded,
                    onToggle: () => setState(() => _reportsExpanded = !_reportsExpanded),
                    children: [
                      _buildSidebarChildTile(label: 'Issue Report', pageIndex: 22),
                      _buildSidebarChildTile(label: 'Machine Report', pageIndex: 26),
                    ],
                  ),
                ] else ...[
                  // ─── Super Admin / CRRM / COO (Full Access) ───────────────
                  _buildSidebarTile(
                    icon: Icons.grid_view_rounded,
                    label: 'Dashboard',
                    pageIndex: 0,
                  ),
                  const SizedBox(height: 4),

                  // Sites Expandable Group
                  _buildSidebarGroup(
                    label: 'Sites',
                    icon: Icons.apartment_rounded,
                    isExpanded: _sitesExpanded,
                    onToggle: () => setState(() => _sitesExpanded = !_sitesExpanded),
                    children: [
                      _buildSidebarChildTile(label: 'All Sites', pageIndex: 1),
                      _buildSidebarChildTile(
                        label: 'Renewal Sites',
                        pageIndex: 2,
                        badge: '5',
                        badgeColor: const Color(0xFFFEF3C7),
                        badgeTextColor: const Color(0xFFD97706),
                      ),
                      _buildSidebarChildTile(
                        label: 'Lost Sites',
                        pageIndex: 3,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),

                  _buildSidebarTile(
                    icon: Icons.assignment_outlined,
                    label: 'Transition',
                    pageIndex: 4,
                    badge: '8',
                    badgeColor: const Color(0xFFFEF3C7),
                    badgeTextColor: const Color(0xFFD97706),
                  ),
                  const SizedBox(height: 4),

                  // Governance Expandable Group
                  _buildSidebarGroup(
                    label: 'Governance',
                    icon: Icons.assignment_outlined,
                    isExpanded: _governanceExpanded,
                    onToggle: () => setState(() => _governanceExpanded = !_governanceExpanded),
                    children: [
                      _buildSidebarChildTile(
                        label: 'Overall Governance',
                        pageIndex: 5,
                      ),
                      _buildSidebarChildTile(
                        label: 'My Governance',
                        pageIndex: 6,
                        badge: '10',
                        badgeColor: const Color(0xFFDBEAFE),
                        badgeTextColor: const Color(0xFF2563EB),
                      ),
                      _buildSidebarChildTile(label: 'Team Governance', pageIndex: 7),
                    ],
                  ),
                  const SizedBox(height: 4),

                  _buildSidebarTile(
                    icon: Icons.calendar_month_outlined,
                    label: 'Attendance',
                    pageIndex: 8,
                  ),
                  const SizedBox(height: 4),

                  _buildSidebarTile(
                    icon: Icons.mail_outline_rounded,
                    label: 'MOM & Email',
                    pageIndex: 10,
                    badge: '3',
                    badgeColor: const Color(0xFFFEE2E2),
                    badgeTextColor: const Color(0xFFDC2626),
                  ),
                  const SizedBox(height: 4),

                  _buildSidebarTile(
                    icon: Icons.fact_check_outlined,
                    label: 'Checklist Report',
                    pageIndex: 12,
                  ),
                  const SizedBox(height: 4),

                  _buildSidebarTile(
                    icon: Icons.inventory_2_outlined,
                    label: 'MMR / MIS',
                    pageIndex: 13,
                  ),
                  if (HiveStorage.canAccessRr) ...[
                    const SizedBox(height: 4),
                    _buildSidebarTile(
                      icon: Icons.military_tech_outlined,
                      label: 'R&R',
                      pageIndex: 14,
                    ),
                  ],
                  const SizedBox(height: 4),

                  _buildSidebarTile(
                    icon: Icons.warning_amber_rounded,
                    label: 'Issues',
                    pageIndex: 15,
                  ),
                  const SizedBox(height: 4),

                  // Reports & Export Expandable Group
                  _buildSidebarGroup(
                    label: 'Reports & Export',
                    icon: Icons.bar_chart_rounded,
                    isExpanded: _reportsExpanded,
                    onToggle: () {
                      setState(() {
                        _reportsExpanded = !_reportsExpanded;
                        if (_reportsExpanded) {
                          _activePageIndex = 20;
                        }
                      });
                    },
                    children: [
                      _buildSidebarChildTile(label: 'Site Report', pageIndex: 20),
                      _buildSidebarChildTile(label: 'Governance & Visits', pageIndex: 21),
                      _buildSidebarChildTile(label: 'Issue Report', pageIndex: 22),
                      _buildSidebarChildTile(label: 'Transition / L&D', pageIndex: 23),
                      _buildSidebarChildTile(label: 'EHS Report', pageIndex: 24),
                      _buildSidebarChildTile(label: 'HR Report', pageIndex: 25),
                      _buildSidebarChildTile(label: 'Machine Report', pageIndex: 26),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebarTile({
    required IconData icon,
    required String label,
    required int pageIndex,
    String? badge,
    Color? badgeColor,
    Color? badgeTextColor,
  }) {
    final isSelected = _activePageIndex == pageIndex;
    final primaryColor = const Color(0xFF2563EB);

    void select() {
      if (pageIndex == 0) {
        _openDashboard();
      } else {
        setState(() => _activePageIndex = pageIndex);
      }
    }

    if (_isSidebarCollapsed) {
      return Tooltip(
        message: label,
        child: InkWell(
          onTap: select,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            height: 44,
            margin: const EdgeInsets.symmetric(vertical: 2),
            decoration: BoxDecoration(
              color: isSelected ? const Color(0xFFEFF6FF) : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Center(
              child: Icon(
                icon,
                size: 22,
                color: isSelected ? primaryColor : const Color(0xFF64748B),
              ),
            ),
          ),
        ),
      );
    }

    return InkWell(
      onTap: select,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFEFF6FF) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 20,
              color: isSelected ? primaryColor : const Color(0xFF64748B),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: GoogleFonts.outfit(
                  fontSize: 13.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? primaryColor : const Color(0xFF334155),
                ),
              ),
            ),
            if (badge != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeColor ?? const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  badge,
                  style: GoogleFonts.outfit(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: badgeTextColor ?? primaryColor,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSidebarGroup({
    required String label,
    required IconData icon,
    required bool isExpanded,
    required VoidCallback onToggle,
    required List<Widget> children,
  }) {
    if (_isSidebarCollapsed) {
      return Tooltip(
        message: label,
        child: InkWell(
          onTap: () {
            setState(() {
              _isSidebarCollapsed = false;
            });
          },
          borderRadius: BorderRadius.circular(10),
          child: Container(
            height: 44,
            margin: const EdgeInsets.symmetric(vertical: 2),
            child: Center(
              child: Icon(
                icon,
                size: 22,
                color: const Color(0xFF64748B),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: onToggle,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Icon(icon, size: 20, color: const Color(0xFF64748B)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: GoogleFonts.outfit(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF334155),
                    ),
                  ),
                ),
                Icon(
                  isExpanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  size: 18,
                  color: const Color(0xFF94A3B8),
                ),
              ],
            ),
          ),
        ),
        if (isExpanded)
          Padding(
            padding: const EdgeInsets.only(left: 20),
            child: Stack(
              children: [
                Positioned(
                  left: 2,
                  top: 0,
                  bottom: 8,
                  child: Container(
                    width: 1.5,
                    color: const Color(0xFFE2E8F0),
                  ),
                ),
                Column(children: children),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildSidebarChildTile({
    required String label,
    required int pageIndex,
    String? badge,
    Color? badgeColor,
    Color? badgeTextColor,
  }) {
    final isSelected = _activePageIndex == pageIndex;
    final primaryColor = const Color(0xFF2563EB);

    return InkWell(
      onTap: () => setState(() {
        _activePageIndex = pageIndex;
        if (pageIndex == 11 ||
            pageIndex == 16 ||
            pageIndex == 17 ||
            pageIndex == 27 ||
            pageIndex == 28) {
          _menuState = NavMenuState.training;
        } else if (pageIndex == 5 || pageIndex == 6 || pageIndex == 7) {
          // Single governance option → stay on main nav (no Back submenu).
          _menuState = _governancePageIndexes.length == 1
              ? NavMenuState.main
              : NavMenuState.governance;
        } else if (pageIndex == 1 ||
            pageIndex == 2 ||
            pageIndex == 3 ||
            (pageIndex == 4 && !HiveStorage.isLdRole)) {
          _menuState = NavMenuState.sites;
        }
      }),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 38,
        margin: const EdgeInsets.symmetric(vertical: 1),
        padding: const EdgeInsets.only(left: 18, right: 12),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFEFF6FF) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? primaryColor : const Color(0xFF475569),
                ),
              ),
            ),
            if (badge != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: badgeColor ?? const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  badge,
                  style: GoogleFonts.outfit(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: badgeTextColor ?? primaryColor,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _BottomNavItemWidget extends StatelessWidget {
  final NavItemData item;
  final bool isInSubMenu;

  const _BottomNavItemWidget({
    required this.item,
    required this.isInSubMenu,
  });

  @override
  Widget build(BuildContext context) {
    final isSelected = item.isSelected;
    final isBack = item.isBack;

    final activeColor = isBack ? const Color(0xFFE11D48) : AppColors.primary;
    final inactiveColor = const Color(0xFF64748B);

    return InkWell(
      onTap: item.onTap,
      splashColor: activeColor.withValues(alpha: 0.1),
      highlightColor: Colors.transparent,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            padding: EdgeInsets.symmetric(
              horizontal: isSelected ? 12 : 0,
              vertical: 4,
            ),
            decoration: BoxDecoration(
              color: isSelected
                  ? activeColor.withValues(alpha: 0.12)
                  : (isBack ? const Color(0xFFFFF1F2) : Colors.transparent),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(
              item.icon,
              size: 22,
              color: isSelected ? activeColor : (isBack ? activeColor : inactiveColor),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            item.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.outfit(
              fontSize: 11,
              fontWeight: isSelected || isBack ? FontWeight.w700 : FontWeight.w500,
              color: isSelected ? activeColor : (isBack ? activeColor : inactiveColor),
            ),
          ),
        ],
      ),
    );
  }
}
