import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/widgets/app_top_header.dart';
import '../../../../core/widgets/connected_nodes_loader.dart';
import '../../../mom/presentation/mom_list_refresh.dart';
import '../../data/datasources/ld_training_remote_datasource.dart';
import '../../data/models/ld_training_moms_model.dart';
import 'ld_training_mom_compose_page.dart';

const _kBlue = Color(0xFF1A73E8);
const _kOrange = Color(0xFFEA580C);
const _kGreen = Color(0xFF16A34A);
const _kSlate = Color(0xFF64748B);
const _kInk = Color(0xFF0F172A);
const _kBorder = Color(0xFFE2E8F0);

/// L&D MOM & Email — GET `/ld-training/moms` (same as web).
class LdTrainingMomsPage extends StatefulWidget {
  final LdTrainingRemoteDataSource? dataSource;
  final bool showBackButton;
  final bool isActive;
  /// 1 = pending, 2 = completed. Web defaults to completed.
  final int? initialTabIndex;

  const LdTrainingMomsPage({
    super.key,
    this.dataSource,
    this.showBackButton = false,
    this.isActive = true,
    this.initialTabIndex,
  });

  @override
  State<LdTrainingMomsPage> createState() => _LdTrainingMomsPageState();
}

class _LdTrainingMomsPageState extends State<LdTrainingMomsPage> {
  late final LdTrainingRemoteDataSource _ds;
  bool _loading = true;
  String? _error;
  LdTrainingMomsResponse _data = const LdTrainingMomsResponse();
  /// 0 = completed, 1 = pending. Matches web default tab.
  late int _tabIndex;
  bool _refreshBound = false;
  static const int _pageSize = 10;
  int _page = 1;

