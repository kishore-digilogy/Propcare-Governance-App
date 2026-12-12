import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/datasources/training_report_remote_datasource.dart';
import '../../data/models/training_report_model.dart';
import '../../data/services/pdf_download_service.dart';
import '../../data/services/voice_input_service.dart';
import '../widgets/observation_photo_widgets.dart';
import '../widgets/training_report_preview_widgets.dart';
import 'training_report_form_page.dart';

class TrainingReportDetailPage extends StatefulWidget {
  final TrainingReportModel report;
  final TrainingReportRemoteDataSource dataSource;
  final VoiceInputService? voiceInputService;
  final PdfDownloadService? pdfDownloadService;

  const TrainingReportDetailPage({
    super.key,
    required this.report,
    required this.dataSource,
    this.voiceInputService,
    this.pdfDownloadService,
  });

  @override
  State<TrainingReportDetailPage> createState() =>
      _TrainingReportDetailPageState();
}

class _TrainingReportDetailPageState extends State<TrainingReportDetailPage> {
  late TrainingReportModel _report;
  late final PdfDownloadService _pdfDownloadService;
  bool _changed = false;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    _report = widget.report;
    _pdfDownloadService =
        widget.pdfDownloadService ?? NativePdfDownloadService();
  }

  Future<void> _openEdit() async {
    final result = await Navigator.of(context).push<Object?>(
      MaterialPageRoute(
        builder: (_) => TrainingReportFormPage(
          existingReport: _report,
          dataSource: widget.dataSource,
          voiceInputService: widget.voiceInputService,
          pdfDownloadService: _pdfDownloadService,
        ),
      ),
    );
    if (!mounted) return;
    if (result is TrainingReportModel) {
      _changed = true;
      setState(() => _report = result);
    } else if (result == true) {
      _changed = true;
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _confirmDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Delete Training Report?',
          style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Delete the report for "${_report.siteName}" (${_report.trainingDate})?',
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
    setState(() => _deleting = true);
    try {
      await widget.dataSource.deleteReport(_report.id);
      if (!mounted) return;
      Navigator.of(context).pop('deleted');
    } catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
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
    final objectiveText = _report.effectiveObjective;
    final hcText =
        '${_report.overallHcCoverage}/${_report.overallApprovedHc} '
        '(${_report.overallCoveragePercent}%) · Pending ${_report.overallPendingHc}';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed ? _report : null);
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          elevation: 0,
          leadingWidth: 112,
          leading: TextButton.icon(
            onPressed: () =>
                Navigator.of(context).pop(_changed ? _report : null),
            icon: const Icon(Icons.arrow_back_rounded, size: 17),
            label: Text(
              'All reports',
              style: GoogleFonts.outfit(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            style: TextButton.styleFrom(
              foregroundColor: kObsOrange,
              padding: const EdgeInsets.only(left: 6),
            ),
          ),
          title: Text(
            _report.siteName.isNotEmpty ? _report.siteName : 'Training Report',
            style: GoogleFonts.outfit(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: kObsDark,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () {
                        showTrainingReportPdfModal(
                          context,
                          report: _report,
                          pdfDownloadService: _pdfDownloadService,
                        );
                      },
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                      label: Text(
                        'PDF',
                        style: GoogleFonts.outfit(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: _actionOutlineStyle(kObsOrange),
                    ),
                    OutlinedButton.icon(
                      onPressed: _openEdit,
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: Text(
                        'Edit',
                        style: GoogleFonts.outfit(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: _actionOutlineStyle(kObsOrange),
                    ),
                    OutlinedButton.icon(
                      onPressed: _deleting ? null : _confirmDelete,
                      icon: const Icon(Icons.delete_outline_rounded, size: 16),
                      label: Text(
                        _deleting ? 'Deleting...' : 'Delete',
                        style: GoogleFonts.outfit(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: _actionOutlineStyle(Colors.red.shade600),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: kObsBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 22,
                        runSpacing: 14,
                        children: [
                          _kvBlock('Trainer', _report.trainerName),
                          _kvBlock('Designation', _report.designation),
                          _kvBlock('Date', _report.trainingDate),
                          _kvBlock('Zone', _report.zoneName),
                          _kvBlock('Cluster', _report.clusterName),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _kvBlock('HC', hcText),
                      if (objectiveText.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        RichText(
                          text: TextSpan(
                            style: GoogleFonts.outfit(
                              fontSize: 13,
                              height: 1.45,
                              color: kObsDark,
                            ),
                            children: [
                              const TextSpan(
                                text: 'Objective: ',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              TextSpan(text: objectiveText),
                            ],
                          ),
                        ),
                      ],
                      if (_report.remarks.trim().isNotEmpty &&
                          _report.remarks.trim() != objectiveText) ...[
                        const SizedBox(height: 8),
                        RichText(
                          text: TextSpan(
                            style: GoogleFonts.outfit(
                              fontSize: 12.5,
                              height: 1.45,
                              color: kObsSlate,
                            ),
                            children: [
                              const TextSpan(
                                text: 'Remarks: ',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              TextSpan(text: _report.remarks.trim()),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                ...List.generate(_report.sessions.length, (i) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _buildSessionCard(i, _report.sessions[i]),
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSessionCard(int index, TrainingSessionModel session) {
    final topics = session.nonEmptyTopics;
    final topicPercent = _report.sessionTopicPercent(session);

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
            children: [
              Expanded(
                child: Text(
                  'Session ${index + 1} · ${session.trainingType}',
                  style: GoogleFonts.outfit(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: kObsDark,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${session.durationMinutes} Mins',
                  style: GoogleFonts.outfit(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: kObsSlate,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 24,
            runSpacing: 12,
            children: [
              _kvBlock('Available HC', '${session.availableHc}'),
              _kvBlock('Attended HC', '${session.attendedHc}'),
              _kvBlock('Coverage', '${session.coveragePercent}%'),
              _kvBlock('Topic %', '$topicPercent%'),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Topics',
            style: GoogleFonts.outfit(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: kObsSlate,
            ),
          ),
          const SizedBox(height: 6),
          if (topics.isEmpty)
            Text(
              'No topics recorded.',
              style: GoogleFonts.outfit(fontSize: 12.5, color: kObsSlate),
            )
          else
            ...topics.map(
              (t) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '• ',
                      style: GoogleFonts.outfit(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: kObsDark,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        t,
                        style: GoogleFonts.outfit(
                          fontSize: 13.5,
                          color: kObsDark,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 14),
          _mediaBlock('Photos', 'No Photos', session.trainingPhotos),
          const SizedBox(height: 12),
          _mediaBlock('Attendance', 'No Sheets', session.attendanceSheets),
        ],
      ),
    );
  }

  Widget _mediaBlock(String label, String emptyLabel, List<String> urls) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: kObsSlate,
          ),
        ),
        const SizedBox(height: 8),
        if (urls.isEmpty)
          Container(
            width: 112,
            height: 112,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: kObsBorder),
            ),
            child: Text(
              emptyLabel,
              style: GoogleFonts.outfit(
                fontSize: 12,
                color: const Color(0xFF94A3B8),
              ),
            ),
          )
        else
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: urls.map((u) {
              return SizedBox(
                width: 112,
                height: 112,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: ObservationAuthenticatedImage(
                    source: u,
                    emptyLabel: emptyLabel,
                    height: 112,
                  ),
                ),
              );
            }).toList(),
          ),
      ],
    );
  }

  Widget _kvBlock(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: kObsSlate,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value.trim().isNotEmpty ? value : '—',
          style: GoogleFonts.outfit(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: kObsDark,
          ),
        ),
      ],
    );
  }

  ButtonStyle _actionOutlineStyle(Color color) {
    return OutlinedButton.styleFrom(
      foregroundColor: color,
      backgroundColor: Colors.white,
      side: const BorderSide(color: kObsBorder),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
      ),
    );
  }
}
