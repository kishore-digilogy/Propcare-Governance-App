import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/models/activity_detail_model.dart';
import '../../data/models/machinery_ppm_catalog.dart';
import '../activity_edit_access.dart';
import '../../data/services/activity_upload_service.dart';
import '../bloc/activities_bloc.dart';
import '../bloc/activities_event.dart';
import '../../../../core/errors/error_handler.dart';
import '../../../../core/services/location_tracking_service.dart';
import '../../../../core/services/meta_service.dart';
import '../../../../core/storage/hive_storage.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../../mom/data/datasources/governance_tickets_remote_datasource.dart';
import '../../../mom/data/models/governance_ticket_model.dart';
import '../../../mom/data/mom_departments.dart';
import '../../../mom/presentation/checklist_no_mom_points.dart';
import '../../../mom/presentation/mom_list_refresh.dart';
import '../../../mom/presentation/widgets/mom_ticket_widgets.dart';
import '../../../mom/presentation/widgets/multi_email_chip_input.dart';
import '../../../sites/data/models/site_model.dart';

// ── Blue & White Brand Color System ──────────────────────────────────────────
const Color _kLightBlue = Color(0xFFEDF4FF); // soft blue tint
const Color _kBorderBlue = Color(0xFFDCE3EC); // light blue border
const Color _kTextDarkBlue = Color(0xFF1769E8); // dark blue text
const Color _kBg = Color(0xFFF5F7FA); // Modern minimal light grey bg
const Color _kTextDark = Color(0xFF17243A);

// Modern Minimal – Professional Blue Palette
const Color _kPrimary = Color(0xFF1769E8);
const Color _kTextPrimary = Color(0xFF17243A);
const Color _kTextSecondary = Color(0xFF718096);
const Color _kBorderColor = Color(0xFFDCE3EC);
const Color _kLightBlueBg = Color(0xFFEDF4FF);

String _defaultClosingRemarks() {
  final name = HiveStorage.userName?.trim();
  if (name != null && name.isNotEmpty) {
    return 'Regards,\n$name';
  }
  final profile = HiveStorage.userProfile;
  final profileName = profile?['name']?.toString().trim();
  if (profileName != null && profileName.isNotEmpty) {
    return 'Regards,\n$profileName';
  }
  return 'Regards,\nGovernance Team';
}

class ActivityExecutionView extends StatefulWidget {
  final ActivityDetailModel activityDetail;
  final bool isSubmittingVisit;
  final bool isSendingMom;
  final String? updatingMomPointId;
  /// When true, visit / MOM actions are disabled (Training L&D Head view).
  final bool viewOnly;
  /// Status text shown on the list/card — header must match this exactly.
  final String? listStatusLabel;
  final VoidCallback onBack;
  final ActivitiesBloc bloc;
  final GovernanceTicketsRemoteDataSource? ticketsDataSource;

  const ActivityExecutionView({
    super.key,
    required this.activityDetail,
    required this.isSubmittingVisit,
    required this.isSendingMom,
    this.updatingMomPointId,
    this.viewOnly = false,
    this.listStatusLabel,
    required this.onBack,
    required this.bloc,
    this.ticketsDataSource,
  });

  @override
  State<ActivityExecutionView> createState() => _ActivityExecutionViewState();
}

class _ActivityExecutionViewState extends State<ActivityExecutionView> {
  static const int _checklistPageSize = 10;

  int _currentStep = 0; // 0: Walk Around Checklist & Visit details, 1: MOM
  bool _hasAttemptedSubmit = false;
  int _visibleChecklistCount = _checklistPageSize;

  // Step 1: Visit details & Checklist state
  late DateTime _visitDate;
  bool? _clientMet;
  late final TextEditingController _visitNoteController;
  final Map<String, String> _checklistStatus =
      {}; // key -> 'OK' | 'ISSUE' | 'NA'
  final Map<String, TextEditingController> _remarksControllers =
      {}; // key -> TextEditingController

  // Step 2: MOM & Email state
  late final TextEditingController _subjectController;
  late final TextEditingController _bodyController;
  late final TextEditingController _meetingAttendeesController;
  late final TextEditingController _clientAttendeesController;
  late final TextEditingController _closingController;

  late List<String> _toList;
  late List<String> _ccList;
  late List<Map<String, String>> _points;
  final List<TextEditingController> _pointControllers = [];
  late List<EmailAttachmentModel> _attachments;

  final ActivityUploadService _uploadService = ActivityUploadService();
  late final GovernanceTicketsRemoteDataSource _ticketsDs;
  List<GovernanceTicketModel> _tickets = [];
  bool _ticketsLoading = false;
  bool _raisingTicket = false;
  String? _updatingInternalTicketId;
  bool _uploadingAttachments = false;
  String? _emailFormError;

  // CC search filter
  String _ccSearchQuery = '';

  /// Machine Technician PPM: selected machine tab + expanded unit cards.
  int _selectedMachineTab = 0;
  final Set<String> _expandedMachineUnits = {};

  /// Cluster Head / Group Cluster Head activity (or logged-in CH).
  bool get _isClusterHeadRole {
    final actRole = widget.activityDetail.activity.role.trim().toUpperCase();
    final isActivityClusterHead = actRole == 'CLUSTER_HEAD' ||
        actRole == 'GROUP_CLUSTER_HEAD' ||
        actRole == 'CLUSTER HEAD' ||
        actRole == 'GROUP CLUSTER HEAD' ||
        actRole.contains('CLUSTER_HEAD') ||
        actRole.contains('CLUSTER HEAD');
    return isActivityClusterHead || HiveStorage.isClusterHead;
  }

  /// Checklist is shown for Cluster Head when template exists, but never required.
  bool get _enforceChecklistValidation => !_isClusterHeadRole;

  @override
  void initState() {
    super.initState();
    _ticketsDs =
        widget.ticketsDataSource ?? GovernanceTicketsRemoteDataSourceImpl();
    _initData();
  }

  void _initData() {
    final act = widget.activityDetail.activity;
    final site = widget.activityDetail.site;

    // Email-only activities (MMR / MIS & R&R) open directly in Send Email mode.
    _currentStep = (act.isEmailOnlyActivity || act.isCompleted) ? 1 : 0;
    _emailFormError = null;
    _attachments = List.of(act.momAttachments);
    _visibleChecklistCount = _checklistPageSize;

    // Visit date parsing
    if (act.visitDate != null && act.visitDate!.isNotEmpty) {
      try {
        _visitDate = DateTime.parse(act.visitDate!);
      } catch (_) {
        _visitDate = DateTime.now();
      }
    } else {
      _visitDate = DateTime.now();
    }

    _clientMet = act.clientMet;
    // Completed visits store a structured completionNote (Visit date / Client met /
    // Note: …). Do not dump that blob into the optional Note field.
    _visitNoteController = TextEditingController(
      text: act.isCompleted ? '' : (act.completionNote ?? ''),
    );
    _visitNoteController.addListener(() {
      setState(() {});
    });

    // Populate checklist status & remarks (leave unanswered when no saved status)
    _checklistStatus.clear();
    for (final c in _remarksControllers.values) {
      c.dispose();
    }
    _remarksControllers.clear();

    final answersMap = {for (final a in act.answers) a.key: a};

    void bindChecklistKey(String key, {String remarks = ''}) {
      final existingAns = answersMap[key];
      final existingStatus = existingAns?.status.trim().toUpperCase() ?? '';
      if (existingStatus.isNotEmpty) {
        _checklistStatus[key] = existingStatus;
      }
      final ctrl = TextEditingController(
        text: existingAns?.remarks ?? remarks,
      );
      ctrl.addListener(() {
        if (mounted) setState(() {});
      });
      _remarksControllers[key] = ctrl;
    }

    for (final item in act.template) {
      bindChecklistKey(item.key);
    }

    // Machine Technician: per-unit parts checklist (web-shaped keys)
    if (act.isMachineTechnician) {
      _selectedMachineTab = 0;
      _expandedMachineUnits
        ..clear()
        ..addAll(
          site.ppmMachinery.isEmpty
              ? const <String>{}
              : {
                  '${MachineryPpmCatalog.slugFor(site.ppmMachinery.first)}#1',
                },
        );
      for (final row in MachineryPpmCatalog.expandAll(site.ppmMachinery)) {
        if (!_remarksControllers.containsKey(row.key)) {
          bindChecklistKey(row.key);
        }
      }
    }

    // Step 2: MOM data
    final mom = act.mom;

    // TO recipients: default to site.contactEmails or site.clientEmail
    _toList = [];
    if (mom['to'] is List && (mom['to'] as List).isNotEmpty) {
      _toList = (mom['to'] as List).map((e) => e.toString()).toList();
    } else if (site.contactEmails.isNotEmpty) {
      _toList = [site.contactEmails.first.value];
    } else if (site.clientEmail != null && site.clientEmail!.isNotEmpty) {
      _toList = [site.clientEmail!];
    }

    // CC recipients: default to site.ccEmails
    _ccList = [];
    if (mom['cc'] is List && (mom['cc'] as List).isNotEmpty) {
      _ccList = (mom['cc'] as List).map((e) => e.toString()).toList();
    } else {
      _ccList = site.ccEmails.map((c) => c.value).take(4).toList();
    }

    // Subject
    final formattedDate = _formatDateShort(_visitDate);
    final todayFormatted = _formatDateShort(DateTime.now());
    final String defaultSubject;
    if (mom['subject']?.toString().isNotEmpty == true) {
      defaultSubject = mom['subject'].toString();
    } else if (act.isMmrMisActivity) {
      defaultSubject = 'MMR / MIS Activity - ${site.name} - $todayFormatted';
    } else if (act.isRrActivity) {
      defaultSubject = 'R&R Activity - ${site.name} - $formattedDate';
    } else {
      defaultSubject = 'Site walkaround MOM - ${site.name} - $formattedDate';
    }
    _subjectController = TextEditingController(text: defaultSubject);

    // Body & Attendees
    _bodyController = TextEditingController(
      text: mom['body']?.toString() ?? '',
    );
    _meetingAttendeesController = TextEditingController(
      text: mom['meetingAttendees']?.toString() ?? '',
    );
    _clientAttendeesController = TextEditingController(
      text: mom['clientAttendees']?.toString() ?? '',
    );

    // Points
    for (final c in _pointControllers) {
      c.dispose();
    }
    _pointControllers.clear();
    _points = [];
    _addMomPoints(mom, act);
    _seedChecklistNoPoints();
    _hydrateTicketsFromMomPoints();
    _syncPointControllers();

    // Closing Email Text — default to current user name from local storage
    final defaultClosing = mom['closing']?.toString().isNotEmpty == true
        ? mom['closing'].toString()
        : _defaultClosingRemarks();
    _closingController = TextEditingController(text: defaultClosing);

    _loadTickets();
  }

  Map<String, String> _pointMapFromMomJson(Map p) {
    final parsed = MomPointModel.fromJson(Map<String, dynamic>.from(p));
    return _pointMapFromMomPoint(parsed);
  }

  Map<String, String> _pointMapFromMomPoint(MomPointModel mp) {
    return {
      'id': mp.id,
      'point': mp.point,
      'department': momDepartmentLabel(mp.department),
      'targetDate': mp.targetDate,
      'status': mp.status,
      'issueId': mp.resolvedTicketId ?? '',
      'raiseTicket': mp.hasRaisedTicket.toString(),
      'ticketRaisedAt': mp.ticketRaisedAt ?? '',
    };
  }

  void _addMomPoints(Map mom, dynamic act) {
    if (act.momPoints.isNotEmpty) {
      for (final mp in act.momPoints) {
        _points.add(_pointMapFromMomPoint(mp));
      }
      return;
    }
    if (mom['points'] is List && (mom['points'] as List).isNotEmpty) {
      for (final p in mom['points'] as List) {
        if (p is Map) {
          _points.add(_pointMapFromMomJson(p));
        }
      }
    }
  }

  String _titleForChecklistKey(String key) {
    final act = widget.activityDetail.activity;
    for (final item in act.template) {
      if (item.key == key && item.title.trim().isNotEmpty) return item.title;
    }
    for (final row in MachineryPpmCatalog.expandAll(
      widget.activityDetail.site.ppmMachinery,
    )) {
      if (row.key == key) return row.title;
    }
    for (final answer in act.answers) {
      if (answer.key == key && answer.title.trim().isNotEmpty) {
        return answer.title;
      }
    }
    return key;
  }

  /// While MOM is still open, copy checklist "No" rows into Points Discussed.
  void _seedChecklistNoPoints() {
    final act = widget.activityDetail.activity;
    if (!act.isCompleted || act.isMomSent) return;

    final answers = <Map<String, dynamic>>[
      for (final answer in act.answers) answer.toJson(),
    ];

    // Complete can open MOM before the refreshed answers payload lands.
    void addLocalIssue(String key) {
      if (!isChecklistNoStatus(_checklistStatus[key])) return;
      final already = answers.any((a) => a['key']?.toString() == key);
      if (already) return;
      answers.add({
        'key': key,
        'title': _titleForChecklistKey(key),
        'status': 'ISSUE',
        'remarks': _remarksControllers[key]?.text.trim() ?? '',
      });
    }

    for (final item in act.template) {
      addLocalIssue(item.key);
    }
    if (act.isMachineTechnician) {
      for (final row in MachineryPpmCatalog.expandAll(
        widget.activityDetail.site.ppmMachinery,
      )) {
        addLocalIssue(row.key);
      }
    }

    final existing = {
      for (final point in _points)
        (point['point'] ?? '').trim().toLowerCase(),
    };
    final today = DateTime.now().toIso8601String().split('T').first;
    var added = false;
    for (final item in checklistNoMomPointsFromAnswers(
      answers,
      titleForKey: _titleForChecklistKey,
    )) {
      if (!existing.add(item.text.toLowerCase())) continue;
      _points.add({
        'id': 'p-checklist-${item.key.isNotEmpty ? item.key : _points.length}',
        'point': item.text,
        'department': '',
        'targetDate': today,
        'status': 'OPEN',
        'issueId': '',
        'raiseTicket': 'false',
        'ticketRaisedAt': '',
      });
      added = true;
    }
    if (added) _syncPointControllers();
  }

  void _hydrateTicketsFromMomPoints() {
    final act = widget.activityDetail.activity;
    final extras = <GovernanceTicketModel>[];
    for (final mp in act.momPoints) {
      if (!mp.hasRaisedTicket) continue;
      final existing = findTicketForPoint(
        _tickets,
        mp.id,
        issueId: mp.resolvedTicketId,
        issueDescription: mp.point,
      );
      if (existing != null) continue;
      final stub = ticketFromMomPointFields(
        pointId: mp.id,
        point: mp.point,
        department: mp.department,
        targetDate: mp.targetDate,
        activityId: act.id,
        issueId: mp.issueId,
        momTicketId: mp.momTicketId,
        raiseTicket: mp.raiseTicket,
        internalSaved: mp.internalSaved,
        ticketStatus: mp.ticketStatus,
        ticketApiStatus: mp.ticketApiStatus,
        ticketRaisedAt: mp.ticketRaisedAt,
      );
      if (stub != null) extras.add(stub);
    }
    if (extras.isEmpty) return;
    _tickets = uniqueGovernanceTickets([..._tickets, ...extras]);
  }