  @override
  void initState() {
    super.initState();
    _ds = widget.dataSource ?? LdTrainingRemoteDataSourceImpl();
    _tabIndex = widget.initialTabIndex == 1 ? 1 : 0;
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_refreshBound) {
      _refreshBound = true;
      MomListRefresh.notifier.addListener(_onRefreshRequested);
    }
  }

  @override
  void didUpdateWidget(covariant LdTrainingMomsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
  }

  @override
  void dispose() {
    MomListRefresh.notifier.removeListener(_onRefreshRequested);
    super.dispose();
  }

  void _onRefreshRequested() {
    if (!mounted || !widget.isActive) return;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _ds.getMoms();
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
        _page = _clampedPage(_page);
      });
    } on DioException catch (e) {
      if (!mounted) return;
      final msg = e.response?.data is Map
          ? (e.response?.data['message'] ??
                  e.response?.data['error'] ??
                  e.message)
              ?.toString()
          : e.message;
      setState(() {
        _loading = false;
        _error = msg ?? 'Failed to load MOM';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  int _listLength() {
    return _tabIndex == 1 ? _data.pendingSites.length : _data.completedRows.length;
  }

  int _totalPages() {
    final total = _listLength();
    if (total <= 0) return 1;
    return ((total + _pageSize - 1) / _pageSize).floor();
  }

  int _clampedPage(int page) => page.clamp(1, _totalPages());

  void _selectTab(int tabIndex) {
    if (_tabIndex == tabIndex) return;
    setState(() {
      _tabIndex = tabIndex;
      _page = 1;
    });
  }

  List<T> _pageItems<T>(List<T> items) {
    if (items.isEmpty) return const [];
    final page = _clampedPage(_page);
    final start = (page - 1) * _pageSize;
    if (start >= items.length) return const [];
    final end = (start + _pageSize).clamp(0, items.length);
    return items.sublist(start, end);
  }

  Future<void> _openSite(String siteId) async {
    final id = siteId.trim();
    if (id.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Missing site id', style: GoogleFonts.outfit()),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
      return;
    }

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: ConnectedNodesLoader(
          message: 'Loading MOM...',
          fullScreen: false,
        ),
      ),
    );

    try {
      final session = await _ds.getSite(id);
      if (!mounted) return;
      Navigator.of(context).pop();
      final sent = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => LdTrainingMomComposePage(
            session: session,
            module: 'L&D Training',
            trainingMom: true,
            dataSource: _ds,
          ),
        ),
      );
      if (!mounted) return;
      if (sent == true) {
        setState(() {
          _tabIndex = 0;
          _page = 1;
        });
      }
      await _load();
    } on DioException catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      final msg = e.response?.data is Map
          ? (e.response?.data['message'] ??
                  e.response?.data['error'] ??
                  e.message)
              ?.toString()
          : e.message;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            msg ?? 'Failed to load site MOM',
            style: GoogleFonts.outfit(),
          ),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString(), style: GoogleFonts.outfit()),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pendingSites = _pageItems(_data.pendingSites);
    final completedRows = _pageItems(_data.completedRows);
    final showPending = _tabIndex == 1;
    final listTotal = _listLength();

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const AppTopHeader(),
            if (widget.showBackButton)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: Text(
                      'Back',
                      style: GoogleFonts.outfit(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: _kBlue,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: RefreshIndicator(
                color: _kBlue,
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                  children: [
                    Text(
                      'MOM & Email',
                      style: GoogleFonts.outfit(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: _kInk,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'L&D Training - Completed MOM For Your Allocated / Assigned Sites.',
                      style: GoogleFonts.outfit(
                        fontSize: 13,
                        color: _kSlate,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: _KpiCard(
                            label: 'Pending MOM',
                            count: _data.pending,
                            color: _kOrange,
                            selected: showPending,
                            onTap: () => _selectTab(1),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _KpiCard(
                            label: 'Completed MOM',
                            count: _data.completed,
                            color: _kGreen,
                            selected: !showPending,
                            onTap: () => _selectTab(0),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.only(top: 48),
                        child: ConnectedNodesLoader(
                          message: 'Loading MOM...',
                          fullScreen: false,
                        ),
                      )
                    else if (_error != null)
                      _EmptyState(
                        title: 'Unable to load',
                        subtitle: _error!,
                        actionLabel: 'Retry',
                        onAction: _load,
                      )
                    else if (showPending && _data.pendingSites.isEmpty)
                      const _EmptyState(
                        title: 'No pending MOM',
                        subtitle:
                            'When a training session is open and MOM is not sent, it will appear here.',
                      )
                    else if (!showPending && _data.completedRows.isEmpty)
                      const _EmptyState(
                        title: 'No completed MOM',
                        subtitle:
                            'Sent L&D Training MOM emails for your sites will appear here.',
                      )
                    else if (showPending)
                      ...pendingSites.map(
                        (site) => _SiteCard(
                          title: site.siteName.isNotEmpty
                              ? site.siteName
                              : 'Site',
                          subtitle: site.subtitle,
                          module: 'L&D Training',
                          status: 'Pending',
                          statusColor: _kOrange,
                          onTap: () => _openSite(site.siteId),
                        ),
                      )
                    else
                      ...completedRows.map(
                        (row) => _SiteCard(
                          title: row.siteName.isNotEmpty
                              ? row.siteName
                              : 'Site',
                          subtitle: row.subtitle,
                          module: row.mom.module.isNotEmpty
                              ? row.mom.module
                              : 'L&D Training',
                          status: row.mom.skipped ? 'Not delivered' : 'Sent',
                          statusColor:
                              row.mom.skipped ? _kOrange : _kGreen,
                          extra: row.mom.subject,
                          onTap: () => _openSite(row.siteId),
                        ),
                      ),
                    if (!_loading && _error == null && listTotal > _pageSize) ...[
                      const SizedBox(height: 8),
                      _PaginationBar(
                        page: _clampedPage(_page),
                        totalPages: _totalPages(),
                        total: listTotal,
                        pageSize: _pageSize,
                        visible: showPending
                            ? pendingSites.length
                            : completedRows.length,
                        onPrev: _page > 1
                            ? () => setState(() => _page -= 1)
                            : null,
                        onNext: _page < _totalPages()
                            ? () => setState(() => _page += 1)
                            : null,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  final String label;
  final int count;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _KpiCard({
    required this.label,
    required this.count,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? color : _kBorder,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: _kSlate,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '$count',
                style: GoogleFonts.outfit(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaginationBar extends StatelessWidget {
  final int page;
  final int totalPages;
  final int total;
  final int pageSize;
  final int visible;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  const _PaginationBar({
    required this.page,
    required this.totalPages,
    required this.total,
    required this.pageSize,
    required this.visible,
    this.onPrev,
    this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final start = visible == 0 ? 0 : (page - 1) * pageSize + 1;
    final end = visible == 0 ? 0 : (start + visible - 1).clamp(0, total);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _kBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              visible == 0
                  ? 'Showing 0 of $total'
                  : 'Showing $start–$end of $total',
              style: GoogleFonts.outfit(fontSize: 12, color: _kSlate),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_left_rounded, size: 20),
            onPressed: onPrev,
            tooltip: 'Previous page',
          ),
          Text(
            'Page $page of $totalPages',
            style: GoogleFonts.outfit(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: _kInk,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded, size: 20),
            onPressed: onNext,
            tooltip: 'Next page',
          ),
        ],
      ),
    );
  }
}

class _SiteCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final String module;
  final String status;
  final Color statusColor;
  final String? extra;
  final VoidCallback onTap;

  const _SiteCard({
    required this.title,
    required this.subtitle,
    required this.module,
    required this.status,
    required this.statusColor,
    required this.onTap,
    this.extra,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _kBorder),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: GoogleFonts.outfit(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: _kInk,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: GoogleFonts.outfit(
                          fontSize: 12,
                          color: _kSlate,
                        ),
                      ),
                      if ((extra ?? '').trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          extra!,
                          style: GoogleFonts.outfit(
                            fontSize: 12.5,
                            color: _kInk,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Text(
                            module,
                            style: GoogleFonts.outfit(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _kSlate,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              status,
                              style: GoogleFonts.outfit(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: statusColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: _kSlate),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _EmptyState({
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 48),
      child: Column(
        children: [
          const Icon(Icons.inbox_outlined, size: 42, color: _kSlate),
          const SizedBox(height: 12),
          Text(
            title,
            style: GoogleFonts.outfit(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: _kInk,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(fontSize: 13, color: _kSlate),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 14),
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}
