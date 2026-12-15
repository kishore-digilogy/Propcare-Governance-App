import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/connected_nodes_loader.dart';
import '../../../../core/widgets/custom_dropdown_button2.dart';
import '../../data/datasources/site_observation_remote_datasource.dart';
import '../../data/models/site_observation_model.dart';
import '../../data/services/voice_input_service.dart';
import '../widgets/observation_photo_widgets.dart';
import 'training_observation_detail_page.dart';
import 'training_observation_form_page.dart';

/// Site Observation Report list — GET /api/site-observations
class TrainingObservationPage extends StatefulWidget {
  final SiteObservationRemoteDataSource? dataSource;
  final VoiceInputService? voiceInputService;

  const TrainingObservationPage({
    super.key,
    this.dataSource,
    this.voiceInputService,
  });

  @override
  State<TrainingObservationPage> createState() =>
      _TrainingObservationPageState();
}

class _TrainingObservationPageState extends State<TrainingObservationPage> {
  late final SiteObservationRemoteDataSource _dataSource;
  final TextEditingController _searchCtrl = TextEditingController();

  bool _loading = true;
  String? _error;
  List<SiteObservationReportModel> _reports = const [];

  String? _selectedStatusFilter; // null = all, 'Open', 'Pending', 'Closed'
  String? _selectedZone;
  String? _selectedCluster;
  String? _selectedInspector;
  String? _deletingReportId;