  @override
  void didUpdateWidget(covariant ActivityExecutionView oldWidget) {
    super.didUpdateWidget(oldWidget);

    final oldAct = oldWidget.activityDetail.activity;
    final newAct = widget.activityDetail.activity;

    if (oldAct.id != newAct.id) {
      _visibleChecklistCount = _checklistPageSize;
      // Never carry tickets / points from a previous activity.
      _tickets = [];
      _ticketsLoading = false;
      _loadTickets();
    }

    // Only open MOM after visit actually completed — never on a failed complete.
    final justCompleted = !newAct.isEmailOnlyActivity &&
        newAct.isCompleted &&
        !oldAct.isCompleted;
    if (justCompleted && !newAct.isMomSent && _currentStep != 1) {
      _currentStep = 1;
    }
    if (justCompleted && !newAct.isMomSent) {
      _seedChecklistNoPoints();
    }
    // After Complete, load ticket statuses for Points Discussed (CREATED/FAILED).
    if (justCompleted) {
      _loadTickets();
      Future<void>.delayed(const Duration(milliseconds: 600), () {
        if (mounted) _loadTickets();
      });
    }

    // Complete API failed → stay on checklist/visit step (do not leave user on MOM).
    if (oldWidget.isSubmittingVisit &&
        !widget.isSubmittingVisit &&
        !newAct.isCompleted &&
        !newAct.isEmailOnlyActivity &&
        _currentStep != 0) {
      _currentStep = 0;
    }

    if (oldAct.status != newAct.status ||
        oldAct.isCompleted != newAct.isCompleted ||
        oldAct.isMomSent != newAct.isMomSent ||
        oldAct.momPoints != newAct.momPoints) {
      if (newAct.isMomSent && !oldAct.isMomSent) {
        setState(() {
          _attachments = List.of(newAct.momAttachments);
          _points.clear();
          _addMomPoints(newAct.mom, newAct);
          _hydrateTicketsFromMomPoints();
          _syncPointControllers();
        });
        _loadTickets();
        Future<void>.delayed(const Duration(milliseconds: 600), () {
          if (mounted) _loadTickets();
        });
      } else if (!newAct.isMomSent &&
          newAct.momPoints.isNotEmpty &&
          _points.isEmpty) {
        for (final mp in newAct.momPoints) {
          _points.add(_pointMapFromMomPoint(mp));
        }
        _seedChecklistNoPoints();
        _hydrateTicketsFromMomPoints();
        _syncPointControllers();
        _loadTickets();
      } else if (oldAct.momPoints != newAct.momPoints) {
        // Mark done / reopen: patch local point status only — no tickets GET.
        _syncMomPointStatusesLocally(newAct.momPoints);
      }
    }
  }

  void _syncMomPointStatusesLocally(List<MomPointModel> momPoints) {
    var changed = false;
    for (final mp in momPoints) {
      for (final p in _points) {
        final sameId = (p['id'] ?? '').isNotEmpty && p['id'] == mp.id;
        final sameText = (p['point'] ?? '').trim().toLowerCase() ==
            mp.point.trim().toLowerCase();
        if (!sameId && !sameText) continue;
        if (p['status'] != mp.status) {
          p['status'] = mp.status;
          changed = true;
        }
        if (isMomPointId(mp.id) && p['id'] != mp.id) {
          p['id'] = mp.id;
          changed = true;
        }
      }
    }
    if (changed && mounted) setState(() {});
  }

  Future<void> _loadTickets() async {
    final act = widget.activityDetail.activity;
    final activityId = act.id.trim();
    if (activityId.isEmpty) return;
    setState(() => _ticketsLoading = true);
    try {
      final list =
          await _ticketsDs.getActivityTickets(activityId: activityId);
      if (!mounted) return;
      setState(() {
        _tickets = uniqueGovernanceTickets(list);
        _hydrateTicketsFromMomPoints();
        _ticketsLoading = false;
        if (act.isMomSent) {
          if (_tickets.isEmpty) {
            _points = [];
            _addMomPoints(act.mom, act);
            _hydrateTicketsFromMomPoints();
            _syncPointControllers();
          } else {
            _replacePointsFromTickets();
            if (_points.isEmpty) {
              _addMomPoints(act.mom, act);
              _hydrateTicketsFromMomPoints();
              _syncPointControllers();
            }
          }
        } else {
          if (_points.isEmpty) {
            _addMomPoints(act.mom, act);
          }
          _seedChecklistNoPoints();
          _linkTicketsToExistingPoints();
          _seedPointsFromTickets();
          _hydrateTicketsFromMomPoints();
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _tickets = [];
        _ticketsLoading = false;
        if (_points.isEmpty) {
          _addMomPoints(act.mom, act);
        }
        _seedChecklistNoPoints();
        _syncPointControllers();
        _hydrateTicketsFromMomPoints();
      });
    }
  }

  void _replacePointsFromTickets() {
    _points = [];
    for (final ticket in _tickets) {
      final description = ticket.issueDescription.trim();
      if (description.isEmpty) continue;
      _points.add({
        'id': (ticket.pointId ?? '').trim().isNotEmpty
            ? ticket.pointId!.trim()
            : ticket.resolvedMomTicketId,
        'point': description,
        'department': momDepartmentLabel(ticket.department),
        'targetDate': ticket.targetDate,
        'status': ticket.isCompleted ? 'DONE' : 'OPEN',
        'issueId': ticket.resolvedMomTicketId,
        'raiseTicket': 'true',
        'ticketRaisedAt': ticket.createdAt ?? '',
      });
    }
    _syncPointControllers();
  }

  /// Attach governance tickets onto existing MOM points.
  void _linkTicketsToExistingPoints() {
    if (_tickets.isEmpty || _points.isEmpty) return;

    var changed = false;
    for (final p in _points) {
      final byPoint = findTicketForPoint(_tickets, p['id']);
      if (byPoint != null) {
        p['issueId'] = byPoint.resolvedMomTicketId;
        p['raiseTicket'] = 'true';
        p['ticketRaisedAt'] = byPoint.createdAt ?? p['ticketRaisedAt'] ?? '';
        changed = true;
        continue;
      }
      final byIssue = findTicketForPoint(
        _tickets,
        p['id'],
        issueId: p['issueId'],
      );
      if (byIssue != null) {
        p['issueId'] = byIssue.resolvedMomTicketId;
        p['raiseTicket'] = 'true';
        p['ticketRaisedAt'] = byIssue.createdAt ?? p['ticketRaisedAt'] ?? '';
        changed = true;
        continue;
      }
      if (!_pointRaiseTicketFlag(p)) continue;
      final byDesc = findTicketForPoint(
        _tickets,
        p['id'],
        issueDescription: p['point'],
      );
      if (byDesc != null) {
        p['issueId'] = byDesc.resolvedMomTicketId;
        p['ticketRaisedAt'] = byDesc.createdAt ?? p['ticketRaisedAt'] ?? '';
        changed = true;
      }
    }
    if (changed) _syncPointControllers();
  }

  /// Show tickets from GET `/activities/{id}/mom/tickets` even when MOM
  /// points were not saved yet.
  void _seedPointsFromTickets() {
    if (_tickets.isEmpty) return;
    var added = false;
    for (final ticket in _tickets) {
      final alreadyShown = _points.any((p) {
        if ((ticket.pointId ?? '').isNotEmpty && p['id'] == ticket.pointId) {
          return true;
        }
        if ((p['issueId'] ?? '').isNotEmpty &&
            p['issueId'] == ticket.resolvedMomTicketId) {
          return true;
        }
        final pointText = (p['point'] ?? '').trim().toLowerCase();
        final ticketText = ticket.issueDescription.trim().toLowerCase();
        return pointText.isNotEmpty && pointText == ticketText;
      });
      if (alreadyShown) continue;
      final description = ticket.issueDescription.trim();
      if (description.isEmpty) continue;
      _points.add({
        'id': (ticket.pointId ?? '').trim().isNotEmpty
            ? ticket.pointId!.trim()
            : ticket.resolvedMomTicketId,
        'point': description,
        'department': momDepartmentLabel(ticket.department),
        'targetDate': ticket.targetDate,
        'status': ticket.isCompleted ? 'DONE' : 'OPEN',
        'issueId': ticket.resolvedMomTicketId,
        'raiseTicket': 'true',
        'ticketRaisedAt': ticket.createdAt ?? '',
      });
      added = true;
    }
    if (added) _syncPointControllers();
  }

  GovernanceTicketModel? _ticketForEditablePoint(int index) {
    if (index < 0 || index >= _points.length) return null;
    final p = _points[index];
    final byPoint = findTicketForPoint(_tickets, p['id']);
    if (byPoint != null) return byPoint;
    if ((p['issueId'] ?? '').trim().isNotEmpty) {
      return findTicketForPoint(_tickets, p['id'], issueId: p['issueId']);
    }
    if (!_pointRaiseTicketFlag(p)) return null;
    return findTicketForPoint(
      _tickets,
      p['id'],
      issueDescription: p['point'] ?? _controllerForPoint(index).text,
    );
  }

  bool _pointRaiseTicketFlag(Map<String, String> p) =>
      (p['raiseTicket'] ?? '').toLowerCase() == 'true' ||
      (p['ticketRaisedAt'] ?? '').trim().isNotEmpty ||
      (p['issueId'] ?? '').trim().isNotEmpty;

  String _resolveZoneName(ActivitySiteDetailModel site) {
    final id = site.zoneId?.trim();
    if (id == null || id.isEmpty) return '';
    final name = MetaService.instance.meta.getZoneName(id);
    return name == '—' ? '' : name;
  }

  String _resolveClusterName(ActivitySiteDetailModel site) {
    final id = site.clusterId?.trim();
    if (id == null || id.isEmpty) return '';
    final name = MetaService.instance.meta.getClusterName(id);
    return name == '—' ? '' : name;
  }

  void _syncPointControllers() {
    while (_pointControllers.length < _points.length) {
      final idx = _pointControllers.length;
      _pointControllers.add(
        TextEditingController(text: _points[idx]['point'] ?? ''),
      );
    }
    while (_pointControllers.length > _points.length) {
      _pointControllers.removeLast().dispose();
    }
    for (var i = 0; i < _points.length; i++) {
      final expected = _points[i]['point'] ?? '';
      if (_pointControllers[i].text != expected) {
        _pointControllers[i].text = expected;
      }
    }
  }

  TextEditingController _controllerForPoint(int idx) {
    while (_pointControllers.length <= idx) {
      final i = _pointControllers.length;
      _pointControllers.add(
        TextEditingController(
          text: i < _points.length ? (_points[i]['point'] ?? '') : '',
        ),
      );
    }
    return _pointControllers[idx];
  }

  @override
  void dispose() {
    _visitNoteController.dispose();
    for (final c in _remarksControllers.values) {
      c.dispose();
    }
    for (final c in _pointControllers) {
      c.dispose();
    }
    _subjectController.dispose();
    _bodyController.dispose();
    _meetingAttendeesController.dispose();
    _clientAttendeesController.dispose();
    _closingController.dispose();
    super.dispose();
  }

  String _formatDateShort(DateTime d) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  String _formatDateWithWeekday(DateTime d) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return '${d.day} ${months[d.month - 1]} ${d.year} ${days[d.weekday - 1].toUpperCase()}';
  }

