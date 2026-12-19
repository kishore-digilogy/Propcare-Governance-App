import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/models/meta_model.dart';
import '../../../../core/services/meta_service.dart';
import '../../../../core/storage/hive_storage.dart';
import '../../../../core/widgets/custom_dropdown_button2.dart';
import '../../data/datasources/site_observation_remote_datasource.dart';
import '../../data/models/site_observation_model.dart';
import '../../data/services/voice_input_service.dart';
import '../../../tracking/presentation/widgets/gps_guard_dialog.dart';
import '../widgets/observation_photo_widgets.dart';

class TrainingObservationFormPage extends StatefulWidget {
  final SiteObservationReportModel? existingReport;
  final SiteObservationRemoteDataSource dataSource;
  final VoiceInputService? voiceInputService;

  const TrainingObservationFormPage({
    super.key,
    this.existingReport,
    required this.dataSource,
    this.voiceInputService,
  });

  @override
  State<TrainingObservationFormPage> createState() =>
      _TrainingObservationFormPageState();
}

class _ObservationItemDraft {
  final String id;
  final TextEditingController areaCtrl;
  final TextEditingController locationCtrl;
  final TextEditingController observationCtrl;
  final TextEditingController responsibleCtrl;
  final TextEditingController remarksCtrl;
  String category;
  String severity;
  String status;
  String? beforePhoto;
  String? afterPhoto;
  bool uploadingBefore = false;
  bool uploadingAfter = false;

  _ObservationItemDraft({
    required this.id,
    String area = '',
    String location = '',
    String observation = '',
    String responsible = '',
    String remarks = '',
    this.category = 'Safety',
    this.severity = 'Medium',
    this.status = 'Open',
    this.beforePhoto,
    this.afterPhoto,
  })  : areaCtrl = TextEditingController(text: area),
        locationCtrl = TextEditingController(text: location),
        observationCtrl = TextEditingController(text: observation),
        responsibleCtrl = TextEditingController(text: responsible),
        remarksCtrl = TextEditingController(text: remarks);

  void dispose() {
    areaCtrl.dispose();
    locationCtrl.dispose();
    observationCtrl.dispose();
    responsibleCtrl.dispose();
    remarksCtrl.dispose();
  }

  SiteObservationItemModel toModel() => SiteObservationItemModel(
        id: id,
        area: areaCtrl.text.trim(),
        location: locationCtrl.text.trim(),
        observation: observationCtrl.text.trim(),
        category: category,
        severity: severity,
        responsible: responsibleCtrl.text.trim(),
        status: status,
        beforePhoto: beforePhoto,
        afterPhoto: afterPhoto,
        remarks: remarksCtrl.text.trim(),
      );
}

