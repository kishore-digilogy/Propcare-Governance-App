import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../../core/services/meta_service.dart';
import '../../../../core/widgets/custom_dropdown_button2.dart';
import '../../data/datasources/training_report_remote_datasource.dart';
import '../../data/models/training_report_model.dart';
import '../../data/services/pdf_download_service.dart';
import '../../data/services/voice_input_service.dart';
import '../widgets/observation_photo_widgets.dart';
import '../widgets/training_report_preview_widgets.dart';
import 'training_report_detail_page.dart';
import 'training_report_form_page.dart';

class TrainingReportsPage extends StatefulWidget {
  final TrainingReportRemoteDataSource? dataSource;
  final VoiceInputService? voiceInputService;
  final PdfDownloadService? pdfDownloadService;

  const TrainingReportsPage({
    super.key,
    this.dataSource,
    this.voiceInputService,
    this.pdfDownloadService,
  });

  @override
  State<TrainingReportsPage> createState() => _TrainingReportsPageState();
}

class _TrainingReportsPageState extends State<TrainingReportsPage> {
  late final TrainingReportRemoteDataSource _dataSource;
  late final PdfDownloadService _pdfDownloadService;
  final TextEditingController _searchCtrl = TextEditingController();

  bool _loading = true;
  String? _error;
  List<TrainingReportModel> _reports = const [];
  String _searchQuery = '';
  String _selectedZone = 'All';
  String _selectedCluster = 'All';