  @override
  Widget build(BuildContext context) {
    final act = widget.activityDetail.activity;
    final site = widget.activityDetail.site;

    return LayoutBuilder(
      builder: (context, constraints) {
        final screenWidth = constraints.maxWidth;
        final isTablet = screenWidth >= 768;
        final isDesktop = screenWidth >= 992;

        return GestureDetector(
          onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
          behavior: HitTestBehavior.opaque,
          child: Container(
          color: _kBg,
          child: Stack(
            children: [
              // Bottom-right subtle accent
              Positioned(
                right: 0,
                bottom: 0,
                width: isTablet ? 280 : 180,
                height: isTablet ? 70 : 45,
                child: IgnorePointer(
                  child: CustomPaint(painter: _BottomCornerWavePainter()),
                ),
              ),

              Column(
                mainAxisSize: constraints.hasBoundedHeight
                    ? MainAxisSize.max
                    : MainAxisSize.min,
                children: [
                  if (constraints.hasBoundedHeight)
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Top Header
                            _buildHeader(act, site, isTablet, isDesktop),

                            Center(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: isDesktop
                                      ? 1180
                                      : (isTablet ? 820 : double.infinity),
                                ),
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: isTablet ? 24 : 14,
                                    vertical: isTablet ? 18 : 12,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      // Stepper (Walk Around Checklist ────── MOM)
                                      if (!act.isEmailOnlyActivity) ...[
                                        _buildStepper(act, isTablet),
                                        const SizedBox(height: 18),
                                      ],

                                      // Main Form Area
                                      if (isDesktop) ...[
                                        Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Expanded(
                                              flex: 64,
                                              child: _buildActiveStepForm(
                                                act,
                                                site,
                                                isTablet,
                                              ),
                                            ),
                                            const SizedBox(width: 20),
                                            Expanded(
                                              flex: 36,
                                              child: _buildSidebarCards(
                                                act,
                                                site,
                                                isTablet,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ] else
                                        _buildActiveStepForm(
                                          act,
                                          site,
                                          isTablet,
                                        ),
                                      const SizedBox(height: 24),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else ...[
                    _buildHeader(act, site, isTablet, isDesktop),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: isTablet ? 24 : 14,
                        vertical: isTablet ? 18 : 12,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!act.isEmailOnlyActivity) ...[
                            _buildStepper(act, isTablet),
                            const SizedBox(height: 18),
                          ],
                          _buildActiveStepForm(act, site, isTablet),
                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
                  ],
                  if (_hasBottomBar(act))
                    _buildStickyBottomBar(act, isTablet),
                ],
              ),
            ],
          ),
        ),
        );
      },
    );
  }

  /// L&D Head can edit any L&D activity by default (not locked to assignee).
  bool get _isLdHeadOverride => HiveStorage.isLdHead;

  /// True when the logged-in user can edit this activity.
  /// Machine Technician / EHS / HR: same role only, ignore assignee.
  /// Other roles: assigned SPOC only. If the API omits assignee fields, do not lock.
  bool get _isAssignedToMe {
    final act = widget.activityDetail.activity;
    return canCurrentUserEditActivity(
      activityRole: act.role,
      assignedToId: act.assignedToId,
      assignedToName: act.assignedToName,
      isLdHeadOverride: _isLdHeadOverride,
    );
  }

  /// Locks walk-around / visit submit. Visit COMPLETED still allows MOM edits.
  bool get _isReadOnly {
    final act = widget.activityDetail.activity;
    return widget.viewOnly || act.isCompleted || !_isAssignedToMe;
  }

  /// Assignee can edit MOM until it is sent (even after visit COMPLETED).
  bool get _canEditMom {
    final act = widget.activityDetail.activity;
    if (widget.viewOnly || !_isAssignedToMe) return false;
    return !act.isMomSent;
  }

  /// Ticket status updates stay with the assigned editor, including after MOM sent.
  bool get _canUpdateTicketStatus => !widget.viewOnly && _isAssignedToMe;

  bool get _showAssigneeLockBanner {
    final act = widget.activityDetail.activity;
    if (act.isCompleted) return false;
    if (!isSharedRoleActivity(act.role) &&
        _isLdHeadOverride &&
        !widget.viewOnly) {
      return false;
    }
    return widget.viewOnly || !_isAssignedToMe;
  }

  bool _hasBottomBar(ActivityItemDetailModel act) {
    if (widget.viewOnly || !_isAssignedToMe) return false;
    // MOM already sent → no sticky CTA.
    if (act.isMomSent) return false;
    if (act.isEmailOnlyActivity) return true;
    // Visit done: show Send MOM only on MOM step — hide when reviewing Visit Details.
    if (act.isCompleted) return _currentStep == 1;
    // Visit still open → Complete.
    return true;
  }

  /// Sticky CTA is Send MOM only after visit is completed and user is on MOM step.
  bool _isSendMomCta(ActivityItemDetailModel act) {
    if (act.isEmailOnlyActivity) return true;
    return act.isCompleted && _currentStep == 1;
  }

  Widget _buildStickyBottomBar(ActivityItemDetailModel act, bool isTablet) {
    final isEmailOnly = act.isEmailOnlyActivity;
    final sendMom = _isSendMomCta(act);
    final isBusy = sendMom ? widget.isSendingMom : widget.isSubmittingVisit;
    final primaryLabel = isEmailOnly
        ? 'Send email'
        : (sendMom ? 'Send MOM' : 'Complete');
    final primaryAction = isEmailOnly
        ? (_uploadingAttachments || widget.isSendingMom ? null : _sendEmailOnly)
        : (sendMom
              ? (widget.isSendingMom ? null : _sendMom)
              : (widget.isSubmittingVisit ? null : _submitVisit));

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(top: BorderSide(color: Color(0xFFE2E8F0))),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 8),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: isTablet ? 24 : 14,
            vertical: 10,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1180),
              child: Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      onPressed: primaryAction,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _kPrimary,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: isBusy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              primaryLabel,
                              style: GoogleFonts.outfit(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showActivityMasterSheet(
    ActivityItemDetailModel act,
    ActivitySiteDetailModel site,
    bool isTablet,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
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
                  const SizedBox(height: 12),
                  _buildCollapsibleActivityMasterCard(act, site, isTablet),
                  if (!act.isEmailOnlyActivity) ...[
                    const SizedBox(height: 12),
                    _buildExecutionFlowCard(isTablet),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ── Header: Modern, Adaptive & Touch-Optimized ────────────────────────────
  Widget _buildHeader(
    ActivityItemDetailModel act,
    ActivitySiteDetailModel site,
    bool isTablet,
    bool isDesktop,
  ) {
    // Prefer the exact label from the list/card the user tapped.
    final statusLabel = () {
      final fromList = widget.listStatusLabel?.trim() ?? '';
      if (fromList.isNotEmpty) return fromList;
      return act.displayStatusLabel;
    }();
    final statusKeyLower = statusLabel.toLowerCase();
    final statusKey = statusKeyLower.contains('complete') ||
            statusKeyLower == 'sent' ||
            statusKeyLower == 'closed'
        ? 'COMPLETED'
        : (statusKeyLower.contains('overdue') ||
                statusKeyLower == 'due'
            ? 'OVERDUE'
            : (statusKeyLower.contains('mom')
                ? 'MOM_PENDING'
                : 'PENDING'));
    final statusBg = switch (statusKey) {
      'COMPLETED' => const Color(0xFFDCFCE7),
      'OVERDUE' => const Color(0xFFFEF2F2),
      'MOM_PENDING' => _kLightBlueBg,
      _ => const Color(0xFFFEF3C7),
    };
    final statusFg = switch (statusKey) {
      'COMPLETED' => const Color(0xFF16A34A),
      'OVERDUE' => const Color(0xFFDC2626),
      'MOM_PENDING' => _kPrimary,
      _ => const Color(0xFFD97706),
    };

    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: EdgeInsets.fromLTRB(
        isTablet ? 32 : 16,
        14,
        isTablet ? 32 : 16,
        16,
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Navigation Bar: Back & Breadcrumb on Left, Activity Master + Status on Right
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Back & Breadcrumb
                Expanded(
                  child: Row(
                    children: [
                      InkWell(
                        onTap: widget.onBack,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.arrow_back_rounded,
                                size: 15,
                                color: _kPrimary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Back',
                                style: GoogleFonts.outfit(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: _kPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          act.isEmailOnlyActivity
                              ? '${act.isRrActivity ? "R&R" : "MMR / MIS"} > ${site.name}'
                              : 'Activities > ${act.code}',
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.outfit(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: _kTextSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),

                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Same status as list/card (Pending / Due / Completed / …)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: statusBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        statusLabel,
                        style: GoogleFonts.outfit(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: statusFg,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Title & Role Badge
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    act.title,
                    style: GoogleFonts.outfit(
                      fontSize: isTablet ? 23 : 19,
                      fontWeight: FontWeight.w700,
                      color: _kTextPrimary,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFC7D2FE)),
                  ),
                  child: Text(
                    act.roleLabel,
                    style: GoogleFonts.outfit(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF4F46E5),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Metadata Chips & Compact Activity Master Trigger Wrap
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _buildHeaderMetaChip(Icons.business_outlined, site.name),
                _buildHeaderMetaChip(
                  Icons.confirmation_number_outlined,
                  act.code,
                ),
                _buildHeaderMetaChip(Icons.repeat_rounded, act.frequencyLabel),
                _buildHeaderMetaChip(
                  Icons.person_outline_rounded,
                  'SPOC ${act.assignedToName ?? "Unassigned"}',
                ),
                if (!isDesktop)
                  InkWell(
                    onTap: () => _showActivityMasterSheet(act, site, isTablet),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _kLightBlueBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFBFDBFE)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            size: 13.5,
                            color: _kPrimary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Activity Master',
                            style: GoogleFonts.outfit(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: _kPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            if (_showAssigneeLockBanner) ...[
              const SizedBox(height: 12),
              _buildViewOnlyBanner(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildHeaderMetaChip(IconData icon, String text) {
    // Long site/client names must wrap — unconstrained Row chips overflow.
    final maxChipWidth = MediaQuery.sizeOf(context).width - 48;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxChipWidth),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 12.5, color: _kTextSecondary),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                text,
                softWrap: true,
                style: GoogleFonts.outfit(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: _kTextPrimary,
                  height: 1.25,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Stepper matching Image 1 & 2 ──────────────────────────────────────────
  Widget _buildStepper(ActivityItemDetailModel act, bool isTablet) {
    final step1Done = act.isCompleted;
    final step2Done = act.isMomSent;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _kBorderColor),
      ),
      child: Row(
        children: [
          // Step 1: Walk Around Checklist
          InkWell(
            onTap: () {
              setState(() => _currentStep = 0);
            },
            borderRadius: BorderRadius.circular(8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: step1Done
                        ? const Color(0xFF16A34A)
                        : (_currentStep == 0
                              ? _kPrimary
                              : const Color(0xFFE2E8F0)),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: step1Done
                        ? const Icon(Icons.check, size: 16, color: Colors.white)
                        : Icon(
                            Icons.assignment_outlined,
                            size: 15,
                            color: _currentStep == 0
                                ? Colors.white
                                : _kTextSecondary,
                          ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  'Visit Details',
                  style: GoogleFonts.outfit(
                    fontSize: isTablet ? 14 : 13,
                    fontWeight: _currentStep == 0
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: _currentStep == 0 ? _kTextPrimary : _kTextSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          // Connector line
          Expanded(
            child: Container(
              height: 2,
              color: step1Done
                  ? const Color(0xFF86EFAC)
                  : const Color(0xFFE2E8F0),
            ),
          ),
          const SizedBox(width: 16),
          // Step 2: MOM
          InkWell(
            onTap: () {
              setState(() => _currentStep = 1);
            },
            borderRadius: BorderRadius.circular(8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: step2Done
                        ? const Color(0xFF16A34A)
                        : (_currentStep == 1
                              ? _kPrimary
                              : const Color(0xFFE2E8F0)),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: step2Done
                        ? const Icon(Icons.check, size: 16, color: Colors.white)
                        : Icon(
                            Icons.mail_outline_rounded,
                            size: 15,
                            color: _currentStep == 1
                                ? Colors.white
                                : _kTextSecondary,
                          ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  isTablet ? 'MOM & Email' : 'MOM',
                  style: GoogleFonts.outfit(
                    fontSize: isTablet ? 14 : 13,
                    fontWeight: _currentStep == 1
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: _currentStep == 1 ? _kTextPrimary : _kTextSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Switch between Email-Only, Step 1, and Step 2 Forms ───────────────────
  Widget _buildActiveStepForm(
    ActivityItemDetailModel act,
    ActivitySiteDetailModel site,
    bool isTablet,
  ) {
    if (act.isEmailOnlyActivity) {
      return _buildEmailOnlyForm(act, site, isTablet);
    }
    if (_currentStep == 0) {
      return _buildStep1VisitDetails(act, site, isTablet);
    } else {
      return _buildStep2MomForm(act, site, isTablet);
    }
  }

  // ═════════════════════════════════════════════════════════════════════════════
  // STEP 1: WALK AROUND CHECKLIST & VISIT DETAILS (Matching Image 1)
  // ═════════════════════════════════════════════════════════════════════════════
  Widget _buildViewOnlyBanner() {
    final act = widget.activityDetail.activity;
    final message = activityEditDeniedMessage(
      activityRole: act.role,
      assignedToName: act.assignedToName,
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFDBA74)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.lock_outline_rounded,
            size: 18,
            color: Color(0xFFC2410C),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: GoogleFonts.outfit(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF9A3412),
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep1VisitDetails(
    ActivityItemDetailModel act,
    ActivitySiteDetailModel site,
    bool isTablet,
  ) {
    final isCompleted = _isReadOnly;
    // Walk-around from activity.template when available (incl. Cluster Head —
    // optional, no validation). Machine Tech also gets Equipment - PPM.
    final showWalkAroundChecklist = act.template.isNotEmpty;
    final showEquipmentPpmChecklist = act.isMachineTechnician;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Equipment - PPM Checklist — Machine Technician only ──
        if (showEquipmentPpmChecklist) ...[
          _buildEquipmentPpmChecklistCard(
            act: act,
            site: site,
            isCompleted: isCompleted,
            isTablet: isTablet,
          ),
          const SizedBox(height: 18),
        ],

        // ── Walk Around Checklist — any role with activity.template (EHS, CL, …) ──
        if (showWalkAroundChecklist) ...[
          Container(
            padding: EdgeInsets.all(isTablet ? 22 : 18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _kBorderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            'Walk Around Checklist · ${act.role}',
                            style: GoogleFonts.outfit(
                              fontSize: isTablet ? 16 : 15,
                              fontWeight: FontWeight.w700,
                              color: _kTextPrimary,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${act.template.length} Items',
                              style: GoogleFonts.outfit(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: _kTextSecondary,
                              ),
                            ),
                          ),
                          if (_isClusterHeadRole)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                'Optional',
                                style: GoogleFonts.outfit(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: _kPrimary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Loaded From Master Data · Yes / No / NA · Remarks On No',
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    color: _kTextSecondary,
                  ),
                ),
                const SizedBox(height: 18),
                if (act.template.isEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    alignment: Alignment.center,
                    child: Text(
                      'No checklist items configured for this activity.',
                      style: GoogleFonts.outfit(
                        fontSize: 13,
                        color: _kTextSecondary,
                      ),
                    ),
                  )
                else
                  _buildChecklistTable(act, isCompleted, isTablet),
              ],
            ),
          ),
          const SizedBox(height: 18),
        ],

        // ── Visit Details ──
        Container(
          padding: EdgeInsets.all(isTablet ? 22 : 18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _kBorderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    'Visit Details',
                    style: GoogleFonts.outfit(
                      fontSize: isTablet ? 16 : 15,
                      fontWeight: FontWeight.w700,
                      color: _kTextPrimary,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: _kLightBlueBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Visit Date Required · Note Optional',
                      style: GoogleFonts.outfit(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: _kPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Visit Date *
              Text(
                'Visit Date *',
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: _kTextPrimary,
                ),
              ),
              const SizedBox(height: 6),
              InkWell(
                onTap: isCompleted ? null : () => _pickVisitDate(context),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _kBorderColor),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.calendar_today_outlined,
                        size: 16,
                        color: _kPrimary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _formatDateWithWeekday(_visitDate),
                          style: GoogleFonts.outfit(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: _kTextPrimary,
                          ),
                        ),
                      ),
                      if (!isCompleted)
                        const Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: _kTextSecondary,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Client Met *
              Text(
                'Client Met *',
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: _kTextPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _buildOptionChip(
                    label: 'Yes',
                    isSelected: _clientMet == true,
                    hasError: _hasAttemptedSubmit && _clientMet == null,
                    onTap: isCompleted
                        ? null
                        : () => setState(() => _clientMet = true),
                  ),
                  const SizedBox(width: 10),
                  _buildOptionChip(
                    label: 'No',
                    isSelected: _clientMet == false,
                    hasError: _hasAttemptedSubmit && _clientMet == null,
                    onTap: isCompleted
                        ? null
                        : () => setState(() => _clientMet = false),
                  ),
                ],
              ),
              if (_hasAttemptedSubmit && _clientMet == null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Please select Yes or No',
                    style: GoogleFonts.outfit(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFFDC2626),
                    ),
                  ),
                ),
              const SizedBox(height: 16),

              // Note (Optional)
              Text(
                'Note (Optional)',
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: _kTextPrimary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _visitNoteController,
                readOnly: isCompleted,
                maxLines: 3,
                style: GoogleFonts.outfit(fontSize: 13.5, color: _kTextPrimary),
                decoration: InputDecoration(
                  hintText:
                      'Optional - Visit Notes, Discussion Points, Client Feedback...',
                  hintStyle: GoogleFonts.outfit(
                    fontSize: 12.5,
                    color: _kTextSecondary.withValues(alpha: 0.6),
                  ),
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.all(12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: _kBorderColor),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: _kBorderColor),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: _kPrimary, width: 1.5),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Divider(height: 1, color: Color(0xFFF1F5F9)),
              const SizedBox(height: 12),
              Text(
                () {
                  final clientMetLabel = _clientMet == null
                      ? 'Not selected'
                      : (_clientMet! ? 'Yes' : 'No');
                  if (act.template.isNotEmpty) {
                    final answeredCount = act.template
                        .where(
                          (t) => _checklistStatus[t.key]?.isNotEmpty == true,
                        )
                        .length;
                    final optionalTag =
                        _isClusterHeadRole ? ' · Optional' : '';
                    return '$answeredCount/${act.template.length} Answered$optionalTag · Visit ${_formatDateShort(_visitDate)} · Client Met $clientMetLabel';
                  }
                  return 'Visit ${_formatDateShort(_visitDate)} · Client Met $clientMetLabel';
                }(),
                style: GoogleFonts.outfit(
                  fontSize: 12,
                  color: _kTextSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── Checklist Table Widget (Area, Status: Yes/No/NA, Remarks) ─────────────
  Widget _buildChecklistViewAllFooter(int visibleCount, int totalCount) {
    if (visibleCount >= totalCount) return const SizedBox.shrink();
    final remaining = totalCount - visibleCount;
    final nextBatch = remaining > _checklistPageSize
        ? _checklistPageSize
        : remaining;

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            'Showing $visibleCount of $totalCount',
            style: GoogleFonts.outfit(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: _kTextSecondary,
            ),
          ),
          OutlinedButton.icon(
            onPressed: () {
              setState(() {
                _visibleChecklistCount += _checklistPageSize;
              });
            },
            icon: const Icon(
              Icons.expand_more_rounded,
              size: 16,
              color: _kPrimary,
            ),
            label: Text(
              'View All (+$nextBatch)',
              style: GoogleFonts.outfit(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: _kPrimary,
              ),
            ),
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Color(0xFFBFDBFE)),
              backgroundColor: _kLightBlueBg,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ],
      ),
    );
  }

  bool _shouldShowChecklistSectionHeader(
    List<ActivityTemplateItemModel> items,
    int index,
  ) {
    final section = items[index].section.trim();
    if (section.isEmpty) return false;
    if (index == 0) return true;
    return items[index - 1].section.trim() != section;
  }

  Widget _buildEquipmentPpmChecklistCard({
    required ActivityItemDetailModel act,
    required ActivitySiteDetailModel site,
    required bool isCompleted,
    required bool isTablet,
  }) {
    final machines = site.ppmMachinery;
    final totalItems = MachineryPpmCatalog.totalChecklistItems(machines);
    final answered = MachineryPpmCatalog.expandAll(machines)
        .where((r) => _checklistStatus[r.key]?.isNotEmpty == true)
        .length;

    return Container(
      padding: EdgeInsets.all(isTablet ? 14 : 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _kBorderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Text(
                      '1. Machine Checklist',
                      style: GoogleFonts.outfit(
                        fontSize: isTablet ? 13.5 : 12.5,
                        fontWeight: FontWeight.w700,
                        color: _kTextPrimary,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF7ED),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFDBA74)),
                      ),
                      child: Text(
                        '$answered/$totalItems',
                        style: GoogleFonts.outfit(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFC2410C),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Select Machine · Qty Units Inside · Yes / No · Remarks On No',
                  textAlign: TextAlign.end,
                  style: GoogleFonts.outfit(
                    fontSize: 10,
                    color: _kTextSecondary,
                    height: 1.25,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (machines.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Text(
                'No machinery assigned on this site. Add machines under Services & Manpower, then reopen the visit.',
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(
                  fontSize: 11.5,
                  color: _kTextSecondary,
                  height: 1.35,
                ),
              ),
            )
          else ...[
            _buildMachineTypeTabs(machines),
            const SizedBox(height: 8),
            _buildSelectedMachineUnits(
              machine: machines[
                  _selectedMachineTab.clamp(0, machines.length - 1)],
              isCompleted: isCompleted,
              isTablet: isTablet,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMachineTypeTabs(List<MachineryItemModel> machines) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: List.generate(machines.length, (i) {
          final m = machines[i];
          final selected = i == _selectedMachineTab;
          final qty = MachineryPpmCatalog.unitCount(m);
          return Padding(
            padding: EdgeInsets.only(right: i == machines.length - 1 ? 0 : 6),
            child: InkWell(
              onTap: () {
                setState(() {
                  _selectedMachineTab = i;
                  final unitKey = '${MachineryPpmCatalog.slugFor(m)}#1';
                  if (!_expandedMachineUnits.contains(unitKey)) {
                    _expandedMachineUnits.add(unitKey);
                  }
                });
              },
              borderRadius: BorderRadius.circular(8),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: selected
                      ? const Color(0xFFEA580C)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: selected
                        ? const Color(0xFFEA580C)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      m.name.isNotEmpty ? m.name : m.code,
                      style: GoogleFonts.outfit(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: selected ? Colors.white : _kTextPrimary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      width: 18,
                      height: 18,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected
                            ? Colors.white
                            : const Color(0xFFE2E8F0),
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '$qty',
                        style: GoogleFonts.outfit(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: selected
                              ? const Color(0xFFEA580C)
                              : _kTextSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildSelectedMachineUnits({
    required MachineryItemModel machine,
    required bool isCompleted,
    required bool isTablet,
  }) {
    final units = MachineryPpmCatalog.unitCount(machine);
    final parts = MachineryPpmCatalog.partsFor(machine);
    final slug = MachineryPpmCatalog.slugFor(machine);

    return Column(
      children: List.generate(units, (i) {
        final unitNumber = i + 1;
        final unitKey = '$slug#$unitNumber';
        final expanded = _expandedMachineUnits.contains(unitKey);
        final answered = List.generate(parts.length, (pi) {
          final key = MachineryPpmCatalog.answerKey(
            machine: machine,
            unitNumber: unitNumber,
            partIndex: pi,
          );
          return _checklistStatus[key]?.isNotEmpty == true;
        }).where((v) => v).length;

        return Container(
          margin: EdgeInsets.only(bottom: i == units - 1 ? 0 : 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: expanded
                  ? const Color(0xFFFDBA74)
                  : const Color(0xFFE2E8F0),
            ),
          ),
          child: Column(
            children: [
              InkWell(
                onTap: () {
                  setState(() {
                    if (expanded) {
                      _expandedMachineUnits.remove(unitKey);
                    } else {
                      _expandedMachineUnits.add(unitKey);
                    }
                  });
                },
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            Text(
                              '${machine.name} · Unit $unitNumber',
                              style: GoogleFonts.outfit(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: _kTextPrimary,
                              ),
                            ),
                            if (machine.code.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  machine.code,
                                  style: GoogleFonts.outfit(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: _kTextSecondary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Text(
                          '$answered/${parts.length}',
                          style: GoogleFonts.outfit(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: _kTextSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        expanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        color: _kTextSecondary,
                      ),
                    ],
                  ),
                ),
              ),
              if (expanded) ...[
                const Divider(height: 1, color: Color(0xFFF1F5F9)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 12),
                  child: Column(
                    children: [
                      if (isTablet)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 40,
                                child: Text(
                                  'S.NO',
                                  style: GoogleFonts.outfit(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: _kTextSecondary,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  'PARTS CHECK LIST',
                                  style: GoogleFonts.outfit(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: _kTextSecondary,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 120,
                                child: Text(
                                  'STATUS',
                                  style: GoogleFonts.outfit(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: _kTextSecondary,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  'REMARKS',
                                  style: GoogleFonts.outfit(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: _kTextSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      for (var pi = 0; pi < parts.length; pi++)
                        _buildMachinePartRow(
                          machine: machine,
                          unitNumber: unitNumber,
                          partIndex: pi,
                          part: parts[pi],
                          isCompleted: isCompleted,
                          isTablet: isTablet,
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      }),
    );
  }

  Widget _buildMachinePartRow({
    required MachineryItemModel machine,
    required int unitNumber,
    required int partIndex,
    required MachineryPpmPart part,
    required bool isCompleted,
    required bool isTablet,
  }) {
    final key = MachineryPpmCatalog.answerKey(
      machine: machine,
      unitNumber: unitNumber,
      partIndex: partIndex,
    );
    final status = _checklistStatus[key];
    final remarksCtrl = _remarksControllers.putIfAbsent(
      key,
      () => TextEditingController(),
    );
    final isNo = status == 'ISSUE';
    final isUnanswered = _enforceChecklistValidation &&
        _hasAttemptedSubmit &&
        (status == null || status.isEmpty);
    final isMissingRemarks = _enforceChecklistValidation &&
        _hasAttemptedSubmit &&
        isNo &&
        remarksCtrl.text.trim().isEmpty;
    final hasRowError = isUnanswered || isMissingRemarks;
    final displayLabel = part.label
        .split(' ')
        .map((w) => w.isEmpty
            ? w
            : '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');

    final statusChips = Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: hasRowError
              ? const Color(0xFFEF4444)
              : const Color(0xFFCBD5E1),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildCompactSegmentChip(
            label: 'Yes',
            isSelected: status == 'OK',
            activeColor: const Color(0xFF16A34A),
            onTap: isCompleted
                ? null
                : () {
                    _unfocusObservation();
                    setState(() => _checklistStatus[key] = 'OK');
                  },
          ),
          _buildCompactSegmentChip(
            label: 'No',
            isSelected: status == 'ISSUE',
            activeColor: const Color(0xFFDC2626),
            onTap: isCompleted
                ? null
                : () {
                    _unfocusObservation();
                    setState(() => _checklistStatus[key] = 'ISSUE');
                  },
          ),
        ],
      ),
    );

    final remarksField = TextField(
      controller: remarksCtrl,
      readOnly: isCompleted,
      textInputAction: TextInputAction.done,
      onEditingComplete: _unfocusObservation,
      onTapOutside: (_) => _unfocusObservation(),
      style: GoogleFonts.outfit(fontSize: 12),
      decoration: InputDecoration(
        isDense: true,
        hintText: isMissingRemarks
            ? 'Remarks mandatory *'
            : (isNo ? 'Remarks required *' : 'Optional'),
        hintStyle: GoogleFonts.outfit(
          fontSize: 11.5,
          fontWeight: isMissingRemarks ? FontWeight.w600 : FontWeight.w400,
          color: isMissingRemarks
              ? const Color(0xFFDC2626)
              : _kTextSecondary.withValues(alpha: 0.6),
        ),
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 10,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(
            color: isMissingRemarks
                ? const Color(0xFFEF4444)
                : const Color(0xFFE2E8F0),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(
            color: isMissingRemarks
                ? const Color(0xFFEF4444)
                : const Color(0xFFE2E8F0),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(
            color: isMissingRemarks ? const Color(0xFFEF4444) : _kPrimary,
          ),
        ),
      ),
    );

    if (isTablet) {
      return Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: hasRowError
              ? const Color(0xFFFEF2F2)
              : (isNo ? const Color(0xFFFFF7F7) : const Color(0xFFF8FAFC)),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: hasRowError
                ? const Color(0xFFEF4444)
                : const Color(0xFFE2E8F0),
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 40,
              child: Text(
                '${partIndex + 1}',
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: _kTextSecondary,
                ),
              ),
            ),
            Expanded(
              child: Text(
                displayLabel,
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: _kTextPrimary,
                ),
              ),
            ),
            SizedBox(width: 120, child: statusChips),
            const SizedBox(width: 8),
            Expanded(child: remarksField),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: hasRowError
            ? const Color(0xFFFEF2F2)
            : (isNo ? const Color(0xFFFFF7F7) : const Color(0xFFF8FAFC)),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: hasRowError
              ? const Color(0xFFEF4444)
              : (isNo ? const Color(0xFFFCA5A5) : const Color(0xFFE2E8F0)),
          width: hasRowError ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF2FF),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  '${partIndex + 1}',
                  style: GoogleFonts.outfit(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: _kPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  displayLabel,
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: _kTextPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              statusChips,
              SizedBox(width: 160, child: remarksField),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildChecklistSectionHeader(String section) {
    final label = section.trim();
    final titled = label.isEmpty
        ? label
        : label
            .split(RegExp(r'\s+'))
            .map((w) => w.isEmpty
                ? w
                : '${w[0].toUpperCase()}${w.length > 1 ? w.substring(1) : ''}')
            .join(' ');
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8, bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Text(
        titled,
        style: GoogleFonts.outfit(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: const Color(0xFF334155),
          letterSpacing: 0.2,
        ),
      ),
    );
  }

  Widget _buildChecklistTable(
    ActivityItemDetailModel act,
    bool isCompleted,
    bool isTablet,
  ) {
    final sortedTemplate = [...act.template]
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final totalCount = sortedTemplate.length;
    final visibleCount = _visibleChecklistCount.clamp(0, totalCount);
    final visibleItems =
        sortedTemplate.take(visibleCount).toList(growable: false);

    // ── MOBILE: Card/Stack Layout (Zero Horizontal Overflow, 100% Responsive) ──
    if (!isTablet) {
      return Column(
        children: [
          for (var idx = 0; idx < visibleItems.length; idx++) ...[
            if (_shouldShowChecklistSectionHeader(visibleItems, idx))
              _buildChecklistSectionHeader(visibleItems[idx].section),
            () {
            final item = visibleItems[idx];
          final status = _checklistStatus[item.key];
          final remarksCtrl = _remarksControllers[item.key]!;
          final isNo = status == 'ISSUE';
          final isUnanswered = _enforceChecklistValidation &&
              _hasAttemptedSubmit &&
              (status == null || status.isEmpty);
          final isMissingRemarks = _enforceChecklistValidation &&
              _hasAttemptedSubmit &&
              isNo &&
              remarksCtrl.text.trim().isEmpty;
          final hasRowError = isUnanswered || isMissingRemarks;

          return Container(
            margin: EdgeInsets.only(
              bottom: idx == visibleItems.length - 1 ? 0 : 10,
            ),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: hasRowError
                  ? const Color(0xFFFEF2F2)
                  : (isNo ? const Color(0xFFFFF7F7) : const Color(0xFFF8FAFC)),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: hasRowError
                    ? const Color(0xFFEF4444)
                    : (isNo
                          ? const Color(0xFFFCA5A5)
                          : const Color(0xFFE2E8F0)),
                width: hasRowError ? 1.5 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Area Title Row with index badge
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: hasRowError
                            ? const Color(0xFFFEE2E2)
                            : const Color(0xFFEEF2FF),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '#${idx + 1}',
                        style: GoogleFonts.outfit(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: hasRowError
                              ? const Color(0xFFDC2626)
                              : _kPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.title,
                        style: GoogleFonts.outfit(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: _kTextPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Bottom Row: Status choices on left, Remarks input on right
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Segmented Choices: Yes / No / NA
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: hasRowError
                              ? const Color(0xFFEF4444)
                              : const Color(0xFFCBD5E1),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildCompactSegmentChip(
                            label: 'Yes',
                            isSelected: status == 'OK',
                            activeColor: const Color(0xFF16A34A),
                            onTap: isCompleted
                                ? null
                                : () {
                                    _unfocusObservation();
                                    setState(
                                      () => _checklistStatus[item.key] = 'OK',
                                    );
                                  },
                          ),
                          _buildCompactSegmentChip(
                            label: 'No',
                            isSelected: status == 'ISSUE',
                            activeColor: const Color(0xFFDC2626),
                            onTap: isCompleted
                                ? null
                                : () {
                                    _unfocusObservation();
                                    setState(
                                      () =>
                                          _checklistStatus[item.key] = 'ISSUE',
                                    );
                                  },
                          ),
                          _buildCompactSegmentChip(
                            label: 'NA',
                            isSelected: status == 'NA',
                            activeColor: const Color(0xFF64748B),
                            onTap: isCompleted
                                ? null
                                : () {
                                    _unfocusObservation();
                                    setState(
                                      () => _checklistStatus[item.key] = 'NA',
                                    );
                                  },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),

                    // Remarks field
                    Expanded(
                      child: TextField(
                        controller: remarksCtrl,
                        readOnly: isCompleted,
                        textInputAction: TextInputAction.done,
                        onEditingComplete: _unfocusObservation,
                        onTapOutside: (_) => _unfocusObservation(),
                        style: GoogleFonts.outfit(fontSize: 12),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: isMissingRemarks
                              ? 'Remarks mandatory *'
                              : (isNo
                                    ? 'Remarks required *'
                                    : 'Optional remarks'),
                          hintStyle: GoogleFonts.outfit(
                            fontSize: 11.5,
                            fontWeight: isMissingRemarks
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: isMissingRemarks
                                ? const Color(0xFFDC2626)
                                : _kTextSecondary.withValues(alpha: 0.6),
                          ),
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(
                              color: isMissingRemarks
                                  ? const Color(0xFFEF4444)
                                  : const Color(0xFFCBD5E1),
                              width: isMissingRemarks ? 1.5 : 1,
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(
                              color: isMissingRemarks
                                  ? const Color(0xFFEF4444)
                                  : (isNo
                                        ? const Color(0xFFFCA5A5)
                                        : const Color(0xFFCBD5E1)),
                              width: isMissingRemarks ? 1.5 : 1,
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(
                              color: isMissingRemarks
                                  ? const Color(0xFFDC2626)
                                  : _kPrimary,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                // Inline Error Message if unanswered or missing remarks
                if (isUnanswered || isMissingRemarks)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          size: 13,
                          color: Color(0xFFDC2626),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          isUnanswered
                              ? 'Please select Yes, No, or NA'
                              : 'Remarks are mandatory when marked as "No"',
                          style: GoogleFonts.outfit(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFFDC2626),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
            }(),
          ],
          _buildChecklistViewAllFooter(visibleCount, totalCount),
        ],
      );
    }

    // ── TABLET / DESKTOP: 3-Column Table ─────────────────────────────────────
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _kBorderColor),
          ),
          child: Column(
            children: [
              // Table Header
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: const BoxDecoration(
                  color: Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(9)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      flex: 5,
                      child: Text(
                        'AREA',
                        style: GoogleFonts.outfit(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: _kTextSecondary,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 4,
                      child: Text(
                        'STATUS',
                        style: GoogleFonts.outfit(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: _kTextSecondary,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 4,
                      child: Text(
                        'REMARKS',
                        style: GoogleFonts.outfit(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: _kTextSecondary,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),

              // Rows (grouped by template.section)
              for (var idx = 0; idx < visibleItems.length; idx++) ...[
                if (_shouldShowChecklistSectionHeader(visibleItems, idx))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                    child: _buildChecklistSectionHeader(visibleItems[idx].section),
                  ),
                () {
                final item = visibleItems[idx];
            final status = _checklistStatus[item.key];
            final remarksCtrl = _remarksControllers[item.key]!;
            final isNo = status == 'ISSUE';
            final isUnanswered = _enforceChecklistValidation &&
                _hasAttemptedSubmit &&
                (status == null || status.isEmpty);
            final isMissingRemarks = _enforceChecklistValidation &&
                _hasAttemptedSubmit &&
                isNo &&
                remarksCtrl.text.trim().isEmpty;
            final hasRowError = isUnanswered || isMissingRemarks;

            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: hasRowError
                    ? const Color(0xFFFEF2F2)
                    : Colors.transparent,
                border: Border(
                  top: idx > 0
                      ? BorderSide(
                          color: hasRowError
                              ? const Color(0xFFFCA5A5)
                              : const Color(0xFFF1F5F9),
                        )
                      : BorderSide.none,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    flex: 5,
                    child: Text(
                      item.title,
                      style: GoogleFonts.outfit(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: _kTextPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 4,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildStatusSegmentChip(
                              label: 'Yes',
                              isSelected: status == 'OK',
                              activeColor: const Color(0xFF16A34A),
                              onTap: isCompleted
                                  ? null
                                  : () {
                                      _unfocusObservation();
                                      setState(
                                        () =>
                                            _checklistStatus[item.key] = 'OK',
                                      );
                                    },
                            ),
                            const SizedBox(width: 4),
                            _buildStatusSegmentChip(
                              label: 'No',
                              isSelected: status == 'ISSUE',
                              activeColor: const Color(0xFFDC2626),
                              onTap: isCompleted
                                  ? null
                                  : () {
                                      _unfocusObservation();
                                      setState(
                                        () => _checklistStatus[item.key] =
                                            'ISSUE',
                                      );
                                    },
                            ),
                            const SizedBox(width: 4),
                            _buildStatusSegmentChip(
                              label: 'NA',
                              isSelected: status == 'NA',
                              activeColor: const Color(0xFF64748B),
                              onTap: isCompleted
                                  ? null
                                  : () {
                                      _unfocusObservation();
                                      setState(
                                        () =>
                                            _checklistStatus[item.key] = 'NA',
                                      );
                                    },
                            ),
                          ],
                        ),
                        if (isUnanswered)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              'Please select Yes, No, or NA',
                              style: GoogleFonts.outfit(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFFDC2626),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 4,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextField(
                          controller: remarksCtrl,
                          readOnly: isCompleted,
                          textInputAction: TextInputAction.done,
                          onEditingComplete: _unfocusObservation,
                          onTapOutside: (_) => _unfocusObservation(),
                          style: GoogleFonts.outfit(
                            fontSize: 12.5,
                            color: _kTextPrimary,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: isMissingRemarks
                                ? 'Remarks mandatory *'
                                : (isNo ? 'Remarks required *' : 'Optional'),
                            hintStyle: GoogleFonts.outfit(
                              fontSize: 12,
                              fontWeight: isMissingRemarks
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: isMissingRemarks
                                  ? const Color(0xFFDC2626)
                                  : _kTextSecondary.withValues(alpha: 0.6),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(
                                color: isMissingRemarks
                                    ? const Color(0xFFEF4444)
                                    : const Color(0xFFE2E8F0),
                                width: isMissingRemarks ? 1.5 : 1,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(
                                color: isMissingRemarks
                                    ? const Color(0xFFEF4444)
                                    : (isNo
                                          ? const Color(0xFFFCA5A5)
                                          : const Color(0xFFE2E8F0)),
                                width: isMissingRemarks ? 1.5 : 1,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(
                                color: isMissingRemarks
                                    ? const Color(0xFFDC2626)
                                    : _kPrimary,
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                        if (isMissingRemarks)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              'Remarks required for "No"',
                              style: GoogleFonts.outfit(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFFDC2626),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            );
                }(),
              ],
            ],
          ),
        ),
        _buildChecklistViewAllFooter(visibleCount, totalCount),
      ],
    );
  }

  Widget _buildCompactSegmentChip({
    required String label,
    required bool isSelected,
    required Color activeColor,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? activeColor : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? Colors.white : _kTextSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildStatusSegmentChip({
    required String label,
    required bool isSelected,
    required Color activeColor,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected
              ? activeColor.withValues(alpha: 0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isSelected ? activeColor : const Color(0xFFE2E8F0),
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 11.5,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? activeColor : _kTextSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildOptionChip({
    required String label,
    required bool isSelected,
    bool hasError = false,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected
              ? _kLightBlueBg
              : (hasError ? const Color(0xFFFEF2F2) : Colors.white),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected
                ? _kPrimary
                : (hasError
                      ? const Color(0xFFEF4444)
                      : const Color(0xFFCBD5E1)),
            width: isSelected || hasError ? 1.5 : 1,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 13,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? _kPrimary : _kTextPrimary,
          ),
        ),
      ),
    );
  }

  Future<void> _pickVisitDate(BuildContext context) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // Visit date cannot be in the future (governance complete flow only).
    final initial = _visitDate.isAfter(today) ? today : _visitDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: today,
    );
    if (picked != null) {
      setState(() {
        _visitDate = picked;
      });
    }
  }

  // ═════════════════════════════════════════════════════════════════════════════
  // STEP 2: MOM & EMAIL & ACTION POINTS (Matching Images 2, 3, 4, 5)
  // ═════════════════════════════════════════════════════════════════════════════
  Widget _buildStep2MomForm(
    ActivityItemDetailModel act,
    ActivitySiteDetailModel site,
    bool isTablet,
  ) {
    return Container(
      padding: EdgeInsets.all(isTablet ? 24 : 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kBorderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: "2. MOM & Email" + "Draft" or "Sent" badge
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                '2. MOM & Email',
                style: GoogleFonts.outfit(
                  fontSize: isTablet ? 17 : 16,
                  fontWeight: FontWeight.w700,
                  color: _kTextPrimary,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: act.isMomSent
                      ? const Color(0xFFDCFCE7)
                      : _kLightBlueBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  act.isMomSent ? 'Sent' : 'Draft',
                  style: GoogleFonts.outfit(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: act.isMomSent ? const Color(0xFF16A34A) : _kPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),

          // Subtitle
          Text(
            'Minutes Of Meeting - ${site.name} · Client ${site.clientName}, ${_formatDateShort(_visitDate)}. Prepared After The Visit Is Submitted.',
            style: GoogleFonts.outfit(fontSize: 12, color: _kTextSecondary),
          ),
          const SizedBox(height: 16),

          // MOM form (points + optional raise ticket; no separate tickets tab)
          _buildMomTabContent(act, site, isTablet),
        ],
      ),
    );
  }

  // ── Email-Only Flow for MMR / MIS & R&R (No Checklist / Visit / MOM Steps) ──
  Widget _buildEmailOnlyForm(
    ActivityItemDetailModel act,
    ActivitySiteDetailModel site,
    bool isTablet,
  ) {
    final dateStr = _formatDateShort(
      act.isRrActivity ? _visitDate : DateTime.now(),
    );

    return Container(
      padding: EdgeInsets.all(isTablet ? 24 : 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kBorderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                'Send Email',
                style: GoogleFonts.outfit(
                  fontSize: isTablet ? 17 : 16,
                  fontWeight: FontWeight.w700,
                  color: _kTextPrimary,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: act.isMomSent
                      ? const Color(0xFFDCFCE7)
                      : _kLightBlueBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  act.isMomSent ? 'Sent' : 'Draft',
                  style: GoogleFonts.outfit(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: act.isMomSent ? const Color(0xFF16A34A) : _kPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFDBEAFE)),
            ),
            child: Text(
              'Email For ${site.name} · $dateStr. Attach Supporting Files, Then Send.',
              style: GoogleFonts.outfit(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: _kTextPrimary,
              ),
            ),
          ),
          if (_emailFormError != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Text(
                _emailFormError!,
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFFB91C1C),
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          ..._buildEmailRecipientAndBodyFields(act, site),
          const SizedBox(height: 16),
          _buildAttachmentsSection(act),
          if (act.isMomSent) ...[
            const SizedBox(height: 20),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFDCFCE7),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF86EFAC)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    size: 18,
                    color: Color(0xFF16A34A),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Email Sent to Recipients',
                    style: GoogleFonts.outfit(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF16A34A),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAttachmentsSection(ActivityItemDetailModel act) {
    final canEdit = _canEditMom;
    final canAddMore =
        canEdit &&
        !_uploadingAttachments &&
        _attachments.length < ActivityUploadService.maxFiles;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Attach File · Photos / Images / PPT / PDF / DOCX / XLSX',
          style: GoogleFonts.outfit(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: _kTextSecondary,
          ),
        ),
        const SizedBox(height: 8),
        if (canEdit) ...[
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: canAddMore ? () => _pickAndUploadAttachments() : null,
                icon: _uploadingAttachments
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(
                        Icons.attach_file_rounded,
                        size: 15,
                        color: _kPrimary,
                      ),
                label: Text(
                  _uploadingAttachments ? 'Uploading…' : 'Attach file',
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: _kTextPrimary,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: _kBorderColor),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: canAddMore
                    ? () => _pickAndUploadAttachments(imagesOnly: true)
                    : null,
                icon: const Icon(
                  Icons.photo_library_outlined,
                  size: 15,
                  color: _kPrimary,
                ),
                label: Text(
                  'Attach photo',
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: _kTextPrimary,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: _kBorderColor),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              Text(
                'Up To ${ActivityUploadService.maxFiles} Files · 25 MB Each',
                style: GoogleFonts.outfit(fontSize: 12, color: _kTextSecondary),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (_attachments.isEmpty)
          Text(
            act.isMomSent
                ? 'No attachments.'
                : 'Upload photos, images, PPT, PDF, or docs for this ${act.isRrActivity ? "R&R" : "MMR / MIS"} email.',
            style: GoogleFonts.outfit(fontSize: 12.5, color: _kTextSecondary),
          )
        else
          Column(
            children: _attachments
                .map(
                  (file) => Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.insert_drive_file_outlined,
                          size: 16,
                          color: _kPrimary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                file.name,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.outfit(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: _kTextPrimary,
                                ),
                              ),
                              if (file.formattedSize != null)
                                Text(
                                  file.formattedSize!,
                                  style: GoogleFonts.outfit(
                                    fontSize: 11,
                                    color: _kTextSecondary,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (file.isImage)
                          TextButton(
                            onPressed: () => _previewAttachment(file),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              'Preview',
                              style: GoogleFonts.outfit(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: _kPrimary,
                              ),
                            ),
                          ),
                        if (canEdit)
                          InkWell(
                            onTap: () => setState(() {
                              _attachments.removeWhere((a) => a.id == file.id);
                            }),
                            borderRadius: BorderRadius.circular(6),
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: Icon(
                                Icons.close_rounded,
                                size: 16,
                                color: _kTextSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                )
                .toList(),
          ),
      ],
    );
  }

  List<Widget> _buildEmailRecipientAndBodyFields(
    ActivityItemDetailModel act,
    ActivitySiteDetailModel site,
  ) {
    return [
      // Field: To *
      MultiEmailChipInput(
        label: 'To *',
        helperText:
            'Defaults To Site Contact Person. Use Add For Additional To Recipients.',
        emails: _toList,
        isReadonly: !_canEditMom,
        extraSuggestions: site.contactEmails.isNotEmpty
            ? site.contactEmails.map((e) => e.value)
            : [
                if (site.clientEmail != null && site.clientEmail!.isNotEmpty)
                  site.clientEmail!,
              ],
        chipBackgroundColor: _kLightBlueBg,
        chipBorderColor: const Color(0xFFD0E1FD),
        chipTextColor: _kPrimary,
        onAdd: (val) {
          if (!_toList.contains(val)) {
            setState(() {
              _toList.add(val);
              _emailFormError = null;
            });
          }
        },
        onRemove: (val) => setState(() => _toList.remove(val)),
      ),
      const SizedBox(height: 16),
      const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
      const SizedBox(height: 16),

      // Field: Cc
      MultiEmailChipInput(
        label: 'Cc',
        helperText:
            'Defaults To Site Allocation + HR / EHS / Machine. Use Add For Extra Cc Emails.',
        emails: _ccList,
        isReadonly: !_canEditMom,
        extraSuggestions: site.contactEmails.map((e) => e.value),
        chipBackgroundColor: const Color(0xFFF1F5F9),
        chipBorderColor: const Color(0xFFE2E8F0),
        chipTextColor: _kTextPrimary,
        headerAction: InkWell(
          onTap: () => _showCcSelectionModal(site),
          child: Text(
            'Select CC',
            style: GoogleFonts.outfit(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: _kPrimary,
            ),
          ),
        ),
        onAdd: (val) {
          if (!_ccList.contains(val)) {
            setState(() => _ccList.add(val));
          }
        },
        onRemove: (val) => setState(() => _ccList.remove(val)),
      ),
      const SizedBox(height: 16),
      const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
      const SizedBox(height: 16),

      // Field: Subject *
      Text(
        'Subject *',
        style: GoogleFonts.outfit(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: _kTextPrimary,
        ),
      ),
      const SizedBox(height: 6),
      TextField(
        controller: _subjectController,
        readOnly: !_canEditMom,
        style: GoogleFonts.outfit(
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
          color: _kTextPrimary,
        ),
        decoration: InputDecoration(
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 10,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _kBorderColor),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _kBorderColor),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _kPrimary, width: 1.5),
          ),
        ),
      ),
      const SizedBox(height: 16),

      // Field: Body *
      Text(
        'Body *',
        style: GoogleFonts.outfit(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: _kTextPrimary,
        ),
      ),
      const SizedBox(height: 6),
      TextField(
        controller: _bodyController,
        readOnly: !_canEditMom,
        maxLines: act.isEmailOnlyActivity ? 4 : 3,
        style: GoogleFonts.outfit(fontSize: 13, color: _kTextPrimary),
        decoration: InputDecoration(
          hintText: 'E.G. Dear HR / L&D,',
          hintStyle: GoogleFonts.outfit(
            fontSize: 12.5,
            color: _kTextSecondary.withValues(alpha: 0.6),
          ),
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.all(12),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(
              color: _emailFormError != null &&
                      _bodyController.text.trim().isEmpty
                  ? const Color(0xFFEF4444)
                  : _kBorderColor,
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(
              color: _emailFormError != null &&
                      _bodyController.text.trim().isEmpty
                  ? const Color(0xFFEF4444)
                  : _kBorderColor,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _kPrimary, width: 1.5),
          ),
        ),
      ),
    ];
  }

  // ── MOM Sub-tab Content (To, Cc, Subject, Body, Attendees, Points, Closing) ──
  Widget _buildMomTabContent(
    ActivityItemDetailModel act,
    ActivitySiteDetailModel site,
    bool isTablet,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_emailFormError != null) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFFECACA)),
            ),
            child: Text(
              _emailFormError!,
              style: GoogleFonts.outfit(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFFB91C1C),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        ..._buildEmailRecipientAndBodyFields(act, site),
        const SizedBox(height: 16),

        // PropCare Attendees
        Text(
          'PropCare Attendees',
          style: GoogleFonts.outfit(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: _kTextPrimary,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _meetingAttendeesController,
          readOnly: !_canEditMom,
          style: GoogleFonts.outfit(fontSize: 13, color: _kTextPrimary),
          decoration: InputDecoration(
            hintText: 'Names Of PropCare Attendees',
            hintStyle: GoogleFonts.outfit(
              fontSize: 12.5,
              color: _kTextSecondary.withValues(alpha: 0.6),
            ),
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 10,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _kBorderColor),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _kBorderColor),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _kPrimary, width: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Client Attendees
        Text(
          'Client Attendees',
          style: GoogleFonts.outfit(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: _kTextPrimary,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _clientAttendeesController,
          readOnly: !_canEditMom,
          style: GoogleFonts.outfit(fontSize: 13, color: _kTextPrimary),
          decoration: InputDecoration(
            hintText: 'Client Attendees...',
            hintStyle: GoogleFonts.outfit(
              fontSize: 12.5,
              color: _kTextSecondary.withValues(alpha: 0.6),
            ),
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 10,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _kBorderColor),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _kBorderColor),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _kPrimary, width: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 20),

        // Points Discussed Header, Cards/Table & Add Point button (same UI as MOM)
        _buildPointsDiscussedHeader(isSent: act.isMomSent),
        const SizedBox(height: 10),
        _buildPointsTable(isReadonly: !_canEditMom, isTablet: isTablet),
        if (_canEditMom) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                _unfocusObservation();
                setState(() {
                  _points.add({
                    'id': 'p-${DateTime.now().millisecondsSinceEpoch}',
                    'point': '',
                    'department': '',
                    'targetDate': DateTime.now()
                        .add(const Duration(days: 7))
                        .toIso8601String()
                        .split('T')
                        .first,
                    'status': 'OPEN',
                    'issueId': '',
                    'raiseTicket': 'false',
                    'ticketRaisedAt': '',
                  });
                  _pointControllers.add(TextEditingController());
                });
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: _kPrimary,
                backgroundColor: const Color(0xFFEFF6FF),
                side: const BorderSide(color: Color(0xFFBFDBFE)),
                padding: const EdgeInsets.symmetric(vertical: 11),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(
                'Add Point',
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 20),

        // Closing Remarks
        Text(
          'Closing Remarks',
          style: GoogleFonts.outfit(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: _kTextPrimary,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _closingController,
          readOnly: !_canEditMom,
          maxLines: 3,
          style: GoogleFonts.outfit(fontSize: 13, color: _kTextPrimary),
          decoration: InputDecoration(
            hintText: 'Closing text for MOM email...',
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.all(12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _kBorderColor),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _kBorderColor),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _kPrimary, width: 1.5),
            ),
          ),
        ),
        if (act.isMomSent) ...[
          const SizedBox(height: 24),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFDCFCE7),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF86EFAC)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.check_circle_rounded,
                  size: 18,
                  color: Color(0xFF16A34A),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'MOM Email Sent to Recipients',
                    style: GoogleFonts.outfit(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF16A34A),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  void _unfocusObservation() {
    FocusManager.instance.primaryFocus?.unfocus();
  }

  Widget _buildPointsDiscussedHeader({required bool isSent}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFFEFF6FF),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(
            Icons.forum_outlined,
            size: 18,
            color: _kPrimary,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Points Discussed',
                style: GoogleFonts.outfit(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: _kTextPrimary,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                isSent
                    ? '${_points.length} recorded point${_points.length == 1 ? '' : 's'}'
                    : 'Capture actions, owners & target dates',
                style: GoogleFonts.outfit(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: _kTextSecondary,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
        if (_points.isNotEmpty)
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              '${_points.length}',
              style: GoogleFonts.outfit(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: _kTextPrimary,
                height: 1,
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _raiseTicketForPoint(int index) async {
    _unfocusObservation();
    if (!_canEditMom) return;
    if (_raisingTicket) return;
    if (index < 0 || index >= _points.length) return;

    final point = _points[index];
    final description =
        (_pointControllers.length > index
                ? _pointControllers[index].text
                : point['point'] ?? '')
            .trim();
    final department = momDepartmentLabel(point['department']);
    final targetDate = (point['targetDate'] ?? '').trim();
    final activityUuid = widget.activityDetail.activity.id.trim();
    final activityCode = widget.activityDetail.activity.code.trim();
    final operations = isOperationsDepartment(department);
    final actionTitle = operations ? 'Save' : 'Raise Ticket';

    if (description.isEmpty) {
      AppSnackBar.error(
        context,
        title: actionTitle,
        message: 'Enter the action point text first.',
      );
      return;
    }
    if (department.isEmpty) {
      AppSnackBar.error(
        context,
        title: actionTitle,
        message: 'Select a department.',
      );
      return;
    }
    if (targetDate.isEmpty) {
      AppSnackBar.error(
        context,
        title: actionTitle,
        message: 'Select a target date.',
      );
      return;
    }
    if (activityUuid.isEmpty) {
      AppSnackBar.error(
        context,
        title: actionTitle,
        message: 'Activity id is missing.',
      );
      return;
    }
    if (!operations && activityCode.isEmpty) {
      AppSnackBar.error(
        context,
        title: actionTitle,
        message: 'Activity code is missing.',
      );
      return;
    }

    var pointId = (point['id'] ?? '').trim();
    if (pointId.isEmpty) {
      pointId = operations
          ? 'p-${DateTime.now().millisecondsSinceEpoch}'
          : 'draft-${DateTime.now().millisecondsSinceEpoch}';
      point['id'] = pointId;
    }

    final site = widget.activityDetail.site;
    final company =
        site.clientName.trim().isNotEmpty ? site.clientName : site.name;
    final zone = _resolveZoneName(site);
    final cluster = _resolveClusterName(site);

    setState(() => _raisingTicket = true);
    try {
      final created = operations
          ? await _ticketsDs.saveInternalTicket(
              activityUuid: activityUuid,
              point: description,
              department: department,
              targetDate: targetDate,
              pointId: pointId,
            )
          : await _ticketsDs.raiseAndStoreTicket(
              activityUuid: activityUuid,
              activityCode: activityCode,
              company: company,
              zone: zone,
              cluster: cluster,
              department: department,
              issueDescription: description,
              targetDate: targetDate,
              pointId: pointId,
            );
      if (!mounted) return;
      setState(() {
        if (created.resolvedMomTicketId.isNotEmpty) {
          _points[index]['issueId'] = created.resolvedMomTicketId;
        }
        _points[index]['id'] = pointId;
        _points[index]['raiseTicket'] = 'true';
        _points[index]['ticketRaisedAt'] = created.createdAt ?? '';
        _tickets = [
          created,
          ..._tickets.where(
            (t) =>
                normalizeGovernanceTicketKey(t.resolvedMomTicketId) !=
                normalizeGovernanceTicketKey(created.resolvedMomTicketId),
          ),
        ];
        _raisingTicket = false;
      });
      if (operations) {
        AppSnackBar.success(
          context,
          title: 'Saved',
          message: 'Internal ticket saved.',
        );
      } else if (created.isFailed) {
        AppSnackBar.error(
          context,
          title: 'Ticket Failed',
          message: created.reason?.trim().isNotEmpty == true
              ? created.reason!
              : (created.ticketStatus.isNotEmpty
                  ? created.ticketStatus
                  : 'Ticket could not be created.'),
        );
      } else {
        AppSnackBar.success(
          context,
          title: 'Ticket Created',
          message: created.ticketNumber?.trim().isNotEmpty == true
              ? created.ticketNumber!
              : 'Ticket raised successfully.',
        );
      }
      await _loadTickets();
      MomListRefresh.request();
    } catch (e) {
      if (!mounted) return;
      setState(() => _raisingTicket = false);
      AppSnackBar.error(
        context,
        title: operations ? 'Save failed' : 'Raise Ticket failed',
        message: AppErrorHandler.apiErrorMessage(e),
      );
    }
  }

  Future<void> _completeInternalTicket(GovernanceTicketModel ticket) async {
    if (!_canUpdateTicketStatus) return;
    final momTicketId = ticket.resolvedMomTicketId;
    if (momTicketId.isEmpty || ticket.isCompleted) return;
    setState(() => _updatingInternalTicketId = momTicketId);
    try {
      await _ticketsDs.updateInternalTicketStatus(
        momTicketId: momTicketId,
        status: 'COMPLETED',
      );
      if (!mounted) return;
      setState(() {
        _tickets = [
          ticket.copyWith(status: 'COMPLETED'),
          ..._tickets.where(
            (t) =>
                normalizeGovernanceTicketKey(t.resolvedMomTicketId) !=
                normalizeGovernanceTicketKey(momTicketId),
          ),
        ];
        _updatingInternalTicketId = null;
      });
      await _loadTickets();
      MomListRefresh.request();
    } catch (e) {
      if (!mounted) return;
      setState(() => _updatingInternalTicketId = null);
      AppSnackBar.error(
        context,
        title: 'Status update failed',
        message: AppErrorHandler.apiErrorMessage(e),
      );
    }
  }

  bool _isExistingTicketPoint(int index) {
    if (index < 0 || index >= _points.length) return false;
    final p = _points[index];
    return _pointRaiseTicketFlag(p) || _ticketForEditablePoint(index) != null;
  }

  Widget _buildReadonlyPointMetaCard({
    required String department,
    required String targetDate,
  }) {
    final dept = momDepartmentLabel(department);
    final parsed = DateTime.tryParse(targetDate);
    final date = parsed != null
        ? _formatDateShort(parsed)
        : (targetDate.trim().isNotEmpty ? targetDate : '—');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEEF2F7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.apartment_rounded,
                size: 15,
                color: _kTextSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  dept.isNotEmpty ? dept : '—',
                  softWrap: true,
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: _kTextPrimary,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(
                Icons.calendar_today_outlined,
                size: 14,
                color: _kPrimary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  date,
                  softWrap: true,
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: _kTextPrimary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTicketRaiseCell({
    required int index,
    required bool isReadonly,
  }) {
    final p = _points[index];
    final ticket = _ticketForEditablePoint(index);
    final raised = ticket != null || _pointRaiseTicketFlag(p);
    if (raised) {
      return MomTicketRaiseCell(
        ticket: ticket,
        raised: true,
        raisedAt: p['ticketRaisedAt'],
      );
    }
    if (isReadonly) {
      return const MomTicketRaiseCell();
    }
    final operations = isOperationsDepartment(p['department']);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _raisingTicket ? null : () => _raiseTicketForPoint(index),
        borderRadius: BorderRadius.circular(12),
        child: Ink(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: operations
                ? const Color(0xFFFFF7ED)
                : const Color(0xFFEFF6FF),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: operations
                  ? const Color(0xFFFDBA74)
                  : const Color(0xFFDBEAFE),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                operations
                    ? Icons.save_outlined
                    : Icons.confirmation_number_outlined,
                size: 16,
                color: operations ? const Color(0xFFEA580C) : _kPrimary,
              ),
              const SizedBox(width: 8),
              Text(
                _raisingTicket
                    ? (operations ? 'Saving…' : 'Raising…')
                    : (operations ? 'Save' : 'Raise Ticket'),
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: operations ? const Color(0xFFEA580C) : _kPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPointStatusCell({required int index}) {
    if (index < 0 || index >= _points.length) {
      return Text(
        '—',
        style: GoogleFonts.outfit(fontSize: 12.5, color: _kTextSecondary),
      );
    }
    final p = _points[index];
    final ticket = _ticketForEditablePoint(index);

    // Prefer live MOM point status after mark-done PATCH response.
    for (final mp in widget.activityDetail.activity.momPoints) {
      if (mp.id == p['id'] ||
          (mp.point.trim().toLowerCase() ==
              (p['point'] ?? '').trim().toLowerCase())) {
        p['status'] = mp.status;
        if (isMomPointId(mp.id)) p['id'] = mp.id;
        if ((mp.issueId ?? '').isNotEmpty) p['issueId'] = mp.issueId!;
        if (mp.raiseTicket) p['raiseTicket'] = 'true';
        if ((mp.ticketRaisedAt ?? '').isNotEmpty) {
          p['ticketRaisedAt'] = mp.ticketRaisedAt!;
        }
        break;
      }
    }

    final localStatus = (p['status'] ?? 'OPEN').toUpperCase();
    final pointDone =
        localStatus == 'DONE' || localStatus == 'COMPLETED';

    if (ticket?.isInternal == true) {
      final momTicketId = ticket!.resolvedMomTicketId;
      if (!_canUpdateTicketStatus) {
        return MomPointTicketStatusCell(
          ticket: ticket,
          momStatus: localStatus,
          pointDone: pointDone || ticket.isCompleted,
        );
      }
      return MomInternalStatusToggle(
        status: ticket.status ?? 'OPEN',
        busy: _updatingInternalTicketId == momTicketId,
        onComplete: ticket.isCompleted
            ? null
            : () => _completeInternalTicket(ticket),
      );
    }

    // Creation flow: no OPEN / Mark done until MOM is sent.
    // Viewers still see ticket status on this page.
    if (!widget.activityDetail.activity.isMomSent && _canEditMom) {
      return const SizedBox.shrink();
    }

    return MomPointTicketStatusCell(
      ticket: ticket,
      momStatus: localStatus,
      pointDone: pointDone,
    );
  }

  Widget _buildPointDepartmentControl(int idx, bool isReadonly) {
    return buildMomDepartmentField(
      context: context,
      value: _points[idx]['department'] ?? '',
      readOnly: isReadonly,
      onChanged: (v) {
        _unfocusObservation();
        setState(() => _points[idx]['department'] = v);
      },
    );
  }

  Widget _buildPointTargetDateControl(int idx, bool isReadonly) {
    final p = _points[idx];
    final rawDate = p['targetDate'] ?? '';
    final targetDateParsed = DateTime.tryParse(rawDate);
    final targetDateDisplay = targetDateParsed != null
        ? _formatDateShort(targetDateParsed)
        : rawDate;
    final hasDate = targetDateDisplay.trim().isNotEmpty;

    if (isReadonly) {
      return Text(
        hasDate ? targetDateDisplay : '—',
        style: GoogleFonts.outfit(fontSize: 12.5, color: _kTextPrimary),
      );
    }

    return InkWell(
      onTap: () async {
        _unfocusObservation();
        final picked = await showDatePicker(
          context: context,
          initialDate:
              targetDateParsed ?? DateTime.now().add(const Duration(days: 7)),
          firstDate: DateTime(2020),
          lastDate: DateTime(2035),
        );
        if (picked != null) {
          setState(() {
            p['targetDate'] = picked.toIso8601String().split('T').first;
          });
        }
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: _kBorderColor),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Icon(
                Icons.calendar_today_outlined,
                size: 13,
                color: _kPrimary,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                hasDate ? targetDateDisplay : 'Select Date',
                softWrap: true,
                maxLines: 2,
                overflow: TextOverflow.visible,
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: hasDate ? _kTextPrimary : _kTextSecondary,
                ),
              ),
            ),
            if (hasDate)
              InkWell(
                onTap: () {
                  _unfocusObservation();
                  setState(() => p['targetDate'] = '');
                },
                borderRadius: BorderRadius.circular(10),
                child: const Padding(
                  padding: EdgeInsets.all(2),
                  child: Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: _kTextSecondary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _removePointAt(int idx) {
    _unfocusObservation();
    setState(() {
      _points.removeAt(idx);
      if (idx < _pointControllers.length) {
        _pointControllers.removeAt(idx).dispose();
      }
    });
  }

  // ── Points Discussed Section (Matching MOM Card/Table UI) ──
  Widget _buildPointsTable({required bool isReadonly, bool isTablet = true}) {
    if (_points.isEmpty && _ticketsLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_points.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F172A).withValues(alpha: 0.04),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(
                Icons.notes_rounded,
                size: 26,
                color: _kTextSecondary,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              isReadonly
                  ? 'No points discussed were recorded.'
                  : 'No points yet',
              style: GoogleFonts.outfit(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: _kTextPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              isReadonly
                  ? 'Tickets and status appear here when discussion points are recorded.'
                  : 'Tap Add Point to capture observations and actions.',
              textAlign: TextAlign.center,
              style: GoogleFonts.outfit(
                fontSize: 12.5,
                color: _kTextSecondary,
              ),
            ),
          ],
        ),
      );
    }

    // ── MOBILE: Modern Card layout matching MOM Points Discussed UI ──
    if (!isTablet) {
      return Column(
        children: List.generate(_points.length, (idx) {
          final p = _points[idx];
          final ctrl = _controllerForPoint(idx);
          final locked = isReadonly || _isExistingTicketPoint(idx);
          final pointText = (p['point'] ?? '').trim().isNotEmpty
              ? (p['point'] ?? '').trim()
              : '—';

          return Container(
            margin: EdgeInsets.only(bottom: idx == _points.length - 1 ? 0 : 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE8EEF5)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.05),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFDBEAFE)),
                      ),
                      child: Text(
                        '${idx + 1}',
                        style: GoogleFonts.outfit(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: _kPrimary,
                          height: 1,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: locked
                          ? Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFEEF2F7),
                                ),
                              ),
                              child: Text(
                                pointText,
                                softWrap: true,
                                style: GoogleFonts.outfit(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: _kTextPrimary,
                                  height: 1.35,
                                ),
                              ),
                            )
                          : Stack(
                              children: [
                                TextField(
                                  controller: ctrl,
                                  onChanged: (val) {
                                    p['point'] = val;
                                    setState(() {});
                                  },
                                  textAlign: TextAlign.center,
                                  textAlignVertical: TextAlignVertical.center,
                                  minLines: 1,
                                  maxLines: 6,
                                  keyboardType: TextInputType.multiline,
                                  textInputAction: TextInputAction.newline,
                                  style: GoogleFonts.outfit(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: _kTextPrimary,
                                    height: 1.35,
                                  ),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    filled: true,
                                    fillColor: const Color(0xFFF8FAFC),
                                    contentPadding: EdgeInsets.fromLTRB(
                                      12,
                                      10,
                                      ctrl.text.isNotEmpty ? 34 : 12,
                                      10,
                                    ),
                                    hintText: 'Observation / Action',
                                    hintStyle: GoogleFonts.outfit(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: _kTextSecondary.withValues(
                                        alpha: 0.7,
                                      ),
                                      height: 1.35,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: const BorderSide(
                                        color: _kBorderColor,
                                      ),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: const BorderSide(
                                        color: _kBorderColor,
                                      ),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: const BorderSide(
                                        color: _kPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                                if (ctrl.text.isNotEmpty)
                                  Positioned(
                                    top: 4,
                                    right: 4,
                                    child: InkWell(
                                      onTap: () {
                                        setState(() {
                                          ctrl.clear();
                                          p['point'] = '';
                                        });
                                      },
                                      borderRadius: BorderRadius.circular(12),
                                      child: Container(
                                        width: 24,
                                        height: 24,
                                        alignment: Alignment.center,
                                        decoration: const BoxDecoration(
                                          color: Color(0xFFF1F5F9),
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(
                                          Icons.close_rounded,
                                          size: 14,
                                          color: _kTextSecondary,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                    ),
                    if (!locked) ...[
                      const SizedBox(width: 6),
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () => _removePointAt(idx),
                          borderRadius: BorderRadius.circular(10),
                          child: Ink(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: Color(0xFFEF4444),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                if (locked)
                  _buildReadonlyPointMetaCard(
                    department: p['department'] ?? '',
                    targetDate: p['targetDate'] ?? '',
                  )
                else
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFEEF2F7)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildPointDepartmentControl(idx, false),
                        const SizedBox(height: 8),
                        _buildPointTargetDateControl(idx, false),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                _buildTicketRaiseCell(
                  index: idx,
                  isReadonly: isReadonly,
                ),
                if (widget.activityDetail.activity.isMomSent ||
                    isReadonly ||
                    _ticketForEditablePoint(idx)?.isInternal == true) ...[
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _buildPointStatusCell(index: idx),
                  ),
                ],
              ],
            ),
          );
        }),
      );
    }

    // ── TABLET / DESKTOP: Table layout matching MOM Points Discussed UI ──
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _kBorderColor),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: const BoxDecoration(
              color: Color(0xFFF8FAFC),
              borderRadius: BorderRadius.vertical(top: Radius.circular(9)),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Text(
                    'Point',
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _kTextSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 3,
                  child: Text(
                    'Department',
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _kTextSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Target',
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _kTextSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 3,
                  child: Text(
                    'Ticket Raise',
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _kTextSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 3,
                  child: Text(
                    'Status',
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _kTextSecondary,
                    ),
                  ),
                ),
                if (!isReadonly) const SizedBox(width: 40),
              ],
            ),
          ),
          const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
          ...List.generate(_points.length, (idx) {
            final p = _points[idx];
            final ctrl = _controllerForPoint(idx);
            final locked = isReadonly || _isExistingTicketPoint(idx);

            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                border: Border(
                  top: idx > 0
                      ? const BorderSide(color: Color(0xFFF1F5F9))
                      : BorderSide.none,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 5,
                    child: locked
                        ? Text(
                            p['point'] ?? '',
                            softWrap: true,
                            style: GoogleFonts.outfit(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: _kTextPrimary,
                            ),
                          )
                        : TextField(
                            controller: ctrl,
                            onChanged: (val) => p['point'] = val,
                            style: GoogleFonts.outfit(
                              fontSize: 13,
                              color: _kTextPrimary,
                            ),
                            decoration: InputDecoration(
                              isDense: true,
                              border: InputBorder.none,
                              hintText: 'Observation / Action',
                              hintStyle: GoogleFonts.outfit(
                                fontSize: 13,
                                color: _kTextSecondary.withValues(alpha: 0.7),
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 3,
                    child: _buildPointDepartmentControl(idx, locked),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: _buildPointTargetDateControl(idx, locked),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 3,
                    child: _buildTicketRaiseCell(
                      index: idx,
                      isReadonly: isReadonly,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 3,
                    child: _buildPointStatusCell(index: idx),
                  ),
                  if (!locked)
                    IconButton(
                      tooltip: 'Delete',
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 18,
                        color: Color(0xFFEF4444),
                      ),
                      onPressed: () => _removePointAt(idx),
                    )
                  else if (!isReadonly)
                    const SizedBox(width: 48),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  void _showCcSelectionModal(ActivitySiteDetailModel site) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final filtered = site.ccEmails.where((c) {
              final q = _ccSearchQuery.toLowerCase();
              return c.label.toLowerCase().contains(q) ||
                  c.value.toLowerCase().contains(q);
            }).toList();

            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.6,
              maxChildSize: 0.85,
              builder: (_, controller) {
                return Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Select CC Recipients',
                            style: GoogleFonts.outfit(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        onChanged: (val) {
                          setModalState(() => _ccSearchQuery = val);
                        },
                        decoration: InputDecoration(
                          hintText: 'Search people or email...',
                          prefixIcon: const Icon(Icons.search),
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: ListView.builder(
                          controller: controller,
                          itemCount: filtered.length,
                          itemBuilder: (context, idx) {
                            final item = filtered[idx];
                            final isChecked = _ccList.contains(item.value);

                            return CheckboxListTile(
                              value: isChecked,
                              title: Text(
                                item.name.isNotEmpty ? item.name : item.label,
                              ),
                              subtitle: Text(item.value),
                              onChanged: (val) {
                                setModalState(() {
                                  if (val == true) {
                                    _ccList.add(item.value);
                                  } else {
                                    _ccList.remove(item.value);
                                  }
                                });
                                setState(() {});
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  // ── Sidebar Cards: Activity Master & Execution Flow ───────────────────────
  Widget _buildSidebarCards(
    ActivityItemDetailModel act,
    ActivitySiteDetailModel site,
    bool isTablet,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildCollapsibleActivityMasterCard(act, site, isTablet),
        if (!act.isEmailOnlyActivity) ...[
          const SizedBox(height: 16),
          _buildExecutionFlowCard(isTablet),
        ],
      ],
    );
  }

  Widget _buildCollapsibleActivityMasterCard(
    ActivityItemDetailModel act,
    ActivitySiteDetailModel site,
    bool isTablet,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _kBorderColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Activity Master',
              style: GoogleFonts.outfit(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: _kTextPrimary,
              ),
            ),
            const SizedBox(height: 16),
            const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
            const SizedBox(height: 14),

            if (act.isEmailOnlyActivity) ...[
              _buildMasterRow('Type', act.emailActivityTypeLabel),
              _buildMasterRow('Site', site.name),
              _buildMasterRow('Role', act.roleLabel),
              _buildMasterRow('Due', act.dueDate ?? '—'),
              _buildMasterRow('Frequency', act.frequencyLabel),
              _buildMasterRow('Status', act.displayStatusLabel, isStatus: true),
              _buildMasterRow('Email', act.isMomSent ? 'Sent' : 'Pending'),
            ] else ...[
              _buildMasterRow('Activity ID', act.code),
              _buildMasterRow('Site', site.name),
              _buildMasterRow('Category / Function', act.functionLabel),
              _buildMasterRow('Role', act.roleLabel),
              _buildMasterRow('SPOC', act.assignedToName ?? '—'),
              _buildMasterRow(
                'Client Type',
                act.clientType.isNotEmpty ? act.clientType : '—',
              ),
              _buildMasterRow('Frequency', act.frequencyLabel),
              _buildMasterRow('Scheduled', act.scheduledDate ?? '—'),
              _buildMasterRow('Due', act.dueDate ?? '—'),
              _buildMasterRow('Attendance', 'See Attendance'),
              _buildMasterRow(
                'Current Step',
                _currentStep == 0
                    ? (act.template.isNotEmpty || act.isMachineTechnician
                        ? (isTablet ? 'Walk Around Checklist' : 'Checklist')
                        : 'Visit Details')
                    : (isTablet ? 'MOM & Email' : 'MOM'),
              ),
              _buildMasterRow('Status', act.displayStatusLabel, isStatus: true),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMasterRow(String label, String value, {bool isStatus = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 5,
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.outfit(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: _kTextSecondary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 5,
            child: label == 'Attendance'
                ? StreamBuilder<LocationTrackingStatus>(
                    stream: LocationTrackingService.instance.statusStream,
                    initialData: LocationTrackingService.instance.currentStatus,
                    builder: (context, snapshot) {
                      final status = snapshot.data;
                      final isThisTracking =
                          status != null &&
                          status.isTracking &&
                          status.activityId ==
                              widget.activityDetail.activity.id;

                      if (isThisTracking) {
                        final isOnHold = status.isOnHold;
                        return Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: isOnHold
                                    ? const Color(0xFFFEF3C7)
                                    : const Color(0xFFDCFCE7),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isOnHold
                                      ? const Color(0xFFFDE68A)
                                      : const Color(0xFF86EFAC),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: isOnHold
                                          ? const Color(0xFFD97706)
                                          : const Color(0xFF16A34A),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    isOnHold ? 'On Hold' : 'Tracking (5m)',
                                    style: GoogleFonts.outfit(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: isOnHold
                                          ? const Color(0xFF92400E)
                                          : const Color(0xFF166534),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      }

                      return InkWell(
                        onTap: () {
                          AppSnackBar.info(
                            context,
                            message: 'Attendance is under progress',
                          );
                        },
                        child: Text(
                          value,
                          textAlign: TextAlign.end,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.outfit(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _kPrimary,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      );
                    },
                  )
                : Text(
                    value,
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.outfit(
                      fontSize: 13,
                      fontWeight: isStatus ? FontWeight.w700 : FontWeight.w600,
                      color: isStatus ? _kPrimary : _kTextPrimary,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildExecutionFlowCard(bool isTablet) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _kLightBlueBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD0E1FD)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Execution Flow',
            style: GoogleFonts.outfit(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: _kPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '1. Walk Around Checklist → 2. Visit Details → 3. MOM. Attendance Is Marked Under Attendance.',
            style: GoogleFonts.outfit(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: _kTextDarkBlue,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  // ═════════════════════════════════════════════════════════════════════════════
  // ACTIONS & DISPATCH
  // ═════════════════════════════════════════════════════════════════════════════
  void _submitVisit() {
    if (_isReadOnly) {
      final act = widget.activityDetail.activity;
      AppSnackBar.warning(
        context,
        message: activityEditDeniedMessage(
          activityRole: act.role,
          assignedToName: act.assignedToName,
        ),
      );
      return;
    }

    setState(() {
      _hasAttemptedSubmit = true;
    });

    // Checklist is optional — unanswered items are auto-marked NA on complete.
    // Cluster Head: no checklist validation at all (fill or skip).
    // Other roles: only require remarks when user explicitly marked an item as "No".
    final act = widget.activityDetail.activity;
    final site = widget.activityDetail.site;
    final missingRemarks = <String>[];

    if (_enforceChecklistValidation && act.template.isNotEmpty) {
      for (final item in act.template) {
        final status = _checklistStatus[item.key];
        final remarks = _remarksControllers[item.key]?.text.trim() ?? '';
        if (status == 'ISSUE' && remarks.isEmpty) {
          missingRemarks.add(item.title);
        }
      }
    }

    if (_enforceChecklistValidation && act.isMachineTechnician) {
      for (final row in MachineryPpmCatalog.expandAll(site.ppmMachinery)) {
        final status = _checklistStatus[row.key];
        final remarks = _remarksControllers[row.key]?.text.trim() ?? '';
        if (status == 'ISSUE' && remarks.isEmpty) {
          missingRemarks.add(row.title);
        }
      }
    }

    if (missingRemarks.isNotEmpty) {
      final firstName = missingRemarks.first;
      final extra = missingRemarks.length - 1;
      final errorMsg = extra > 0
          ? 'Remarks are mandatory for "$firstName" and $extra other item(s) marked as "No".'
          : 'Remarks are mandatory for "$firstName" because it is marked as "No".';

      AppSnackBar.error(
        context,
        title: 'Remarks Required',
        message: errorMsg,
      );
      return;
    }

    if (_clientMet == null) {
      AppSnackBar.warning(
        context,
        title: 'Client Met Required',
        message: 'Please specify whether you met with the client (Yes/No).',
      );
      return;
    }

    _showSubmitVisitDialog();
  }

  void _showSubmitVisitDialog() {
    final visitDateStr = _visitDate.toIso8601String().split('T').first;
    final formattedDateText = _formatDateShort(_visitDate);
    final noteText = _visitNoteController.text.trim();
    final clientMetVal = _clientMet ?? false;

    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        return Dialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Submit Visit',
                        style: GoogleFonts.outfit(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: _kTextDark,
                        ),
                      ),
                      InkWell(
                        onTap: () => Navigator.of(ctx).pop(),
                        borderRadius: BorderRadius.circular(20),
                        child: const Padding(
                          padding: EdgeInsets.all(4),
                          child: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Divider(height: 1, color: Color(0xFFE2E8F0)),
                  const SizedBox(height: 14),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Visit Date',
                        style: GoogleFonts.outfit(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                      Text(
                        formattedDateText,
                        style: GoogleFonts.outfit(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: _kTextDark,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Client Met',
                        style: GoogleFonts.outfit(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                      Text(
                        clientMetVal ? 'Yes' : 'No',
                        style: GoogleFonts.outfit(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: clientMetVal
                              ? const Color(0xFF16A34A)
                              : const Color(0xFFDC2626),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Note',
                        style: GoogleFonts.outfit(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text(
                          noteText.isNotEmpty ? noteText : '—',
                          textAlign: TextAlign.end,
                          style: GoogleFonts.outfit(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _kTextDark,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _kLightBlue,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _kBorderBlue),
                    ),
                    child: Text(
                      'After Submit You Will Move To MOM & Email To Send The Client Communication.',
                      style: GoogleFonts.outfit(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: _kTextDarkBlue,
                        height: 1.4,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            side: const BorderSide(color: Color(0xFFCBD5E1)),
                          ),
                          child: Text(
                            'Back',
                            style: GoogleFonts.outfit(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF475569),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 7,
                        child: ElevatedButton(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            _dispatchSubmitVisit(
                              visitDateStr,
                              clientMetVal,
                              noteText,
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _kPrimary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            elevation: 0,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Complete',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.outfit(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _dispatchSubmitVisit(
    String visitDateStr,
    bool clientMetVal,
    String noteText,
  ) {
    final act = widget.activityDetail.activity;
    final site = widget.activityDetail.site;
    final hasWalkAround = act.template.isNotEmpty;
    final machines =
        act.isMachineTechnician ? site.ppmMachinery : const <MachineryItemModel>[];
    final hasEquipmentPpm = machines.isNotEmpty;

    // Complete API: answers[{key,status,remarks(,title)}] + findings for ISSUE.
    // Unanswered → NA so complete / MOM are not blocked.
    final answersPayload = <Map<String, dynamic>>[];
    final findingsPayload = <Map<String, dynamic>>[];

    if (hasWalkAround) {
      for (final t in act.template) {
        final raw = _checklistStatus[t.key] ?? '';
        final status = raw.isEmpty ? 'NA' : raw;
        final remarks = _remarksControllers[t.key]?.text.trim() ?? '';
        answersPayload.add({
          'key': t.key,
          'status': status,
          'remarks': remarks,
        });
        if (status == 'ISSUE') {
          findingsPayload.add({
            'title': t.title,
            'description': remarks,
            'ownerId': act.assignedToId ?? HiveStorage.userId ?? '',
            'dueDate': visitDateStr,
            'priority': 'MEDIUM',
          });
        }
      }
    }

    if (hasEquipmentPpm) {
      // Web-shaped Machine Technician payload:
      // key "single-disc#1:0", title "Single Disc · Unit 1 · Scrubbing brush"
      for (final row in MachineryPpmCatalog.expandAll(machines)) {
        final raw = _checklistStatus[row.key] ?? '';
        final status = raw.isEmpty ? 'NA' : raw;
        final remarks = _remarksControllers[row.key]?.text.trim() ?? '';
        answersPayload.add({
          'key': row.key,
          'title': row.title,
          'status': status,
          'remarks': remarks,
        });
        if (status == 'ISSUE') {
          findingsPayload.add({
            'title': row.title,
            'description': remarks,
            'ownerId': act.assignedToId ?? HiveStorage.userId ?? '',
            'dueDate': visitDateStr,
            'priority': 'MEDIUM',
          });
        }
      }
    }

    // Stay on checklist until complete succeeds; didUpdateWidget opens MOM then.
    widget.bloc.add(
      SubmitActivityVisit(
        activityId: act.id,
        visitDate: visitDateStr,
        clientMet: clientMetVal,
        note: noteText,
        answers: answersPayload,
        findings: findingsPayload,
      ),
    );
  }

  Future<void> _pickAndUploadAttachments({bool imagesOnly = false}) async {
    if (widget.activityDetail.activity.isMomSent || _uploadingAttachments) {
      return;
    }

    final files = await FilePicker.pickFiles(
      type: imagesOnly ? FileType.image : FileType.custom,
      allowedExtensions:
          imagesOnly ? null : ActivityUploadService.allowedExtensions,
    );
    if (files.isEmpty) return;

    if (_attachments.length + files.length > ActivityUploadService.maxFiles) {
      setState(() {
        _emailFormError =
            'Maximum ${ActivityUploadService.maxFiles} attachments allowed.';
      });
      return;
    }

    setState(() {
      _uploadingAttachments = true;
      _emailFormError = null;
    });

    try {
      final uploaded = <EmailAttachmentModel>[];
      for (final f in files) {
        final item = await _uploadService.uploadFile(
          fileName: f.name,
          bytes: await f.readAsBytes(),
          filePath: f.path,
        );
        uploaded.add(item);
      }
      if (!mounted) return;
      setState(() {
        _attachments = [..._attachments, ...uploaded].take(10).toList();
      });
      AppSnackBar.success(
        context,
        message: uploaded.length == 1
            ? 'File uploaded'
            : '${uploaded.length} files uploaded',
      );
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceAll('Exception: ', '');
      setState(() => _emailFormError = msg);
      AppSnackBar.error(context, message: msg);
    } finally {
      if (mounted) {
        setState(() => _uploadingAttachments = false);
      }
    }
  }

  Future<void> _previewAttachment(EmailAttachmentModel file) async {
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        file.name,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.outfit(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: _kTextPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                FutureBuilder(
                  future: _uploadService.fetchAttachmentBytes(file.id),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const SizedBox(
                        height: 180,
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    if (snapshot.hasError || !snapshot.hasData) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          'Unable to preview attachment.',
                          style: GoogleFonts.outfit(color: _kTextSecondary),
                        ),
                      );
                    }
                    return ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 380),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.memory(
                          snapshot.data!,
                          fit: BoxFit.contain,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _sendEmailOnly() {
    if (_isReadOnly) {
      final act = widget.activityDetail.activity;
      AppSnackBar.warning(
        context,
        message: activityEditDeniedMessage(
          activityRole: act.role,
          assignedToName: act.assignedToName,
        ),
      );
      return;
    }
    final subject = _subjectController.text.trim();
    if (_toList.isEmpty) {
      setState(() => _emailFormError = 'Add at least one To email');
      AppSnackBar.warning(context, message: 'Add at least one To email');
      return;
    }
    if (subject.length < 3) {
      setState(() => _emailFormError = 'Enter a subject');
      AppSnackBar.warning(context, message: 'Enter a subject');
      return;
    }
    setState(() => _emailFormError = null);
    HiveStorage.saveRecipientEmails([..._toList, ..._ccList]);

    widget.bloc.add(
      SendActivityMomEmail(
        activityId: widget.activityDetail.activity.id,
        payload: {
          'to': _toList,
          'cc': _ccList,
          'subject': subject,
          'body': _bodyController.text.trim(),
          'meetingAttendees': '',
          'clientAttendees': '',
          'points': const <Map<String, dynamic>>[],
          'closing': '',
          'attachmentIds': _attachments.map((a) => a.id).toList(),
        },
      ),
    );
  }

  void _sendMom() {
    if (!_canEditMom) {
      final act = widget.activityDetail.activity;
      if (act.isMomSent) {
        AppSnackBar.info(
          context,
          message: 'MOM already sent for this activity.',
        );
        return;
      }
      AppSnackBar.warning(
        context,
        message: activityEditDeniedMessage(
          activityRole: act.role,
          assignedToName: act.assignedToName,
        ),
      );
      return;
    }

    final to = List<String>.from(_toList);
    final cc = List<String>.from(_ccList);
    final subject = _subjectController.text.trim();
    final body = _bodyController.text.trim();
    final closing = _closingController.text.trim().isNotEmpty
        ? _closingController.text.trim()
        : _defaultClosingRemarks();

    if (to.isEmpty) {
      setState(() => _emailFormError = 'Add at least one To email');
      AppSnackBar.warning(context, message: 'Add at least one To email');
      return;
    }
    if (subject.length < 3) {
      setState(() => _emailFormError = 'Enter a subject');
      AppSnackBar.warning(context, message: 'Enter a subject');
      return;
    }
    if (body.isEmpty) {
      setState(() => _emailFormError = 'Enter MOM body text');
      AppSnackBar.warning(context, message: 'Enter MOM body text');
      return;
    }

    // Drop incomplete action points (empty text fails API validation).
    final pointsPayload = _points
        .map((p) {
          final pointText = (p['point'] ?? '').trim();
          final deptVal = momDepartmentLabel(p['department']);
          return <String, dynamic>{
            'point': pointText,
            'targetDate': (p['targetDate'] ?? '').trim(),
            if (deptVal.isNotEmpty) 'department': deptVal,
          };
        })
        .where((p) => (p['point'] as String).isNotEmpty)
        .toList();

    for (final p in pointsPayload) {
      final target = (p['targetDate'] as String?) ?? '';
      if (target.isEmpty) {
        AppSnackBar.warning(
          context,
          title: 'Action Point Incomplete',
          message: 'Each action point needs a target date.',
        );
        return;
      }
    }

    setState(() => _emailFormError = null);
    HiveStorage.saveRecipientEmails([...to, ...cc]);

    // Match web POST /activities/{id}/mom body exactly.
    final payload = <String, dynamic>{
      'to': to,
      'cc': cc,
      'subject': subject,
      'body': body,
      'meetingAttendees': _meetingAttendeesController.text.trim(),
      'clientAttendees': _clientAttendeesController.text.trim(),
      'points': pointsPayload,
      'closing': closing,
    };

    widget.bloc.add(
      SendActivityMomEmail(
        activityId: widget.activityDetail.activity.id,
        payload: payload,
      ),
    );
  }
}

// ── Translucent Wave Painter for Decorative Accents ──────────────────────────
class _BottomCornerWavePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF1769E8).withValues(alpha: 0.05)
      ..style = PaintingStyle.fill;

    final path = Path();
    path.moveTo(0, size.height);
    path.quadraticBezierTo(size.width * 0.45, size.height * 0.8, size.width, 0);
    path.lineTo(size.width, size.height);
    path.close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