  @override
  void initState() {
    super.initState();
    _dataSource = widget.dataSource ?? SiteObservationRemoteDataSourceImpl();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _dataSource.getReports();
      if (!mounted) return;
      setState(() {
        _reports = list;
        _loading = false;
      });
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message ?? 'Failed to load observation reports';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  int _countByStatus(String status) {
    final target = status.toLowerCase();
    return _reports
        .where((r) => r.overallStatus.toLowerCase() == target)
        .length;
  }

  List<SiteObservationReportModel> get _filteredReports {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _reports.where((r) {
      if (_selectedStatusFilter != null &&
          r.overallStatus.toLowerCase() !=
              _selectedStatusFilter!.toLowerCase()) {
        return false;
      }
      if (_selectedZone != null && r.zoneName != _selectedZone) {
        return false;
      }
      if (_selectedCluster != null && r.clusterName != _selectedCluster) {
        return false;
      }
      if (_selectedInspector != null &&
          r.inspectorName != _selectedInspector) {
        return false;
      }
      if (q.isEmpty) return true;
      final obsMatch = r.items.any((i) =>
          i.observation.toLowerCase().contains(q) ||
          i.area.toLowerCase().contains(q) ||
          i.location.toLowerCase().contains(q) ||
          i.category.toLowerCase().contains(q));
      return r.siteName.toLowerCase().contains(q) ||
          r.inspectorName.toLowerCase().contains(q) ||
          r.zoneName.toLowerCase().contains(q) ||
          r.clusterName.toLowerCase().contains(q) ||
          obsMatch;
    }).toList();
  }

  Future<void> _openCreateOrEditForm([
    SiteObservationReportModel? existing,
  ]) async {
    final saved = await Navigator.of(context).push<SiteObservationReportModel>(
      MaterialPageRoute(
        builder: (_) => TrainingObservationFormPage(
          existingReport: existing,
          dataSource: _dataSource,
          voiceInputService: widget.voiceInputService,
        ),
      ),
    );
    if (saved != null && mounted) {
      await _load();
    }
  }

  Future<void> _openDetail(SiteObservationReportModel report) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TrainingObservationDetailPage(
          report: report,
          dataSource: _dataSource,
          voiceInputService: widget.voiceInputService,
        ),
      ),
    );
    if (changed == true && mounted) {
      await _load();
    }
  }

  Future<void> _deleteReport(SiteObservationReportModel report) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Delete Report?',
          style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Are you sure you want to delete the observation report for ${report.siteName}?',
          style: GoogleFonts.outfit(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel', style: GoogleFonts.outfit()),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            child: Text('Delete', style: GoogleFonts.outfit()),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => _deletingReportId = report.id);
    try {
      await _dataSource.deleteReport(report.id);
      if (!mounted) return;
      setState(() {
        _reports = _reports.where((r) => r.id != report.id).toList();
        _deletingReportId = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Report deleted', style: GoogleFonts.outfit()),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _deletingReportId = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Delete failed: $e', style: GoogleFonts.outfit()),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredReports;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      body: SafeArea(
        child: RefreshIndicator(
          color: kObsOrange,
          onRefresh: _load,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 700;
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  isWide ? 24 : 16,
                  18,
                  isWide ? 24 : 16,
                  24,
                ),
                children: [
                  // ── Title + Add Report Button ────────────────────────────
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Site Observation Report',
                              style: GoogleFonts.outfit(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                color: AppColors.secondary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Track site findings and observation reports.',
                              style: GoogleFonts.outfit(
                                fontSize: 12.5,
                                color: kObsSlate,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      ElevatedButton.icon(
                        onPressed: () => _openCreateOrEditForm(),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: Text(
                          'Add Report',
                          style: GoogleFonts.outfit(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kObsOrange,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // ── 4 Metric Cards (Reports, Open, Pending, Closed) ───────
                  Row(
                    children: [
                      Expanded(
                        child: _MetricChip(
                          label: 'Reports',
                          count: _reports.length,
                          color: kObsOrange,
                          isSelected: _selectedStatusFilter == null,
                          onTap: () =>
                              setState(() => _selectedStatusFilter = null),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _MetricChip(
                          label: 'Open',
                          count: _countByStatus('Open'),
                          color: const Color(0xFFDC2626),
                          isSelected: _selectedStatusFilter == 'Open',
                          onTap: () => setState(() {
                            _selectedStatusFilter =
                                _selectedStatusFilter == 'Open' ? null : 'Open';
                          }),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _MetricChip(
                          label: 'Pending',
                          count: _countByStatus('Pending'),
                          color: const Color(0xFFD97706),
                          isSelected: _selectedStatusFilter == 'Pending',
                          onTap: () => setState(() {
                            _selectedStatusFilter =
                                _selectedStatusFilter == 'Pending'
                                    ? null
                                    : 'Pending';
                          }),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _MetricChip(
                          label: 'Closed',
                          count: _countByStatus('Closed'),
                          color: const Color(0xFF16A34A),
                          isSelected: _selectedStatusFilter == 'Closed',
                          onTap: () => setState(() {
                            _selectedStatusFilter =
                                _selectedStatusFilter == 'Closed'
                                    ? null
                                    : 'Closed';
                          }),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // ── Search + Zone / Cluster / Inspector Filter Card ───────
                  _buildFilterCard(isWide, constraints.maxWidth),
                  const SizedBox(height: 16),

                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.only(top: 70),
                      child: ConnectedNodesLoader(
                        message: 'Loading reports...',
                        fullScreen: false,
                      ),
                    )
                  else if (_error != null)
                    _EmptyCard(
                      icon: Icons.error_outline_rounded,
                      title: 'Unable to load',
                      subtitle: _error ?? 'Something went wrong',
                      actionLabel: 'Retry',
                      onAction: _load,
                    )
                  else if (_reports.isEmpty)
                    _EmptyCard(
                      icon: Icons.find_in_page_outlined,
                      title: 'No Observation Reports',
                      subtitle:
                          'Create your first site observation report to start tracking findings.',
                      actionLabel: '+ Add Report',
                      onAction: () => _openCreateOrEditForm(),
                    )
                  else if (filtered.isEmpty)
                    _EmptyCard(
                      icon: Icons.filter_list_off_rounded,
                      title: 'No Matching Reports',
                      subtitle:
                          'Try clearing your search or filter selections.',
                      actionLabel: 'Clear Filters',
                      onAction: () {
                        setState(() {
                          _searchCtrl.clear();
                          _selectedStatusFilter = null;
                          _selectedZone = null;
                          _selectedCluster = null;
                          _selectedInspector = null;
                        });
                      },
                    )
                  else if (isWide)
                    _buildDesktopTable(filtered)
                  else
                    _buildMobileCards(filtered),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildFilterCard(bool isWide, double availableWidth) {
    final zones = _reports
        .map((r) => r.zoneName.trim())
        .where((z) => z.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    final clusters = _reports
        .where((r) => _selectedZone == null || r.zoneName == _selectedZone)
        .map((r) => r.clusterName.trim())
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    final inspectors = _reports
        .map((r) => r.inspectorName.trim())
        .where((n) => n.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    final zoneOptions = <DropdownItemOption<String?>>[
      const DropdownItemOption(value: null, label: 'All Zones'),
      ...zones.map((z) => DropdownItemOption(value: z, label: z)),
    ];
    final clusterOptions = <DropdownItemOption<String?>>[
      const DropdownItemOption(value: null, label: 'All Clusters'),
      ...clusters.map((c) => DropdownItemOption(value: c, label: c)),
    ];
    final inspectorOptions = <DropdownItemOption<String?>>[
      const DropdownItemOption(value: null, label: 'Inspector'),
      ...inspectors.map((n) => DropdownItemOption(value: n, label: n)),
    ];

    final innerWidth = isWide ? availableWidth - 72 : availableWidth - 56;
    final dropdownWidth = isWide ? 150.0 : (innerWidth - 16) / 3;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kObsBorder),
      ),
      child: Column(
        children: [
          Container(
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: kObsBorder),
            ),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => setState(() {}),
              style: GoogleFonts.outfit(fontSize: 13, color: kObsDark),
              decoration: InputDecoration(
                hintText: 'Search Site, Inspector, Obs...',
                hintStyle: GoogleFonts.outfit(
                  fontSize: 12.5,
                  color: const Color(0xFF94A3B8),
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  size: 18,
                  color: Color(0xFF94A3B8),
                ),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 16),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() {});
                        },
                      )
                    : null,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              SizedBox(
                width: dropdownWidth.clamp(80.0, 220.0),
                child: CustomDropdownButton2<String?>(
                  selectedValue: _selectedZone,
                  options: zoneOptions,
                  placeholder: 'All Zones',
                  buttonHeight: 36,
                  maxHeight: 240,
                  onSelect: (val) {
                    setState(() {
                      _selectedZone = val;
                      _selectedCluster = null;
                    });
                  },
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: dropdownWidth.clamp(80.0, 220.0),
                child: CustomDropdownButton2<String?>(
                  selectedValue: _selectedCluster,
                  options: clusterOptions,
                  placeholder: 'All Clusters',
                  buttonHeight: 36,
                  maxHeight: 240,
                  onSelect: (val) => setState(() => _selectedCluster = val),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: CustomDropdownButton2<String?>(
                  selectedValue: _selectedInspector,
                  options: inspectorOptions,
                  placeholder: 'Inspector',
                  buttonHeight: 36,
                  maxHeight: 240,
                  onSelect: (val) => setState(() => _selectedInspector = val),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopTable(List<SiteObservationReportModel> reports) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kObsBorder),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: 960,
            child: Column(
              children: [
                Container(
                  color: const Color(0xFFF8FAFC),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      _headerCell('S.No', 48),
                      _headerCell('Site', 160),
                      _headerCell('Zone', 110),
                      _headerCell('Cluster', 100),
                      _headerCell('Inspector', 140),
                      _headerCell('Observations', 100),
                      _headerCell('Status', 90),
                      _headerCell('Updated', 150),
                      _headerCell('Actions', 130),
                    ],
                  ),
                ),
                for (int i = 0; i < reports.length; i++) ...[
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  _buildDesktopRow(i, reports[i]),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _headerCell(String text, double width) => SizedBox(
        width: width,
        child: Text(
          text,
          style: GoogleFonts.outfit(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: kObsSlate,
          ),
        ),
      );

  Widget _buildDesktopRow(int index, SiteObservationReportModel report) {
    final statusStyle = observationStatusColors(report.overallStatus);
    final isDeleting = _deletingReportId == report.id;

    return InkWell(
      onTap: () => _openDetail(report),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 48,
              child: Text(
                '${index + 1}',
                style: GoogleFonts.outfit(fontSize: 13, color: kObsSlate),
              ),
            ),
            SizedBox(
              width: 160,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    report.siteName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.outfit(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: kObsDark,
                    ),
                  ),
                  Text(
                    '${report.items.length} ${report.items.length == 1 ? 'Observation' : 'Observations'}',
                    style: GoogleFonts.outfit(fontSize: 11.5, color: kObsSlate),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 110,
              child: Text(
                report.zoneName.isNotEmpty ? report.zoneName : '—',
                style: GoogleFonts.outfit(fontSize: 12.5, color: kObsDark),
              ),
            ),
            SizedBox(
              width: 100,
              child: Text(
                report.clusterName.isNotEmpty ? report.clusterName : '—',
                style: GoogleFonts.outfit(fontSize: 12.5, color: kObsDark),
              ),
            ),
            SizedBox(
              width: 140,
              child: Text(
                report.inspectorName.isNotEmpty ? report.inspectorName : '—',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.outfit(fontSize: 12.5, color: kObsDark),
              ),
            ),
            SizedBox(
              width: 100,
              child: Text(
                '${report.items.length}',
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: kObsDark,
                ),
              ),
            ),
            SizedBox(
              width: 90,
              child: Align(
                alignment: Alignment.centerLeft,
                child: ObservationBadgePill(
                  label: report.overallStatus,
                  bgColor: statusStyle.bg,
                  borderColor: statusStyle.border,
                  textColor: statusStyle.text,
                ),
              ),
            ),
            SizedBox(
              width: 150,
              child: Text(
                report.formattedUpdatedAt,
                style: GoogleFonts.outfit(fontSize: 12, color: kObsSlate),
              ),
            ),
            SizedBox(
              width: 130,
              child: _buildActionButtons(report, isDeleting),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileCards(List<SiteObservationReportModel> reports) {
    return Column(
      children: [
        for (int i = 0; i < reports.length; i++) ...[
          _buildMobileCard(i, reports[i]),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _buildMobileCard(int index, SiteObservationReportModel report) {
    final statusStyle = observationStatusColors(report.overallStatus);
    final isDeleting = _deletingReportId == report.id;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kObsBorder),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openDetail(report),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '#${index + 1}',
                      style: GoogleFonts.outfit(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: kObsSlate,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      report.siteName.isNotEmpty
                          ? report.siteName
                          : 'Observation',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.outfit(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: kObsDark,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ObservationBadgePill(
                    label: report.overallStatus,
                    bgColor: statusStyle.bg,
                    borderColor: statusStyle.border,
                    textColor: statusStyle.text,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (report.zoneName.isNotEmpty)
                    _infoTag(Icons.location_on_outlined, report.zoneName),
                  if (report.clusterName.isNotEmpty)
                    _infoTag(Icons.hub_outlined, report.clusterName),
                  if (report.inspectorName.isNotEmpty)
                    _infoTag(Icons.person_outline_rounded, report.inspectorName),
                  _infoTag(
                    Icons.list_alt_rounded,
                    '${report.items.length} ${report.items.length == 1 ? 'Observation' : 'Observations'}',
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Divider(height: 1, color: Color(0xFFF1F5F9)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      report.formattedUpdatedAt,
                      style: GoogleFonts.outfit(
                        fontSize: 11.5,
                        color: kObsSlate,
                      ),
                    ),
                  ),
                  _buildActionButtons(report, isDeleting),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoTag(IconData icon, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: kObsSlate),
        const SizedBox(width: 4),
        Text(
          label,
          style: GoogleFonts.outfit(fontSize: 12, color: kObsDark),
        ),
      ],
    );
  }

  Widget _buildActionButtons(
    SiteObservationReportModel report,
    bool isDeleting,
  ) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _ActionIconBox(
          icon: Icons.visibility_outlined,
          color: const Color(0xFF475569),
          borderColor: kObsBorder,
          bgColor: const Color(0xFFF8FAFC),
          tooltip: 'View report',
          onTap: () => _openDetail(report),
        ),
        const SizedBox(width: 6),
        _ActionIconBox(
          icon: Icons.edit_outlined,
          color: const Color(0xFFD97706),
          borderColor: const Color(0xFFFDE68A),
          bgColor: const Color(0xFFFFFBEB),
          tooltip: 'Edit report',
          onTap: () => _openCreateOrEditForm(report),
        ),
        const SizedBox(width: 6),
        _ActionIconBox(
          icon: isDeleting ? Icons.hourglass_top_rounded : Icons.delete_outline_rounded,
          color: const Color(0xFFDC2626),
          borderColor: const Color(0xFFFECACA),
          bgColor: const Color(0xFFFEF2F2),
          tooltip: 'Delete report',
          onTap: isDeleting ? null : () => _deleteReport(report),
        ),
      ],
    );
  }
}

class _ActionIconBox extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color borderColor;
  final Color bgColor;
  final String tooltip;
  final VoidCallback? onTap;

  const _ActionIconBox({
    required this.icon,
    required this.color,
    required this.borderColor,
    required this.bgColor,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: borderColor),
          ),
          child: Icon(icon, size: 16, color: color),
        ),
      ),
    );
  }
}

class _MetricChip extends StatelessWidget {
  final String label;
  final int count;
  final Color color;
  final bool isSelected;
  final VoidCallback onTap;

  const _MetricChip({
    required this.label,
    required this.count,
    required this.color,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? color.withValues(alpha: 0.08) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? color : color.withValues(alpha: 0.35),
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Column(
          children: [
            Text(
              '$count',
              style: GoogleFonts.outfit(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.outfit(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: kObsSlate,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onAction;

  const _EmptyCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 36),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kObsBorder),
      ),
      child: Column(
        children: [
          Icon(icon, size: 42, color: const Color(0xFF94A3B8)),
          const SizedBox(height: 12),
          Text(
            title,
            style: GoogleFonts.outfit(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.secondary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(
              fontSize: 13,
              color: kObsSlate,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 18),
          ElevatedButton(
            onPressed: onAction,
            style: ElevatedButton.styleFrom(
              backgroundColor: kObsOrange,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              actionLabel,
              style: GoogleFonts.outfit(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
