import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/models/meta_model.dart';
import '../../../../core/services/meta_service.dart';
import '../../../../core/storage/hive_storage.dart';
import '../../../../core/widgets/custom_dropdown_button2.dart';
import '../../../activities/data/services/activity_upload_service.dart';
import '../../data/datasources/training_report_remote_datasource.dart';
import '../../data/models/training_report_model.dart';
import '../../data/services/pdf_download_service.dart';
import '../../data/services/voice_input_service.dart';
import '../../../tracking/presentation/widgets/gps_guard_dialog.dart';
import '../widgets/observation_photo_widgets.dart';
import '../widgets/training_report_preview_widgets.dart';

typedef TrainingDocumentPickResult = ({
  String fileName,
  Uint8List? bytes,
  String? filePath,
});

class TrainingReportFormPage extends StatefulWidget {
  final TrainingReportModel? existingReport;
  final TrainingReportRemoteDataSource dataSource;
  final VoiceInputService? voiceInputService;
  final PdfDownloadService? pdfDownloadService;
  final Future<TrainingDocumentPickResult?> Function()? pickDocumentOverride;

  const TrainingReportFormPage({
    super.key,
    this.existingReport,
    required this.dataSource,
    this.voiceInputService,
    this.pdfDownloadService,
    this.pickDocumentOverride,
  });

  @override
  State<TrainingReportFormPage> createState() => _TrainingReportFormPageState();
}

class _SessionDraft {
  final String id;
  String trainingType;
  final TextEditingController durationCtrl;
  final TextEditingController availableHcCtrl;
  final TextEditingController attendedHcCtrl;
  final List<String> trainingPhotos;
  final List<String> attendanceSheets;
  final List<TextEditingController> topicCtrls;
  bool uploadingPhoto = false;
  bool uploadingSheet = false;

  _SessionDraft({
    required this.id,
    this.trainingType = 'Classroom',
    int durationMinutes = 0,
    int availableHc = 0,
    int attendedHc = 0,
    List<String>? trainingPhotos,
    List<String>? attendanceSheets,
    List<String>? topics,
  })  : durationCtrl = TextEditingController(
          text: durationMinutes > 0 ? '$durationMinutes' : '0',
        ),
        availableHcCtrl = TextEditingController(
          text: availableHc > 0 ? '$availableHc' : '0',
        ),
        attendedHcCtrl = TextEditingController(
          text: attendedHc > 0 ? '$attendedHc' : '0',
        ),
        trainingPhotos = List<String>.from(trainingPhotos ?? const []),
        attendanceSheets = List<String>.from(attendanceSheets ?? const []),
        topicCtrls = (topics != null && topics.isNotEmpty ? topics : const [''])
            .map((t) => TextEditingController(text: t))
            .toList();

  void dispose() {
    durationCtrl.dispose();
    availableHcCtrl.dispose();
    attendedHcCtrl.dispose();
    for (final c in topicCtrls) {
      c.dispose();
    }
  }

  TrainingSessionModel toModel() {
    return TrainingSessionModel(
      id: id,
      trainingType: trainingType,
      durationMinutes: int.tryParse(durationCtrl.text.trim()) ?? 0,
      availableHc: int.tryParse(availableHcCtrl.text.trim()) ?? 0,
      attendedHc: int.tryParse(attendedHcCtrl.text.trim()) ?? 0,
      trainingPhotos: List<String>.from(trainingPhotos),
      attendanceSheets: List<String>.from(attendanceSheets),
      topics: topicCtrls.map((c) => c.text).toList(),
    );
  }
}

class _TrainingReportFormPageState extends State<TrainingReportFormPage> {
  static const _uuid = Uuid();

  late final VoiceInputService _voiceService;
  late final PdfDownloadService _pdfDownloadService;
  final ImagePicker _imagePicker = ImagePicker();

  late MetaDataModel _meta;
  String? _siteId;
  String _siteName = '';
  String _zoneId = '';
  String _zoneName = '';
  String _clusterId = '';
  String _clusterName = '';

  late String _trainingDateIso;
  late final TextEditingController _trainerCtrl;
  late final TextEditingController _designationCtrl;
  late final TextEditingController _remarksCtrl;
  late final TextEditingController _overallApprovedHcCtrl;
  late final TextEditingController _overallHcCoverageCtrl;

  final List<_SessionDraft> _sessions = [];
  final Map<String, String> _uploadedFileNames = {};
  int _activeSessionIndex = 0;

  int? _listeningTopicSessionIdx;
  int? _listeningTopicIdx;
  String _voiceBaseText = '';
  bool _saving = false;

  bool get _isEditing => widget.existingReport != null;

