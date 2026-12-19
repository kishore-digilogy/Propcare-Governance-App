import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/errors/error_handler.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../data/datasources/reports_remote_datasource.dart';

const _kBlue = Color(0xFF1A73E8);
const _kSlate = Color(0xFF64748B);
const _kBorder = Color(0xFFE2E8F0);

/// Full in-app interactive Report Viewer screen.
/// Chart-first layout: status breakdown + zone chips, then compact detail cards.
class ReportViewerPage extends StatefulWidget {
  final String title;
  final String csvContent;
  final String exportKind;
  final bool? showBackButton;
  final VoidCallback? onBack;

  /// When false (e.g. dormant IndexedStack child), skip network fetch until
  /// the page becomes active. Defaults to true for standalone pushes.
  final bool isActive;

  /// When true, render without Scaffold/SafeArea so a parent NestedScrollView
  /// can drive the primary scroll (sticky report chips).
  final bool nestUnderParentScroll;

  const ReportViewerPage({
    super.key,
    required this.title,
    this.csvContent = '',
    this.exportKind = '',
    this.showBackButton,
    this.onBack,
    this.isActive = true,
    this.nestUnderParentScroll = false,
  });

  @override
  State<ReportViewerPage> createState() => _ReportViewerPageState();
}

class _ReportViewerPageState extends State<ReportViewerPage> {
  final TextEditingController _searchController = TextEditingController();
  List<String> _headers = [];
  List<List<String>> _allRows = [];
  List<List<String>> _searchRows = [];
  bool _isLoading = false;
  bool _hasAttemptedLoad = false;
  String? _errorMessage;
  String? _errorTitle;
  bool _accessDenied = false;
  String _activeCsvContent = '';

  String? _selectedStatus;
  String? _selectedZone;

  static const int _pageSize = 10;
  int _currentPage = 1;

  // Column indexes (resolved after parse)
  int _titleIdx = -1;
  int _codeIdx = -1;
  int _statusIdx = -1;
  int _zoneIdx = -1;
  int _clusterIdx = -1;
  int _clientTypeIdx = -1;

  static const _statusPalette = <Color>[
    Color(0xFF2563EB),
    Color(0xFF16A34A),
    Color(0xFFD97706),
    Color(0xFFDC2626),
    Color(0xFF7C3AED),
    Color(0xFF0D9488),
    Color(0xFF64748B),
    Color(0xFFDB2777),
  ];

  @override
  void initState() {
    super.initState();
    _activeCsvContent = widget.csvContent;
    if (_activeCsvContent.isNotEmpty) {
      _parseCsv(_activeCsvContent);
      _searchRows = List.from(_allRows);
      _hasAttemptedLoad = true;
    } else if (widget.exportKind.isNotEmpty && widget.isActive) {
      _loadReportData();
    }
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void didUpdateWidget(covariant ReportViewerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive &&
        widget.isActive &&
        widget.exportKind.isNotEmpty &&
        !_hasAttemptedLoad &&
        _activeCsvContent.isEmpty) {
      _loadReportData();
    }
  }

