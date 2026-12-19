import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/connected_nodes_loader.dart';
import '../../../../core/widgets/custom_dropdown_button2.dart';
import '../../data/datasources/ld_training_remote_datasource.dart';
import '../../data/datasources/site_observation_remote_datasource.dart';
import '../../data/datasources/training_report_remote_datasource.dart';
import '../../data/models/ld_training_site_model.dart';
import '../../data/models/site_observation_model.dart';
import '../../data/models/training_report_model.dart';
import 'ld_training_mom_compose_page.dart';

const _kOrange = Color(0xFFEA580C);
const _kGreen = Color(0xFF16A34A);
const _kSlate = Color(0xFF64748B);
const _kInk = Color(0xFF0F172A);
const _kBorder = Color(0xFFE2E8F0);

enum _LdMomModule { siteObservation, trainingReport }

/// Unified row for L&D Training → MOM.
class _LdMomRow {
  /// Observation/report id (pending) or MOM record id (completed).
  final String id;
  /// Training report id when known (for send MOM payload).
  final String? reportId;
  final String siteId;
  final String siteName;
  final String personLabel;
  final String personName;
  final String moduleLabel;
  final _LdMomModule module;
  final String zoneName;
  final String clusterName;
  final String dateIso;
  /// From GET /ld-training/module-moms (sent) or still pending.
  final bool isCompleted;

  const _LdMomRow({
    required this.id,
    this.reportId,
    required this.siteId,
    required this.siteName,
    required this.personLabel,
    required this.personName,
    required this.moduleLabel,
    required this.module,
    required this.zoneName,
    required this.clusterName,
    required this.dateIso,
    required this.isCompleted,
  });

  bool get isPending => !isCompleted;
  String get statusLabel => isCompleted ? 'MOM Sent' : 'MOM Not Sent';

  String get dateLabel {
    final raw = dateIso.trim();
    if (raw.isEmpty) return '—';
    // Prefer yyyy-MM-dd display like web for trainingDate.
    final dateOnly = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(raw);
    if (dateOnly != null) {
      return '${dateOnly.group(1)}-${dateOnly.group(2)}-${dateOnly.group(3)}';
    }
    final d = DateTime.tryParse(raw);
    if (d == null) return raw;
    final local = d.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }
}

/// L&D Training → MOM — matches web.
/// Completed: GET /ld-training/module-moms
/// Pending: site-observations + training-reports not yet in module-moms.
class TrainingModuleMomPage extends StatefulWidget {
  final SiteObservationRemoteDataSource? observationDataSource;
  final TrainingReportRemoteDataSource? trainingReportDataSource;
  final LdTrainingRemoteDataSource? ldTrainingDataSource;

  const TrainingModuleMomPage({
    super.key,
    this.observationDataSource,
    this.trainingReportDataSource,
    this.ldTrainingDataSource,
  });

  @override
  State<TrainingModuleMomPage> createState() => _TrainingModuleMomPageState();
}

class _TrainingModuleMomPageState extends State<TrainingModuleMomPage> {
  late final SiteObservationRemoteDataSource _obsDs;
  late final TrainingReportRemoteDataSource _trDs;
  late final LdTrainingRemoteDataSource _ldDs;

  final TextEditingController _searchCtrl = TextEditingController();

  bool _loading = true;
  String? _error;
  List<_LdMomRow> _rows = const [];

  /// 0 = Pending, 1 = Completed
  int _tabIndex = 0;
  String? _moduleFilter;
  String? _zoneFilter;
  String? _clusterFilter;