  @override
  void initState() {
    super.initState();
    _voiceService = widget.voiceInputService ?? NativeVoiceInputService();
    _pdfDownloadService =
        widget.pdfDownloadService ?? NativePdfDownloadService();

    final existing = widget.existingReport;
    _trainingDateIso = (existing != null && existing.trainingDate.isNotEmpty)
        ? existing.trainingDate
        : DateFormat('yyyy-MM-dd').format(DateTime.now());

    _trainerCtrl = TextEditingController(
      text: (existing != null && existing.trainerName.isNotEmpty)
          ? existing.trainerName
          : (HiveStorage.userName ?? ''),
    );
    _designationCtrl = TextEditingController(
      text: (existing != null && existing.designation.isNotEmpty)
          ? existing.designation
          : 'Manager L&D / Trainer',
    );
    _remarksCtrl = TextEditingController(text: existing?.remarks ?? '');
    _overallApprovedHcCtrl = TextEditingController(
      text: existing != null ? '${existing.overallApprovedHc}' : '0',
    );
    _overallHcCoverageCtrl = TextEditingController(
      text: existing != null ? '${existing.overallHcCoverage}' : '0',
    );

    if (existing != null) {
      _siteId = existing.siteId.isNotEmpty ? existing.siteId : null;
      _siteName = existing.siteName;
      _zoneId = existing.zoneId;
      _zoneName = existing.zoneName;
      _clusterId = existing.clusterId;
      _clusterName = existing.clusterName;

      for (final s in existing.sessions) {
        _sessions.add(
          _SessionDraft(
            id: s.id.isNotEmpty ? s.id : _uuid.v4(),
            trainingType: s.trainingType,
            durationMinutes: s.durationMinutes,
            availableHc: s.availableHc,
            attendedHc: s.attendedHc,
            trainingPhotos: s.trainingPhotos,
            attendanceSheets: s.attendanceSheets,
            topics: s.topics,
          ),
        );
      }
    }

    if (_sessions.isEmpty) {
      _sessions.add(_SessionDraft(id: _uuid.v4()));
    }

    _meta = MetaService.instance.meta;
    if (_meta.sites.isEmpty || _meta.units.isEmpty) {
      MetaService.instance.fetchMetadata().then((loaded) {
        if (!mounted) return;
        setState(() {
          _meta = loaded;
          if (_siteId != null && (_zoneName.isEmpty || _clusterName.isEmpty)) {
            _applySelectedSite(_siteId);
          }
        });
      });
    }
  }

  @override
  void dispose() {
    _voiceService.stopListening();
    _trainerCtrl.dispose();
    _designationCtrl.dispose();
    _remarksCtrl.dispose();
    _overallApprovedHcCtrl.dispose();
    _overallHcCoverageCtrl.dispose();
    for (final s in _sessions) {
      s.dispose();
    }
    super.dispose();
  }

  void _applySelectedSite(String? siteId) {
    if (siteId == null || siteId.isEmpty) {
      _siteId = null;
      _siteName = '';
      _zoneId = '';
      _zoneName = '';
      _clusterId = '';
      _clusterName = '';
      return;
    }

    final site = _meta.sites.where((s) => s.id == siteId).firstOrNull;
    _siteId = siteId;
    if (site == null) return;

    _siteName = site.name;
    _zoneId = site.zoneId ?? '';
    _zoneName = site.zoneName ?? '';
    _clusterId = site.clusterId ?? '';
    _clusterName = site.clusterName ?? '';

    if (_zoneId.isEmpty && _zoneName.isNotEmpty) {
      final zone = _meta.zones
          .where((z) => z.name.toLowerCase() == _zoneName.toLowerCase())
          .firstOrNull;
      if (zone != null) _zoneId = zone.id;
    }
    if (_clusterId.isEmpty && _clusterName.isNotEmpty) {
      final cluster = _meta.clusters
          .where((c) => c.name.toLowerCase() == _clusterName.toLowerCase())
          .firstOrNull;
      if (cluster != null) _clusterId = cluster.id;
    }
    if (_zoneName.isEmpty && _zoneId.isNotEmpty) {
      final resolved = _meta.getZoneName(_zoneId);
      if (resolved != '—') _zoneName = resolved;
    }
    if (_clusterName.isEmpty && _clusterId.isNotEmpty) {
      final resolved = _meta.getClusterName(_clusterId);
      if (resolved != '—') _clusterName = resolved;
    }
    if (_zoneId.isEmpty && _clusterId.isNotEmpty) {
      final cluster =
          _meta.clusters.where((c) => c.id == _clusterId).firstOrNull;
      final parentZoneId = cluster?.zoneId ?? cluster?.parentId ?? '';
      if (parentZoneId.isNotEmpty) {
        _zoneId = parentZoneId;
        final resolved = _meta.getZoneName(_zoneId);
        if (resolved != '—') _zoneName = resolved;
      }
    }
  }