  Future<void> _loadReportData() async {
    if (_isLoading) return;
    _hasAttemptedLoad = true;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _errorTitle = null;
      _accessDenied = false;
    });

    try {
      final dataSource = ReportsRemoteDataSourceImpl();
      final csv = await dataSource.downloadReportCsv(
        exportKind: widget.exportKind,
      );
      if (mounted) {
        setState(() {
          _activeCsvContent = csv;
          _parseCsv(csv);
          _searchRows = List.from(_allRows);
          _selectedStatus = null;
          _selectedZone = null;
          _currentPage = 1;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        final parsed = AppErrorHandler.parse(e);
        final denied = AppErrorHandler.isForbidden(e);
        setState(() {
          _accessDenied = denied;
          _errorTitle = parsed.title;
          _errorMessage = parsed.message;
          _isLoading = false;
        });
        // Only toast when the user is actually viewing this report.
        if (!denied && widget.isActive) {
          AppSnackBar.showError(
            context,
            error: e,
            title: parsed.title,
          );
        }
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _parseCsv(String content) {
    final lines = content
        .trim()
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .toList();

    if (lines.isEmpty) {
      _headers = [];
      _allRows = [];
      _resolveColumns();
      return;
    }

    _headers = _parseCsvLine(lines.first);
    _allRows = lines.skip(1).map(_parseCsvLine).toList();
    _resolveColumns();
  }

  void _resolveColumns() {
    _titleIdx = _indexWhereHeader(
      (l) => l == 'site name' || l == 'name' || l == 'title' || l == 'activity',
    );
    if (_titleIdx == -1 && _headers.length > 1) {
      _titleIdx = 1;
    } else if (_titleIdx == -1) {
      _titleIdx = 0;
    }

    _codeIdx = _indexWhereHeader(
      (l) =>
          l == 'site code' ||
          l == 'code' ||
          l == 'id' ||
          l == 's.no' ||
          l == 'sno',
    );

    _statusIdx = _indexWhereHeader(
      (l) =>
          l == 'status' ||
          l == 'state' ||
          l == 'site status' ||
          l.contains('status'),
    );

    _zoneIdx = _indexWhereHeader(
      (l) => l == 'zone' || l == 'zone name' || l.contains('zone'),
    );

    _clusterIdx = _indexWhereHeader(
      (l) => l == 'cluster' || l == 'cluster name' || l.contains('cluster'),
    );

    _clientTypeIdx = _indexWhereHeader(
      (l) =>
          l == 'client type' ||
          l == 'client' ||
          l == 'classification' ||
          l.contains('client type'),
    );
  }

  int _indexWhereHeader(bool Function(String normalized) test) {
    for (var i = 0; i < _headers.length; i++) {
      final l = _headers[i].toLowerCase().trim();
      if (test(l)) return i;
    }
    return -1;
  }

  List<String> _parseCsvLine(String line) {
    final result = <String>[];
    final current = StringBuffer();
    var inQuotes = false;

    for (int i = 0; i < line.length; i++) {
      final char = line[i];
      if (char == '"') {
        inQuotes = !inQuotes;
      } else if (char == ',' && !inQuotes) {
        result.add(_cleanCell(current.toString()));
        current.clear();
      } else {
        current.write(char);
      }
    }
    result.add(_cleanCell(current.toString()));
    return result;
  }

  String _cleanCell(String val) {
    var v = val.trim();
    if (v.startsWith('"') && v.endsWith('"') && v.length >= 2) {
      v = v.substring(1, v.length - 1).trim();
    }
    return v;
  }

  void _onSearchChanged() {
    final query = _searchController.text.trim().toLowerCase();
    setState(() {
      if (query.isEmpty) {
        _searchRows = List.from(_allRows);
      } else {
        _searchRows = _allRows.where((row) {
          return row.any((cell) => cell.toLowerCase().contains(query));
        }).toList();
      }
      // Clear facet filters that no longer match search results
      if (_selectedStatus != null) {
        final stillPresent = _searchRows.any(
          (r) => _cellAt(r, _statusIdx).toLowerCase() ==
              _selectedStatus!.toLowerCase(),
        );
        if (!stillPresent) _selectedStatus = null;
      }
      if (_selectedZone != null) {
        final stillPresent = _searchRows.any(
          (r) =>
              _cellAt(r, _zoneIdx).toLowerCase() ==
              _selectedZone!.toLowerCase(),
        );
        if (!stillPresent) _selectedZone = null;
      }
      _currentPage = 1;
    });
  }

  String _cellAt(List<String> row, int idx) {
    if (idx < 0 || idx >= row.length) return '';
    return row[idx].trim();
  }

  /// Rows after search + status + zone filters.
  List<List<String>> get _displayRows {
    var rows = _searchRows;
    if (_selectedStatus != null && _statusIdx >= 0) {
      final target = _selectedStatus!.toLowerCase();
      rows = rows
          .where((r) => _cellAt(r, _statusIdx).toLowerCase() == target)
          .toList();
    }
    if (_selectedZone != null && _zoneIdx >= 0) {
      final target = _selectedZone!.toLowerCase();
      rows = rows
          .where((r) => _cellAt(r, _zoneIdx).toLowerCase() == target)
          .toList();
    }
    return rows;
  }

  int get _totalPages {
    final total = _displayRows.length;
    if (total <= 0) return 1;
    return ((total + _pageSize - 1) ~/ _pageSize).clamp(1, 999999);
  }

  List<List<String>> get _pageRows {
    final rows = _displayRows;
    if (rows.isEmpty) return const [];
    final page = _currentPage.clamp(1, _totalPages);
    final start = (page - 1) * _pageSize;
    if (start >= rows.length) return const [];
    final end = (start + _pageSize).clamp(0, rows.length);
    return rows.sublist(start, end);
  }

  /// Status counts from search-filtered rows (zone filter does not shrink chart).
  Map<String, int> get _statusCounts {
    final counts = <String, int>{};
    if (_statusIdx < 0) return counts;
    for (final row in _searchRows) {
      final status = _cellAt(row, _statusIdx);
      if (status.isEmpty) continue;
      counts[status] = (counts[status] ?? 0) + 1;
    }
    return counts;
  }

  List<String> get _zoneOptions {
    if (_zoneIdx < 0) return const [];
    final zones = <String>{};
    for (final row in _searchRows) {
      final z = _cellAt(row, _zoneIdx);
      if (z.isNotEmpty) zones.add(z);
    }
    final list = zones.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return list;
  }

  void _copyCsv(BuildContext context) {
    Clipboard.setData(ClipboardData(text: _activeCsvContent));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Report data copied to clipboard!',
          style: GoogleFonts.outfit(),
        ),
        backgroundColor: _kBlue,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // No AppBar title row — chips / shell already name the report.
    final Widget body;
    if (_isLoading) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: _kBlue),
            const SizedBox(height: 16),
            Text(
              'Loading ${widget.title}...',
              style: GoogleFonts.outfit(
                fontSize: 14,
                color: _kSlate,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    } else if (_errorMessage != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: _accessDenied
                      ? const Color(0xFFF1F5F9)
                      : const Color(0xFFFEE2E2),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _accessDenied
                      ? Icons.lock_outline_rounded
                      : Icons.error_outline_rounded,
                  size: 32,
                  color: _accessDenied
                      ? const Color(0xFF64748B)
                      : Colors.redAccent,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                _errorTitle ??
                    (_accessDenied ? 'Access Restricted' : 'Unable to Load'),
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(
                  fontSize: 14,
                  height: 1.4,
                  color: AppColors.secondary,
                ),
              ),
              if (!_accessDenied) ...[
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: _loadReportData,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Retry'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _kBlue,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    } else {
      body = Column(
        children: [
          _buildSearchAndMetaBar(),
          const Divider(height: 1, color: _kBorder),
          Expanded(
            child: _headers.isEmpty
                ? Center(
                    child: Text(
                      'No data returned for this report.',
                      style: GoogleFonts.outfit(
                        fontSize: 14,
                        color: _kSlate,
                      ),
                    ),
                  )
                : _displayRows.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.search_off_rounded,
                              size: 40,
                              color: _kSlate,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'No matching rows found',
                              style: GoogleFonts.outfit(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: AppColors.secondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Try clearing search or filters',
                              style: GoogleFonts.outfit(
                                fontSize: 12,
                                color: _kSlate,
                              ),
                            ),
                          ],
                        ),
                      )
                    : _buildChartAndCards(),
          ),
        ],
      );
    }

    if (widget.nestUnderParentScroll) {
      return ColoredBox(
        color: Colors.white,
        child: body,
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(child: body),
    );
  }

  Widget _buildSearchAndMetaBar() {
    final displayCount = _displayRows.length;
    final searchCount = _searchRows.length;

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        children: [
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: TextField(
              controller: _searchController,
              style: GoogleFonts.outfit(fontSize: 13, color: AppColors.secondary),
              decoration: InputDecoration(
                hintText: 'Search records...',
                hintStyle: GoogleFonts.outfit(
                  fontSize: 13,
                  color: const Color(0xFF94A3B8),
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  color: Color(0xFF94A3B8),
                  size: 20,
                ),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(
                          Icons.clear_rounded,
                          size: 18,
                          color: _kSlate,
                        ),
                        onPressed: () => _searchController.clear(),
                      )
                    : null,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  _searchController.text.isNotEmpty ||
                          _selectedStatus != null ||
                          _selectedZone != null
                      ? 'Showing $displayCount of ${_allRows.length} records'
                      : '$searchCount records in scope',
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _kSlate,
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFDBEAFE)),
                    ),
                    child: Text(
                      '${_headers.length} columns',
                      style: GoogleFonts.outfit(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: _kBlue,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Copy data as CSV',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    icon: const Icon(
                      Icons.copy_rounded,
                      color: _kBlue,
                      size: 18,
                    ),
                    onPressed: () => _copyCsv(context),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildChartAndCards() {
    final statusCounts = _statusCounts;
    final zones = _zoneOptions;
    final pageRows = _pageRows;
    final total = _displayRows.length;
    final page = _currentPage.clamp(1, _totalPages);
    final rowOffset = (page - 1) * _pageSize;

    return CustomScrollView(
      // Link to parent NestedScrollView only when embedded under reports chips.
      primary: widget.nestUnderParentScroll,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              if (statusCounts.isNotEmpty) ...[
                _StatusBreakdownChart(
                  counts: statusCounts,
                  selectedStatus: _selectedStatus,
                  colors: _statusPalette,
                  onSelect: (status) {
                    setState(() {
                      _selectedStatus =
                          _selectedStatus == status ? null : status;
                      _currentPage = 1;
                    });
                  },
                ),
                const SizedBox(height: 12),
              ] else ...[
                _RecordsSummaryStrip(count: _searchRows.length),
                const SizedBox(height: 12),
              ],
            ]),
          ),
        ),
        if (zones.isNotEmpty)
          SliverPersistentHeader(
            pinned: true,
            delegate: _StickyZoneChipsDelegate(
              zones: zones,
              selectedZone: _selectedZone,
              onSelect: (zone) {
                setState(() {
                  _selectedZone = zone;
                  _currentPage = 1;
                });
              },
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _buildCompactCard(
                    pageRows[index],
                    rowOffset + index,
                  ),
                );
              },
              childCount: pageRows.length,
            ),
          ),
        ),
        if (total > _pageSize)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
              child: _buildPaginationBar(
                total: total,
                page: page,
                visible: pageRows.length,
              ),
            ),
          )
        else
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }

  Widget _buildPaginationBar({
    required int total,
    required int page,
    required int visible,
  }) {
    final totalPages = _totalPages;
    final start = visible == 0 ? 0 : (page - 1) * _pageSize + 1;
    final end = visible == 0
        ? 0
        : ((page - 1) * _pageSize + visible).clamp(0, total);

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
                  ? 'Showing 0 of $total'
                  : 'Showing $start–$end of $total',
              style: GoogleFonts.outfit(fontSize: 12, color: _kSlate),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left_rounded, size: 20),
                onPressed: page > 1
                    ? () => setState(() => _currentPage = page - 1)
                    : null,
                tooltip: 'Previous page',
              ),
              Text(
                'Page $page of $totalPages',
                style: GoogleFonts.outfit(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF0F172A),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right_rounded, size: 20),
                onPressed: page < totalPages
                    ? () => setState(() => _currentPage = page + 1)
                    : null,
                tooltip: 'Next page',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCompactCard(List<String> row, int index) {
    final titleText = _titleIdx >= 0 && _cellAt(row, _titleIdx).isNotEmpty
        ? _cellAt(row, _titleIdx)
        : 'Record #${index + 1}';
    final codeText = _cellAt(row, _codeIdx);
    final statusText = _cellAt(row, _statusIdx);
    final zone = _cellAt(row, _zoneIdx);
    final cluster = _cellAt(row, _clusterIdx);
    final clientType = _cellAt(row, _clientTypeIdx);

    final meta = <String>[
      if (zone.isNotEmpty) zone,
      if (cluster.isNotEmpty) cluster,
      if (clientType.isNotEmpty) clientType,
    ];

    // Fallback: up to 3 secondary fields when known meta columns are missing
    if (meta.isEmpty) {
      for (var i = 0; i < _headers.length && meta.length < 3; i++) {
        if (i == _titleIdx || i == _codeIdx || i == _statusIdx) continue;
        final v = _cellAt(row, i);
        if (v.isNotEmpty) meta.add(v);
      }
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _kBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titleText,
                      style: GoogleFonts.outfit(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF0F172A),
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (codeText.isNotEmpty && codeText != titleText) ...[
                      const SizedBox(height: 2),
                      Text(
                        codeText,
                        style: GoogleFonts.outfit(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: _kSlate,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (statusText.isNotEmpty) ...[
                const SizedBox(width: 8),
                _buildStatusBadge(statusText),
              ],
            ],
          ),
          if (meta.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: meta
                  .map(
                    (m) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Text(
                        m,
                        style: GoogleFonts.outfit(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF475569),
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatusBadge(String value) {
    final upper = value.toUpperCase();

    if (upper == 'OPEN' ||
        upper == 'PENDING' ||
        upper == 'ACTIVE' ||
        upper == 'LIVE') {
      final isGreen = upper == 'LIVE' || upper == 'ACTIVE';
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: isGreen ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isGreen ? const Color(0xFFBBF7D0) : const Color(0xFFFDE68A),
          ),
        ),
        child: Text(
          value,
          style: GoogleFonts.outfit(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: isGreen ? const Color(0xFF16A34A) : const Color(0xFFD97706),
          ),
        ),
      );
    }

    if (upper == 'RESOLVED' ||
        upper == 'CLOSED' ||
        upper == 'COMPLETED' ||
        upper == 'INACTIVE') {
      final isInactive = upper == 'INACTIVE';
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: isInactive
              ? const Color(0xFFF1F5F9)
              : const Color(0xFFDCFCE7),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isInactive
                ? const Color(0xFFE2E8F0)
                : const Color(0xFFBBF7D0),
          ),
        ),
        child: Text(
          value,
          style: GoogleFonts.outfit(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: isInactive
                ? const Color(0xFF64748B)
                : const Color(0xFF16A34A),
          ),
        ),
      );
    }

    if (upper == 'HIGH' ||
        upper == 'CRITICAL' ||
        upper == 'OVERDUE' ||
        upper == 'DUE') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFFEE2E2),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFFECACA)),
        ),
        child: Text(
          value,
          style: GoogleFonts.outfit(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: const Color(0xFFDC2626),
          ),
        ),
      );
    }

    return Text(
      value.isEmpty ? '—' : value,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: GoogleFonts.outfit(
        fontSize: 12,
        color: const Color(0xFF1E293B),
      ),
    );
  }
}