  @override
  void initState() {
    super.initState();
    _obsDs =
        widget.observationDataSource ?? SiteObservationRemoteDataSourceImpl();
    _trDs =
        widget.trainingReportDataSource ?? TrainingReportRemoteDataSourceImpl();
    _ldDs = widget.ldTrainingDataSource ?? LdTrainingRemoteDataSourceImpl();
    _searchCtrl.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  _LdMomModule _moduleFromLabel(String raw) {
    final m = raw.toLowerCase();
    if (m.contains('training')) return _LdMomModule.trainingReport;
    return _LdMomModule.siteObservation;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final LdTrainingModuleMomsModel moduleMoms = await _ldDs.getModuleMoms();
      final List<SiteObservationReportModel> observations =
          await _obsDs.getReports();
      final List<TrainingReportModel> trainings = await _trDs.getReports();

      final List<LdTrainingMomRecord> sentObs = moduleMoms.observationMoms;
      final List<LdTrainingMomRecord> sentRep = moduleMoms.reportMoms;

      final sentReportIds = <String>{
        for (final m in sentRep)
          if (m.reportId != null && m.reportId!.isNotEmpty) m.reportId!,
      };
      final sentObservationSiteIds = <String>{
        for (final m in sentObs)
          if (m.siteId.isNotEmpty) m.siteId,
      };

      final rows = <_LdMomRow>[
        // Completed — from /ld-training/module-moms
        ...[...sentObs, ...sentRep].map((m) {
          final moduleLabel =
              m.module.isNotEmpty ? m.module : 'MOM';
          final module = _moduleFromLabel(moduleLabel);
          final siteName = m.siteName.isNotEmpty ? m.siteName : 'Site';
          final client = m.clientName.isNotEmpty ? m.clientName : siteName;
          return _LdMomRow(
            id: m.id,
            reportId: m.reportId,
            siteId: m.siteId,
            siteName: siteName,
            personLabel: 'Client',
            personName: client,
            moduleLabel: moduleLabel,
            module: module,
            zoneName: '',
            clusterName: '',
            dateIso: m.sentAt,
            isCompleted: true,
          );
        }),
        // Pending — reports/observations not yet covered by module-moms
        ...observations
            .where((r) => !sentObservationSiteIds.contains(r.siteId))
            .map(
              (r) => _LdMomRow(
                id: r.id,
                siteId: r.siteId,
                siteName: r.siteName.isNotEmpty ? r.siteName : 'Site',
                personLabel: 'Inspector',
                personName:
                    r.inspectorName.isNotEmpty ? r.inspectorName : '—',
                moduleLabel: 'Site Observation',
                module: _LdMomModule.siteObservation,
                zoneName: r.zoneName,
                clusterName: r.clusterName,
                dateIso: r.createdAt.isNotEmpty ? r.createdAt : r.updatedAt,
                isCompleted: false,
              ),
            ),
        ...trainings
            .where((r) => !sentReportIds.contains(r.id))
            .map(
              (r) => _LdMomRow(
                id: r.id,
                reportId: r.id,
                siteId: r.siteId,
                siteName: r.siteName.isNotEmpty ? r.siteName : 'Site',
                personLabel: 'Trainer',
                personName: r.trainerName.isNotEmpty ? r.trainerName : '—',
                moduleLabel: 'Training Report',
                module: _LdMomModule.trainingReport,
                zoneName: r.zoneName,
                clusterName: r.clusterName,
                dateIso:
                    r.trainingDate.isNotEmpty ? r.trainingDate : r.createdAt,
                isCompleted: false,
              ),
            ),
      ];

      rows.sort((a, b) => b.dateIso.compareTo(a.dateIso));

      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message ?? 'Failed to load MOM';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  List<String> get _zones {
    final s = <String>{};
    for (final r in _rows) {
      if (r.zoneName.trim().isNotEmpty) s.add(r.zoneName.trim());
    }
    final list = s.toList()..sort();
    return list;
  }

  List<String> get _clusters {
    final s = <String>{};
    for (final r in _rows) {
      if (_zoneFilter != null && r.zoneName != _zoneFilter) continue;
      if (r.clusterName.trim().isNotEmpty) s.add(r.clusterName.trim());
    }
    final list = s.toList()..sort();
    return list;
  }

  int get _pendingCount => _rows.where((r) => r.isPending).length;
  int get _completedCount => _rows.where((r) => r.isCompleted).length;

  List<_LdMomRow> get _filtered {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _rows.where((r) {
      if (_tabIndex == 0 && r.isCompleted) return false;
      if (_tabIndex == 1 && r.isPending) return false;
      if (_moduleFilter == 'Site Observation' &&
          r.module != _LdMomModule.siteObservation) {
        return false;
      }
      if (_moduleFilter == 'Training Report' &&
          r.module != _LdMomModule.trainingReport) {
        return false;
      }
      if (_zoneFilter != null && r.zoneName != _zoneFilter) return false;
      if (_clusterFilter != null && r.clusterName != _clusterFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return r.siteName.toLowerCase().contains(q) ||
          r.personName.toLowerCase().contains(q) ||
          r.moduleLabel.toLowerCase().contains(q) ||
          r.zoneName.toLowerCase().contains(q) ||
          r.clusterName.toLowerCase().contains(q);
    }).toList();
  }

  Future<void> _openCompose(_LdMomRow row) async {
    if (row.siteId.trim().isEmpty) {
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
      final session =
          await LdTrainingRemoteDataSourceImpl().getSite(row.siteId);
      if (!mounted) return;
      Navigator.of(context).pop(); // close loader

      // Web: Training Report sends reportId; Site Observation uses null.
      final reportId = row.module == _LdMomModule.trainingReport
          ? (row.reportId ?? row.id)
          : null;

      final sent = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => LdTrainingMomComposePage(
            session: session,
            module: row.moduleLabel,
            reportId: reportId,
          ),
        ),
      );
      if (sent == true && mounted) {
        await _load();
      }
    } on DioException catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop(); // close loader
      final msg = e.response?.data is Map
          ? (e.response?.data['message'] ??
                  e.response?.data['error'] ??
                  e.message)
              ?.toString()
          : e.message;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg ?? 'Failed to load site MOM', style: GoogleFonts.outfit()),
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
    final filtered = _filtered;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      body: SafeArea(
        child: RefreshIndicator(
          color: _kOrange,
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
            children: [
              Text(
                'MOM',
                style: GoogleFonts.outfit(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: _kInk,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Site Observation And Training Report',
                style: GoogleFonts.outfit(fontSize: 13, color: _kSlate),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _SummaryCard(
                      label: 'Pending MOM',
                      count: _pendingCount,
                      color: _kOrange,
                      icon: Icons.error_outline_rounded,
                      selected: _tabIndex == 0,
                      onTap: () => setState(() => _tabIndex = 0),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _SummaryCard(
                      label: 'Completed MOM',
                      count: _completedCount,
                      color: _kGreen,
                      icon: Icons.check_circle_outline_rounded,
                      selected: _tabIndex == 1,
                      onTap: () => setState(() => _tabIndex = 1),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _SearchField(controller: _searchCtrl),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _FilterDropdown(
                      hint: 'Module',
                      value: _moduleFilter,
                      items: const ['Site Observation', 'Training Report'],
                      onChanged: (v) => setState(() => _moduleFilter = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _FilterDropdown(
                      hint: 'Zone',
                      value: _zoneFilter,
                      items: _zones,
                      onChanged: (v) => setState(() {
                        _zoneFilter = v;
                        _clusterFilter = null;
                      }),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _FilterDropdown(
                      hint: 'Cluster',
                      value: _clusterFilter,
                      items: _clusters,
                      onChanged: (v) => setState(() => _clusterFilter = v),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _TabChip(
                    label: 'Completed MOM ($_completedCount)',
                    selected: _tabIndex == 1,
                    onTap: () => setState(() => _tabIndex = 1),
                  ),
                  const SizedBox(width: 16),
                  _TabChip(
                    label: 'Pending MOM ($_pendingCount)',
                    selected: _tabIndex == 0,
                    onTap: () => setState(() => _tabIndex = 0),
                    accent: true,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.only(top: 60),
                  child: ConnectedNodesLoader(
                    message: 'Loading MOM...',
                    fullScreen: false,
                  ),
                )
              else if (_error != null)
                _EmptyState(
                  title: 'Unable to load',
                  subtitle: _error!,
                  onRetry: _load,
                )
              else if (filtered.isEmpty)
                _EmptyState(
                  title: _tabIndex == 0 ? 'No Pending MOM' : 'No Completed MOM',
                  subtitle: _tabIndex == 0
                      ? 'Site observation and training report MOM will show here.'
                      : 'Closed observations appear here as completed.',
                )
              else
                ...filtered.map(
                  (row) => _MomRowCard(
                    row: row,
                    onTap: () => _openCompose(row),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final String label;
  final int count;
  final Color color;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _SummaryCard({
    required this.label,
    required this.count,
    required this.color,
    required this.icon,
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
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? color : _kBorder,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 14, color: color),
                  ),
                  const Spacer(),
                  Text(
                    '$count',
                    style: GoogleFonts.outfit(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: _kSlate,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  final TextEditingController controller;
  const _SearchField({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _kBorder),
      ),
      child: TextField(
        controller: controller,
        style: GoogleFonts.outfit(fontSize: 13.5, color: _kInk),
        decoration: InputDecoration(
          hintText: 'Search Site, Person, Subject...',
          hintStyle: GoogleFonts.outfit(
            fontSize: 13,
            color: const Color(0xFF94A3B8),
          ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            color: Color(0xFF94A3B8),
            size: 20,
          ),
          border: InputBorder.none,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        ),
      ),
    );
  }
}

class _FilterDropdown extends StatelessWidget {
  final String hint;
  final String? value;
  final List<String> items;
  final ValueChanged<String?> onChanged;

  const _FilterDropdown({
    required this.hint,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final options = <DropdownItemOption<String?>>[
      const DropdownItemOption<String?>(value: null, label: 'All'),
      ...items.map((e) => DropdownItemOption<String?>(value: e, label: e)),
    ];
    return CustomDropdownButton2<String?>(
      selectedValue: value,
      options: options,
      placeholder: hint,
      buttonHeight: 36,
      maxHeight: 240,
      onSelect: onChanged,
    );
  }
}

class _TabChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool accent;

  const _TabChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.accent = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? _kOrange : _kSlate;
    return InkWell(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: GoogleFonts.outfit(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: color,
            ),
          ),
          const SizedBox(height: 6),
          AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: 2.5,
            width: selected ? 48 : 0,
            color: selected ? _kOrange : Colors.transparent,
          ),
        ],
      ),
    );
  }
}

class _MomRowCard extends StatelessWidget {
  final _LdMomRow row;
  final VoidCallback onTap;

  const _MomRowCard({required this.row, required this.onTap});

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
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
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
                      Row(
                        children: [
                          const Icon(
                            Icons.apartment_rounded,
                            size: 16,
                            color: _kSlate,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              row.siteName,
                              style: GoogleFonts.outfit(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: _kInk,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Padding(
                        padding: const EdgeInsets.only(left: 22),
                        child: Text(
                          row.personName,
                          style: GoogleFonts.outfit(
                            fontSize: 12,
                            color: _kSlate,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              row.moduleLabel,
                              style: GoogleFonts.outfit(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: _kInk,
                              ),
                            ),
                          ),
                          Text(
                            row.statusLabel,
                            style: GoogleFonts.outfit(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: row.isCompleted ? _kGreen : _kOrange,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            row.dateLabel,
                            style: GoogleFonts.outfit(
                              fontSize: 12,
                              color: _kSlate,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: Color(0xFF94A3B8),
                ),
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
  final VoidCallback? onRetry;

  const _EmptyState({
    required this.title,
    required this.subtitle,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 36),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kBorder),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.mail_outline_rounded,
            size: 42,
            color: Color(0xFF94A3B8),
          ),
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
              color: _kSlate,
              height: 1.4,
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 14),
            TextButton(
              onPressed: onRetry,
              child: Text(
                'Retry',
                style: GoogleFonts.outfit(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
