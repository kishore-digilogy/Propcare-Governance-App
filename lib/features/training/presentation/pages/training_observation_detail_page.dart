import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/widgets/custom_dropdown_button2.dart';
import '../../../reports/presentation/widgets/report_csv_preview_dialog.dart';
import '../../data/datasources/site_observation_remote_datasource.dart';
import '../../data/models/site_observation_model.dart';
import '../../data/services/voice_input_service.dart';
import '../widgets/observation_photo_widgets.dart';
import 'training_observation_form_page.dart';

class TrainingObservationDetailPage extends StatefulWidget {
  final SiteObservationReportModel report;
  final SiteObservationRemoteDataSource dataSource;
  final VoiceInputService? voiceInputService;

  const TrainingObservationDetailPage({
    super.key,
    required this.report,
    required this.dataSource,
    this.voiceInputService,
  });

  @override
  State<TrainingObservationDetailPage> createState() =>
      _TrainingObservationDetailPageState();
}

class _TrainingObservationDetailPageState
    extends State<TrainingObservationDetailPage> {
  late SiteObservationReportModel _report;
  String? _updatingItemId;
  bool _deleting = false;
  bool _hasChanges = false;

  @override
  void initState() {
    super.initState();
    _report = widget.report;
  }

  Future<void> _updateItemStatus(
    SiteObservationItemModel item,
    String newStatus,
  ) async {
    if (item.status == newStatus || _updatingItemId != null) return;
    setState(() => _updatingItemId = item.id);
    try {
      await widget.dataSource.updateItemStatus(
        reportId: _report.id,
        itemId: item.id,
        status: newStatus,
      );
      if (!mounted) return;
      setState(() {
        final updatedItems = _report.items
            .map((e) => e.id == item.id ? e.copyWith(status: newStatus) : e)
            .toList();
        _report = _report.copyWith(items: updatedItems);
        _updatingItemId = null;
        _hasChanges = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _updatingItemId = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Failed to update status: $e',
            style: GoogleFonts.outfit(),
          ),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _editReport() async {
    final updated = await Navigator.of(context).push<SiteObservationReportModel>(
      MaterialPageRoute(
        builder: (_) => TrainingObservationFormPage(
          existingReport: _report,
          dataSource: widget.dataSource,
          voiceInputService: widget.voiceInputService,
        ),
      ),
    );
    if (updated != null && mounted) {
      setState(() {
        _report = updated;
        _hasChanges = true;
      });
    }
  }

  Future<void> _confirmDeleteReport() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Delete Observation Report?',
          style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
        ),
        content: Text(
          'This will permanently delete the site observation report for ${_report.siteName}.',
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

    setState(() => _deleting = true);
    try {
      await widget.dataSource.deleteReport(_report.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Delete failed: $e'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    }
  }

  String _csvCell(String v) =>
      v.replaceAll(',', ' ').replaceAll(RegExp(r'[\r\n]+'), ' ').trim();

  void _exportCsv() {
    final buffer = StringBuffer();
    buffer.writeln(
      'S.No,Site,Zone,Cluster,Inspector,Area,Location,Observation,Category,Severity,Responsible,Status,Remarks,Updated',
    );
    for (int i = 0; i < _report.items.length; i++) {
      final item = _report.items[i];
      buffer.writeln([
        '${i + 1}',
        _csvCell(_report.siteName),
        _csvCell(_report.zoneName),
        _csvCell(_report.clusterName),
        _csvCell(_report.inspectorName),
        _csvCell(item.area),
        _csvCell(item.location),
        _csvCell(item.observation),
        _csvCell(item.category),
        _csvCell(item.severity),
        _csvCell(item.responsible),
        _csvCell(item.status),
        _csvCell(item.remarks),
        _csvCell(_report.formattedUpdatedAt),
      ].join(','));
    }

    showDialog<void>(
      context: context,
      builder: (ctx) => ReportCsvPreviewDialog(
        title: '${_report.siteName} Observation Report',
        csvContent: buffer.toString(),
        onClose: () => Navigator.of(ctx).pop(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          Navigator.of(context).pop(_hasChanges);
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF4F6FA),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
            children: [
              InkWell(
                onTap: () => Navigator.of(context).pop(_hasChanges),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.arrow_back_rounded,
                        size: 16,
                        color: kObsOrange,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'All reports',
                        style: GoogleFonts.outfit(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: kObsOrange,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),

              // Site Title + Action Buttons (Export, Edit, Delete)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    _report.siteName.isNotEmpty ? _report.siteName : 'Site Report',
                    style: GoogleFonts.outfit(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: kObsDark,
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _DetailActionButton(
                        icon: Icons.description_outlined,
                        label: 'Export',
                        color: kObsOrange,
                        onTap: _exportCsv,
                      ),
                      _DetailActionButton(
                        icon: Icons.edit_outlined,
                        label: 'Edit',
                        color: kObsOrange,
                        onTap: _editReport,
                      ),
                      _DetailActionButton(
                        icon: Icons.delete_outline_rounded,
                        label: _deleting ? 'Deleting...' : 'Delete',
                        color: const Color(0xFFDC2626),
                        onTap: _deleting ? null : _confirmDeleteReport,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Summary Strip Card (Inspector, Site, Zone, Cluster, Updated)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: kObsBorder),
                ),
                child: Wrap(
                  spacing: 18,
                  runSpacing: 12,
                  children: [
                    _SummaryField('Inspector', _report.inspectorName),
                    _SummaryField('Site', _report.siteName),
                    _SummaryField('Zone', _report.zoneName),
                    _SummaryField('Cluster', _report.clusterName),
                    _SummaryField('Updated', _report.formattedUpdatedAt),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Individual Observation Cards
              if (_report.items.isEmpty)
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: kObsBorder),
                  ),
                  child: Center(
                    child: Text(
                      'No observation items in this report.',
                      style: GoogleFonts.outfit(color: kObsSlate),
                    ),
                  ),
                )
              else
                for (int i = 0; i < _report.items.length; i++) ...[
                  _buildObservationItemCard(i, _report.items[i]),
                  const SizedBox(height: 12),
                ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildObservationItemCard(
    int index,
    SiteObservationItemModel item,
  ) {
    final statusStyle = observationStatusColors(item.status);
    final severityStyle = observationSeverityColors(item.severity);
    final isUpdating = _updatingItemId == item.id;

    return Container(
      padding: const EdgeInsets.all(16),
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
                      'OBSERVATION ${index + 1}',
                      style: GoogleFonts.outfit(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                        color: kObsSlate,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.observation.isNotEmpty
                          ? item.observation
                          : 'No observation description',
                      style: GoogleFonts.outfit(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: kObsDark,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.areaLocationLabel,
                      style: GoogleFonts.outfit(
                        fontSize: 12.5,
                        color: kObsSlate,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 112,
                child: isUpdating
                    ? const Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: kObsOrange,
                          ),
                        ),
                      )
                    : CustomDropdownButton2<String>(
                        selectedValue: item.status,
                        options: kSiteObservationStatuses
                            .map((s) => DropdownItemOption(value: s, label: s))
                            .toList(),
                        buttonHeight: 34,
                        maxHeight: 200,
                        onSelect: (val) {
                          if (val != null) _updateItemStatus(item, val);
                        },
                      ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ObservationBadgePill(
                label: item.category,
                bgColor: const Color(0xFFF1F5F9),
                textColor: kObsDark,
              ),
              ObservationBadgePill(
                label: item.severity,
                bgColor: severityStyle.bg,
                borderColor: severityStyle.border,
                textColor: severityStyle.text,
              ),
              ObservationBadgePill(
                label: item.status,
                bgColor: statusStyle.bg,
                borderColor: statusStyle.border,
                textColor: statusStyle.text,
              ),
              if (item.responsible.trim().isNotEmpty)
                ObservationBadgePill(
                  label: 'Owner: ${item.responsible.trim()}',
                  bgColor: const Color(0xFFF8FAFC),
                  borderColor: kObsBorder,
                  textColor: kObsSlate,
                ),
            ],
          ),
          if (item.remarks.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: kObsBorder),
              ),
              child: Text(
                'Remarks: ${item.remarks.trim()}',
                style: GoogleFonts.outfit(fontSize: 12.5, color: kObsDark),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _PhotoDisplayFrame(
                  source: item.beforePhoto,
                  emptyLabel: 'No Before Photo',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _PhotoDisplayFrame(
                  source: item.afterPhoto,
                  emptyLabel: 'No After Photo',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SummaryField extends StatelessWidget {
  final String label;
  final String value;

  const _SummaryField(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: kObsSlate,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value.trim().isNotEmpty ? value.trim() : '—',
          style: GoogleFonts.outfit(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: kObsDark,
          ),
        ),
      ],
    );
  }
}

class _DetailActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  const _DetailActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 15, color: color),
      label: Text(
        label,
        style: GoogleFonts.outfit(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: kObsDark,
        ),
      ),
      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.white,
        side: const BorderSide(color: kObsBorder),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}

class _PhotoDisplayFrame extends StatelessWidget {
  final String? source;
  final String emptyLabel;

  static const _photoComingSoonMsg =
      "We're working to show the image — you'll see it here soon.";

  const _PhotoDisplayFrame({
    required this.source,
    required this.emptyLabel,
  });

  @override
  Widget build(BuildContext context) {
    final hasPhoto = source != null && source!.trim().isNotEmpty;
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kObsBorder),
      ),
      child: hasPhoto
          ? ObservationAuthenticatedImage(
              source: source!,
              emptyLabel: emptyLabel,
              height: 120,
              unavailableMessage: _photoComingSoonMsg,
            )
          : GestureDetector(
              onTap: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      _photoComingSoonMsg,
                      style: GoogleFonts.outfit(),
                    ),
                    behavior: SnackBarBehavior.floating,
                    duration: const Duration(seconds: 3),
                  ),
                );
              },
              child: SizedBox(
                height: 120,
                child: Center(
                  child: Text(
                    emptyLabel,
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      color: const Color(0xFF94A3B8),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