// ── Status breakdown chart (stacked horizontal bar + legend) ─────────────────

class _StatusBreakdownChart extends StatelessWidget {
  final Map<String, int> counts;
  final String? selectedStatus;
  final List<Color> colors;
  final ValueChanged<String> onSelect;

  const _StatusBreakdownChart({
    required this.counts,
    required this.selectedStatus,
    required this.colors,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final entries = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final total = entries.fold<int>(0, (s, e) => s + e.value);
    if (total <= 0) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'By Status',
                style: GoogleFonts.outfit(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0F172A),
                ),
              ),
              const Spacer(),
              Text(
                '$total total',
                style: GoogleFonts.outfit(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: _kSlate,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 18,
              child: Row(
                children: [
                  for (var i = 0; i < entries.length; i++)
                    Flexible(
                      flex: entries[i].value,
                      child: GestureDetector(
                        onTap: () => onSelect(entries[i].key),
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 160),
                          opacity: selectedStatus == null ||
                                  selectedStatus == entries[i].key
                              ? 1
                              : 0.35,
                          child: Container(
                            color: colors[i % colors.length],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < entries.length; i++)
                InkWell(
                  onTap: () => onSelect(entries[i].key),
                  borderRadius: BorderRadius.circular(20),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: selectedStatus == entries[i].key
                          ? colors[i % colors.length].withValues(alpha: 0.12)
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: selectedStatus == entries[i].key
                            ? colors[i % colors.length]
                            : _kBorder,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: colors[i % colors.length],
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${entries[i].key} · ${entries[i].value}',
                          style: GoogleFonts.outfit(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF334155),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RecordsSummaryStrip extends StatelessWidget {
  final int count;
  const _RecordsSummaryStrip({required this.count});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _kBorder),
      ),
      child: Text(
        '$count records',
        style: GoogleFonts.outfit(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: const Color(0xFF0F172A),
        ),
      ),
    );
  }
}

class _StickyZoneChipsDelegate extends SliverPersistentHeaderDelegate {
  final List<String> zones;
  final String? selectedZone;
  final ValueChanged<String?> onSelect;

  _StickyZoneChipsDelegate({
    required this.zones,
    required this.selectedZone,
    required this.onSelect,
  });

  static const double _extent = 78;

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
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
        child: _ZoneFilterChips(
          zones: zones,
          selectedZone: selectedZone,
          onSelect: onSelect,
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _StickyZoneChipsDelegate oldDelegate) {
    return zones != oldDelegate.zones ||
        selectedZone != oldDelegate.selectedZone;
  }
}

class _ZoneFilterChips extends StatelessWidget {
  final List<String> zones;
  final String? selectedZone;
  final ValueChanged<String?> onSelect;

  const _ZoneFilterChips({
    required this.zones,
    required this.selectedZone,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Zone',
          style: GoogleFonts.outfit(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: _kSlate,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _chip(
                label: 'All',
                selected: selectedZone == null,
                onTap: () => onSelect(null),
              ),
              const SizedBox(width: 8),
              for (final z in zones) ...[
                _chip(
                  label: z,
                  selected: selectedZone == z,
                  onTap: () => onSelect(selectedZone == z ? null : z),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _chip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? _kBlue : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: selected ? _kBlue : _kBorder),
          ),
          child: Text(
            label,
            style: GoogleFonts.outfit(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : const Color(0xFF0F172A),
            ),
          ),
        ),
      ),
    );
  }
}