  @override
  void initState() {
    super.initState();
    _dataSource = widget.dataSource ?? TrainingReportRemoteDataSourceImpl();
    _pdfDownloadService =
        widget.pdfDownloadService ?? NativePdfDownloadService();
    _loadReports();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadReports() async {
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
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Failed to load training reports.';
        _loading = false;
      });
    }
  }

  String _resolvedZone(TrainingReportModel r) {
    final name = r.zoneName.trim();
    if (name.isNotEmpty) return name;
    if (r.zoneId.trim().isNotEmpty) {
      final resolved = MetaService.instance.meta.getZoneName(r.zoneId);
      if (resolved != '—') return resolved;
    }
    return '';
  }

  String _resolvedCluster(TrainingReportModel r) {
    final name = r.clusterName.trim();
    if (name.isNotEmpty) return name;
    if (r.clusterId.trim().isNotEmpty) {
      final resolved = MetaService.instance.meta.getClusterName(r.clusterId);
      if (resolved != '—') return resolved;
    }
    return '';
  }

  List<String> get _zoneOptions {
    final byLower = <String, String>{};
    for (final r in _reports) {
      final z = _resolvedZone(r);
      if (z.isNotEmpty) {
        byLower.putIfAbsent(z.toLowerCase(), () => z);
      }
    }
    final zones = byLower.values.toList()..sort();
    return ['All', ...zones];
  }

  List<String> get _clusterOptions {
    final byLower = <String, String>{};
    for (final r in _reports) {
      final z = _resolvedZone(r);
      if (_selectedZone != 'All' &&
          z.toLowerCase() != _selectedZone.toLowerCase()) {
        continue;
      }
      final c = _resolvedCluster(r);
      if (c.isNotEmpty) {
        byLower.putIfAbsent(c.toLowerCase(), () => c);
      }
    }
    final clusters = byLower.values.toList()..sort();
    return ['All', ...clusters];
  }

  List<TrainingReportModel> get _filteredReports {
    final q = _searchQuery.trim().toLowerCase();
    return _reports.where((r) {
      final zone = _resolvedZone(r);
      final cluster = _resolvedCluster(r);
      if (_selectedZone != 'All' &&
          zone.toLowerCase() != _selectedZone.toLowerCase()) {
        return false;
      }
      if (_selectedCluster != 'All' &&
          cluster.toLowerCase() != _selectedCluster.toLowerCase()) {
        return false;
      }
      if (q.isEmpty) return true;
      return r.siteName.toLowerCase().contains(q) ||
          r.trainerName.toLowerCase().contains(q) ||
          cluster.toLowerCase().contains(q) ||
          zone.toLowerCase().contains(q) ||
          r.remarks.toLowerCase().contains(q) ||
          r.objective.toLowerCase().contains(q);
    }).toList();
  }

  int get _uniqueSitesCount => _filteredReports
      .map((r) => r.siteId.isNotEmpty ? r.siteId : r.siteName)
      .where((s) => s.trim().isNotEmpty)
      .toSet()
      .length;

  int get _totalSessionsCount =>
      _filteredReports.fold(0, (sum, r) => sum + r.totalSessions);

  Future<void> _openDetail(TrainingReportModel report) async {
    final result = await Navigator.of(context).push<Object?>(
      MaterialPageRoute(
        builder: (_) => TrainingReportDetailPage(
          report: report,
          dataSource: _dataSource,
          voiceInputService: widget.voiceInputService,
          pdfDownloadService: _pdfDownloadService,
        ),
      ),
    );
    if (!mounted) return;
    if (result == 'deleted') {
      setState(() {
        _reports = _reports.where((r) => r.id != report.id).toList();
      });
    } else if (result is TrainingReportModel) {
      _upsertReportLocally(result);
    } else if (result == true) {
      await _loadReports();
    }
  }

  void _upsertReportLocally(TrainingReportModel saved) {
    final idx = _reports.indexWhere((r) => r.id == saved.id);
    setState(() {
      if (idx >= 0) {
        final next = List<TrainingReportModel>.from(_reports);
        next[idx] = saved;
        _reports = next;
      } else {
        _reports = [saved, ..._reports];
      }
    });
  }

  Future<void> _openForm([TrainingReportModel? existing]) async {
    final result = await Navigator.of(context).push<Object?>(
      MaterialPageRoute(
        builder: (_) => TrainingReportFormPage(
          existingReport: existing,
          dataSource: _dataSource,
          voiceInputService: widget.voiceInputService,
          pdfDownloadService: _pdfDownloadService,
        ),
      ),
    );
    if (!mounted) return;
    if (result is TrainingReportModel) {
      _upsertReportLocally(result);
    } else if (result == true) {
      await _loadReports();
    }
  }

  Future<void> _confirmDelete(TrainingReportModel report) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Delete Training Report?',
          style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Delete the report for "${report.siteName}" (${report.trainingDate})?',
          style: GoogleFonts.outfit(fontSize: 13.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade600,
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _dataSource.deleteReport(report.id);
      if (!mounted) return;
      setState(() {
        _reports = _reports.where((r) => r.id != report.id).toList();
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Delete failed: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredReports;
    final zoneItems = _zoneOptions;
    final clusterItems = _clusterOptions;
    final safeZone = zoneItems.contains(_selectedZone) ? _selectedZone : 'All';
    final safeCluster =
        clusterItems.contains(_selectedCluster) ? _selectedCluster : 'All';

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: RefreshIndicator(
          color: kObsOrange,
          onRefresh: _loadReports,
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          Text(
                            'Training Report Generator',
                            style: GoogleFonts.outfit(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: kObsDark,
                            ),
                          ),
                          ElevatedButton.icon(
                            onPressed: () => _openForm(),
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
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: _summaryCard(
                              title: 'Reports',
                              value: '${filtered.length}',
                              icon: Icons.description_outlined,
                              tint: kObsSlate,
                              bgGradient: const [Colors.white, Color(0xFFF8FAFC)],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _summaryCard(
                              title: 'Sites Covered',
                              value: '$_uniqueSitesCount',
                              icon: Icons.apartment_outlined,
                              tint: kTrGreen,
                              bgGradient: const [
                                Color(0xFFF0FDF4),
                                Colors.white,
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _summaryCard(
                              title: 'Sessions',
                              value: '$_totalSessionsCount',
                              icon: Icons.check_circle_outline_rounded,
                              tint: kTrAmber,
                              bgGradient: const [
                                Color(0xFFFFFBEB),
                                Colors.white,
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: kObsBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              controller: _searchCtrl,
                              onChanged: (v) => setState(() => _searchQuery = v),
                              style: GoogleFonts.outfit(
                                fontSize: 13.5,
                                color: kObsDark,
                              ),
                              decoration: InputDecoration(
                                hintText: 'Search Site, Trainer, Cluster...',
                                hintStyle: GoogleFonts.outfit(
                                  fontSize: 13,
                                  color: const Color(0xFF94A3B8),
                                ),
                                prefixIcon: const Icon(
                                  Icons.search_rounded,
                                  size: 19,
                                  color: Color(0xFF94A3B8),
                                ),
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 11,
                                ),
                                filled: true,
                                fillColor: Colors.white,
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide:
                                      const BorderSide(color: kObsBorder),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide:
                                      const BorderSide(color: kObsOrange),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: CustomDropdownButton2<String>(
                                    options: zoneItems
                                        .map(
                                          (z) => DropdownItemOption<String>(
                                            value: z,
                                            label: z == 'All' ? 'All Zones' : z,
                                          ),
                                        )
                                        .toList(),
                                    selectedValue: safeZone,
                                    placeholder: 'All Zones',
                                    enableSearch: true,
                                    searchHint: 'Search zone...',
                                    onSelect: (v) {
                                      setState(() {
                                        _selectedZone = v ?? 'All';
                                        _selectedCluster = 'All';
                                      });
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: CustomDropdownButton2<String>(
                                    options: clusterItems
                                        .map(
                                          (c) => DropdownItemOption<String>(
                                            value: c,
                                            label: c == 'All' ? 'All Clusters' : c,
                                          ),
                                        )
                                        .toList(),
                                    selectedValue: safeCluster,
                                    placeholder: 'All Clusters',
                                    enableSearch: true,
                                    searchHint: 'Search cluster...',
                                    onSelect: (v) {
                                      setState(() {
                                        _selectedCluster = v ?? 'All';
                                      });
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
              ),
              if (_loading)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: CircularProgressIndicator(color: kObsOrange),
                  ),
                )
              else if (_error != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _error!,
                          style: GoogleFonts.outfit(
                            fontSize: 13.5,
                            color: kObsSlate,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ElevatedButton(
                          onPressed: _loadReports,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: kObsOrange,
                            foregroundColor: Colors.white,
                          ),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              else if (filtered.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 40,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: kObsBorder),
                      ),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.inbox_outlined,
                            size: 38,
                            color: Color(0xFF94A3B8),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'No Training Reports',
                            style: GoogleFonts.outfit(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: kObsSlate,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Create Your First L&D Training Report For A Site.',
                            style: GoogleFonts.outfit(
                              fontSize: 12,
                              color: const Color(0xFF94A3B8),
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            onPressed: () => _openForm(),
                            icon: const Icon(Icons.add_rounded, size: 17),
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
                                horizontal: 16,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, idx) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _reportCard(filtered[idx]),
                      ),
                      childCount: filtered.length,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _summaryCard({
    required String title,
    required String value,
    required IconData icon,
    required Color tint,
    required List<Color> bgGradient,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: bgGradient,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kObsBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.outfit(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: kObsSlate,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Icon(icon, size: 15, color: tint),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: GoogleFonts.outfit(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: tint == kObsSlate ? kObsDark : tint,
            ),
          ),
        ],
      ),
    );
  }

  String _formatUpdatedAt(TrainingReportModel r) {
    final raw = r.updatedAt.isNotEmpty ? r.updatedAt : r.createdAt;
    if (raw.isEmpty) return '';
    try {
      final dt = DateTime.parse(raw).toLocal();
      return DateFormat('dd MMM yyyy, hh:mm a').format(dt);
    } catch (_) {
      return raw;
    }
  }

  Widget _reportCard(TrainingReportModel report) {
    final location = [_resolvedZone(report), _resolvedCluster(report)]
        .where((s) => s.trim().isNotEmpty)
        .join(' · ');
    final updatedLabel = _formatUpdatedAt(report);

    return InkWell(
      onTap: () => _openDetail(report),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: kObsBorder),
        ),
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
                        report.siteName.isNotEmpty
                            ? report.siteName
                            : 'Untitled Site',
                        style: GoogleFonts.outfit(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: kObsDark,
                        ),
                      ),
                      if (location.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          location,
                          style: GoogleFonts.outfit(
                            fontSize: 12,
                            color: kObsSlate,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: kTrAmberBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${report.overallHcCoverage}/${report.overallApprovedHc} (${report.overallCoveragePercent}%)',
                    style: GoogleFonts.outfit(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF92400E),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                _metaChip(Icons.person_outline, report.trainerName),
                _metaChip(Icons.calendar_today_outlined, report.trainingDate),
                _metaChip(
                  Icons.layers_outlined,
                  '${report.totalSessions} Session(S)',
                ),
                if (updatedLabel.isNotEmpty)
                  _metaChip(Icons.schedule_outlined, updatedLabel),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                IconButton(
                  onPressed: () => _openDetail(report),
                  icon: const Icon(
                    Icons.visibility_outlined,
                    size: 19,
                    color: kObsSlate,
                  ),
                  tooltip: 'View details',
                  visualDensity: VisualDensity.compact,
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    showTrainingReportPdfModal(
                      context,
                      report: report,
                      pdfDownloadService: _pdfDownloadService,
                    );
                  },
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 15),
                  label: Text(
                    'PDF',
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kObsOrange,
                    side: const BorderSide(color: kObsBorder),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: const Size(0, 32),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => _openForm(report),
                  icon: const Icon(Icons.edit_outlined, size: 15),
                  label: Text(
                    'Edit',
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kObsDark,
                    side: const BorderSide(color: kObsBorder),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: const Size(0, 32),
                  ),
                ),
                IconButton(
                  onPressed: () => _confirmDelete(report),
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 19,
                    color: Colors.red.shade600,
                  ),
                  tooltip: 'Delete report',
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _metaChip(IconData icon, String label) {
    if (label.trim().isEmpty) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13.5, color: kObsSlate),
        const SizedBox(width: 4),
        Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: kObsSlate,
          ),
        ),
      ],
    );
  }
}