class _TrainingObservationFormPageState
    extends State<TrainingObservationFormPage> {
  static const _uuid = Uuid();

  late final TextEditingController _inspectorCtrl;
  late final VoiceInputService _voiceService;
  final ImagePicker _imagePicker = ImagePicker();

  late MetaDataModel _meta;
  String? _siteId;
  String _siteName = '';
  String _zoneId = '';
  String _zoneName = '';
  String _clusterId = '';
  String _clusterName = '';

  final List<_ObservationItemDraft> _items = [];
  int? _listeningItemIndex;
  String _voiceBaseText = '';
  bool _submitting = false;

  bool get _isEditing => widget.existingReport != null;

  @override
  void initState() {
    super.initState();
    _voiceService = widget.voiceInputService ?? NativeVoiceInputService();
    final existing = widget.existingReport;

    _inspectorCtrl = TextEditingController(
      text: existing != null && existing.inspectorName.isNotEmpty
          ? existing.inspectorName
          : (HiveStorage.userName ?? ''),
    );

    if (existing != null) {
      _siteId = existing.siteId.isNotEmpty ? existing.siteId : null;
      _siteName = existing.siteName;
      _zoneId = existing.zoneId;
      _zoneName = existing.zoneName;
      _clusterId = existing.clusterId;
      _clusterName = existing.clusterName;

      if (existing.items.isNotEmpty) {
        for (final it in existing.items) {
          _items.add(
            _ObservationItemDraft(
              id: it.id.isNotEmpty ? it.id : _uuid.v4(),
              area: it.area,
              location: it.location,
              observation: it.observation,
              responsible: it.responsible,
              remarks: it.remarks,
              category: it.category,
              severity: it.severity,
              status: it.status,
              beforePhoto: it.beforePhoto,
              afterPhoto: it.afterPhoto,
            ),
          );
        }
      }
    }

    if (_items.isEmpty) {
      _items.add(_ObservationItemDraft(id: _uuid.v4()));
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
    _inspectorCtrl.dispose();
    for (final item in _items) {
      item.dispose();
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

  Future<void> _toggleVoiceInput(int index) async {
    if (_listeningItemIndex == index) {
      await _voiceService.stopListening();
      if (!mounted) return;
      setState(() => _listeningItemIndex = null);
      return;
    }

    if (_listeningItemIndex != null) {
      await _voiceService.stopListening();
    }

    if (!mounted) return;
    // Injected fakes in tests skip the OS microphone prompt.
    if (widget.voiceInputService == null) {
      final allowed = await ensureMicrophonePermissionWithDisclosure(context);
      if (!allowed || !mounted) return;
    }

    final draft = _items[index];
    _voiceBaseText = draft.observationCtrl.text.trim();

    setState(() => _listeningItemIndex = index);

    final started = await _voiceService.startListening(
      onResult: (spoken) {
        if (!mounted || index >= _items.length) return;
        final combined =
            _voiceBaseText.isEmpty ? spoken : '$_voiceBaseText $spoken';
        _items[index].observationCtrl.value = TextEditingValue(
          text: combined,
          selection: TextSelection.collapsed(offset: combined.length),
        );
      },
      onError: (err) {
        if (!mounted) return;
        setState(() => _listeningItemIndex = null);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(err, style: GoogleFonts.outfit()),
            behavior: SnackBarBehavior.floating,
          ),
        );
      },
      onDone: () {
        if (!mounted) return;
        setState(() => _listeningItemIndex = null);
      },
    );

    if (!started && mounted) {
      setState(() => _listeningItemIndex = null);
    }
  }

  Future<void> _pickAndUploadPhoto({
    required int index,
    required bool isBefore,
    required ImageSource source,
  }) async {
    try {
      if (source == ImageSource.camera) {
        final allowed = await ensureCameraPermissionWithDisclosure(context);
        if (!allowed || !mounted) return;
      }
      final picked = await _imagePicker.pickImage(
        source: source,
        imageQuality: 80,
        maxWidth: 1600,
      );
      if (picked == null || !mounted) return;

      setState(() {
        if (isBefore) {
          _items[index].uploadingBefore = true;
        } else {
          _items[index].uploadingAfter = true;
        }
      });

      final bytes = await picked.readAsBytes();
      final url = await widget.dataSource.uploadPhotoUrl(
        fileName: picked.name.isNotEmpty
            ? picked.name
            : 'observation_${DateTime.now().millisecondsSinceEpoch}.jpg',
        bytes: bytes,
        filePath: picked.path,
      );

      if (!mounted) return;
      setState(() {
        if (isBefore) {
          _items[index].beforePhoto = url;
          _items[index].uploadingBefore = false;
        } else {
          _items[index].afterPhoto = url;
          _items[index].uploadingAfter = false;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (isBefore) {
          _items[index].uploadingBefore = false;
        } else {
          _items[index].uploadingAfter = false;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Image upload failed: $e',
            style: GoogleFonts.outfit(),
          ),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (_listeningItemIndex != null) {
      await _voiceService.stopListening();
      if (mounted) setState(() => _listeningItemIndex = null);
    }

    if (_inspectorCtrl.text.trim().isEmpty) {
      _showError('Please enter inspector name.');
      return;
    }
    if (_siteId == null || _siteId!.isEmpty || _siteName.isEmpty) {
      _showError('Please select a site.');
      return;
    }
    if (_items.any((i) => i.uploadingBefore || i.uploadingAfter)) {
      _showError('Please wait for photo uploads to finish.');
      return;
    }
    for (int idx = 0; idx < _items.length; idx++) {
      if (_items[idx].observationCtrl.text.trim().isEmpty) {
        _showError('Please enter Observation Point for Observation ${idx + 1}.');
        return;
      }
    }

    setState(() => _submitting = true);
    try {
      final payload = {
        'inspectorName': _inspectorCtrl.text.trim(),
        'siteId': _siteId!,
        'siteName': _siteName,
        'zoneId': _zoneId,
        'zoneName': _zoneName,
        'clusterId': _clusterId,
        'clusterName': _clusterName,
        // Photos uploaded via /uploads → send {id} (or null if not uploaded).
        'items': _items.map((e) => e.toModel().toPayloadJson()).toList(),
      };

      final saved = _isEditing
          ? await widget.dataSource
              .updateReport(widget.existingReport!.id, payload)
          : await widget.dataSource.createReport(payload);

      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showError('Failed to save observation report: $e');
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: GoogleFonts.outfit()),
        backgroundColor: const Color(0xFFDC2626),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  List<DropdownItemOption<String?>> _buildSiteOptions() {
    final source = _meta.liveSites.isNotEmpty ? _meta.liveSites : _meta.sites;
    final sorted = List<MetaSiteModel>.from(source)
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final options = <DropdownItemOption<String?>>[
      const DropdownItemOption(value: null, label: 'Select Site'),
    ];
    final seen = <String>{};
    if (_siteId != null &&
        _siteId!.isNotEmpty &&
        !sorted.any((s) => s.id == _siteId)) {
      seen.add(_siteId!);
      options.add(DropdownItemOption(value: _siteId, label: _siteName));
    }
    for (final s in sorted) {
      if (s.id.isNotEmpty && seen.add(s.id)) {
        options.add(DropdownItemOption(value: s.id, label: s.name));
      }
    }
    return options;
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          text,
          style: GoogleFonts.outfit(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: kObsDark,
          ),
        ),
      );

  InputDecoration _inputDec(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: GoogleFonts.outfit(
          fontSize: 13,
          color: const Color(0xFF94A3B8),
        ),
        filled: true,
        fillColor: Colors.white,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: kObsOrange, width: 1.4),
        ),
      );

  Widget _sectionHeader({
    required IconData icon,
    required String title,
    required String stepLabel,
  }) {
    return Row(
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: kObsOrangeLight,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 17, color: kObsOrange),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: GoogleFonts.outfit(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: kObsDark,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: kObsBorder),
          ),
          child: Text(
            stepLabel,
            style: GoogleFonts.outfit(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: kObsSlate,
            ),
          ),
        ),
      ],
    );
  }

  Widget _readOnlyBox(String value, String fallback) {
    final display = value.trim().isNotEmpty ? value.trim() : fallback;
    final hasValue = value.trim().isNotEmpty;
    return Container(
      width: double.infinity,
      height: 42,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kObsBorder),
      ),
      child: Text(
        display,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.outfit(
          fontSize: 13,
          fontWeight: hasValue ? FontWeight.w600 : FontWeight.w400,
          color: hasValue ? kObsDark : kObsSlate,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final siteOptions = _buildSiteOptions();

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                children: [
                  InkWell(
                    onTap: () => Navigator.of(context).pop(),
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
                  Text(
                    _isEditing
                        ? 'Edit Observation Report'
                        : 'New Observation Report',
                    style: GoogleFonts.outfit(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: kObsDark,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Capture The Finding For This Site, Then Submit To Return To The List.',
                    style: GoogleFonts.outfit(
                      fontSize: 12.5,
                      color: kObsSlate,
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ── Section 1: Site Information ───────────────────────────
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: kObsBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _sectionHeader(
                          icon: Icons.apartment_rounded,
                          title: '1. Site Information',
                          stepLabel: 'Section 1 Of 2',
                        ),
                        const SizedBox(height: 14),
                        _label('Inspector Name'),
                        TextField(
                          controller: _inspectorCtrl,
                          style: GoogleFonts.outfit(fontSize: 13, color: kObsDark),
                          decoration: _inputDec('Enter inspector name'),
                        ),
                        const SizedBox(height: 14),
                        _label('Site Name'),
                        CustomDropdownButton2<String?>(
                          selectedValue: _siteId,
                          options: siteOptions,
                          placeholder: 'Select Site',
                          buttonHeight: 42,
                          maxHeight: 260,
                          enableSearch: true,
                          searchHint: 'Search site...',
                          onSelect: (val) {
                            setState(() => _applySelectedSite(val));
                          },
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _label('Zone'),
                                  _readOnlyBox(_zoneName, 'Select Site First'),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _label('Cluster'),
                                  _readOnlyBox(
                                      _clusterName, 'Select Site First'),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ── Section 2: Observation Entry ──────────────────────────
                  for (int i = 0; i < _items.length; i++) ...[
                    _buildObservationCard(i),
                    const SizedBox(height: 14),
                  ],

                  OutlinedButton.icon(
                    onPressed: () {
                      setState(() {
                        _items.add(_ObservationItemDraft(id: _uuid.v4()));
                      });
                    },
                    icon: const Icon(Icons.add_rounded,
                        size: 18, color: kObsOrange),
                    label: Text(
                      'Add Another Observation',
                      style: GoogleFonts.outfit(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: kObsOrange,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFFFDBA74)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),

                  SizedBox(
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: _submitting ? null : _submit,
                      icon: _submitting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.assignment_turned_in_outlined,
                              size: 18),
                      label: Text(
                        _submitting
                            ? (_isEditing ? 'Updating...' : 'Submitting...')
                            : (_isEditing
                                ? 'Update Observation'
                                : 'Submit Observation'),
                        style: GoogleFonts.outfit(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kObsOrange,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildObservationCard(int index) {
    final item = _items[index];
    final isListening = _listeningItemIndex == index;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kObsBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _sectionHeader(
                  icon: Icons.visibility_outlined,
                  title: index == 0
                      ? '2. Observation Entry'
                      : 'Observation ${index + 1}',
                  stepLabel: _items.length == 1
                      ? 'Section 2 Of 2'
                      : 'Item ${index + 1} Of ${_items.length}',
                ),
              ),
              if (_items.length > 1) ...[
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Remove observation',
                  onPressed: () {
                    setState(() {
                      if (_listeningItemIndex == index) {
                        _voiceService.stopListening();
                        _listeningItemIndex = null;
                      }
                      final removed = _items.removeAt(index);
                      removed.dispose();
                    });
                  },
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: Color(0xFFDC2626),
                    size: 20,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label('Area'),
                    TextField(
                      controller: item.areaCtrl,
                      style: GoogleFonts.outfit(fontSize: 13, color: kObsDark),
                      decoration: _inputDec('E.G. Ground Floor'),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label('Location'),
                    TextField(
                      controller: item.locationCtrl,
                      style: GoogleFonts.outfit(fontSize: 13, color: kObsDark),
                      decoration: _inputDec('E.G. Main Lobby'),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _label('Observation Point'),
          TextField(
            controller: item.observationCtrl,
            minLines: 3,
            maxLines: 6,
            style: GoogleFonts.outfit(fontSize: 13, color: kObsDark),
            decoration: _inputDec(
              'Describe The Issue... (E.G. Water Is Leaking From The Roof Near Entrance)',
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => _toggleVoiceInput(index),
            icon: Icon(
              isListening ? Icons.mic_rounded : Icons.mic_none_rounded,
              size: 16,
              color: isListening ? Colors.white : kObsOrange,
            ),
            label: Text(
              isListening ? 'Stop Voice Input' : 'Start Voice Input',
              style: GoogleFonts.outfit(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: isListening ? Colors.white : kObsOrange,
              ),
            ),
            style: OutlinedButton.styleFrom(
              backgroundColor: isListening ? kObsOrange : Colors.white,
              side: const BorderSide(color: Color(0xFFFDBA74)),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label('Category'),
                    CustomDropdownButton2<String>(
                      selectedValue: item.category,
                      options: kSiteObservationCategories
                          .map((c) => DropdownItemOption(value: c, label: c))
                          .toList(),
                      buttonHeight: 42,
                      maxHeight: 260,
                      onSelect: (val) {
                        if (val != null) setState(() => item.category = val);
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label('Severity'),
                    CustomDropdownButton2<String>(
                      selectedValue: item.severity,
                      options: kSiteObservationSeverities
                          .map((s) => DropdownItemOption(value: s, label: s))
                          .toList(),
                      buttonHeight: 42,
                      maxHeight: 260,
                      onSelect: (val) {
                        if (val != null) setState(() => item.severity = val);
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label('Responsible Person'),
                    TextField(
                      controller: item.responsibleCtrl,
                      style: GoogleFonts.outfit(fontSize: 13, color: kObsDark),
                      decoration: _inputDec('E.G. Facilities Team'),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label('Status'),
                    CustomDropdownButton2<String>(
                      selectedValue: item.status,
                      options: kSiteObservationStatuses
                          .map((st) => DropdownItemOption(value: st, label: st))
                          .toList(),
                      buttonHeight: 42,
                      maxHeight: 220,
                      onSelect: (val) {
                        if (val != null) setState(() => item.status = val);
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ObservationPhotoPickerBox(
            label: 'Before Image',
            buttonText: 'Take Before Photo',
            photoUrl: item.beforePhoto,
            isUploading: item.uploadingBefore,
            onPickImage: (src) =>
                _pickAndUploadPhoto(index: index, isBefore: true, source: src),
            onRemove: () => setState(() => item.beforePhoto = null),
          ),
          const SizedBox(height: 14),
          ObservationPhotoPickerBox(
            label: 'After Image',
            buttonText: 'Take After Photo',
            photoUrl: item.afterPhoto,
            isUploading: item.uploadingAfter,
            onPickImage: (src) =>
                _pickAndUploadPhoto(index: index, isBefore: false, source: src),
            onRemove: () => setState(() => item.afterPhoto = null),
          ),
          const SizedBox(height: 14),
          _label('Remarks / Corrective Action'),
          TextField(
            controller: item.remarksCtrl,
            minLines: 2,
            maxLines: 4,
            style: GoogleFonts.outfit(fontSize: 13, color: kObsDark),
            decoration: _inputDec('Notes Regarding The After Image...'),
          ),
        ],
      ),
    );
  }
}