  TrainingReportModel _buildReportDraft() {
    return TrainingReportModel(
      id: widget.existingReport?.id ?? '',
      siteId: _siteId ?? '',
      siteName: _siteName,
      zoneId: _zoneId,
      zoneName: _zoneName,
      clusterId: _clusterId,
      clusterName: _clusterName,
      trainingDate: _trainingDateIso,
      trainerName: _trainerCtrl.text.trim(),
      designation: _designationCtrl.text.trim(),
      remarks: _remarksCtrl.text.trim(),
      objective: _remarksCtrl.text.trim().isNotEmpty
          ? _remarksCtrl.text.trim()
          : (widget.existingReport?.objective ?? ''),
      overallApprovedHc:
          int.tryParse(_overallApprovedHcCtrl.text.trim()) ?? 0,
      overallHcCoverage:
          int.tryParse(_overallHcCoverageCtrl.text.trim()) ?? 0,
      sessions: _sessions.map((s) => s.toModel()).toList(),
    );
  }

  String _formatDateForDisplay(String iso) {
    try {
      final dt = DateTime.parse(iso);
      return DateFormat('dd/MM/yyyy').format(dt);
    } catch (_) {
      return iso;
    }
  }

  Future<void> _pickTrainingDate() async {
    DateTime initial;
    try {
      initial = DateTime.parse(_trainingDateIso);
    } catch (_) {
      initial = DateTime.now();
    }
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _trainingDateIso = DateFormat('yyyy-MM-dd').format(picked);
    });
  }

  Future<void> _uploadPickedBytesOrPath(
    int sessionIdx, {
    required bool isAttendanceSheet,
    required String fileName,
    Uint8List? bytes,
    String? filePath,
  }) async {
    final draft = _sessions[sessionIdx];
    setState(() {
      if (isAttendanceSheet) {
        draft.uploadingSheet = true;
      } else {
        draft.uploadingPhoto = true;
      }
    });

    try {
      final url = await widget.dataSource.uploadPhotoUrl(
        fileName: fileName,
        bytes: bytes,
        filePath: filePath,
      );

      if (!mounted) return;
      setState(() {
        if (url.isNotEmpty) {
          _uploadedFileNames[url] = fileName;
        }
        if (isAttendanceSheet) {
          draft.uploadingSheet = false;
          if (url.isNotEmpty) draft.attendanceSheets.add(url);
        } else {
          draft.uploadingPhoto = false;
          if (url.isNotEmpty) draft.trainingPhotos.add(url);
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        draft.uploadingSheet = false;
        draft.uploadingPhoto = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Upload failed: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  Future<void> _pickAndUploadImage(
    int sessionIdx, {
    required bool isAttendanceSheet,
    required ImageSource source,
  }) async {
    try {
      if (source == ImageSource.camera) {
        final allowed = await ensureCameraPermissionWithDisclosure(context);
        if (!allowed || !mounted) return;
      }
      final XFile? picked = await _imagePicker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1600,
      );
      if (picked == null || !mounted) return;
      final Uint8List bytes = await picked.readAsBytes();
      await _uploadPickedBytesOrPath(
        sessionIdx,
        isAttendanceSheet: isAttendanceSheet,
        fileName: picked.name,
        bytes: bytes,
        filePath: picked.path,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Upload failed: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  Future<void> _pickAndUploadDocument(
    int sessionIdx, {
    required bool isAttendanceSheet,
  }) async {
    try {
      String fileName = '';
      Uint8List? bytes;
      String? filePath;

      if (widget.pickDocumentOverride != null) {
        final overridden = await widget.pickDocumentOverride!();
        if (overridden == null || !mounted) return;
        fileName = overridden.fileName;
        bytes = overridden.bytes;
        filePath = overridden.filePath;
      } else {
        final result = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: const [
            ...ActivityUploadService.allowedExtensions,
            'csv',
            'txt',
          ],
          withData: true,
        );
        if (result == null || result.files.isEmpty || !mounted) return;
        final file = result.files.first;
        fileName = file.name;
        bytes = file.bytes;
        filePath = file.path;
        final path = filePath;
        if (bytes == null && path != null && path.isNotEmpty) {
          bytes = await File(path).readAsBytes();
        }
      }

      if (!mounted || fileName.isEmpty) return;
      await _uploadPickedBytesOrPath(
        sessionIdx,
        isAttendanceSheet: isAttendanceSheet,
        fileName: fileName,
        bytes: bytes,
        filePath: filePath,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Document upload failed: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  Future<void> _showAddMediaSheet(
    int sessionIdx, {
    required bool isAttendanceSheet,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isAttendanceSheet
                    ? 'Add Attendance Sheet / Document'
                    : 'Add Training Photo / Document',
                style: GoogleFonts.outfit(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: kObsDark,
                ),
              ),
              const SizedBox(height: 10),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: const Icon(
                  Icons.photo_library_outlined,
                  color: kObsOrange,
                ),
                title: Text(
                  'Choose Image from Gallery',
                  style: GoogleFonts.outfit(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: kObsDark,
                  ),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickAndUploadImage(
                    sessionIdx,
                    isAttendanceSheet: isAttendanceSheet,
                    source: ImageSource.gallery,
                  );
                },
              ),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: const Icon(
                  Icons.upload_file_outlined,
                  color: kObsOrange,
                ),
                title: Text(
                  'Choose Document (PDF, Excel, Word, CSV)',
                  style: GoogleFonts.outfit(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: kObsDark,
                  ),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickAndUploadDocument(
                    sessionIdx,
                    isAttendanceSheet: isAttendanceSheet,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _toggleTopicVoiceInput(int sessionIdx, int topicIdx) async {
    final isSame = _listeningTopicSessionIdx == sessionIdx &&
        _listeningTopicIdx == topicIdx;
    if (isSame) {
      await _voiceService.stopListening();
      if (!mounted) return;
      setState(() {
        _listeningTopicSessionIdx = null;
        _listeningTopicIdx = null;
      });
      return;
    }

    await _voiceService.stopListening();
    if (!mounted) return;
    // Injected fakes in tests skip the OS microphone prompt.
    if (widget.voiceInputService == null) {
      final allowed = await ensureMicrophonePermissionWithDisclosure(context);
      if (!allowed || !mounted) return;
    }
    final ctrl = _sessions[sessionIdx].topicCtrls[topicIdx];
    _voiceBaseText = ctrl.text.trim();

    setState(() {
      _listeningTopicSessionIdx = sessionIdx;
      _listeningTopicIdx = topicIdx;
    });

    final ok = await _voiceService.startListening(
      onResult: (spoken) {
        if (!mounted) return;
        final combined =
            _voiceBaseText.isEmpty ? spoken : '$_voiceBaseText $spoken';
        ctrl.text = combined;
        ctrl.selection = TextSelection.fromPosition(
          TextPosition(offset: ctrl.text.length),
        );
        setState(() {});
      },
      onDone: () {
        if (!mounted) return;
        setState(() {
          _listeningTopicSessionIdx = null;
          _listeningTopicIdx = null;
        });
      },
      onError: (msg) {
        if (!mounted) return;
        setState(() {
          _listeningTopicSessionIdx = null;
          _listeningTopicIdx = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: Colors.red.shade700),
        );
      },
    );

    if (!ok && mounted) {
      setState(() {
        _listeningTopicSessionIdx = null;
        _listeningTopicIdx = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Microphone / Speech permission unavailable on this device.',
          ),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  Future<void> _saveReport() async {
    if (_siteId == null || _siteId!.isEmpty || _siteName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select Site Name.')),
      );
      return;
    }
    if (_trainerCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter Trainer Name.')),
      );
      return;
    }

    FocusScope.of(context).unfocus();
    final report = _buildReportDraft();
    setState(() => _saving = true);
    try {
      final TrainingReportModel saved;
      if (_isEditing && widget.existingReport!.id.isNotEmpty) {
        saved = await widget.dataSource.updateReport(
          widget.existingReport!.id,
          report.toPayloadJson(),
        );
      } else {
        saved = await widget.dataSource.createReport(report.toPayloadJson());
      }
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save report: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  void _openPdfPreview() {
    showTrainingReportPdfModal(
      context,
      report: _buildReportDraft(),
      pdfDownloadService: _pdfDownloadService,
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = _buildReportDraft();
    final safeSessionIdx = _activeSessionIndex.clamp(0, _sessions.length - 1);
    final activeDraft = _sessions[safeSessionIdx];
    final activeSessionModel = activeDraft.toModel();
    final isWide = MediaQuery.of(context).size.width >= 680;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        leadingWidth: 108,
        leading: TextButton.icon(
          onPressed: () => Navigator.of(context).pop(false),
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
          _isEditing ? 'Edit Training Report' : 'New Training Report',
          style: GoogleFonts.outfit(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: kObsDark,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Preview / PDF',
            onPressed: _openPdfPreview,
            icon: const Icon(Icons.picture_as_pdf_outlined, color: kObsOrange),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10, top: 8, bottom: 8),
            child: ElevatedButton(
              onPressed: _saving ? null : _saveReport,
              style: ElevatedButton.styleFrom(
                backgroundColor: kObsOrange,
                foregroundColor: Colors.white,
                disabledBackgroundColor: kObsOrange.withValues(alpha: 0.78),
                disabledForegroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      'Save Report',
                      style: GoogleFonts.outfit(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 96),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildSection1ReportDetails(isWide),
              const SizedBox(height: 14),
              _buildSection2Sessions(
                safeSessionIdx,
                activeDraft,
                activeSessionModel,
                isWide,
              ),
              const SizedBox(height: 14),
              _buildSection3OverallSummary(report, isWide),
              const SizedBox(height: 14),
              _buildSection4StructurePreview(report),
              const SizedBox(height: 14),
              _buildSection5GenerateFinal(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSection1ReportDetails(bool isWide) {
    final siteField = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldLabel('Site Name *'),
        const SizedBox(height: 6),
        CustomDropdownButton2<String>(
          options: _meta.sites
              .map((s) => DropdownItemOption<String>(value: s.id, label: s.name))
              .toList(),
          selectedValue: _meta.sites.any((s) => s.id == _siteId) ? _siteId : null,
          placeholder: 'Select Site',
          enableSearch: true,
          searchHint: 'Search site...',
          buttonHeight: 46,
          onSelect: (siteId) {
            setState(() => _applySelectedSite(siteId));
          },
        ),
      ],
    );

    final dateField = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldLabel('Training Date *'),
        const SizedBox(height: 6),
        InkWell(
          onTap: _pickTrainingDate,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: kObsBorder),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _formatDateForDisplay(_trainingDateIso),
                    style: GoogleFonts.outfit(
                      fontSize: 13.5,
                      color: kObsDark,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const Icon(
                  Icons.calendar_today_outlined,
                  size: 16,
                  color: kObsSlate,
                ),
              ],
            ),
          ),
        ),
      ],
    );

    final trainerField = _textInputField(
      label: 'Trainer Name *',
      controller: _trainerCtrl,
      hint: 'Enter trainer name',
    );
    final designationField = _textInputField(
      label: 'Designation',
      controller: _designationCtrl,
      hint: 'Manager L&D / Trainer',
    );

    final zoneField = _readOnlyBox(
      label: 'Zone',
      value: _zoneName.isNotEmpty ? _zoneName : 'Select Site First',
      hasValue: _zoneName.isNotEmpty,
    );
    final clusterField = _readOnlyBox(
      label: 'Cluster',
      value: _clusterName.isNotEmpty ? _clusterName : 'Select Site First',
      hasValue: _clusterName.isNotEmpty,
    );

    return _sectionCard(
      icon: Icons.apartment_rounded,
      title: '1. Report Details',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _twoOrOneCol(isWide, siteField, dateField),
          const SizedBox(height: 12),
          _twoOrOneCol(isWide, trainerField, designationField),
          const SizedBox(height: 12),
          _twoOrOneCol(isWide, zoneField, clusterField),
          const SizedBox(height: 12),
          _fieldLabel('Training Details / Remarks'),
          const SizedBox(height: 6),
          TextField(
            controller: _remarksCtrl,
            maxLines: 3,
            onChanged: (_) => setState(() {}),
            style: GoogleFonts.outfit(fontSize: 13.5, color: kObsDark),
            decoration: _inputDecoration(
              'Briefly Describe The Overall Training Context, Activity Or Key Focus.',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSection2Sessions(
    int safeIdx,
    _SessionDraft draft,
    TrainingSessionModel model,
    bool isWide,
  ) {
    final typeField = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldLabel('Training Type'),
        const SizedBox(height: 6),
        CustomDropdownButton2<String>(
          options: kTrainingSessionTypes
              .map((t) => DropdownItemOption<String>(value: t, label: t))
              .toList(),
          selectedValue: kTrainingSessionTypes.contains(draft.trainingType)
              ? draft.trainingType
              : kTrainingSessionTypes.first,
          placeholder: 'Select Type',
          buttonHeight: 46,
          onSelect: (v) {
            if (v != null) {
              setState(() => draft.trainingType = v);
            }
          },
        ),
      ],
    );

    final durationField = _numberInputField(
      fieldKey: ValueKey('session_${safeIdx}_duration'),
      label: 'Duration (Minutes)',
      controller: draft.durationCtrl,
    );
    final availField = _numberInputField(
      fieldKey: ValueKey('session_${safeIdx}_available'),
      label: 'Currently Available HC',
      controller: draft.availableHcCtrl,
    );
    final attendedField = _numberInputField(
      fieldKey: ValueKey('session_${safeIdx}_attended'),
      label: 'Attended HC',
      controller: draft.attendedHcCtrl,
    );

    final photosBox = _mediaUploadCard(
      title: 'Training Photos',
      addLabel: 'Add Photos',
      emptyLabel: 'No Photos Yet',
      urls: draft.trainingPhotos,
      uploading: draft.uploadingPhoto,
      onAddGallery: () => _showAddMediaSheet(
        safeIdx,
        isAttendanceSheet: false,
      ),
      onAddCamera: () => _pickAndUploadImage(
        safeIdx,
        isAttendanceSheet: false,
        source: ImageSource.camera,
      ),
      onRemove: (i) => setState(() => draft.trainingPhotos.removeAt(i)),
    );

    final sheetsBox = _mediaUploadCard(
      title: 'Attendance Sheets',
      addLabel: 'Add Sheet',
      emptyLabel: 'No Sheets Yet',
      urls: draft.attendanceSheets,
      uploading: draft.uploadingSheet,
      onAddGallery: () => _showAddMediaSheet(
        safeIdx,
        isAttendanceSheet: true,
      ),
      onAddCamera: () => _pickAndUploadImage(
        safeIdx,
        isAttendanceSheet: true,
        source: ImageSource.camera,
      ),
      onRemove: (i) => setState(() => draft.attendanceSheets.removeAt(i)),
    );

    return _sectionCard(
      title: '2. Training Sessions',
      trailing: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          OutlinedButton.icon(
            onPressed: () {
              setState(() {
                _sessions.add(_SessionDraft(id: _uuid.v4()));
                _activeSessionIndex = _sessions.length - 1;
              });
            },
            icon: const Icon(Icons.add_rounded, size: 16),
            label: Text(
              'Add Session',
              style: GoogleFonts.outfit(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: kObsOrange,
              side: const BorderSide(color: kObsBorder),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 34),
            ),
          ),
          OutlinedButton.icon(
            onPressed: _sessions.length > 1
                ? () {
                    setState(() {
                      final removed = _sessions.removeAt(safeIdx);
                      removed.dispose();
                      if (_activeSessionIndex >= _sessions.length) {
                        _activeSessionIndex = _sessions.length - 1;
                      }
                    });
                  }
                : null,
            icon: const Icon(Icons.delete_outline_rounded, size: 16),
            label: Text(
              'Delete Session',
              style: GoogleFonts.outfit(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.red.shade600,
              side: const BorderSide(color: kObsBorder),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 34),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: List.generate(_sessions.length, (i) {
                final selected = i == safeIdx;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InkWell(
                    onTap: () => setState(() => _activeSessionIndex = i),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: selected ? kObsOrangeLight : Colors.white,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: selected ? kObsOrange : kObsBorder,
                          width: selected ? 1.4 : 1,
                        ),
                      ),
                      child: Text(
                        'Session ${i + 1}',
                        style: GoogleFonts.outfit(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: selected ? kObsOrange : kObsSlate,
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
          const SizedBox(height: 14),
          _twoOrOneCol(isWide, typeField, durationField),
          const SizedBox(height: 12),
          _twoOrOneCol(isWide, availField, attendedField),
          const SizedBox(height: 12),
          _twoOrOneCol(isWide, photosBox, sheetsBox),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _fieldLabel('Training Topics *')),
              OutlinedButton.icon(
                onPressed: () {
                  setState(() {
                    draft.topicCtrls.add(TextEditingController());
                  });
                },
                icon: const Icon(Icons.add_rounded, size: 15),
                label: Text(
                  'Add Topic',
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: kObsOrange,
                  side: const BorderSide(color: kObsBorder),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(0, 34),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...List.generate(draft.topicCtrls.length, (topicIdx) {
            final isListening = _listeningTopicSessionIdx == safeIdx &&
                _listeningTopicIdx == topicIdx;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: ValueKey('topic_${safeIdx}_$topicIdx'),
                      controller: draft.topicCtrls[topicIdx],
                      onChanged: (_) => setState(() {}),
                      style:
                          GoogleFonts.outfit(fontSize: 13.5, color: kObsDark),
                      decoration: _inputDecoration(
                        'Type Or Speak The Training Topic...',
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    key: ValueKey('speak_${safeIdx}_$topicIdx'),
                    onPressed: () =>
                        _toggleTopicVoiceInput(safeIdx, topicIdx),
                    icon: Icon(
                      isListening ? Icons.stop_rounded : Icons.mic_none_rounded,
                      size: 16,
                      color: isListening ? Colors.red.shade700 : kObsOrange,
                    ),
                    label: Text(
                      isListening ? 'Stop' : 'Speak',
                      style: GoogleFonts.outfit(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color:
                            isListening ? Colors.red.shade700 : kObsOrange,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      backgroundColor:
                          isListening ? Colors.red.shade50 : Colors.white,
                      side: BorderSide(
                        color:
                            isListening ? Colors.red.shade300 : kObsBorder,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 10,
                      ),
                      minimumSize: const Size(0, 44),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    onPressed: draft.topicCtrls.length > 1
                        ? () {
                            setState(() {
                              final removed =
                                  draft.topicCtrls.removeAt(topicIdx);
                              removed.dispose();
                            });
                          }
                        : () {
                            setState(() {
                              draft.topicCtrls[topicIdx].clear();
                            });
                          },
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 19,
                      color: kObsOrange,
                    ),
                    tooltip: 'Remove topic',
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              const spacing = 8.0;
              final cols = constraints.maxWidth >= 600 ? 5 : 2;
              final tileWidth =
                  (constraints.maxWidth - spacing * (cols - 1)) / cols;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  _metricBox('Pending HC', '${model.pendingHc}', tileWidth),
                  _metricBox('Coverage', '${model.coveragePercent}%', tileWidth),
                  _metricBox(
                    'Topics',
                    '${model.nonEmptyTopics.length}',
                    tileWidth,
                  ),
                  _metricBox(
                    'Photos',
                    '${model.trainingPhotos.length}',
                    tileWidth,
                  ),
                  _metricBox(
                    'Attendance',
                    '${model.attendanceSheets.length}',
                    tileWidth,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: (model.coveragePercent / 100.0).clamp(0.0, 1.0),
              minHeight: 7,
              backgroundColor: const Color(0xFFE2E8F0),
              valueColor: const AlwaysStoppedAnimation<Color>(kTrAmber),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSection3OverallSummary(TrainingReportModel report, bool isWide) {
    final approvedField = _numberInputField(
      fieldKey: const ValueKey('overall_approved_hc'),
      label: 'Overall Approved Head Count *',
      controller: _overallApprovedHcCtrl,
    );
    final coverageField = _numberInputField(
      fieldKey: const ValueKey('overall_hc_coverage'),
      label: 'Overall HC Coverage *',
      controller: _overallHcCoverageCtrl,
    );

    return _sectionCard(
      title: '3. Overall Training Summary',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _twoOrOneCol(isWide, approvedField, coverageField),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              const spacing = 8.0;
              final cols = constraints.maxWidth >= 600 ? 5 : 2;
              final tileWidth =
                  (constraints.maxWidth - spacing * (cols - 1)) / cols;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  _metricBox(
                    'Total Sessions',
                    '${report.totalSessions}',
                    tileWidth,
                  ),
                  _metricBox(
                    'Overall Approved HC',
                    '${report.overallApprovedHc}',
                    tileWidth,
                  ),
                  _metricBox(
                    'Overall HC Coverage',
                    '${report.overallHcCoverage}',
                    tileWidth,
                  ),
                  _metricBox(
                    'Pending HC · AUTO',
                    '${report.overallPendingHc}',
                    tileWidth,
                  ),
                  _metricBox(
                    'Percentage · AUTO',
                    '${report.overallCoveragePercent}%',
                    tileWidth,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: (report.overallCoveragePercent / 100.0).clamp(0.0, 1.0),
              minHeight: 8,
              backgroundColor: const Color(0xFFE2E8F0),
              valueColor: const AlwaysStoppedAnimation<Color>(kTrAmber),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${report.totalTopics} Topic(S) · ${report.totalPhotos} Training Photo(S) · '
            '${report.totalAttendanceSheets} Attendance Sheet(S) · '
            '${report.totalDurationMinutes} Total Training Minute(S)',
            style: GoogleFonts.outfit(
              fontSize: 12,
              color: kObsSlate,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSection4StructurePreview(TrainingReportModel report) {
    return _sectionCard(
      title: '4. Report Structure Preview',
      subtitle:
          'Review Every Report Page Before Generating The Final PDF. Use The Page List Or Previous / Next To Check The Complete Report.',
      child: TrainingReportStructurePreview(report: report),
    );
  }

  Widget _buildSection5GenerateFinal() {
    return _sectionCard(
      title: '5. Generate Final Report',
      subtitle:
          'Review The Structure Preview Above, Then Save The Report Or Generate A Printable PDF.',
      child: Wrap(
        alignment: WrapAlignment.end,
        spacing: 10,
        runSpacing: 10,
        children: [
          OutlinedButton.icon(
            onPressed: _openPdfPreview,
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
            label: Text(
              'Generate PDF',
              style: GoogleFonts.outfit(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: kObsOrange,
              side: const BorderSide(color: kObsBorder),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          ElevatedButton.icon(
            onPressed: _saving ? null : _saveReport,
            icon: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.save_outlined, size: 17),
            label: Text(
              _saving ? 'Saving...' : 'Save & Return',
              style: GoogleFonts.outfit(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: kObsOrange,
              foregroundColor: Colors.white,
              disabledBackgroundColor: kObsOrange.withValues(alpha: 0.78),
              disabledForegroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _mediaUploadCard({
    required String title,
    required String addLabel,
    required String emptyLabel,
    required List<String> urls,
    required bool uploading,
    required VoidCallback onAddGallery,
    required VoidCallback onAddCamera,
    required ValueChanged<int> onRemove,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kObsBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: GoogleFonts.outfit(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: kObsDark,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: uploading ? null : onAddGallery,
                  icon: const Icon(Icons.photo_library_outlined, size: 15),
                  label: Text(
                    addLabel,
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kObsOrange,
                    side: const BorderSide(color: kObsBorder),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: uploading ? null : onAddCamera,
                  icon: const Icon(Icons.camera_alt_outlined, size: 15),
                  label: Text(
                    'Camera',
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kObsOrange,
                    side: const BorderSide(color: kObsBorder),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (uploading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: kObsOrange,
                  ),
                ),
              ),
            )
          else if (urls.isEmpty)
            Container(
              height: 82,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: kObsBorder),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.camera_alt_outlined,
                    size: 18,
                    color: Color(0xFF94A3B8),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    emptyLabel,
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      color: const Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: List.generate(urls.length, (i) {
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    SizedBox(
                      width: 68,
                      height: 68,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: ObservationAuthenticatedImage(
                          source: urls[i],
                          fileName: _uploadedFileNames[urls[i]],
                          emptyLabel: 'File',
                          height: 68,
                        ),
                      ),
                    ),
                    Positioned(
                      top: -6,
                      right: -6,
                      child: InkWell(
                        onTap: () => onRemove(i),
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: const BoxDecoration(
                            color: Color(0xFF334155),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.close_rounded,
                            size: 13,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              }),
            ),
        ],
      ),
    );
  }

  Widget _sectionCard({
    IconData? icon,
    required String title,
    String? subtitle,
    Widget? trailing,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kObsBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: kObsOrangeLight,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(icon, size: 17, color: kObsOrange),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      title,
                      style: GoogleFonts.outfit(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: kObsDark,
                      ),
                    ),
                  ),
                ],
              ),
              if (trailing != null) trailing,
            ],
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: GoogleFonts.outfit(
                fontSize: 12,
                color: kObsSlate,
              ),
            ),
          ],
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Divider(height: 1, color: Color(0xFFF1F5F9)),
          ),
          child,
        ],
      ),
    );
  }

  Widget _twoOrOneCol(bool isWide, Widget left, Widget right) {
    if (isWide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: left),
          const SizedBox(width: 12),
          Expanded(child: right),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        left,
        const SizedBox(height: 12),
        right,
      ],
    );
  }

  Widget _textInputField({
    required String label,
    required TextEditingController controller,
    required String hint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldLabel(label),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          onChanged: (_) => setState(() {}),
          style: GoogleFonts.outfit(fontSize: 13.5, color: kObsDark),
          decoration: _inputDecoration(hint),
        ),
      ],
    );
  }

  Widget _numberInputField({
    Key? fieldKey,
    required String label,
    required TextEditingController controller,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldLabel(label),
        const SizedBox(height: 6),
        TextField(
          key: fieldKey,
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(
            decimal: false,
            signed: false,
          ),
          autocorrect: false,
          enableSuggestions: false,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            TextInputFormatter.withFunction((oldValue, newValue) {
              final normalized = newValue.text.replaceFirst(
                RegExp(r'^0+(?=\d)'),
                '',
              );
              if (normalized == newValue.text) return newValue;
              return TextEditingValue(
                text: normalized,
                selection: TextSelection.collapsed(offset: normalized.length),
              );
            }),
          ],
          onChanged: (_) => setState(() {}),
          style: GoogleFonts.outfit(fontSize: 13.5, color: kObsDark),
          decoration: _inputDecoration('0'),
        ),
      ],
    );
  }

  Widget _readOnlyBox({
    required String label,
    required String value,
    required bool hasValue,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldLabel(label),
        const SizedBox(height: 6),
        Container(
          height: 46,
          width: double.infinity,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: kObsBorder),
          ),
          child: Text(
            value,
            style: GoogleFonts.outfit(
              fontSize: 13.5,
              color: hasValue ? kObsDark : const Color(0xFF94A3B8),
              fontWeight: hasValue ? FontWeight.w500 : FontWeight.w400,
            ),
          ),
        ),
      ],
    );
  }

  Widget _metricBox(String label, String value, double width) {
    return SizedBox(
      width: width,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFFAFAFA),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: kObsBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: GoogleFonts.outfit(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: kObsSlate,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: GoogleFonts.outfit(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: kObsDark,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fieldLabel(String text) {
    return Text(
      text,
      style: GoogleFonts.outfit(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: kObsDark,
      ),
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: GoogleFonts.outfit(
        fontSize: 13.5,
        color: const Color(0xFF94A3B8),
      ),
      filled: true,
      fillColor: Colors.white,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: kObsBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: kObsOrange, width: 1.4),
      ),
    );
  }
}
