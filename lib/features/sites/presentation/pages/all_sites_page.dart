import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/models/industry_type_model.dart';
import '../../../../core/models/meta_model.dart';
import '../../../../core/services/industry_type_service.dart';
import '../../../../core/services/meta_service.dart';
import '../../../../core/storage/hive_storage.dart';
import '../../../../core/utils/safe_nav.dart';
import '../../../../core/widgets/custom_dropdown_button2.dart';
import '../../../../core/widgets/app_shimmer.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../data/datasources/sites_remote_datasource.dart';
import '../../data/models/site_model.dart';
import '../../services/site_stats_sync.dart';
import 'site_detail_page.dart';
import '../bloc/sites_bloc.dart';
import '../bloc/sites_event.dart';
import '../bloc/sites_state.dart';

const _kBlue = Color(0xFF1A73E8);
const _kSlate = Color(0xFF64748B);
const _kBorder = Color(0xFFE2E8F0);
const _kGreen = Color(0xFF16A34A);
const _kAmber = Color(0xFFD97706);
const _kRed = Color(0xFFEF4444);

class AllSitesPage extends StatelessWidget {
  final SitesBloc? bloc;
  final String? initialZoneId;
  final String? initialClusterId;
  final String? initialStatus;
  /// Metric tab: All | LIVE | Special | Lost
  final String? initialTab;

  const AllSitesPage({
    super.key,
    this.bloc,
    this.initialZoneId,
    this.initialClusterId,
    this.initialStatus,
    this.initialTab,
  });

  @override
  Widget build(BuildContext context) {
    if (bloc != null) {
      return BlocProvider.value(
        value: bloc!,
        child: const _AllSitesView(),
      );
    }
    return BlocProvider(
      create: (_) => SitesBloc(
        dataSource: SitesRemoteDataSourceImpl(),
      )..add(LoadSites(
          initialZoneId: initialZoneId,
          initialClusterId: initialClusterId,
          initialStatus: initialStatus,
          initialTab: initialTab,
        )),
      child: const _AllSitesView(),
    );
  }
}

class _AllSitesView extends StatefulWidget {
  const _AllSitesView();

  @override
  State<_AllSitesView> createState() => _AllSitesViewState();
}

