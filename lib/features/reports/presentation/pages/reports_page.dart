import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/constants/app_assets.dart';
import '../../../../core/services/meta_service.dart';
import '../../../../core/storage/hive_storage.dart';
import '../../../../core/widgets/custom_dropdown_button2.dart';
import '../../../../core/widgets/app_shimmer.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../data/datasources/reports_remote_datasource.dart';
import '../../data/models/report_catalog_model.dart';
import '../../data/models/report_filter_config.dart';
import '../bloc/reports_bloc.dart';
import '../bloc/reports_event.dart';
import '../bloc/reports_state.dart';
import 'report_viewer_page.dart';

const _kBlue = Color(0xFF1A73E8);
const _kSlate = Color(0xFF64748B);
const _kBorder = Color(0xFFE2E8F0);

class ReportsPage extends StatelessWidget {
  final String? filterExportKind;
  final String? titleOverride;
  final ReportsBloc? bloc;

  const ReportsPage({
    super.key,
    this.filterExportKind,
    this.titleOverride,
    this.bloc,
  });

  @override
  Widget build(BuildContext context) {
    if (bloc != null) {
      return BlocProvider.value(
        value: bloc!,
        child: _ReportsView(
          filterExportKind: filterExportKind,
          titleOverride: titleOverride,
        ),
      );
    }
    return BlocProvider(
      create: (_) => ReportsBloc(
        dataSource: ReportsRemoteDataSourceImpl(),
      )..add(const LoadReportCatalog()),
      child: _ReportsView(
        filterExportKind: filterExportKind,
        titleOverride: titleOverride,
      ),
    );
  }
}

class _ReportsView extends StatefulWidget {
  final String? filterExportKind;
  final String? titleOverride;

  const _ReportsView({
    this.filterExportKind,
    this.titleOverride,
  });

  @override
  State<_ReportsView> createState() => _ReportsViewState();
}

