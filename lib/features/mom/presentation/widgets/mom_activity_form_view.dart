import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/errors/error_handler.dart';
import '../../../../core/storage/hive_storage.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../../activities/presentation/activity_edit_access.dart';
import '../../data/datasources/governance_tickets_remote_datasource.dart';
import '../../data/models/governance_ticket_model.dart';
import '../../data/models/mom_activity_model.dart';
import '../../data/models/mom_by_site_model.dart';
import '../../data/mom_departments.dart';
import '../bloc/mom_bloc.dart';
import '../bloc/mom_event.dart';
import '../bloc/mom_state.dart';
import '../checklist_no_mom_points.dart';
import '../mom_list_refresh.dart';
import 'mom_ticket_widgets.dart';
import 'multi_email_chip_input.dart';

const _kBlue = Color(0xFF1A73E8);
const _kSlate = Color(0xFF64748B);
const _kBorder = Color(0xFFE2E8F0);
const _kAmber = Color(0xFFD97706);
const _kGreen = Color(0xFF16A34A);
const _kDarkText = Color(0xFF0F172A);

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

class _EditableMomPoint {
  /// MOM point id (`p-…`) used by mark-done PATCH — never overwrite with ticket UUID.
  String id;
  String status; // OPEN | DONE
  String? issueId; // governance ticket id when raised
  bool raiseTicket;
  String? ticketRaisedAt;
  final TextEditingController pointController;
  String department;
  String targetDate;

  _EditableMomPoint({
    this.id = '',
    this.status = 'OPEN',
    this.issueId,
    this.raiseTicket = false,
    this.ticketRaisedAt,
    required String point,
    required this.department,
    required this.targetDate,
  }) : pointController = TextEditingController(text: point);

  bool get isDone =>
      status.toUpperCase() == 'DONE' || status.toUpperCase() == 'COMPLETED';

  void dispose() => pointController.dispose();
}

/// View displaying the MOM Form & Action Points (Matching Image 10 & Action Points).
class MomActivityFormView extends StatefulWidget {
  final MomSiteItemModel site;
  final List<MomActivityModel> activities;
  final MomActivityModel activity;
  final GovernanceTicketsRemoteDataSource? ticketsDataSource;

  const MomActivityFormView({
    super.key,
    required this.site,
    required this.activities,
    required this.activity,
    this.ticketsDataSource,
  });

  @override
  State<MomActivityFormView> createState() => _MomActivityFormViewState();
}

class _MomActivityFormViewState extends State<MomActivityFormView> {
  /// Hidden for now; set true to re-enable Visit Selector, Summary Strip,
  /// Metric Cards, and Status/Role header strip in the future.
  static const bool _showVisitOverviewSection = false;

  int _visitSelectorStyle = 0; // 0 = Dropdown (Default), 1 = Wrapped Badges, 2 = Card Tiles

  final List<String> _toList = [];
  final List<String> _ccList = [];
  final TextEditingController _subjectController = TextEditingController();
  final TextEditingController _bodyController = TextEditingController();
  final TextEditingController _meetingAttendeesController =
      TextEditingController();
  final TextEditingController _clientAttendeesController =
      TextEditingController();
  final TextEditingController _closingController = TextEditingController();
  final List<_EditableMomPoint> _points = [];
  late final GovernanceTicketsRemoteDataSource _ticketsDs;
  List<GovernanceTicketModel> _tickets = [];
  bool _ticketsLoading = false;
  bool _ticketsFetchAttempted = false;
  bool _raisingTicket = false;
  String? _updatingInternalTicketId;

  @override
  void initState() {
    super.initState();
    _ticketsDs =
        widget.ticketsDataSource ?? GovernanceTicketsRemoteDataSourceImpl();
    _initFormData();
  }

  @override
  void didUpdateWidget(covariant MomActivityFormView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldMom = oldWidget.activity.mom;
    final newMom = widget.activity.mom;
    if (oldWidget.activity.id != widget.activity.id ||
        oldMom.sentAt != newMom.sentAt ||
        _momPointsStructureChanged(oldMom.points, newMom.points)) {
      // New activity / send / points list changed → full reload (incl. tickets).
      _ticketsFetchAttempted = false;
      _initFormData();
      return;
    }
    // Mark done / reopen only changes point status — update locally, no GET.
    if (_momPointStatusesChanged(oldMom.points, newMom.points)) {
      _syncPointStatusesFromActivity();
      return;
    }
    if (!_ticketsFetchAttempted && _tickets.isEmpty && !_ticketsLoading) {
      _loadTickets();
    }
  }