class _AllSitesViewState extends State<_AllSitesView> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _metricsScrollController = ScrollController();
  final Map<String, GlobalKey> _metricKeys = {
    'All': GlobalKey(),
    'LIVE': GlobalKey(),
    'Special': GlobalKey(),
    'Lost': GlobalKey(),
  };
  String? _lastScrolledTab;
  Timer? _searchDebounce;
  int _lastStatsTick = SiteStatsSync.tick.value;

  @override
  void initState() {
    super.initState();
    SiteStatsSync.tick.addListener(_onSiteStatsChanged);
  }

  void _onSiteStatsChanged() {
    if (!mounted) return;
    if (_lastStatsTick == SiteStatsSync.tick.value) return;
    _lastStatsTick = SiteStatsSync.tick.value;
    final patch = SiteStatsSync.lastPatch;
    final bloc = context.read<SitesBloc>();
    // Instant card update (manpower / special flag), then re-hit /sites.
    if (patch != null) {
      bloc.add(ApplySiteStatsPatch(
        siteId: patch.siteId,
        manpowerRequired: patch.manpowerRequired,
        manpowerDeployed: patch.manpowerDeployed,
        specialAttention: patch.specialAttention,
      ));
    }
    bloc.add(const LoadSites(isRefresh: true));
  }

  @override
  void dispose() {
    SiteStatsSync.tick.removeListener(_onSiteStatsChanged);
    _searchDebounce?.cancel();
    _searchController.dispose();
    _metricsScrollController.dispose();
    super.dispose();
  }

  Future<void> _openSiteDetail(String siteId) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SiteDetailPage(siteId: siteId),
      ),
    );
    if (!mounted) return;
    // Always refresh list when returning — catches special attention / manpower.
    context.read<SitesBloc>().add(const LoadSites(isRefresh: true));
  }

  void _scrollSelectedMetricIntoView(String tab, {bool force = false}) {
    if (!force && _lastScrolledTab == tab) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final key = _metricKeys[tab];
      final ctx = key?.currentContext;
      if (ctx == null) {
        // Cards not laid out yet (e.g. still loading) — retry once.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final retryCtx = _metricKeys[tab]?.currentContext;
          if (retryCtx == null) return;
          _lastScrolledTab = tab;
          Scrollable.ensureVisible(
            retryCtx,
            alignment: 0.5,
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
          );
        });
        return;
      }
      _lastScrolledTab = tab;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.5,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: BlocConsumer<SitesBloc, SitesState>(
          listenWhen: (prev, next) {
            if (next is! SitesLoaded) return false;
            if (prev is! SitesLoaded) return true;
            return prev.selectedTab != next.selectedTab;
          },
          listener: (context, state) {
            if (state is SitesLoaded) {
              _scrollSelectedMetricIntoView(state.selectedTab, force: true);
            }
          },
          builder: (context, state) {
            if (state is SitesLoading || state is SitesInitial) {
              return const ShimmerListLoading();
            }

            if (state is SitesError) {
              return _buildErrorView(context, state.message);
            }

            if (state is SitesLoaded) {
              return _buildLoadedContent(context, state);
            }

            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }

  Widget _buildLoadedContent(BuildContext context, SitesLoaded state) {
    final meta = MetaService.instance.meta;
    final items = state.displayItems;
    final tabCounts = state.response.tabCounts;

    return RefreshIndicator(
      color: _kBlue,
      onRefresh: () async {
        context.read<SitesBloc>().add(const LoadSites(isRefresh: true));
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
        children: [
          // ── Header (All Sites + Subtitle + Filter button) ────────────────
          _buildHeader(context, state, meta),
          const SizedBox(height: 14),

          // ── 5 Tab / Metric Cards (Matches Screenshot 2) ───────────────────
          _buildMetricCards(context, state, tabCounts),
          const SizedBox(height: 14),

          // ── Search Bar ─────────────────────────────────────────────────────
          _buildSearchBar(context, state),
          if (_activeSitesFiltersCount(state) > 0)
            _buildActiveFilterChips(context, state, meta),
          const SizedBox(height: 14),

          // ── Table / List View ─────────────────────────────────────────────
          if (state.isLoadingPage)
            const ShimmerListLoading(itemCount: 3, padding: EdgeInsets.symmetric(vertical: 8))
          else if (items.isEmpty)
            _buildEmptyState()
          else
            LayoutBuilder(
              builder: (ctx, constraints) {
                if (constraints.maxWidth < 700) {
                  return _buildMobileCardList(items);
                }
                return _buildDataTable(items);
              },
            ),

          // ── Pagination (tab/filter count, not overall sites total) ──
          if (!state.isLoadingPage && state.totalCount > 10) ...[
            const SizedBox(height: 16),
            _buildPaginationBar(context, state),
          ],
        ],
      ),
    );
  }

  int _activeSitesFiltersCount(SitesLoaded state) {
    int count = 0;
    if (state.selectedStatus != null) count++;
    if (state.selectedZoneId != null) count++;
    if (state.selectedClusterId != null) count++;
    if (state.selectedClientType != null) count++;
    if (state.selectedMode != null) count++;
    if (state.selectedTransition != null) count++;
    if (state.selectedIndustryTypeId != null) count++;
    return count;
  }

  // ── Header (title + filter; active = blue + badge, label stays "Filter") ──
  Widget _buildHeader(BuildContext context, SitesLoaded state, MetaDataModel meta) {
    final activeCount = _activeSitesFiltersCount(state);
    final canPop = SafeNav.canPopRoute(context);
    final filterActive = activeCount > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (canPop) ...[
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => SafeNav.popIfCurrent(context),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _kBorder),
                    ),
                    child: const Icon(
                      Icons.arrow_back_rounded,
                      size: 20,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'All Sites',
                    style: GoogleFonts.outfit(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF0F172A),
                      letterSpacing: -0.4,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Site master · your geography scope',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      color: _kSlate,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => _openFilterBottomSheet(context, state, meta),
                borderRadius: BorderRadius.circular(12),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: filterActive ? _kBlue : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: filterActive ? _kBlue : _kBorder,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        size: 18,
                        color: filterActive
                            ? Colors.white
                            : const Color(0xFF334155),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Filter',
                        style: GoogleFonts.outfit(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: filterActive
                              ? Colors.white
                              : const Color(0xFF334155),
                        ),
                      ),
                      if (filterActive) ...[
                        const SizedBox(width: 8),
                        Container(
                          constraints: const BoxConstraints(minWidth: 20),
                          height: 20,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '$activeCount',
                            style: GoogleFonts.outfit(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: _kBlue,
                              height: 1,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ── Metric Cards (All, Live, Special, Lost) ───────────────────────────────
  Widget _buildMetricCards(
    BuildContext context,
    SitesLoaded state,
    SiteTabCountsModel counts,
  ) {
    // Keep selected metric visible after first paint / tab change.
    _scrollSelectedMetricIntoView(state.selectedTab);

    return LayoutBuilder(
      builder: (ctx, constraints) {
        final isWide = constraints.maxWidth >= 800;
        // Counts come from API tabCounts only (no frontend recalculation).
        final cards = <(String tab, _MetricCardItem card)>[
          (
            'All',
            _MetricCardItem(
              title: 'All Sites',
              count: counts.all,
              subtitle: 'In your allocation',
              icon: Icons.apartment_rounded,
              isSelected: state.selectedTab == 'All',
              activeColor: _kBlue,
              onTap: () =>
                  context.read<SitesBloc>().add(const ChangeSitesTab('All')),
            ),
          ),
          (
            'LIVE',
            _MetricCardItem(
              title: 'Live Sites',
              count: counts.live,
              subtitle: 'Operational · live',
              icon: Icons.check_circle_outline_rounded,
              isSelected: state.selectedTab == 'LIVE',
              activeColor: _kGreen,
              onTap: () =>
                  context.read<SitesBloc>().add(const ChangeSitesTab('LIVE')),
            ),
          ),
          (
            'Special',
            _MetricCardItem(
              title: 'Special attention',
              count: counts.special,
              subtitle: 'Needs attention',
              icon: Icons.flag_outlined,
              isSelected: state.selectedTab == 'Special',
              activeColor: _kRed,
              onTap: () => context
                  .read<SitesBloc>()
                  .add(const ChangeSitesTab('Special')),
            ),
          ),
          (
            'Lost',
            _MetricCardItem(
              title: 'Lost Sites',
              count: counts.lost,
              subtitle: 'Inactive · lost',
              icon: Icons.block_rounded,
              isSelected: state.selectedTab == 'Lost',
              activeColor: _kSlate,
              onTap: () =>
                  context.read<SitesBloc>().add(const ChangeSitesTab('Lost')),
            ),
          ),
        ];

        if (isWide) {
          return Row(
            children: cards
                .map(
                  (c) => Expanded(
                    child: Padding(
                      key: _metricKeys[c.$1],
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: c.$2,
                    ),
                  ),
                )
                .toList(),
          );
        }

        // Horizontal scrollable on compact mobile screens
        return SingleChildScrollView(
          controller: _metricsScrollController,
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            children: cards
                .map(
                  (c) => Container(
                    key: _metricKeys[c.$1],
                    width: 156,
                    margin: const EdgeInsets.only(right: 8),
                    child: c.$2,
                  ),
                )
                .toList(),
          ),
        );
      },
    );
  }

  // ── Search Bar ─────────────────────────────────────────────────────────────
  Widget _buildSearchBar(BuildContext context, SitesLoaded state) {
    final activeCount = _activeSitesFiltersCount(state);

    return Container(
      height: 42,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _searchController,
              onChanged: (val) {
                setState(() {}); // refresh clear icon
                _searchDebounce?.cancel();
                _searchDebounce = Timer(const Duration(milliseconds: 300), () {
                  if (!mounted) return;
                  context
                      .read<SitesBloc>()
                      .add(SearchQueryChanged(val.trim()));
                });
              },
              textInputAction: TextInputAction.search,
              onSubmitted: (val) {
                _searchDebounce?.cancel();
                context
                    .read<SitesBloc>()
                    .add(SearchQueryChanged(val.trim()));
              },
              style: GoogleFonts.outfit(fontSize: 13),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Search name, code, client, city...',
                hintStyle: GoogleFonts.outfit(fontSize: 12.5, color: const Color(0xFF94A3B8)),
                prefixIcon: const Icon(Icons.search_rounded, size: 18, color: _kSlate),
                prefixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 16, color: _kSlate),
                        onPressed: () {
                          _searchDebounce?.cancel();
                          _searchController.clear();
                          setState(() {});
                          context
                              .read<SitesBloc>()
                              .add(const SearchQueryChanged(''));
                        },
                      )
                    : null,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              ),
            ),
          ),
          if (activeCount > 0) ...[
            InkWell(
              onTap: () {
                context.read<SitesBloc>().add(const ResetSitesFilters());
              },
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Clear ($activeCount)',
                      style: GoogleFonts.outfit(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.redAccent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 4),
          ],
        ],
      ),
    );
  }

  Widget _buildActiveFilterChips(BuildContext context, SitesLoaded state, MetaDataModel meta) {
    final chips = <Widget>[];

    if (state.selectedZoneId != null) {
      final zoneName = meta.zones
              .where((z) => z.id == state.selectedZoneId)
              .firstOrNull
              ?.name ??
          'Zone';
      chips.add(_buildFilterChip(
        label: zoneName,
        onClear: () {
          context.read<SitesBloc>().add(const ChangeZoneFilter(null));
        },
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
        onClear: () {
          context.read<SitesBloc>().add(const ChangeClusterFilter(null));
        },
      ));
    }

    if (state.selectedStatus != null) {
      final su = state.selectedStatus!.toUpperCase();
      final statusLabel = su == 'INACTIVE' || su == 'LOST'
          ? 'Lost Sites'
          : su == 'LIVE'
              ? 'Live Sites'
              : su == 'TRANSITION'
                  ? 'Transition Sites'
                  : su == 'SPECIAL'
                      ? 'Special Attention'
                      : state.selectedStatus!;
      chips.add(_buildFilterChip(
        label: 'Status: $statusLabel',
        onClear: () {
          context.read<SitesBloc>().add(const ChangeStatusFilter(null));
        },
      ));
    }

    if (state.selectedClientType != null) {
      chips.add(_buildFilterChip(
        label: 'Type: ${state.selectedClientType}',
        onClear: () {
          context.read<SitesBloc>().add(const ChangeClientTypeFilter(null));
        },
      ));
    }

    if (state.selectedTransition != null) {
      final t = state.selectedTransition!.toUpperCase();
      final transitionLabel = t == 'PENDING'
          ? 'Transition Pending'
          : t == 'COMPLETE' || t == 'COMPLETED'
              ? 'Transition Complete'
              : 'Transition: ${state.selectedTransition}';
      chips.add(_buildFilterChip(
        label: transitionLabel,
        onClear: () {
          context.read<SitesBloc>().add(const ChangeTransitionFilter(null));
        },
      ));
    }

    if (state.selectedIndustryTypeId != null) {
      final name = IndustryTypeService.instance
              .nameForId(state.selectedIndustryTypeId) ??
          'Industry';
      chips.add(_buildFilterChip(
        label: name,
        onClear: () {
          context.read<SitesBloc>().add(const ChangeIndustryTypeFilter(null));
        },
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
          InkWell(
            onTap: () {
              context.read<SitesBloc>().add(const ResetSitesFilters());
            },
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text(
                'Reset all',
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

  Widget _buildFilterChip({required String label, required VoidCallback onClear}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: _kBlue.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _kBlue.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: GoogleFonts.outfit(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: _kBlue,
            ),
          ),
          const SizedBox(width: 6),
          InkWell(
            onTap: onClear,
            borderRadius: BorderRadius.circular(10),
            child: const Icon(
              Icons.close_rounded,
              size: 14,
              color: _kBlue,
            ),
          ),
        ],
      ),
    );
  }

  void _openFilterBottomSheet(
    BuildContext context,
    SitesLoaded state,
    MetaDataModel meta,
  ) {
    final bloc = context.read<SitesBloc>();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return _SitesFilterSheet(
          initialState: state,
          meta: meta,
          onApply: (filters) {
            Navigator.of(ctx).pop();
            bloc.add(ApplySitesFilters(
              zoneId: filters.zoneId,
              clusterId: filters.clusterId,
              status: filters.status,
              clientType: filters.clientType,
              mode: filters.mode,
              transition: filters.transition,
              industryTypeId: filters.industryTypeId,
            ));
          },
          onReset: () {
            Navigator.of(ctx).pop();
            _searchDebounce?.cancel();
            _searchController.clear();
            bloc.add(const ResetSitesFilters());
          },
        );
      },
    );
  }

  // ── Data Table (Desktop / Tablet matching Screenshot 2) ────────────────────
  Widget _buildDataTable(List<SiteItemModel> items) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _kBorder),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 850),
          child: DataTable(
            showCheckboxColumn: false,
            horizontalMargin: 16,
            columnSpacing: 18,
            headingRowHeight: 44,
            dataRowMinHeight: 56,
            dataRowMaxHeight: 64,
            headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
            border: const TableBorder(
              top: BorderSide(color: Color(0xFFE2E8F0), width: 1),
              bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1),
              left: BorderSide(color: Color(0xFFE2E8F0), width: 1),
              right: BorderSide(color: Color(0xFFE2E8F0), width: 1),
              horizontalInside: BorderSide(color: Color(0xFFE2E8F0), width: 1),
              verticalInside: BorderSide.none,
            ),
            columns: [
              DataColumn(label: _tableHeader('Site')),
              DataColumn(label: _tableHeader('Geography')),
              if (HiveStorage.canViewBillingPm)
                DataColumn(label: _tableHeader('Billing PM')),
              DataColumn(label: _tableHeader('Client type')),
              DataColumn(label: _tableHeader('Manpower')),
              DataColumn(label: _tableHeader('SPOC (Lead)')),
              DataColumn(label: _tableHeader('Status')),
              DataColumn(label: _tableHeader('Contract Ends')),
              DataColumn(label: _tableHeader('Actions')),
            ],
            rows: items.map((site) {
              return DataRow(
                onSelectChanged: (_) => _openSiteDetail(site.id),
                cells: [
                  // Site
                  DataCell(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              site.name,
                              style: GoogleFonts.outfit(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF0F172A),
                              ),
                            ),
                            if (site.specialAttention) ...[
                              const SizedBox(width: 6),
                              const Icon(Icons.flag_rounded, size: 14, color: _kRed),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          site.sublineDisplay,
                          style: GoogleFonts.outfit(fontSize: 11, color: _kSlate),
                        ),
                      ],
                    ),
                  ),

                  // Geography
                  DataCell(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          site.zoneName.isNotEmpty ? site.zoneName : '—',
                          style: GoogleFonts.outfit(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF1E293B),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          site.clusterName.isNotEmpty ? site.clusterName : '—',
                          style: GoogleFonts.outfit(fontSize: 11, color: _kSlate),
                        ),
                      ],
                    ),
                  ),

                  // Billing PM — CRRM/COO only; blank when null/0
                  if (HiveStorage.canViewBillingPm)
                    DataCell(
                      Text(
                        site.showBillingPm ? site.formattedBillingPm : '',
                        style: GoogleFonts.outfit(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                    ),

                  // Client type
                  DataCell(_buildClientTypeBadge(site.clientType)),

                  // Manpower
                  DataCell(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '${site.manpowerDeployed}/${site.manpowerRequired}',
                          style: GoogleFonts.outfit(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF0F172A),
                          ),
                        ),
                        if (site.shortage > 0) ...[
                          const SizedBox(height: 2),
                          Text(
                            'Short ${site.shortage}',
                            style: GoogleFonts.outfit(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: _kRed,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  // SPOC (Lead)
                  DataCell(
                    Text(
                      site.leadName,
                      style: GoogleFonts.outfit(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF334155),
                      ),
                    ),
                  ),

                  // Status
                  DataCell(_buildStatusBadge(site.cardStatusKey)),

                  // Contract Ends
                  DataCell(_buildContractEndsCell(site)),

                  // Actions
                  DataCell(
                    IconButton(
                      icon: const Icon(Icons.chevron_right_rounded, size: 20, color: _kSlate),
                      onPressed: () {
                        _openSiteDetail(site.id);
                      },
                      tooltip: 'View details',
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  // ── Mobile Card List (For screens < 700 width) ─────────────────────────────
  Widget _buildMobileCardList(List<SiteItemModel> items) {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (ctx, idx) {
        final site = items[idx];
        return _buildSiteCard(site);
      },
    );
  }

  Widget _buildSiteCard(SiteItemModel site) {
    return InkWell(
      onTap: () => _openSiteDetail(site.id),
      borderRadius: BorderRadius.circular(22),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFFE2E8F0), width: 1.0),
          boxShadow: const [
            BoxShadow(
              color: Color(0x06000000),
              blurRadius: 10,
              offset: Offset(0, 3),
            ),
            BoxShadow(
              color: Color(0x02000000),
              blurRadius: 3,
              offset: Offset(0, 1),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Stack(
            children: [
              // Wave Painter in bottom right (Layers + Coral Arch matching reference design)
              const Positioned(
                bottom: 0,
                right: 0,
                width: 175,
                height: 115,
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _SiteCardWavePainter(),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Top Row: Avatar + Name & Subline + Status Badge
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // Circular Avatar/Icon badge
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFFEFF6FF),
                            border: Border.all(
                              color: const Color(0xFFDBEAFE),
                              width: 1.2,
                            ),
                          ),
                          child: const Center(
                            child: Icon(
                              Icons.apartment_rounded,
                              color: Color(0xFF1A73E8),
                              size: 22,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),

                        // Site Name + Subline
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                site.name,
                                style: GoogleFonts.outfit(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF0F172A),
                                  letterSpacing: -0.2,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(2.5),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEFF6FF),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: const Color(0xFFDBEAFE),
                                        width: 0.8,
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.alternate_email_rounded,
                                      size: 9.5,
                                      color: Color(0xFF1A73E8),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      site.sublineDisplay,
                                      style: GoogleFonts.outfit(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w500,
                                        color: const Color(0xFF64748B),
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),

                        // Special Attention Flag + Status Badge
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (site.specialAttention) ...[
                              Container(
                                padding: const EdgeInsets.all(5),
                                margin: const EdgeInsets.only(right: 6),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF2F2),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: const Color(0xFFFECACA),
                                    width: 0.8,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.flag_rounded,
                                  size: 13,
                                  color: Color(0xFFDC2626),
                                ),
                              ),
                            ],
                            _buildCardStatusBadge(site.cardStatusKey),
                          ],
                        ),
                      ],
                    ),

                    const SizedBox(height: 14),

                    // Middle Info Row: Geography [, Billing PM] , Manpower
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFFE2E8F0),
                          width: 1.0,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          // Geography
                          Expanded(
                            flex: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Geography',
                                  style: GoogleFonts.outfit(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w500,
                                    color: const Color(0xFF64748B),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${site.zoneName} · ${site.clusterName}',
                                  style: GoogleFonts.outfit(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF1E293B),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          Container(
                            width: 1,
                            height: 26,
                            color: const Color(0xFFE2E8F0),
                            margin: const EdgeInsets.symmetric(horizontal: 8),
                          ),

                          // Billing PM — CRRM/COO only; hide when null/0
                          if (site.showBillingPm) ...[
                            Expanded(
                              flex: 4,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Billing PM',
                                    style: GoogleFonts.outfit(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w500,
                                      color: const Color(0xFF64748B),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    site.formattedBillingPm,
                                    style: GoogleFonts.outfit(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF0F172A),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              width: 1,
                              height: 26,
                              color: const Color(0xFFE2E8F0),
                              margin: const EdgeInsets.symmetric(horizontal: 8),
                            ),
                          ],

                          // Manpower
                          Expanded(
                            flex: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Manpower',
                                  style: GoogleFonts.outfit(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w500,
                                    color: const Color(0xFF64748B),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                RichText(
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  text: TextSpan(
                                    text: '${site.manpowerDeployed}/${site.manpowerRequired}',
                                    style: GoogleFonts.outfit(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF1E293B),
                                    ),
                                    children: [
                                      if (site.shortage > 0)
                                        TextSpan(
                                          text: ' (${site.shortage} Short)',
                                          style: GoogleFonts.outfit(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w600,
                                            color: const Color(0xFFDC2626),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 10),
                    _buildCardContractEnds(site),

                    const SizedBox(height: 12),

                    // Bottom Row: Client Tier Pill ("Norwood 2" style) + Lead SPOC + Chevron
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        // Left: Client Tier Pill (like "Norwood 2" pill in reference image)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4.5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF5F3FF),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: const Color(0xFFDDD6FE),
                              width: 1.0,
                            ),
                          ),
                          child: Text(
                            'Client type ${site.clientType}',
                            style: GoogleFonts.outfit(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF7C3AED),
                            ),
                          ),
                        ),

                        // Middle: SPOC (Lead)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(3.5),
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Color(0xFFF1F5F9),
                              ),
                              child: const Icon(
                                Icons.person_outline_rounded,
                                size: 12,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              site.leadName,
                              style: GoogleFonts.outfit(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF334155),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),

                        // Right: Forward Arrow Circle
                        Container(
                          padding: const EdgeInsets.all(5),
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0xFFF1F5F9),
                          ),
                          child: const Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 11,
                            color: Color(0xFF64748B),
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

  Widget _buildContractEndsCell(SiteItemModel site) {
    final soon = site.isContractEndingSoon;
    final color = soon ? _kRed : const Color(0xFF0F172A);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          site.formattedContractEndDate,
          style: GoogleFonts.outfit(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
        if (site.contractEndsLeftLabel.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            site.contractEndsLeftLabel,
            style: GoogleFonts.outfit(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: soon ? _kRed : _kSlate,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildCardContractEnds(SiteItemModel site) {
    final soon = site.isContractEndingSoon;
    final color = soon ? const Color(0xFFDC2626) : const Color(0xFF1E293B);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: soon ? const Color(0xFFFEF2F2) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: soon ? const Color(0xFFFECACA) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.event_outlined,
            size: 16,
            color: soon ? const Color(0xFFDC2626) : _kSlate,
          ),
          const SizedBox(width: 8),
          Text(
            'Contract ends',
            style: GoogleFonts.outfit(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: _kSlate,
            ),
          ),
          const Spacer(),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                site.formattedContractEndDate,
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
              if (site.contractEndsLeftLabel.isNotEmpty)
                Text(
                  site.contractEndsLeftLabel,
                  style: GoogleFonts.outfit(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: soon ? const Color(0xFFDC2626) : _kSlate,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCardStatusBadge(String status) {
    final s = status.toUpperCase();
    Color dotColor = const Color(0xFF16A34A);
    Color bgColor = const Color(0xFFF0FDF4);
    Color borderColor = const Color(0xFFBBF7D0);
    Color textColor = const Color(0xFF15803D);
    String label = status;

    if (s == 'TRANSITION_COMPLETED') {
      dotColor = const Color(0xFF7C3AED);
      bgColor = const Color(0xFFF5F3FF);
      borderColor = const Color(0xFFDDD6FE);
      textColor = const Color(0xFF6D28D9);
      label = 'Transition Complete';
    } else if (s == 'LIVE') {
      dotColor = const Color(0xFF16A34A);
      bgColor = const Color(0xFFF0FDF4);
      borderColor = const Color(0xFFBBF7D0);
      textColor = const Color(0xFF15803D);
      label = 'Live';
    } else if (s.contains('TRANSITION')) {
      dotColor = const Color(0xFFD97706);
      bgColor = const Color(0xFFFFFBEB);
      borderColor = const Color(0xFFFDE68A);
      textColor = const Color(0xFFB45309);
      label = 'Transition';
    } else if (s == 'INACTIVE') {
      dotColor = const Color(0xFF64748B);
      bgColor = const Color(0xFFF1F5F9);
      borderColor = const Color(0xFFE2E8F0);
      textColor = const Color(0xFF475569);
      label = 'Inactive';
    } else {
      dotColor = _kBlue;
      bgColor = const Color(0xFFEFF6FF);
      borderColor = const Color(0xFFBFDBFE);
      textColor = _kBlue;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor, width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: dotColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: GoogleFonts.outfit(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }

  // ── Pagination Bar (uses selected tab / filter count) ───────────────────
  Widget _buildPaginationBar(BuildContext context, SitesLoaded state) {
    if (state.isLoadingPage) {
      return const SizedBox.shrink();
    }
    // total / pages / items all from API for the active status+filters request.
    final total = state.totalCount;
    if (total <= 10) {
      return const SizedBox.shrink();
    }
    final current = state.currentPage.clamp(1, state.totalPages);
    final totalPages = state.totalPages;
    final visible = state.displayItems.length;
    final start = visible == 0 ? 0 : (current - 1) * state.pageSize + 1;
    final end = visible == 0
        ? 0
        : math.min((current - 1) * state.pageSize + visible, total);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _kBorder),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              visible == 0
                  ? 'Showing 0 of $total Sites'
                  : 'Showing $start–$end of $total Sites',
              style: GoogleFonts.outfit(fontSize: 12, color: _kSlate),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left_rounded, size: 20),
                onPressed: current > 1
                    ? () => context
                        .read<SitesBloc>()
                        .add(ChangeSitesPage(current - 1))
                    : null,
                tooltip: 'Previous page',
              ),
              Text(
                'Page $current of $totalPages',
                style: GoogleFonts.outfit(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF0F172A),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right_rounded, size: 20),
                onPressed: current < totalPages
                    ? () => context
                        .read<SitesBloc>()
                        .add(ChangeSitesPage(current + 1))
                    : null,
                tooltip: 'Next page',
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Badges ─────────────────────────────────────────────────────────────────
  Widget _tableHeader(String label) {
    return Text(
      label,
      style: GoogleFonts.outfit(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: const Color(0xFF475569),
      ),
    );
  }

  Widget _buildClientTypeBadge(String type) {
    Color bg;
    Color fg;
    switch (type.toUpperCase()) {
      case 'A+':
        bg = const Color(0xFFF3E8FF);
        fg = const Color(0xFF9333EA);
        break;
      case 'A':
        bg = const Color(0xFFEFF6FF);
        fg = const Color(0xFF2563EB);
        break;
      case 'B':
        bg = const Color(0xFFFEF3C7);
        fg = const Color(0xFFD97706);
        break;
      case 'C':
      default:
        bg = const Color(0xFFF1F5F9);
        fg = const Color(0xFF475569);
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        type,
        style: GoogleFonts.outfit(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }

  Widget _buildStatusBadge(String status) {
    final s = status.toUpperCase();
    Color dotColor;
    Color bgColor;
    Color textColor;
    String label = status;

    if (s == 'TRANSITION_COMPLETED') {
      dotColor = const Color(0xFF7C3AED);
      bgColor = const Color(0xFFF5F3FF);
      textColor = const Color(0xFF6D28D9);
      label = 'Transition Complete';
    } else if (s == 'LIVE') {
      dotColor = _kGreen;
      bgColor = const Color(0xFFF0FDF4);
      textColor = const Color(0xFF15803D);
      label = 'Live';
    } else if (s.contains('TRANSITION')) {
      dotColor = _kAmber;
      bgColor = const Color(0xFFFFFBEB);
      textColor = const Color(0xFFB45309);
      label = 'Transition';
    } else if (s == 'INACTIVE') {
      dotColor = const Color(0xFF94A3B8);
      bgColor = const Color(0xFFF1F5F9);
      textColor = const Color(0xFF475569);
      label = 'Inactive';
    } else {
      dotColor = _kBlue;
      bgColor = const Color(0xFFEFF6FF);
      textColor = _kBlue;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: dotColor.withValues(alpha: 0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: dotColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: GoogleFonts.outfit(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }



  Widget _buildEmptyState() {
    return Container(
      padding: const EdgeInsets.all(32),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _kBorder),
      ),
      child: Column(
        children: [
          const Icon(Icons.apartment_outlined, size: 48, color: _kSlate),
          const SizedBox(height: 12),
          Text(
            'No Sites Found',
            style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Try adjusting your filters or search keywords.',
            style: GoogleFonts.outfit(fontSize: 12, color: _kSlate),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorView(BuildContext context, String message) {
    return AppErrorView(
      error: message,
      customTitle: 'Failed to Load Sites',
      onRetry: () {
        context.read<SitesBloc>().add(const LoadSites());
      },
    );
  }
}

// ── Metric Card Widget ───────────────────────────────────────────────────────
class _SitesFilterDraft {
  String? zoneId;
  String? clusterId;
  String? status;
  String? clientType;
  String? mode;
  String? transition;
  String? industryTypeId;

  _SitesFilterDraft({
    this.zoneId,
    this.clusterId,
    this.status,
    this.clientType,
    this.mode,
    this.transition,
    this.industryTypeId,
  });

  int get activeCount {
    int n = 0;
    if (status != null) n++;
    if (zoneId != null) n++;
    if (clusterId != null) n++;
    if (clientType != null) n++;
    if (mode != null) n++;
    if (transition != null) n++;
    if (industryTypeId != null) n++;
    return n;
  }
}

class _SitesFilterSheet extends StatefulWidget {
  final SitesLoaded initialState;
  final MetaDataModel meta;
  final void Function(_SitesFilterDraft filters) onApply;
  final VoidCallback onReset;

  const _SitesFilterSheet({
    required this.initialState,
    required this.meta,
    required this.onApply,
    required this.onReset,
  });

  @override
  State<_SitesFilterSheet> createState() => _SitesFilterSheetState();
}

class _SitesFilterSheetState extends State<_SitesFilterSheet> {
  late final _SitesFilterDraft _draft;
  List<IndustryTypeModel> _industryTypes = const [];
  bool _loadingIndustryTypes = true;

  @override
  void initState() {
    super.initState();
    final s = widget.initialState;
    _draft = _SitesFilterDraft(
      zoneId: s.selectedZoneId,
      clusterId: s.selectedClusterId,
      status: s.selectedStatus,
      clientType: s.selectedClientType,
      mode: s.selectedMode,
      transition: s.selectedTransition,
      industryTypeId: s.selectedIndustryTypeId,
    );
    _industryTypes = IndustryTypeService.instance.activeItems;
    _loadingIndustryTypes = !IndustryTypeService.instance.isLoaded;
    IndustryTypeService.instance.fetch().then((items) {
      if (!mounted) return;
      setState(() {
        _industryTypes = items.where((e) => e.active).toList();
        _loadingIndustryTypes = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final activeCount = _draft.activeCount;

    const statusOptions = <DropdownItemOption<String?>>[
      DropdownItemOption(value: null, label: 'All Statuses'),
      DropdownItemOption(value: 'LIVE', label: 'Live Sites'),
      DropdownItemOption(value: 'TRANSITION', label: 'Transition Sites'),
      DropdownItemOption(value: 'INACTIVE', label: 'Lost Sites'),
    ];

    const transitionOptions = <DropdownItemOption<String?>>[
      DropdownItemOption(value: null, label: 'All Transitions'),
      DropdownItemOption(value: 'PENDING', label: 'Transition Pending'),
      DropdownItemOption(value: 'COMPLETE', label: 'Transition Complete'),
    ];

    final industryOptions = <DropdownItemOption<String?>>[
      const DropdownItemOption(value: null, label: 'All Industry Types'),
      ..._industryTypes.map(
        (e) => DropdownItemOption(value: e.id, label: e.name),
      ),
    ];

    final zoneOptions = <DropdownItemOption<String?>>[
      const DropdownItemOption(value: null, label: 'All Zones'),
      ...widget.meta.zones
          .map((z) => DropdownItemOption(value: z.id, label: z.name)),
    ];

    final clusterOptions = <DropdownItemOption<String?>>[
      const DropdownItemOption(value: null, label: 'All Clusters'),
      ...widget.meta
          .clustersForZone(_draft.zoneId)
          .map((c) => DropdownItemOption(value: c.id, label: c.name)),
    ];

    const clientTypeOptions = <DropdownItemOption<String?>>[
      DropdownItemOption(value: null, label: 'All Types'),
      DropdownItemOption(value: 'A+', label: 'A+'),
      DropdownItemOption(value: 'A', label: 'A'),
      DropdownItemOption(value: 'B', label: 'B'),
      DropdownItemOption(value: 'C', label: 'C'),
    ];

    const modeOptions = <DropdownItemOption<String?>>[
      DropdownItemOption(value: null, label: 'All Modes'),
      DropdownItemOption(value: 'ORGANIC', label: 'Organic'),
      DropdownItemOption(value: 'NEW', label: 'New'),
    ];

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFCBD5E1),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.tune_rounded, size: 20, color: _kBlue),
                  const SizedBox(width: 8),
                  Text(
                    'Filter Sites',
                    style: GoogleFonts.outfit(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF0F172A),
                    ),
                  ),
                  if (activeCount > 0) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFBFDBFE)),
                      ),
                      child: Text(
                        '$activeCount active',
                        style: GoogleFonts.outfit(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: _kBlue,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              Row(
                children: [
                  if (activeCount > 0)
                    TextButton(
                      onPressed: widget.onReset,
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFFEF4444),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                      ),
                      child: Text(
                        'Reset',
                        style: GoogleFonts.outfit(
                            fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    color: const Color(0xFF64748B),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ],
          ),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          const SizedBox(height: 14),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CustomDropdownButton2<String?>(
                    label: 'Status',
                    selectedValue: _draft.status,
                    options: statusOptions,
                    maxHeight: 260,
                    enableSearch: true,
                    onSelect: (val) => setState(() => _draft.status = val),
                  ),
                  const SizedBox(height: 12),
                  CustomDropdownButton2<String?>(
                    label: 'Zone',
                    selectedValue: _draft.zoneId,
                    options: zoneOptions,
                    maxHeight: 260,
                    enableSearch: true,
                    onSelect: (val) => setState(() {
                      _draft.zoneId = val;
                      _draft.clusterId = null;
                    }),
                  ),
                  const SizedBox(height: 12),
                  CustomDropdownButton2<String?>(
                    label: 'Cluster',
                    selectedValue: _draft.clusterId,
                    options: clusterOptions,
                    maxHeight: 260,
                    enableSearch: true,
                    onSelect: (val) =>
                        setState(() => _draft.clusterId = val),
                  ),
                  const SizedBox(height: 12),
                  CustomDropdownButton2<String?>(
                    label: 'Client Type',
                    selectedValue: _draft.clientType,
                    options: clientTypeOptions,
                    maxHeight: 260,
                    enableSearch: true,
                    onSelect: (val) =>
                        setState(() => _draft.clientType = val),
                  ),
                  const SizedBox(height: 12),
                  CustomDropdownButton2<String?>(
                    label: 'Client Status / Mode',
                    selectedValue: _draft.mode,
                    options: modeOptions,
                    maxHeight: 260,
                    placeholder: 'Client status',
                    enableSearch: true,
                    onSelect: (val) => setState(() => _draft.mode = val),
                  ),
                  const SizedBox(height: 12),
                  CustomDropdownButton2<String?>(
                    label: 'Transition',
                    selectedValue: _draft.transition,
                    options: transitionOptions,
                    maxHeight: 220,
                    placeholder: 'Transition',
                    enableSearch: false,
                    onSelect: (val) =>
                        setState(() => _draft.transition = val),
                  ),
                  const SizedBox(height: 12),
                  CustomDropdownButton2<String?>(
                    label: 'Industry Type',
                    selectedValue: _draft.industryTypeId,
                    options: industryOptions,
                    maxHeight: 280,
                    placeholder: _loadingIndustryTypes
                        ? 'Loading…'
                        : 'Industry Type',
                    enableSearch: true,
                    onSelect: (val) =>
                        setState(() => _draft.industryTypeId = val),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton(
              onPressed: () => widget.onApply(_draft),
              style: ElevatedButton.styleFrom(
                backgroundColor: _kBlue,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: Text(
                'Apply Filters',
                style: GoogleFonts.outfit(
                    fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricCardItem extends StatelessWidget {
  final String title;
  final int count;
  final String subtitle;
  final IconData icon;
  final bool isSelected;
  final Color activeColor;
  final VoidCallback onTap;

  const _MetricCardItem({
    required this.title,
    required this.count,
    required this.subtitle,
    required this.icon,
    required this.isSelected,
    required this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? activeColor : _kBorder,
            width: isSelected ? 1.6 : 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: isSelected ? activeColor.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.02),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    title,
                    style: GoogleFonts.outfit(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: isSelected ? activeColor : _kSlate,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Icon(
                  icon,
                  size: 15,
                  color: isSelected ? activeColor : _kSlate.withValues(alpha: 0.6),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '$count',
              style: GoogleFonts.outfit(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: GoogleFonts.outfit(
                fontSize: 10,
                color: _kSlate,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _SiteCardWavePainter extends CustomPainter {
  const _SiteCardWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Layer 1: Outermost soft translucent sky blue wave
    final outerPaint = Paint()
      ..color = const Color(0xFF3B82F6).withValues(alpha: 0.08)
      ..style = PaintingStyle.fill;

    final outerPath = Path();
    outerPath.moveTo(w * 0.1, h);
    outerPath.quadraticBezierTo(
      w * 0.28,
      h * 0.28,
      w,
      h * 0.12,
    );
    outerPath.lineTo(w, h);
    outerPath.close();
    canvas.drawPath(outerPath, outerPaint);

    // Layer 2: Middle soft royal blue wave
    final midPaint = Paint()
      ..color = const Color(0xFF1D4ED8).withValues(alpha: 0.10)
      ..style = PaintingStyle.fill;

    final midPath = Path();
    midPath.moveTo(w * 0.35, h);
    midPath.quadraticBezierTo(
      w * 0.52,
      h * 0.42,
      w,
      h * 0.36,
    );
    midPath.lineTo(w, h);
    midPath.close();
    canvas.drawPath(midPath, midPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