class _ReportsViewState extends State<_ReportsView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  late final Animation<double> _headerFadeAnimation;
  late final Animation<Offset> _headerSlideAnimation;
  late final Animation<double> _scopeFadeAnimation;
  late final Animation<Offset> _scopeSlideAnimation;

  String? _selectedExportKind;
  String? _lastCatalogKey;
  bool _pendingCsvReload = false;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );

    _headerFadeAnimation = CurvedAnimation(
      parent: _animController,
      curve: const Interval(0.0, 0.55, curve: Curves.easeOutCubic),
    );

    _headerSlideAnimation = Tween<Offset>(
      begin: const Offset(0, -0.12),
      end: Offset.zero,
    ).animate(_headerFadeAnimation);

    _scopeFadeAnimation = CurvedAnimation(
      parent: _animController,
      curve: const Interval(0.15, 0.65, curve: Curves.easeOutCubic),
    );

    _scopeSlideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.18),
      end: Offset.zero,
    ).animate(_scopeFadeAnimation);

    _animController.forward();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  List<ReportItemModel> _displayedReports(ReportsLoaded state) {
    final catalog = state.catalog;
    final isSuperAdmin = HiveStorage.isSuperAdminOrCoo;
    final isLd = HiveStorage.isLdRole;

    if (widget.filterExportKind != null && widget.filterExportKind!.isNotEmpty) {
      final target = widget.filterExportKind!.toLowerCase();
      final filtered = catalog.reports.where((r) {
        final k = '${r.exportKind} ${r.id} ${r.title}'.toLowerCase();
        return k.contains(target);
      }).toList();
      return filtered.isNotEmpty ? filtered : catalog.reports;
    }
    if (isSuperAdmin) return catalog.reports;
    if (isLd) {
      final ldFiltered = catalog.reports.where((r) {
        final k = '${r.exportKind} ${r.id} ${r.title}'.toLowerCase();
        return k.contains('transition') ||
            k.contains('l&d') ||
            k.contains('training');
      }).toList();
      return ldFiltered.isNotEmpty ? ldFiltered : catalog.reports;
    }
    final otherFiltered = catalog.reports.where((r) {
      final k = '${r.exportKind} ${r.id} ${r.title}'.toLowerCase();
      return !k.contains('transition') && !k.contains('l&d');
    }).toList();
    return otherFiltered.isNotEmpty ? otherFiltered : catalog.reports;
  }

  void _runSelectedReport(
    BuildContext context,
    ReportItemModel report,
  ) {
    context.read<ReportsBloc>().add(SetActiveReportKind(report.exportKind));
    context.read<ReportsBloc>().add(
          RunReportCsv(
            exportKind: report.exportKind,
            reportTitle: report.title,
          ),
        );
  }

  void _selectReportChip(
    BuildContext context,
    ReportItemModel report, {
    bool forceReload = false,
  }) {
    final same = _selectedExportKind == report.exportKind;
    if (!same) {
      setState(() => _selectedExportKind = report.exportKind);
      context.read<ReportsBloc>().add(SetActiveReportKind(report.exportKind));
    }
    if (!same || forceReload) {
      _runSelectedReport(context, report);
    }
  }

  void _syncSelectionFromCatalog(
    BuildContext context,
    ReportsLoaded state,
  ) {
    final reports = _displayedReports(state);
    if (reports.isEmpty) {
      _selectedExportKind = null;
      return;
    }

    final activeKind = _selectedExportKind ??
        state.activeExportKind ??
        reports.first.exportKind;
    final filters = state.filtersFor(activeKind);
    final catalogKey =
        '${state.catalog.generatedAt}|$activeKind|${filters.dateRange}|${filters.zoneId}|${filters.clusterId}|${filters.clientType}|${filters.function}|${filters.status}|${reports.map((r) => r.exportKind).join(',')}';

    final stillValid =
        reports.any((r) => r.exportKind == _selectedExportKind);
    if (_selectedExportKind == null || !stillValid) {
      _selectedExportKind = reports.first.exportKind;
      _lastCatalogKey = catalogKey;
      _pendingCsvReload = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _runSelectedReport(context, reports.first);
      });
      return;
    }

    if (_lastCatalogKey != catalogKey || _pendingCsvReload) {
      _lastCatalogKey = catalogKey;
      _pendingCsvReload = false;
      final selected = reports.firstWhere(
        (r) => r.exportKind == _selectedExportKind,
        orElse: () => reports.first,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _runSelectedReport(context, selected);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: BlocConsumer<ReportsBloc, ReportsState>(
          listener: (context, state) {
            if (state is ReportsLoaded) {
              if (!state.isFiltering && !state.isRunningReport) {
                _syncSelectionFromCatalog(context, state);
              }
              if (state.downloadError != null) {
                AppSnackBar.error(
                  context,
                  title: 'Export Failed',
                  message: state.downloadError!,
                );
                context.read<ReportsBloc>().add(const DismissCsvPreview());
              }
            }
          },
          builder: (context, state) {
            if (state is ReportsLoaded) {
              // Nested scroll: header + scope collapse; report chips stay pinned.
              return _buildLoadedContent(context, state);
            }
            return Column(
              children: [
                _buildHeader(context, state),
                Expanded(
                  child: Builder(
                    builder: (ctx) {
                      if (state is ReportsLoading || state is ReportsInitial) {
                        return const ShimmerListLoading();
                      }
                      if (state is ReportsError) {
                        return _buildErrorView(context, state.message);
                      }
                      return const SizedBox.shrink();
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, ReportsState state) {
    final canPop = Navigator.of(context).canPop();
    final isTablet = MediaQuery.sizeOf(context).width >= 720;

    return SlideTransition(
      position: _headerSlideAnimation,
      child: FadeTransition(
        opacity: _headerFadeAnimation,
        child: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFFEAF2FE),
                Color(0xFFF3F7FD),
                Colors.white,
              ],
            ),
            border: const Border(
              bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1),
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF1E293B).withValues(alpha: 0.03),
                blurRadius: 10,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Stack(
            children: [
              // Subtle background circle accents
              Positioned(
                top: -30,
                right: -30,
                width: 140,
                height: 140,
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFFDBEAFE).withValues(alpha: 0.45),
                  ),
                ),
              ),
              Positioned(
                bottom: -20,
                right: 70,
                width: 90,
                height: 90,
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFFEFF6FF).withValues(alpha: 0.5),
                  ),
                ),
              ),
              // Header Foreground Content
              Padding(
                padding: EdgeInsets.fromLTRB(
                  isTablet ? 24 : 16,
                  12,
                  isTablet ? 24 : 16,
                  14,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Back Button Pill
                    if (canPop) ...[
                      InkWell(
                        onTap: () {
                          if (Navigator.of(context).canPop()) {
                            Navigator.of(context).pop();
                          }
                        },
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x06000000),
                                blurRadius: 4,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.arrow_back_ios_new_rounded,
                                size: 13,
                                color: _kBlue,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'Back',
                                style: GoogleFonts.outfit(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: _kBlue,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],

                    // Title + Subtitle on Left, 3D Illustration on Right
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    widget.titleOverride ?? 'Reports & Export',
                                    style: GoogleFonts.outfit(
                                      fontSize: isTablet ? 26 : 22,
                                      fontWeight: FontWeight.w800,
                                      color: const Color(0xFF0F172A),
                                      letterSpacing: -0.4,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    width: 28,
                                    height: 3.5,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF59E0B),
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              Text(
                                'Role-Wise View For All Roles In Your Site Scope — Counts Respect Your Site Scope And Filters.',
                                style: GoogleFonts.outfit(
                                  fontSize: isTablet ? 13 : 11.5,
                                  color: _kSlate,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        // 3D Clipboard Illustration
                        Image.asset(
                          AppAssets.governanceClipboard,
                          height: isTablet ? 115 : 92,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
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

  String _dateRangeLabel(String key) {
    switch (key) {
      case 'last_7':
        return 'Last 7 Days';
      case 'last_90':
        return 'Last 90 Days';
      case 'this_month':
        return 'This Month';
      case 'all':
        return 'All Time';
      default:
        return 'Last 30 Days';
    }
  }

  Widget _buildLoadedContent(BuildContext context, ReportsLoaded state) {
    final catalog = state.catalog;
    final displayedReports = _displayedReports(state);

    final ReportItemModel? selected = displayedReports.isEmpty
        ? null
        : displayedReports.firstWhere(
            (r) =>
                r.exportKind ==
                (_selectedExportKind ?? displayedReports.first.exportKind),
            orElse: () => displayedReports.first,
          );

    final activeKind = selected?.exportKind;
    final filterConfig = ReportFilterConfig.forExportKind(activeKind ?? 'sites');
    final activeFilters = state.filtersFor(activeKind);
    final activeCount = activeFilters.activeCount(filterConfig);
    final dateRangeLabel = _dateRangeLabel(activeFilters.dateRange);

    final content = NestedScrollView(
      headerSliverBuilder: (context, innerBoxIsScrolled) {
        return [
          SliverToBoxAdapter(child: _buildHeader(context, state)),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: SlideTransition(
                position: _scopeSlideAnimation,
                child: FadeTransition(
                  opacity: _scopeFadeAnimation,
                  child: InkWell(
                    onTap: () {
                      _openFilterBottomSheet(context, state);
                    },
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: _kBorder),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF1E293B)
                                .withValues(alpha: 0.03),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEFF6FF),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(
                              Icons.apartment_rounded,
                              size: 16,
                              color: _kBlue,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${catalog.scopeSites} Sites in Scope',
                            style: GoogleFonts.outfit(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF0F172A),
                            ),
                          ),
                          if (filterConfig.dateRange) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                dateRangeLabel,
                                style: GoogleFonts.outfit(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: _kSlate,
                                ),
                              ),
                            ),
                          ],
                          const Spacer(),
                          if (activeCount > 0 && activeKind != null)
                            InkWell(
                              onTap: () {
                                _pendingCsvReload = true;
                                context
                                    .read<ReportsBloc>()
                                    .add(ResetReportFilters(activeKind));
                              },
                              borderRadius: BorderRadius.circular(6),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                child: Text(
                                  'Clear',
                                  style: GoogleFonts.outfit(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.redAccent,
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(width: 4),
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: activeCount > 0
                                  ? const Color(0xFFEFF6FF)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Icon(
                              Icons.tune_rounded,
                              size: 16,
                              color: activeCount > 0 ? _kBlue : _kSlate,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (displayedReports.isNotEmpty)
            SliverPersistentHeader(
              pinned: true,
              delegate: _StickyReportChipsDelegate(
                reports: displayedReports,
                selectedExportKind: _selectedExportKind ??
                    displayedReports.first.exportKind,
                isRunningReport: state.isRunningReport,
                runningExportKind: state.runningExportKind,
                onSelect: (report) => _selectReportChip(context, report),
              ),
            )
          else
            const SliverToBoxAdapter(child: SizedBox(height: 12)),
        ];
      },
      body: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _kBorder),
            ),
            child: _buildReportDetailPane(state, selected),
          ),
        ),
      ),
    );

    return Stack(
      children: [
        content,
        if (state.isFiltering)
          Positioned.fill(
            child: Container(
              color: Colors.white.withValues(alpha: 0.70),
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: _kBlue,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'Applying filters...',
                        style: GoogleFonts.outfit(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildReportDetailPane(
    ReportsLoaded state,
    ReportItemModel? selected,
  ) {
    if (selected == null) {
      return Center(
        child: Text(
          'No reports available',
          style: GoogleFonts.outfit(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: _kSlate,
          ),
        ),
      );
    }

    if (state.isRunningReport &&
        state.runningExportKind == selected.exportKind) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2.6, color: _kBlue),
            ),
            const SizedBox(height: 14),
            Text(
              'Loading ${selected.title}...',
              style: GoogleFonts.outfit(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF0F172A),
              ),
            ),
          ],
        ),
      );
    }

    final csv = state.downloadedCsvContent;
    final title = state.downloadedReportTitle ?? selected.title;
    if (csv == null || csv.trim().isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                selected.count > 0
                    ? 'Tap the chip again to reload this report'
                    : 'No records in scope for ${selected.title}',
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: _kSlate,
                ),
              ),
              if (selected.count > 0) ...[
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: () => _selectReportChip(
                    context,
                    selected,
                    forceReload: true,
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Reload'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return ReportViewerPage(
      key: ValueKey('${selected.exportKind}-${csv.hashCode}'),
      title: title,
      csvContent: csv,
      showBackButton: false,
      nestUnderParentScroll: true,
    );
  }

  void _openFilterBottomSheet(
    BuildContext context,
    ReportsLoaded state,
  ) {
    final exportKind = _selectedExportKind ??
        state.activeExportKind ??
        state.catalog.reports.firstOrNull?.exportKind ??
        'sites';
    final config = ReportFilterConfig.forExportKind(exportKind);
    final initial = state.filtersFor(exportKind);

    // Draft selections for THIS report only — API runs on Apply / Reset.
    var draftDateRange = initial.dateRange;
    String? draftZoneId = initial.zoneId;
    String? draftClusterId = initial.clusterId;
    String? draftClientType = initial.clientType;
    String? draftStatus = initial.status;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        var currentMeta = MetaService.instance.meta;
        bool isMetaLoading =
            !MetaService.instance.isLoaded || currentMeta.zones.isEmpty;

        return StatefulBuilder(
          builder: (bottomSheetContext, setModalState) {
            if (isMetaLoading) {
              MetaService.instance.fetchMetadata().then((fresh) {
                if (ctx.mounted) {
                  setModalState(() {
                    currentMeta = fresh;
                    isMetaLoading = false;
                  });
                }
              });
            }

            final draftValues = ReportFilterValues(
              dateRange: draftDateRange,
              zoneId: draftZoneId,
              clusterId: draftClusterId,
              clientType: draftClientType,
              status: draftStatus,
            );
            final draftActiveCount = draftValues.activeCount(config);

            final dateRangeOptions = const <DropdownItemOption<String?>>[
              DropdownItemOption(value: 'last_7', label: 'Last 7 Days'),
              DropdownItemOption(value: 'last_30', label: 'Last 30 Days'),
              DropdownItemOption(value: 'last_90', label: 'Last 90 Days'),
              DropdownItemOption(value: 'this_month', label: 'This Month'),
              DropdownItemOption(value: 'all', label: 'All Time'),
            ];

            final zoneOptions = <DropdownItemOption<String?>>[
              const DropdownItemOption(value: null, label: 'All Zones'),
              ...currentMeta.zones
                  .map((z) => DropdownItemOption(value: z.id, label: z.name)),
            ];

            final clustersInZone = currentMeta.clustersForZone(draftZoneId);
            final clusterOptions = <DropdownItemOption<String?>>[
              const DropdownItemOption(value: null, label: 'All Clusters'),
              ...clustersInZone.map(
                (c) => DropdownItemOption(value: c.id, label: c.name),
              ),
            ];

            final clientTypeOptions = const <DropdownItemOption<String?>>[
              DropdownItemOption(value: null, label: 'All Types'),
              DropdownItemOption(value: 'A+', label: 'A+'),
              DropdownItemOption(value: 'A', label: 'A'),
              DropdownItemOption(value: 'B', label: 'B'),
              DropdownItemOption(value: 'C', label: 'C'),
            ];

            final statusOptions = const <DropdownItemOption<String?>>[
              DropdownItemOption(value: null, label: 'All Statuses'),
              DropdownItemOption(value: 'LIVE', label: 'Live'),
              DropdownItemOption(
                  value: 'PRE_TRANSITION', label: 'Pre-Transition'),
              DropdownItemOption(
                  value: 'POST_TRANSITION', label: 'Post-Transition'),
              DropdownItemOption(value: 'READY', label: 'Ready'),
              DropdownItemOption(value: 'INACTIVE', label: 'Inactive'),
              DropdownItemOption(value: 'DRAFT', label: 'Draft'),
            ];

            final filterFields = <Widget>[];
            if (config.dateRange) {
              filterFields.addAll([
                _buildDropdownField<String?>(
                  label: 'Date Range',
                  selectedValue: draftDateRange,
                  options: dateRangeOptions,
                  onSelect: (val) {
                    if (val == null) return;
                    setModalState(() => draftDateRange = val);
                  },
                ),
                const SizedBox(height: 12),
              ]);
            }
            if (config.zone) {
              filterFields.addAll([
                _buildDropdownField<String?>(
                  key: const ValueKey('reports-filter-zone'),
                  label: 'Zone',
                  selectedValue: draftZoneId,
                  options: zoneOptions,
                  onSelect: (id) {
                    setModalState(() {
                      draftZoneId = id;
                      draftClusterId = null;
                    });
                  },
                ),
                const SizedBox(height: 12),
              ]);
            }
            if (config.cluster) {
              filterFields.addAll([
                _buildDropdownField<String?>(
                  key: ValueKey('reports-filter-cluster-$draftClusterId'),
                  label: 'Cluster',
                  selectedValue: draftClusterId,
                  options: clusterOptions,
                  onSelect: (id) {
                    setModalState(() => draftClusterId = id);
                  },
                ),
                const SizedBox(height: 12),
              ]);
            }
            if (config.clientType) {
              filterFields.addAll([
                _buildDropdownField<String?>(
                  label: 'Client Type',
                  selectedValue: draftClientType,
                  options: clientTypeOptions,
                  onSelect: (val) {
                    setModalState(() => draftClientType = val);
                  },
                ),
                const SizedBox(height: 12),
              ]);
            }
            if (config.status) {
              filterFields.addAll([
                _buildDropdownField<String?>(
                  label: exportKind.toLowerCase().contains('site')
                      ? 'Site Status'
                      : 'Status',
                  selectedValue: draftStatus,
                  options: statusOptions,
                  onSelect: (val) {
                    setModalState(() => draftStatus = val);
                  },
                ),
                const SizedBox(height: 12),
              ]);
            }
            filterFields.add(const SizedBox(height: 8));

            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              padding: EdgeInsets.fromLTRB(
                20,
                12,
                20,
                MediaQuery.viewInsetsOf(ctx).bottom + 20,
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
                          const Icon(Icons.tune_rounded,
                              size: 20, color: _kBlue),
                          const SizedBox(width: 8),
                          Text(
                            'Report Filters',
                            style: GoogleFonts.outfit(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF0F172A),
                            ),
                          ),
                          if (draftActiveCount > 0) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                    color: const Color(0xFFBFDBFE)),
                              ),
                              child: Text(
                                '$draftActiveCount active',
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
                          if (draftActiveCount > 0)
                            TextButton(
                              onPressed: () {
                                _pendingCsvReload = true;
                                context
                                    .read<ReportsBloc>()
                                    .add(ResetReportFilters(exportKind));
                                Navigator.of(ctx).pop();
                              },
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFFEF4444),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                              ),
                              child: Text(
                                'Reset',
                                style: GoogleFonts.outfit(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, size: 20),
                            color: const Color(0xFF64748B),
                            onPressed: () => Navigator.of(ctx).pop(),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const Divider(height: 1, color: Color(0xFFE2E8F0)),
                  const SizedBox(height: 14),
                  Flexible(
                    child: isMetaLoading
                        ? Padding(
                            padding:
                                const EdgeInsets.symmetric(vertical: 36),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const SizedBox(
                                    width: 28,
                                    height: 28,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.6,
                                      color: _kBlue,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  Text(
                                    'Loading filter options...',
                                    style: GoogleFonts.outfit(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF0F172A),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: filterFields,
                            ),
                          ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton(
                      onPressed: isMetaLoading
                          ? null
                          : () {
                              _pendingCsvReload = true;
                              context.read<ReportsBloc>().add(
                                    ApplyReportFilters(
                                      exportKind: exportKind,
                                      filters: ReportFilterValues(
                                        dateRange: draftDateRange,
                                        zoneId: draftZoneId,
                                        clusterId: draftClusterId,
                                        clientType: draftClientType,
                                        status: draftStatus,
                                      ),
                                    ),
                                  );
                              Navigator.of(ctx).pop();
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _kBlue,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: const Color(0xFF94A3B8),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        'Apply Filters',
                        style: GoogleFonts.outfit(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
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

  Widget _buildDropdownField<T>({
    Key? key,
    required String label,
    required T? selectedValue,
    required List<DropdownItemOption<T>> options,
    required ValueChanged<T?> onSelect,
    bool enableSearch = true,
  }) {
    return CustomDropdownButton2<T>(
      key: key,
      label: label,
      selectedValue: selectedValue,
      options: options,
      onSelect: onSelect,
      enableSearch: enableSearch,
      maxHeight: 260,
    );
  }

  Widget _buildErrorView(BuildContext context, String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded, size: 48, color: Color(0xFFEF4444)),
            const SizedBox(height: 12),
            Text(
              'Failed to load reports catalog',
              style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: GoogleFonts.outfit(fontSize: 12, color: _kSlate),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () {
                context.read<ReportsBloc>().add(const LoadReportCatalog());
              },
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Retry'),
              style: ElevatedButton.styleFrom(
                backgroundColor: _kBlue,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StickyReportChipsDelegate extends SliverPersistentHeaderDelegate {
  final List<ReportItemModel> reports;
  final String selectedExportKind;
  final bool isRunningReport;
  final String? runningExportKind;
  final ValueChanged<ReportItemModel> onSelect;

  _StickyReportChipsDelegate({
    required this.reports,
    required this.selectedExportKind,
    required this.isRunningReport,
    required this.runningExportKind,
    required this.onSelect,
  });

  static const double _extent = 56;

  @override
  double get minExtent => _extent;

  @override
  double get maxExtent => _extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Material(
      color: const Color(0xFFF8FAFC),
      elevation: overlapsContent ? 1.5 : 0,
      shadowColor: Colors.black26,
      child: Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 8),
        child: SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: reports.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (ctx, idx) {
              final report = reports[idx];
              final isSelected = report.exportKind == selectedExportKind;
              final isRunning =
                  isRunningReport && runningExportKind == report.exportKind;
              return _ReportChip(
                label: report.title,
                countLabel: report.countDisplay,
                selected: isSelected,
                isLoading: isRunning,
                onTap: () => onSelect(report),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _StickyReportChipsDelegate oldDelegate) {
    return reports != oldDelegate.reports ||
        selectedExportKind != oldDelegate.selectedExportKind ||
        isRunningReport != oldDelegate.isRunningReport ||
        runningExportKind != oldDelegate.runningExportKind;
  }
}

class _ReportChip extends StatelessWidget {
  final String label;
  final String countLabel;
  final bool selected;
  final bool isLoading;
  final VoidCallback onTap;

  const _ReportChip({
    required this.label,
    required this.countLabel,
    required this.selected,
    required this.isLoading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? _kBlue : Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: selected ? _kBlue : _kBorder,
              width: 1.2,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: _kBlue.withValues(alpha: 0.18),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isLoading) ...[
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: selected ? Colors.white : _kBlue,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Text(
                label,
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: selected
                      ? Colors.white.withValues(alpha: 0.2)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  countLabel,
                  style: GoogleFonts.outfit(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : _kSlate,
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