  /// True when points were added/removed or core fields changed (not status-only).
  bool _momPointsStructureChanged(
    List<MomPointModel> a,
    List<MomPointModel> b,
  ) {
    if (a.length != b.length) return true;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id ||
          a[i].point != b[i].point ||
          a[i].issueId != b[i].issueId ||
          a[i].raiseTicket != b[i].raiseTicket ||
          a[i].department != b[i].department ||
          a[i].targetDate != b[i].targetDate) {
        return true;
      }
    }
    return false;
  }

  bool _momPointStatusesChanged(
    List<MomPointModel> a,
    List<MomPointModel> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id == b[i].id && a[i].status != b[i].status) return true;
    }
    return false;
  }

  void _syncPointStatusesFromActivity() {
    var changed = false;
    for (final mp in widget.activity.mom.points) {
      for (final p in _points) {
        final sameId = p.id.isNotEmpty && p.id == mp.id;
        final sameText = p.pointController.text.trim().toLowerCase() ==
            mp.point.trim().toLowerCase();
        if (!sameId && !sameText) continue;
        if (p.status != mp.status) {
          p.status = mp.status;
          changed = true;
        }
        if (isMomPointId(mp.id) && p.id != mp.id) {
          p.id = mp.id;
          changed = true;
        }
        if ((mp.issueId ?? '').isNotEmpty && p.issueId != mp.issueId) {
          p.issueId = mp.issueId;
          changed = true;
        }
        if (mp.raiseTicket && !p.raiseTicket) {
          p.raiseTicket = true;
          changed = true;
        }
        if ((mp.ticketRaisedAt ?? '').isNotEmpty &&
            p.ticketRaisedAt != mp.ticketRaisedAt) {
          p.ticketRaisedAt = mp.ticketRaisedAt;
          changed = true;
        }
      }
    }
    if (changed && mounted) setState(() {});
  }

  void _initFormData() {
    final act = widget.activity;

    _toList
      ..clear()
      ..addAll(
        act.mom.to.isNotEmpty ? act.mom.to : const ['kishorekumar@digilogy.co'],
      );
    _ccList
      ..clear()
      ..addAll(act.mom.cc);

    if (act.mom.sentAt != null) {
      HiveStorage.saveRecipientEmails([...act.mom.to, ...act.mom.cc]);
    }

    _subjectController.text = act.mom.subject.isNotEmpty
        ? act.mom.subject
        : act.generateDefaultSubject(widget.site.siteName);
    _bodyController.text = act.mom.body;
    _meetingAttendeesController.text = act.mom.meetingAttendees;
    _clientAttendeesController.text = act.mom.clientAttendees;
    _closingController.text =
        act.mom.closing.isNotEmpty ? act.mom.closing : _defaultClosingRemarks();

    for (final p in _points) {
      p.dispose();
    }
    _points.clear();
    // Anyone on this page can view points / tickets / status.
    _addMomPoints(act);
    _seedChecklistNoPoints(act);
    _hydrateTicketsFromMomPoints();
    _loadTickets();
  }

  bool get _canEditActivity {
    final act = widget.activity;
    return canCurrentUserEditActivity(
      activityRole: act.role,
      assignedToId: act.assignedToId,
      assignedToName: act.assignedToName,
      isLdHeadOverride: HiveStorage.isLdHead,
    );
  }

  bool get _canEditMom => !widget.activity.isSent && _canEditActivity;

  bool get _canUpdateTicketStatus => _canEditActivity;

  void _addMomPoints(MomActivityModel act) {
    for (final mp in act.mom.points) {
      _points.add(
        _EditableMomPoint(
          id: mp.id,
          status: mp.status,
          issueId: mp.resolvedTicketId,
          raiseTicket: mp.hasRaisedTicket,
          ticketRaisedAt: mp.ticketRaisedAt,
          point: mp.point,
          department: momDepartmentLabel(mp.department),
          targetDate: mp.targetDate,
        ),
      );
    }
  }

  /// Pending MOM: load checklist "No" rows into Points Discussed.
  void _seedChecklistNoPoints(MomActivityModel act) {
    if (act.isSent) return;
    final existing = {
      for (final point in _points) point.pointController.text.trim().toLowerCase(),
    };
    final today = DateTime.now().toIso8601String().split('T').first;
    for (final item in checklistNoMomPointsFromAnswers(act.answers)) {
      if (!existing.add(item.text.toLowerCase())) continue;
      _points.add(
        _EditableMomPoint(
          id: 'p-checklist-${item.key.isNotEmpty ? item.key : _points.length}',
          point: item.text,
          department: '',
          targetDate: today,
        ),
      );
    }
  }

  void _hydrateTicketsFromMomPoints() {
    final extras = <GovernanceTicketModel>[];
    for (final mp in widget.activity.mom.points) {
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
        activityId: widget.activity.id,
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

  Future<void> _loadTickets() async {
    final activityId = widget.activity.id.trim();
    if (activityId.isEmpty) return;
    _ticketsFetchAttempted = true;
    setState(() => _ticketsLoading = true);
    try {
      final list =
          await _ticketsDs.getActivityTickets(activityId: activityId);
      if (!mounted) return;
      setState(() {
        _tickets = uniqueGovernanceTickets(list);
        _hydrateTicketsFromMomPoints();
        _ticketsLoading = false;
        if (widget.activity.isSent) {
          if (_tickets.isEmpty) {
            if (_points.isEmpty) _addMomPoints(widget.activity);
            _hydrateTicketsFromMomPoints();
          } else {
            _replacePointsFromTickets();
            if (_points.isEmpty) {
              _addMomPoints(widget.activity);
              _hydrateTicketsFromMomPoints();
            }
          }
        } else {
          if (_points.isEmpty) _addMomPoints(widget.activity);
          _seedChecklistNoPoints(widget.activity);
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
          _addMomPoints(widget.activity);
        }
        _seedChecklistNoPoints(widget.activity);
        _hydrateTicketsFromMomPoints();
      });
    }
  }

  void _replacePointsFromTickets() {
    for (final p in _points) {
      p.dispose();
    }
    _points.clear();
    for (final ticket in _tickets) {
      final description = ticket.issueDescription.trim();
      if (description.isEmpty) continue;
      _points.add(
        _EditableMomPoint(
          id: (ticket.pointId ?? '').trim().isNotEmpty
              ? ticket.pointId!.trim()
              : ticket.resolvedMomTicketId,
          status: ticket.isCompleted ? 'DONE' : 'OPEN',
          issueId: ticket.resolvedMomTicketId,
          raiseTicket: true,
          ticketRaisedAt: ticket.createdAt,
          point: description,
          department: momDepartmentLabel(ticket.department),
          targetDate: ticket.targetDate,
        ),
      );
    }
  }

  /// Attach governance tickets onto existing MOM points.
  void _linkTicketsToExistingPoints() {
    if (_tickets.isEmpty || _points.isEmpty) return;

    for (final p in _points) {
      final byPoint = findTicketForPoint(_tickets, p.id);
      if (byPoint != null) {
        p.issueId = byPoint.resolvedMomTicketId;
        p.raiseTicket = byPoint.raiseTicket || byPoint.isInternal;
        p.ticketRaisedAt = byPoint.createdAt ?? p.ticketRaisedAt;
        continue;
      }
      // Prefer explicit issueId link from MOM payload.
      final byIssue = findTicketForPoint(
        _tickets,
        null,
        issueId: p.issueId,
      );
      if (byIssue != null) {
        p.issueId = byIssue.resolvedMomTicketId;
        p.raiseTicket = byIssue.raiseTicket || byIssue.isInternal;
        p.ticketRaisedAt = byIssue.createdAt ?? p.ticketRaisedAt;
        continue;
      }
      // Only description-match when this MOM point already raised a ticket.
      if (!p.raiseTicket) continue;
      final byDesc = findTicketForPoint(
        _tickets,
        null,
        issueDescription: p.pointController.text,
      );
      if (byDesc != null) {
        p.issueId = byDesc.resolvedMomTicketId;
        p.ticketRaisedAt = byDesc.createdAt ?? p.ticketRaisedAt;
      }
    }
  }

  /// Show tickets from GET `/activities/{id}/mom/tickets` even when MOM
  /// points were not saved yet.
  void _seedPointsFromTickets() {
    if (_tickets.isEmpty) return;
    for (final ticket in _tickets) {
      final alreadyShown = _points.any((p) {
        if ((ticket.pointId ?? '').isNotEmpty && p.id == ticket.pointId) {
          return true;
        }
        if ((p.issueId ?? '').isNotEmpty &&
            p.issueId == ticket.resolvedMomTicketId) {
          return true;
        }
        final sameText = p.pointController.text.trim().toLowerCase() ==
            ticket.issueDescription.trim().toLowerCase();
        if (sameText && ticket.issueDescription.trim().isNotEmpty) return true;
        return _ticketForPoint(p)?.resolvedMomTicketId ==
            ticket.resolvedMomTicketId;
      });
      if (alreadyShown) continue;
      final description = ticket.issueDescription.trim();
      if (description.isEmpty) continue;
      _points.add(
        _EditableMomPoint(
          id: (ticket.pointId ?? '').trim().isNotEmpty
              ? ticket.pointId!.trim()
              : ticket.resolvedMomTicketId,
          status: ticket.isCompleted ? 'DONE' : 'OPEN',
          issueId: ticket.resolvedMomTicketId,
          raiseTicket: true,
          ticketRaisedAt: ticket.createdAt,
          point: description,
          department: momDepartmentLabel(ticket.department),
          targetDate: ticket.targetDate,
        ),
      );
    }
  }

  GovernanceTicketModel? _ticketForPoint(_EditableMomPoint p) {
    final byPoint = findTicketForPoint(_tickets, p.id);
    if (byPoint != null) return byPoint;
    if ((p.issueId ?? '').trim().isNotEmpty) {
      return findTicketForPoint(_tickets, p.id, issueId: p.issueId);
    }
    if (!p.raiseTicket) return null;
    return findTicketForPoint(
      _tickets,
      p.id,
      issueDescription: p.pointController.text,
    );
  }

  /// Point already linked to a governance ticket — show read-only card.
  bool _isExistingTicketPoint(int index) {
    if (index < 0 || index >= _points.length) return false;
    final p = _points[index];
    return p.raiseTicket ||
        (p.issueId ?? '').trim().isNotEmpty ||
        _ticketForPoint(p) != null;
  }

  Widget _buildReadonlyPointMetaCard({
    required String department,
    required String targetDate,
  }) {
    final dept = momDepartmentLabel(department);
    final date = targetDate.trim().isNotEmpty
        ? _formatTargetDate(targetDate)
        : '—';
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
              const Icon(Icons.apartment_rounded, size: 15, color: _kSlate),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  dept.isNotEmpty ? dept : '—',
                  softWrap: true,
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: _kDarkText,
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
                color: _kBlue,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  date,
                  softWrap: true,
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: _kDarkText,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Ticket Raise cell: "Ticket Raised" (+ date) when raised; else Raise button.
  Widget _buildTicketRaiseCell({
    required int index,
    required bool isSent,
  }) {
    final p = _points[index];
    final ticket = _ticketForPoint(p);
    final raised = ticket != null ||
        p.raiseTicket ||
        (p.ticketRaisedAt ?? '').trim().isNotEmpty;
    if (raised) {
      return MomTicketRaiseCell(
        ticket: ticket,
        raised: true,
        raisedAt: p.ticketRaisedAt,
      );
    }
    if (isSent || !_canEditMom) {
      return const MomTicketRaiseCell();
    }
    final operations = isOperationsDepartment(p.department);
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
                color: operations ? const Color(0xFFEA580C) : _kBlue,
              ),
              const SizedBox(width: 8),
              Text(
                _raisingTicket
                    ? (operations ? 'Saving…' : 'Raising…')
                    : (operations ? 'Save' : 'Raise Ticket'),
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: operations ? const Color(0xFFEA580C) : _kBlue,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  MomPointModel? _momPointForEditable(_EditableMomPoint p) {
    if (isMomPointId(p.id)) {
      for (final mp in widget.activity.mom.points) {
        if (mp.id == p.id) return mp;
      }
    }
    final issueKey = normalizeGovernanceTicketKey(p.issueId);
    if (issueKey.isNotEmpty) {
      for (final mp in widget.activity.mom.points) {
        if (normalizeGovernanceTicketKey(mp.issueId) == issueKey) return mp;
      }
    }
    final text = p.pointController.text.trim().toLowerCase();
    if (text.isEmpty) return null;
    for (final mp in widget.activity.mom.points) {
      if (mp.point.trim().toLowerCase() == text) return mp;
    }
    return null;
  }

  /// Status column: ticket status only.

  Widget _buildPointStatusCell({required int index}) {
    final p = _points[index];
    final ticket = _ticketForPoint(p);
    final momPoint = _momPointForEditable(p);
    if (momPoint != null) {
      p.status = momPoint.status;
      if (momPoint.issueId != null && momPoint.issueId!.isNotEmpty) {
        p.issueId = momPoint.issueId;
      }
      if (momPoint.raiseTicket) p.raiseTicket = true;
      if ((momPoint.ticketRaisedAt ?? '').isNotEmpty) {
        p.ticketRaisedAt = momPoint.ticketRaisedAt;
      }
      if (isMomPointId(momPoint.id)) p.id = momPoint.id;
    }

    if (ticket?.isInternal == true) {
      final momTicketId = ticket!.resolvedMomTicketId;
      if (!_canUpdateTicketStatus) {
        return MomPointTicketStatusCell(
          ticket: ticket,
          momStatus: p.status,
          pointDone: p.isDone || ticket.isCompleted,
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
    if (!widget.activity.isSent && _canEditMom) {
      return const SizedBox.shrink();
    }

    return MomPointTicketStatusCell(
      ticket: ticket,
      momStatus: p.status,
      pointDone: p.isDone,
    );
  }

  @override
  void dispose() {
    _subjectController.dispose();
    _bodyController.dispose();
    _meetingAttendeesController.dispose();
    _clientAttendeesController.dispose();
    _closingController.dispose();
    for (final p in _points) {
      p.dispose();
    }
    super.dispose();
  }

  void _sendMomEmail() {
    if (!_canEditMom) return;
    final to = List<String>.from(_toList);
    final cc = List<String>.from(_ccList);
    final subject = _subjectController.text.trim();
    final body = _bodyController.text.trim();
    final closing = _closingController.text.trim().isNotEmpty
        ? _closingController.text.trim()
        : _defaultClosingRemarks();

    if (to.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please add at least one recipient in "To".'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }
    if (subject.length < 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a subject.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }
    if (body.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter MOM body text.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    // Same payload shape as Governance MOM send.
    final pointsPayload = _points
        .map((p) {
          final pointText = p.pointController.text.trim();
          final rawDept = p.department.trim();
          final deptVal = (rawDept == 'L&D') ? 'LD' : rawDept;
          return <String, dynamic>{
            'point': pointText,
            'targetDate': p.targetDate.trim(),
            if (deptVal.isNotEmpty) 'department': deptVal,
          };
        })
        .where((p) => (p['point'] as String).isNotEmpty)
        .toList();

    for (final p in pointsPayload) {
      final target = (p['targetDate'] as String?) ?? '';
      if (target.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Each action point needs a target date.'),
            backgroundColor: Colors.redAccent,
          ),
        );
        return;
      }
    }

    HiveStorage.saveRecipientEmails([...to, ...cc]);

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

    context.read<MomBloc>().add(
          SendMomEmailAction(
            activityId: widget.activity.id,
            payload: payload,
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final act = widget.activity;
    final isSent = act.isSent;
    final activities = widget.activities;

    // Available roles
    final availableRoles = <String>{};
    for (final a in activities) {
      final r = a.role.isNotEmpty ? a.role : a.roleLabel;
      if (r.isNotEmpty) availableRoles.add(r);
    }
    final currentRole = act.role.isNotEmpty ? act.role : act.roleLabel;

    return BlocListener<MomBloc, MomState>(
      listenWhen: (prev, next) {
        final was = prev is MomLoaded && prev.momSendSuccess;
        final now = next is MomLoaded && next.momSendSuccess;
        return !was && now;
      },
      listener: (context, state) {
        _loadTickets();
      },
      child: LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 650;

        return GestureDetector(
          onTap: _unfocusObservation,
          behavior: HitTestBehavior.translucent,
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.symmetric(
              horizontal: isWide ? 24 : 16,
              vertical: 16,
            ),
            children: [
            // ── Breadcrumb: <- All sites ────────────────────────────────────
            InkWell(
              onTap: () {
                _unfocusObservation();
                context.read<MomBloc>().add(const BackToMomSitesList());
              },
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.arrow_back_rounded,
                      size: 16,
                      color: _kBlue,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'All sites',
                      style: GoogleFonts.outfit(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _kBlue,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),

            // ── Site Title & Subtitle ──────────────────────────────────────
            Text(
              widget.site.siteName,
              style: GoogleFonts.outfit(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                color: _kDarkText,
                letterSpacing: -0.3,
              ),
            ),
            if (_buildSiteCodeAndZone(widget.site, act).isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                _buildSiteCodeAndZone(widget.site, act),
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  color: _kSlate,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            const SizedBox(height: 2),
            Text(
              'Pick A Visit To Send Or Review MOM.',
              style: GoogleFonts.outfit(
                fontSize: 13,
                color: _kSlate,
                fontWeight: FontWeight.w400,
              ),
            ),
            const SizedBox(height: 16),

            // ── Visit Selection, Summary, Metrics & Status/Role Strip (Hidden for now) ──
            if (_showVisitOverviewSection) ...[
              if (activities.isNotEmpty) ...[
                _buildVisitSelectorSection(act, activities),
                const SizedBox(height: 12),

                // ── Summary Strip: Governance | Role | Visit date | Status ────
                _buildSummaryStrip(act, isSent),
                const SizedBox(height: 16),
              ],

              // ── 3 Metric Cards Row (All, Pending, Completed) ───────────────
              Row(
                children: [
                  Expanded(
                    child: _DetailMetricCard(
                      title: 'All',
                      count: activities.length,
                      icon: Icons.mail_outline_rounded,
                      activeColor: _kBlue,
                      isSelected: true,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _DetailMetricCard(
                      title: 'Pending',
                      count: activities.where((a) => a.isPending).length,
                      icon: Icons.access_time_rounded,
                      activeColor: _kAmber,
                      bgColor: const Color(0xFFFFFBEB),
                      borderColor: const Color(0xFFFDE68A),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _DetailMetricCard(
                      title: 'Completed',
                      count: activities.where((a) => a.isSent).length,
                      icon: Icons.check_circle_outline_rounded,
                      activeColor: _kGreen,
                      bgColor: const Color(0xFFF0FDF4),
                      borderColor: const Color(0xFFBBF7D0),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // ── Sub-row: Green Sent Pill / Amber Pill on Left, Role Dropdown on Right ──
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Status Pill
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: isSent
                          ? const Color(0xFFDCFCE7)
                          : const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isSent
                            ? const Color(0xFFBBF7D0)
                            : const Color(0xFFFDE68A),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isSent
                              ? Icons.check_circle_rounded
                              : Icons.access_time_rounded,
                          size: 15,
                          color: isSent ? _kGreen : _kAmber,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          isSent
                              ? 'SENT ON ${act.formattedSentAt.isNotEmpty ? act.formattedSentAt : act.formattedVisitDate}'
                              : 'MOM PENDING',
                          style: GoogleFonts.outfit(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: isSent ? _kGreen : _kAmber,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Role Dropdown [ EHS ⌵ ]
                  if (availableRoles.isNotEmpty)
                    Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: _kBorder),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: availableRoles.contains(currentRole)
                              ? currentRole
                              : availableRoles.first,
                          icon: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 18,
                            color: _kSlate,
                          ),
                          style: GoogleFonts.outfit(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: _kDarkText,
                          ),
                          items: availableRoles.map((role) {
                            return DropdownMenuItem<String>(
                              value: role,
                              child: Text(role),
                            );
                          }).toList(),
                          onChanged: (newRole) {
                            if (newRole != null) {
                              context
                                  .read<MomBloc>()
                                  .add(SelectMomRole(newRole));
                            }
                          },
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
            ],

            // ── Main Card (Activity Title + Sub-tabs + Content) ────────────
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _kBorder),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x06000000),
                    blurRadius: 10,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              padding: EdgeInsets.all(isWide ? 22 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Activity Header: title + Sent/Draft (match governance activity MOM)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          act.title,
                          style: GoogleFonts.outfit(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                            color: _kDarkText,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: isSent
                              ? const Color(0xFFDCFCE7)
                              : const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          isSent ? 'Sent' : 'Draft',
                          style: GoogleFonts.outfit(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: isSent
                                ? const Color(0xFF16A34A)
                                : _kBlue,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // MOM form (points + optional raise ticket live here)
                  _buildMomSubTabContent(act, isSent),
                ],
              ),
            ),
            const SizedBox(height: 36),
          ],
          ),
        );
      },
    ),
    );
  }

  String _buildSiteCodeAndZone(MomSiteItemModel site, MomActivityModel act) {
    final code = site.siteCode.isNotEmpty ? site.siteCode : act.siteCode;
    final zone = site.zoneName.isNotEmpty ? site.zoneName : act.zoneName;
    if (code.isNotEmpty && zone.isNotEmpty) {
      return '$code · $zone';
    } else if (code.isNotEmpty) {
      return code;
    }
    return zone;
  }

  Widget _buildVisitSelectorSection(
    MomActivityModel act,
    List<MomActivityModel> activities,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.event_note_rounded,
                  size: 15,
                  color: _kBlue,
                ),
                const SizedBox(width: 6),
                Text(
                  'Select Visit (${activities.length})',
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _kDarkText,
                  ),
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _kBorder),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildStyleToggleItem(
                    label: 'Dropdown',
                    icon: Icons.arrow_drop_down_circle_outlined,
                    index: 0,
                  ),
                  _buildStyleToggleItem(
                    label: 'Badges',
                    icon: Icons.label_outline_rounded,
                    index: 1,
                  ),
                  _buildStyleToggleItem(
                    label: 'Cards',
                    icon: Icons.grid_view_rounded,
                    index: 2,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (_visitSelectorStyle == 0)
          _buildDropdownSelector(act, activities)
        else if (_visitSelectorStyle == 1)
          _buildWrappedBadgesSelector(act, activities)
        else
          _buildCardTilesSelector(act, activities),
      ],
    );
  }

  Widget _buildStyleToggleItem({
    required String label,
    required IconData icon,
    required int index,
  }) {
    final isSelected = _visitSelectorStyle == index;
    return InkWell(
      onTap: () => setState(() => _visitSelectorStyle = index),
      borderRadius: BorderRadius.circular(6),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 3,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: isSelected ? _kBlue : _kSlate,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: GoogleFonts.outfit(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? _kBlue : _kSlate,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDropdownSelector(
    MomActivityModel act,
    List<MomActivityModel> activities,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFCBD5E1)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x06000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: activities.any((a) => a.id == act.id) ? act.id : activities.first.id,
          isExpanded: true,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: _kBlue,
            size: 20,
          ),
          borderRadius: BorderRadius.circular(12),
          items: activities.map((a) {
            final isItemSent = a.isSent;
            final isCurrent = a.id == act.id;
            return DropdownMenuItem<String>(
              value: a.id,
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isItemSent ? _kGreen : _kAmber,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${a.title} (${a.code})',
                      style: GoogleFonts.outfit(
                        fontSize: 13,
                        fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                        color: isCurrent ? _kBlue : _kDarkText,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    a.formattedVisitDate,
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      color: _kSlate,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: isItemSent
                          ? const Color(0xFFDCFCE7)
                          : const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isItemSent ? _kGreen : _kAmber,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          isItemSent ? 'Sent' : 'Pending',
                          style: GoogleFonts.outfit(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: isItemSent ? _kGreen : _kAmber,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
          onChanged: (newId) {
            if (newId != null && newId != act.id) {
              final selected = activities.firstWhere((a) => a.id == newId);
              context.read<MomBloc>().add(SelectMomActivityDirectly(selected));
            }
          },
        ),
      ),
    );
  }

  Widget _buildWrappedBadgesSelector(
    MomActivityModel act,
    List<MomActivityModel> activities,
  ) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: activities.map((a) {
        final isSelected = a.id == act.id;
        final isItemSent = a.isSent;
        return InkWell(
          onTap: () {
            if (!isSelected) {
              context.read<MomBloc>().add(SelectMomActivityDirectly(a));
            }
          },
          borderRadius: BorderRadius.circular(10),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: isSelected ? _kBlue : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isSelected ? _kBlue : const Color(0xFFE2E8F0),
                width: isSelected ? 1.5 : 1,
              ),
              boxShadow: isSelected
                  ? [
                      BoxShadow(
                        color: _kBlue.withValues(alpha: 0.25),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isSelected) ...[
                  const Icon(
                    Icons.check_rounded,
                    size: 15,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 6),
                ] else ...[
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isItemSent ? _kGreen : _kAmber,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  '${a.title} (${a.code})',
                  style: GoogleFonts.outfit(
                    fontSize: 12.5,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                    color: isSelected ? Colors.white : _kDarkText,
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildCardTilesSelector(
    MomActivityModel act,
    List<MomActivityModel> activities,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;
        final itemWidth = isMobile
            ? (constraints.maxWidth - (activities.length > 1 ? 10 : 0)) /
                    (activities.length > 1 ? 2 : 1) -
                1
            : 220.0;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: activities.map((a) {
            final isSelected = a.id == act.id;
            final isItemSent = a.isSent;
            return SizedBox(
              width: itemWidth.clamp(140.0, 360.0),
              child: InkWell(
                onTap: () {
                  if (!isSelected) {
                    context.read<MomBloc>().add(SelectMomActivityDirectly(a));
                  }
                },
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: isSelected ? const Color(0xFFEFF6FF) : Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isSelected ? _kBlue : _kBorder,
                      width: isSelected ? 1.5 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            a.code,
                            style: GoogleFonts.outfit(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: isSelected ? _kBlue : _kSlate,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: isItemSent
                                  ? const Color(0xFFDCFCE7)
                                  : const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              isItemSent ? 'Sent' : 'Pending',
                              style: GoogleFonts.outfit(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: isItemSent ? _kGreen : _kAmber,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        a.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.outfit(
                          fontSize: 12.5,
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w600,
                          color: _kDarkText,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        a.formattedVisitDate,
                        style: GoogleFonts.outfit(
                          fontSize: 11,
                          color: _kSlate,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildSummaryStrip(MomActivityModel act, bool isSent) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF1F6FD),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFDBEAFE)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 460;
          if (isNarrow) {
            return Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _buildSummaryItem('Governance', act.title),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildSummaryItem(
                        'Role',
                        act.role.isNotEmpty ? act.role : act.roleLabel,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _buildSummaryItem(
                        'Visit date',
                        act.formattedVisitDate,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildSummaryStatusItem(isSent),
                    ),
                  ],
                ),
              ],
            );
          }
          return Row(
            children: [
              Expanded(
                flex: 3,
                child: _buildSummaryItem('Governance', act.title),
              ),
              Expanded(
                flex: 2,
                child: _buildSummaryItem(
                  'Role',
                  act.role.isNotEmpty ? act.role : act.roleLabel,
                ),
              ),
              Expanded(
                flex: 2,
                child: _buildSummaryItem(
                  'Visit date',
                  act.formattedVisitDate,
                ),
              ),
              Expanded(
                flex: 2,
                child: _buildSummaryStatusItem(isSent),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSummaryItem(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value.isNotEmpty ? value : '—',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.outfit(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: _kDarkText,
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryStatusItem(bool isSent) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Status',
          style: GoogleFonts.outfit(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 3),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSent ? _kGreen : _kAmber,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              isSent ? 'Sent' : 'Pending',
              style: GoogleFonts.outfit(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: isSent ? _kGreen : _kAmber,
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ── MOM form content (To, Cc, Subject, Body, Attendees, Points) ───────────
  Widget _buildMomSubTabContent(MomActivityModel act, bool isSent) {
    final isWide = MediaQuery.sizeOf(context).width >= 720;
    final formLocked = isSent || !_canEditMom;
    final toInput = MultiEmailChipInput(
      key: ValueKey('mom_to_${act.id}'),
      label: 'To *',
      emails: _toList,
      isReadonly: formLocked,
      onAdd: (email) => setState(() => _toList.add(email)),
      onRemove: (email) => setState(() => _toList.remove(email)),
    );
    final ccInput = MultiEmailChipInput(
      key: ValueKey('mom_cc_${act.id}'),
      label: 'Cc',
      emails: _ccList,
      isReadonly: formLocked,
      onAdd: (email) => setState(() => _ccList.add(email)),
      onRemove: (email) => setState(() => _ccList.remove(email)),
      chipBackgroundColor: const Color(0xFFEFF6FF),
      chipBorderColor: const Color(0xFFBFDBFE),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isWide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: toInput),
              const SizedBox(width: 16),
              Expanded(child: ccInput),
            ],
          )
        else ...[
          toInput,
          const SizedBox(height: 14),
          ccInput,
        ],
        const SizedBox(height: 14),

        // Subject *
        _fieldLabel('Subject *'),
        _readonlyOrEditableField(
          controller: _subjectController,
          isReadonly: formLocked,
          hint: 'Subject line',
        ),
        const SizedBox(height: 14),

        // Body
        _fieldLabel('Body'),
        _readonlyOrEditableField(
          controller: _bodyController,
          isReadonly: formLocked,
          maxLines: 4,
          hint: 'E.G. Dear HR / L&D,',
        ),
        const SizedBox(height: 14),

        // PropCare Attendees
        _fieldLabel('PropCare Attendees'),
        _readonlyOrEditableField(
          controller: _meetingAttendeesController,
          isReadonly: formLocked,
          maxLines: 2,
          hint: 'Names Of PropCare Attendees',
        ),
        const SizedBox(height: 14),

        // Client Attendees
        _fieldLabel('Client Attendees'),
        _readonlyOrEditableField(
          controller: _clientAttendeesController,
          isReadonly: formLocked,
          maxLines: 2,
          hint: 'Names Of Client Attendees',
        ),
        const SizedBox(height: 18),

        // POINTS DISCUSSED section
        _buildPointsDiscussedHeader(isSent: isSent),
        const SizedBox(height: 10),
        _buildPointsDiscussedSection(isSent: isSent, formLocked: formLocked),
        if (!formLocked) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                _unfocusObservation();
                setState(() {
                  _points.add(
                    _EditableMomPoint(
                      id: 'p-${DateTime.now().millisecondsSinceEpoch}',
                      point: '',
                      department: '',
                      targetDate: DateTime.now()
                          .toIso8601String()
                          .split('T')
                          .first,
                    ),
                  );
                });
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: _kBlue,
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
        const SizedBox(height: 16),

        // Email closing statement
        _fieldLabel('Email'),
        _readonlyOrEditableField(
          controller: _closingController,
          isReadonly: formLocked,
          maxLines: 3,
          hint: _defaultClosingRemarks(),
        ),
        const SizedBox(height: 22),

        // Actions if pending — SafeArea keeps button above OS nav.
        if (!formLocked) ...[
          SafeArea(
            top: false,
            minimum: const EdgeInsets.only(bottom: 8),
            child: BlocBuilder<MomBloc, MomState>(
              buildWhen: (prev, next) {
                final a = prev is MomLoaded ? prev.isSendingMom : false;
                final b = next is MomLoaded ? next.isSendingMom : false;
                return a != b;
              },
              builder: (context, state) {
                final isBusy =
                    state is MomLoaded ? state.isSendingMom : false;
                return SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: isBusy ? null : _sendMomEmail,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _kBlue,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: _kBlue.withValues(alpha: 0.7),
                      disabledForegroundColor: Colors.white,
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
                            'Send MOM',
                            style: GoogleFonts.outfit(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  Widget _fieldLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: GoogleFonts.outfit(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: _kDarkText,
        ),
      ),
    );
  }

  Widget _readonlyOrEditableField({
    required TextEditingController controller,
    required bool isReadonly,
    int maxLines = 1,
    String hint = '',
  }) {
    return TextField(
      controller: controller,
      readOnly: isReadonly,
      maxLines: maxLines,
      style: GoogleFonts.outfit(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: _kDarkText,
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: GoogleFonts.outfit(
          fontSize: 13,
          color: _kSlate.withValues(alpha: 0.6),
        ),
        filled: true,
        fillColor: isReadonly ? const Color(0xFFF8FAFC) : Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 11,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _kBlue, width: 1.5),
        ),
      ),
    );
  }

  String _formatTargetDate(String iso) {
    if (iso.isEmpty) return 'Select Date';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return iso;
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
    const weekdays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    return '${dt.day} ${months[dt.month - 1]} ${dt.year} ${weekdays[dt.weekday - 1]}';
  }

  Future<void> _pickTargetDate(int index) async {
    final point = _points[index];
    final initial = DateTime.tryParse(point.targetDate) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) {
      setState(() {
        point.targetDate = picked.toIso8601String().split('T').first;
      });
    }
  }

  void _unfocusObservation() {
    FocusManager.instance.primaryFocus?.unfocus();
  }

  Widget _buildDepartmentSelectorWidget(int idx, bool isSent) {
    return buildMomDepartmentField(
      context: context,
      value: _points[idx].department,
      readOnly: isSent,
      onChanged: (v) => setState(() => _points[idx].department = v),
    );
  }

  Widget _buildTargetDateWidget(int idx, bool isSent) {
    final point = _points[idx];
    final hasDate = point.targetDate.isNotEmpty;
    if (isSent) {
      return Text(
        hasDate ? _formatTargetDate(point.targetDate) : '—',
        style: GoogleFonts.outfit(fontSize: 12.5, color: _kDarkText),
      );
    }
    return InkWell(
      onTap: () {
        _unfocusObservation();
        _pickTargetDate(idx);
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: _kBorder),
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
                color: _kBlue,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                hasDate ? _formatTargetDate(point.targetDate) : 'Select Date',
                softWrap: true,
                maxLines: 2,
                overflow: TextOverflow.visible,
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: hasDate ? _kDarkText : _kSlate,
                ),
              ),
            ),
            if (hasDate)
              InkWell(
                onTap: () {
                  _unfocusObservation();
                  setState(() => point.targetDate = '');
                },
                borderRadius: BorderRadius.circular(10),
                child: const Padding(
                  padding: EdgeInsets.all(2),
                  child: Icon(Icons.close_rounded, size: 14, color: _kSlate),
                ),
              ),
          ],
        ),
      ),
    );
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
            color: _kBlue,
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
                  color: _kDarkText,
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
                  color: _kSlate,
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
                color: _kDarkText,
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
    final description = point.pointController.text.trim();
    final department = momDepartmentLabel(point.department);
    final targetDate = point.targetDate.trim();
    final activityUuid = widget.activity.id.trim();
    final activityCode = widget.activity.code.trim();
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

    if (point.id.trim().isEmpty) {
      point.id = operations
          ? 'p-${DateTime.now().millisecondsSinceEpoch}'
          : 'draft-${DateTime.now().millisecondsSinceEpoch}';
    }

    final site = widget.site;
    final act = widget.activity;
    final company = site.siteName.isNotEmpty ? site.siteName : act.siteName;
    final zone = site.zoneName.isNotEmpty ? site.zoneName : act.zoneName;
    final cluster =
        site.clusterName.isNotEmpty ? site.clusterName : act.clusterName;

    setState(() => _raisingTicket = true);
    try {
      final created = operations
          ? await _ticketsDs.saveInternalTicket(
              activityUuid: activityUuid,
              point: description,
              department: department,
              targetDate: targetDate,
              pointId: point.id,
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
              pointId: point.id,
            );
      if (!mounted) return;
      setState(() {
        if (created.resolvedMomTicketId.isNotEmpty) {
          point.issueId = created.resolvedMomTicketId;
        }
        point.raiseTicket = true;
        point.ticketRaisedAt = created.createdAt;
        _tickets = [
          created,
          ..._tickets.where(
            (t) => normalizeGovernanceTicketKey(t.resolvedMomTicketId) !=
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

  Widget _buildPointsDiscussedSection({
    required bool isSent,
    required bool formLocked,
  }) {
    final isWide = MediaQuery.sizeOf(context).width >= 600;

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
                color: _kSlate,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              isSent || formLocked
                  ? 'No points discussed were recorded.'
                  : 'No points yet',
              style: GoogleFonts.outfit(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: _kDarkText,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              isSent || formLocked
                  ? 'Tickets and status appear here when discussion points are recorded.'
                  : 'Tap Add Point to capture observations and actions.',
              textAlign: TextAlign.center,
              style: GoogleFonts.outfit(fontSize: 12.5, color: _kSlate),
            ),
          ],
        ),
      );
    }

    if (!isWide) {
      return Column(
        children: List.generate(_points.length, (idx) {
          final p = _points[idx];
          final locked = formLocked || _isExistingTicketPoint(idx);
          final pointText = p.pointController.text.trim().isNotEmpty
              ? p.pointController.text.trim()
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
                          color: _kBlue,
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
                                  color: _kDarkText,
                                  height: 1.35,
                                ),
                              ),
                            )
                          : Stack(
                              children: [
                                TextField(
                                  controller: p.pointController,
                                  onChanged: (_) => setState(() {}),
                                  textAlign: TextAlign.center,
                                  textAlignVertical: TextAlignVertical.center,
                                  minLines: 1,
                                  maxLines: 6,
                                  keyboardType: TextInputType.multiline,
                                  textInputAction: TextInputAction.newline,
                                  style: GoogleFonts.outfit(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: _kDarkText,
                                    height: 1.35,
                                  ),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    filled: true,
                                    fillColor: const Color(0xFFF8FAFC),
                                    contentPadding: EdgeInsets.fromLTRB(
                                      12,
                                      10,
                                      p.pointController.text.isNotEmpty
                                          ? 34
                                          : 12,
                                      10,
                                    ),
                                    hintText: 'Observation / Action',
                                    hintStyle: GoogleFonts.outfit(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: _kSlate.withValues(alpha: 0.7),
                                      height: 1.35,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: const BorderSide(
                                        color: _kBorder,
                                      ),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: const BorderSide(
                                        color: _kBorder,
                                      ),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: const BorderSide(
                                        color: _kBlue,
                                      ),
                                    ),
                                  ),
                                ),
                                if (p.pointController.text.isNotEmpty)
                                  Positioned(
                                    top: 4,
                                    right: 4,
                                    child: InkWell(
                                      onTap: () {
                                        setState(() {
                                          p.pointController.clear();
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
                                          color: _kSlate,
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
                          onTap: () {
                            _unfocusObservation();
                            setState(() {
                              final removed = _points.removeAt(idx);
                              removed.dispose();
                            });
                          },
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
                    department: p.department,
                    targetDate: p.targetDate,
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
                        _buildDepartmentSelectorWidget(idx, false),
                        const SizedBox(height: 8),
                        _buildTargetDateWidget(idx, false),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                _buildTicketRaiseCell(index: idx, isSent: formLocked),
                if (isSent || formLocked || _ticketForPoint(p)?.isInternal == true) ...[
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

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _kBorder),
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
                      color: _kSlate,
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
                      color: _kSlate,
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
                      color: _kSlate,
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
                      color: _kSlate,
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
                      color: _kSlate,
                    ),
                  ),
                ),
                if (!formLocked) const SizedBox(width: 40),
              ],
            ),
          ),
          const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
          ...List.generate(_points.length, (idx) {
            final p = _points[idx];
            final locked = formLocked || _isExistingTicketPoint(idx);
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
                            p.pointController.text,
                            softWrap: true,
                            style: GoogleFonts.outfit(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: _kDarkText,
                            ),
                          )
                        : TextField(
                            controller: p.pointController,
                            style: GoogleFonts.outfit(
                              fontSize: 13,
                              color: _kDarkText,
                            ),
                            decoration: InputDecoration(
                              isDense: true,
                              border: InputBorder.none,
                              hintText: 'Observation / Action',
                              hintStyle: GoogleFonts.outfit(
                                fontSize: 13,
                                color: _kSlate.withValues(alpha: 0.7),
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 3,
                    child: _buildDepartmentSelectorWidget(idx, locked),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: _buildTargetDateWidget(idx, locked),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 3,
                    child: _buildTicketRaiseCell(index: idx, isSent: formLocked),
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
                      onPressed: () {
                        _unfocusObservation();
                        setState(() {
                          final removed = _points.removeAt(idx);
                          removed.dispose();
                        });
                      },
                    ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

}

// ── Detail Metric Card ───────────────────────────────────────────────────────
class _DetailMetricCard extends StatelessWidget {
  final String title;
  final int count;
  final IconData icon;
  final Color activeColor;
  final Color bgColor;
  final Color borderColor;
  final bool isSelected;

  const _DetailMetricCard({
    required this.title,
    required this.count,
    required this.icon,
    required this.activeColor,
    this.bgColor = Colors.white,
    this.borderColor = const Color(0xFFE2E8F0),
    this.isSelected = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isSelected ? activeColor : borderColor,
          width: isSelected ? 1.8 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: GoogleFonts.outfit(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isSelected ? activeColor : _kSlate,
                ),
              ),
              Icon(
                icon,
                size: 15,
                color: isSelected ? activeColor : _kSlate,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '$count',
            style: GoogleFonts.outfit(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: isSelected ? activeColor : _kDarkText,
              height: 1.0,
            ),
          ),
        ],
      ),
    );
  }
}

