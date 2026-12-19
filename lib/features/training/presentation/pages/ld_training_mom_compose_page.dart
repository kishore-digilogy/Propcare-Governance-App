import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/errors/error_handler.dart';
import '../../../../core/storage/hive_storage.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../../mom/data/datasources/governance_tickets_remote_datasource.dart';
import '../../../mom/data/models/governance_ticket_model.dart';
import '../../../mom/data/mom_departments.dart';
import '../../../mom/presentation/mom_list_refresh.dart';
import '../../../mom/presentation/widgets/mom_ticket_widgets.dart';
import '../../../mom/presentation/widgets/multi_email_chip_input.dart';
import '../../data/datasources/ld_training_remote_datasource.dart';
import '../../data/models/ld_training_site_model.dart';

const _kOrange = Color(0xFFEA580C);
const _kSlate = Color(0xFF64748B);
const _kInk = Color(0xFF0F172A);
const _kBorder = Color(0xFFE2E8F0);
const _kBlue = Color(0xFF1A73E8);

String _defaultClosing() {
  final name = HiveStorage.userName?.trim();
  if (name != null && name.isNotEmpty) return 'Regards,\n$name';
  final profileName = HiveStorage.userProfile?['name']?.toString().trim();
  if (profileName != null && profileName.isNotEmpty) {
    return 'Regards,\n$profileName';
  }
  return 'Regards,\nGovernance Team';
}

String _formatMomDate([DateTime? dt]) {
  final d = (dt ?? DateTime.now()).toLocal();
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

class _PointDraft {
  _PointDraft() : id = 'draft-${DateTime.now().microsecondsSinceEpoch}';

  String id;
  final TextEditingController pointCtrl = TextEditingController();
  String department = '';
  String targetDate = '';
  bool raiseTicket = false;
  bool internalSaved = false;
  String? ticketRaisedAt;
  String? momTicketId;
  GovernanceTicketModel? ticket;
  bool raising = false;
  bool completing = false;

  bool get locked =>
      raiseTicket ||
      internalSaved ||
      ticket != null ||
      (ticketRaisedAt ?? '').trim().isNotEmpty;

  void dispose() => pointCtrl.dispose();

  Map<String, dynamic>? toPayload() {
    final point = pointCtrl.text.trim();
    if (point.isEmpty) return null;
    final rawDept = department.trim();
    final deptVal = (rawDept == 'L&D') ? 'LD' : rawDept;
    return {
      'id': id,
      'point': point,
      'targetDate': targetDate.trim(),
      if (deptVal.isNotEmpty) 'department': deptVal,
      'raiseTicket': raiseTicket,
      if (ticketRaisedAt != null) 'ticketRaisedAt': ticketRaisedAt,
      if (momTicketId != null) 'momTicketId': momTicketId,
      if (internalSaved) 'internalSaved': true,
    };
  }
}

/// L&D MOM compose — POST /ld-training/sessions/{sessionId}/mom
class LdTrainingMomComposePage extends StatefulWidget {
  final LdTrainingSiteModel session;
  final String module; // "Site Observation" | "Training Report" | "L&D Training"
  final String? reportId;
  /// Web L&D MOM & Email sends training MOM without `module` / `reportId`.
  final bool trainingMom;
  final LdTrainingRemoteDataSource? dataSource;
  final GovernanceTicketsRemoteDataSource? ticketsDataSource;

  const LdTrainingMomComposePage({
    super.key,
    required this.session,
    required this.module,
    this.reportId,
    this.trainingMom = false,
    this.dataSource,
    this.ticketsDataSource,
  });

  @override
  State<LdTrainingMomComposePage> createState() =>
      _LdTrainingMomComposePageState();
}

class _LdTrainingMomComposePageState extends State<LdTrainingMomComposePage> {
  late final LdTrainingRemoteDataSource _ds;
  late final GovernanceTicketsRemoteDataSource _ticketsDs;

  final List<String> _to = [];
  final List<String> _cc = [];
  final _subjectCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  final _meetingCtrl = TextEditingController();
  final _clientCtrl = TextEditingController();
  final _closingCtrl = TextEditingController();
  final List<_PointDraft> _points = [];

  bool _sending = false;

  LdTrainingSiteInfo get _site => widget.session.site;

  String get _bannerText {
    final site = _site.name.isNotEmpty ? _site.name : 'Site';
    final client =
        _site.clientName.isNotEmpty ? _site.clientName : site;
    return '${widget.module} MOM - $site · Client $client, ${_formatMomDate()}.';
  }

  @override
  void initState() {
    super.initState();
    _ds = widget.dataSource ?? LdTrainingRemoteDataSourceImpl();
    _ticketsDs =
        widget.ticketsDataSource ?? GovernanceTicketsRemoteDataSourceImpl();
    _bootstrap();
  }

  void _bootstrap() {
    final site = _site.name.isNotEmpty ? _site.name : 'Site';
    _subjectCtrl.text = widget.trainingMom
        ? 'L&D Training MOM - $site - ${_formatMomDate()}'
        : '${widget.module} MOM - $site - ${_formatMomDate()}';
    _closingCtrl.text = _defaultClosing();

    final clientEmail = _site.clientEmail.trim();
    if (clientEmail.isNotEmpty) _to.add(clientEmail);

    // Prefill from last matching MOM draft/history if present.
    final history = widget.trainingMom
        ? widget.session.moms
        : widget.module == 'Training Report'
            ? widget.session.reportMoms
            : widget.session.observationMoms;
    LdTrainingMomRecord? match;
    for (final m in history) {
      if (widget.reportId != null &&
          m.reportId != null &&
          m.reportId == widget.reportId) {
        match = m;
        break;
      }
    }
    match ??= history.isNotEmpty ? history.first : null;
    if (match != null && match.sentAt.isEmpty) {
      // Only prefill unsent/draft-like fields; history is already sent.
    }
    // Always seed suggestions; keep To as client email for a fresh compose.
  }

  @override
  void dispose() {
    _subjectCtrl.dispose();
    _bodyCtrl.dispose();
    _meetingCtrl.dispose();
    _clientCtrl.dispose();
    _closingCtrl.dispose();
    for (final p in _points) {
      p.dispose();
    }
    super.dispose();
  }

  Future<void> _raiseTicketForPoint(int index) async {
    if (index < 0 || index >= _points.length) return;
    final point = _points[index];
    if (point.raising || point.locked) return;

    final description = point.pointCtrl.text.trim();
    final department = momDepartmentLabel(point.department);
    final targetDate = point.targetDate.trim();
    final operations = isOperationsDepartment(department);
    final actionTitle = operations ? 'Save' : 'Raise Ticket';
    final sessionId = widget.session.id.trim();

    if (description.length < 2) {
      AppSnackBar.error(
        context,
        title: actionTitle,
        message: 'Enter the point first.',
      );
      return;
    }
    if (department.isEmpty) {
      AppSnackBar.error(
        context,
        title: actionTitle,
        message: operations
            ? 'Select Operations before saving.'
            : 'Select a department.',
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
    if (sessionId.isEmpty) {
      AppSnackBar.error(
        context,
        title: actionTitle,
        message: 'Training session id is missing.',
      );
      return;
    }

    final site = widget.session.site;
    final company = site.name.trim().isNotEmpty ? site.name.trim() : 'Site';
    final zone = site.zoneName.trim().isEmpty ? '-' : site.zoneName.trim();
    final cluster =
        site.clusterName.trim().isEmpty ? '-' : site.clusterName.trim();

    setState(() => point.raising = true);
    try {
      final created = operations
          ? await _ticketsDs.saveTrainingInternalTicket(
              sessionId: sessionId,
              point: description,
              department: department,
              targetDate: targetDate,
              pointId: point.id,
            )
          : await _ticketsDs.raiseAndStoreTrainingTicket(
              sessionId: sessionId,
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
        point.ticket = created;
        point.momTicketId = created.resolvedMomTicketId;
        point.ticketRaisedAt = created.createdAt ?? DateTime.now().toIso8601String();
        point.internalSaved = operations || created.isInternal;
        point.raiseTicket = !point.internalSaved;
        point.raising = false;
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
          message: (created.reason ?? '').trim().isNotEmpty
              ? created.reason!
              : (created.ticketStatus.isNotEmpty
                  ? created.ticketStatus
                  : 'Ticket could not be created.'),
        );
      } else {
        AppSnackBar.success(
          context,
          title: 'Ticket Created',
          message: (created.ticketNumber ?? '').trim().isNotEmpty
              ? created.ticketNumber!
              : 'Ticket raised successfully.',
        );
      }
      MomListRefresh.request();
    } catch (e) {
      if (!mounted) return;
      setState(() => point.raising = false);
      AppSnackBar.error(
        context,
        title: operations ? 'Save failed' : 'Raise Ticket failed',
        message: AppErrorHandler.apiErrorMessage(e),
      );
    }
  }

  Future<void> _completeInternalTicket(int index) async {
    if (index < 0 || index >= _points.length) return;
    final point = _points[index];
    final momTicketId = (point.momTicketId ?? point.ticket?.resolvedMomTicketId ?? '')
        .trim();
    if (momTicketId.isEmpty || point.completing) return;
    if (point.ticket?.isCompleted == true) return;

    setState(() => point.completing = true);
    try {
      final updated = await _ticketsDs.updateInternalTicketStatus(
        momTicketId: momTicketId,
        status: 'COMPLETED',
      );
      if (!mounted) return;
      setState(() {
        point.ticket = (point.ticket ?? updated).copyWith(status: 'COMPLETED');
        point.completing = false;
      });
      MomListRefresh.request();
    } catch (e) {
      if (!mounted) return;
      setState(() => point.completing = false);
      AppSnackBar.error(
        context,
        title: 'Status update failed',
        message: AppErrorHandler.apiErrorMessage(e),
      );
    }
  }

  Future<void> _onAddPoint() async {
    if (HiveStorage.isLdRole) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            'Under Discussion',
            style: GoogleFonts.outfit(
              fontWeight: FontWeight.w700,
              color: _kInk,
            ),
          ),
          content: Text(
            'Adding MOM points is under discussion. Stay tuned!',
            style: GoogleFonts.outfit(color: _kSlate, height: 1.35),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(
                'Got it',
                style: GoogleFonts.outfit(
                  fontWeight: FontWeight.w700,
                  color: _kOrange,
                ),
              ),
            ),
          ],
        ),
      );
      return;
    }
    setState(() => _points.add(_PointDraft()));
  }

  Future<void> _pickTargetDate(_PointDraft point) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(point.targetDate) ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
    );
    if (picked == null) return;
    final y = picked.year.toString().padLeft(4, '0');
    final m = picked.month.toString().padLeft(2, '0');
    final d = picked.day.toString().padLeft(2, '0');
    setState(() => point.targetDate = '$y-$m-$d');
  }

  Future<void> _send() async {
    final to = List<String>.from(_to);
    final cc = List<String>.from(_cc);
    final subject = _subjectCtrl.text.trim();
    final body = _bodyCtrl.text.trim();
    final closing = _closingCtrl.text.trim().isNotEmpty
        ? _closingCtrl.text.trim()
        : _defaultClosing();

    if (to.isEmpty) {
      _toast('Please add at least one recipient in "To".', error: true);
      return;
    }
    if (subject.length < 3) {
      _toast('Please enter a subject.', error: true);
      return;
    }
    if (body.isEmpty) {
      _toast('Please enter MOM body text.', error: true);
      return;
    }

    final points = <Map<String, dynamic>>[];
    for (final p in _points) {
      final payload = p.toPayload();
      if (payload == null) continue;
      if ((payload['targetDate'] as String?)?.isEmpty ?? true) {
        _toast('Each action point needs a target date.', error: true);
        return;
      }
      points.add(payload);
    }

    final payload = <String, dynamic>{
      'to': to,
      'cc': cc,
      'subject': subject,
      'body': body,
      'meetingAttendees': _meetingCtrl.text.trim(),
      'clientAttendees': _clientCtrl.text.trim(),
      'points': points,
      'closing': closing,
      if (!widget.trainingMom) 'module': widget.module,
      if (!widget.trainingMom) 'reportId': widget.reportId,
    };

    setState(() => _sending = true);
    try {
      await HiveStorage.saveRecipientEmails([...to, ...cc]);
      await _ds.sendMom(sessionId: widget.session.id, payload: payload);
      if (!mounted) return;
      _toast('MOM sent successfully.');
      MomListRefresh.request();
      Navigator.of(context).pop(true);
    } on DioException catch (e) {
      if (!mounted) return;
      final msg = e.response?.data is Map
          ? (e.response?.data['message'] ??
                  e.response?.data['error'] ??
                  e.message)
              ?.toString()
          : e.message;
      _toast(msg ?? 'Failed to send MOM', error: true);
    } catch (e) {
      if (!mounted) return;
      _toast(e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _toast(String msg, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: GoogleFonts.outfit()),
        backgroundColor: error ? const Color(0xFFDC2626) : const Color(0xFF16A34A),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final siteTitle = _site.name.isNotEmpty ? _site.name : 'Site';
    final client =
        _site.clientName.isNotEmpty ? _site.clientName : siteTitle;
    final suggestions = <String>{
      ...widget.session.suggestedEmails,
      ...HiveStorage.savedRecipientEmails,
    }..removeWhere((e) => _to.contains(e) || _cc.contains(e));

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 16, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                    color: _kInk,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'MOM & Email',
                          style: GoogleFonts.outfit(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: _kInk,
                          ),
                        ),
                        Text(
                          '$siteTitle · $client',
                          style: GoogleFonts.outfit(
                            fontSize: 12.5,
                            color: _kSlate,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFEDD5),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Draft',
                      style: GoogleFonts.outfit(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: _kOrange,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF7ED),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFDBA74)),
                  ),
                  child: Text(
                    _bannerText,
                    style: GoogleFonts.outfit(
                      fontSize: 12.5,
                      color: const Color(0xFF9A3412),
                      height: 1.35,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                MultiEmailChipInput(
                  label: 'To *',
                  helperText:
                      'Defaults To Site Contact Person. Use Add For Additional To Recipients.',
                  emails: _to,
                  isReadonly: _sending,
                  extraSuggestions: suggestions,
                  onAdd: (e) => setState(() {
                    if (!_to.contains(e)) _to.add(e);
                  }),
                  onRemove: (e) => setState(() => _to.remove(e)),
                ),
                const SizedBox(height: 14),
                MultiEmailChipInput(
                  label: 'Cc',
                  helperText: 'Use Add For Extra Cc Emails.',
                  emails: _cc,
                  isReadonly: _sending,
                  extraSuggestions: suggestions,
                  onAdd: (e) => setState(() {
                    if (!_cc.contains(e)) _cc.add(e);
                  }),
                  onRemove: (e) => setState(() => _cc.remove(e)),
                ),
                const SizedBox(height: 14),
                _LabeledField(
                  label: 'Subject',
                  child: TextField(
                    controller: _subjectCtrl,
                    enabled: !_sending,
                    style: GoogleFonts.outfit(fontSize: 13.5),
                    decoration: _inputDecoration(),
                  ),
                ),
                const SizedBox(height: 14),
                _LabeledField(
                  label: 'Body',
                  child: TextField(
                    controller: _bodyCtrl,
                    enabled: !_sending,
                    minLines: 4,
                    maxLines: 8,
                    style: GoogleFonts.outfit(fontSize: 13.5),
                    decoration: _inputDecoration(hint: 'E.G. Dear HR / L&D,'),
                  ),
                ),
                const SizedBox(height: 14),
                _LabeledField(
                  label: 'Propcare Attendees',
                  child: TextField(
                    controller: _meetingCtrl,
                    enabled: !_sending,
                    minLines: 2,
                    maxLines: 4,
                    style: GoogleFonts.outfit(fontSize: 13.5),
                    decoration: _inputDecoration(
                      hint: 'Names Of People Who Attended This Meeting',
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                _LabeledField(
                  label: 'Client Attendees',
                  child: TextField(
                    controller: _clientCtrl,
                    enabled: !_sending,
                    minLines: 2,
                    maxLines: 4,
                    style: GoogleFonts.outfit(fontSize: 13.5),
                    decoration: _inputDecoration(
                      hint: 'Names Of Client Attendees',
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Points Discussed',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.outfit(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: _kInk,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _sending ? null : _onAddPoint,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: Text(
                        'Add Point',
                        style: GoogleFonts.outfit(fontWeight: FontWeight.w600),
                      ),
                      style: TextButton.styleFrom(foregroundColor: _kOrange),
                    ),
                  ],
                ),
                if (_points.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _kBorder),
                    ),
                    child: Text(
                      'No Points Yet - Add Manually, Or Seed From Checklist "No" Rows If Filled',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.outfit(
                        fontSize: 12.5,
                        color: _kSlate,
                      ),
                    ),
                  )
                else
                  ...List.generate(_points.length, (i) {
                    final p = _points[i];
                    final operations = isOperationsDepartment(p.department);
                    final locked = p.locked || _sending;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: _kBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: p.pointCtrl,
                                  enabled: !locked,
                                  decoration: _inputDecoration(hint: 'Point'),
                                  style: GoogleFonts.outfit(fontSize: 13),
                                ),
                              ),
                              if (!p.locked) ...[
                                const SizedBox(width: 4),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 36,
                                    minHeight: 36,
                                  ),
                                  onPressed: _sending
                                      ? null
                                      : () => setState(() {
                                            p.dispose();
                                            _points.removeAt(i);
                                          }),
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    color: Color(0xFFDC2626),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: locked
                                    ? InputDecorator(
                                        decoration: _inputDecoration(
                                          hint: 'Department',
                                        ),
                                        child: Text(
                                          momDepartmentLabel(p.department)
                                                  .isEmpty
                                              ? 'Department'
                                              : momDepartmentLabel(
                                                  p.department,
                                                ),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.outfit(
                                            fontSize: 12.5,
                                            color: _kInk,
                                          ),
                                        ),
                                      )
                                    : buildMomDepartmentField(
                                        context: context,
                                        value: p.department,
                                        onChanged: (v) => setState(
                                          () => p.department = v,
                                        ),
                                      ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: InkWell(
                                  onTap: locked
                                      ? null
                                      : () => _pickTargetDate(p),
                                  child: InputDecorator(
                                    decoration: _inputDecoration(
                                      hint: 'Target',
                                    ),
                                    child: Text(
                                      p.targetDate.isEmpty
                                          ? 'Target'
                                          : p.targetDate,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.outfit(
                                        fontSize: 12.5,
                                        color: p.targetDate.isEmpty
                                            ? const Color(0xFF94A3B8)
                                            : _kInk,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (p.locked)
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                MomTicketRaiseCell(
                                  ticket: p.ticket,
                                  raised: true,
                                  raisedAt: p.ticketRaisedAt,
                                ),
                                if (p.internalSaved ||
                                    p.ticket?.isInternal == true) ...[
                                  const SizedBox(height: 8),
                                  MomInternalStatusToggle(
                                    status: p.ticket?.status ?? 'OPEN',
                                    busy: p.completing,
                                    onComplete: () =>
                                        _completeInternalTicket(i),
                                  ),
                                ],
                              ],
                            )
                          else
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: p.raising || _sending
                                    ? null
                                    : () => _raiseTicketForPoint(i),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: operations
                                      ? const Color(0xFFFFF7ED)
                                      : const Color(0xFFEFF6FF),
                                  foregroundColor:
                                      operations ? _kOrange : _kBlue,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    side: BorderSide(
                                      color: operations
                                          ? const Color(0xFFFDBA74)
                                          : const Color(0xFFDBEAFE),
                                    ),
                                  ),
                                ),
                                icon: p.raising
                                    ? SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: operations
                                              ? _kOrange
                                              : _kBlue,
                                        ),
                                      )
                                    : Icon(
                                        operations
                                            ? Icons.save_outlined
                                            : Icons
                                                .confirmation_number_outlined,
                                        size: 16,
                                      ),
                                label: Text(
                                  p.raising
                                      ? (operations
                                          ? 'Saving…'
                                          : 'Raising…')
                                      : (operations
                                          ? 'Save'
                                          : 'Raise Ticket'),
                                  style: GoogleFonts.outfit(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  }),
                const SizedBox(height: 14),
                _LabeledField(
                  label: 'Signature',
                  child: TextField(
                    controller: _closingCtrl,
                    enabled: !_sending,
                    minLines: 2,
                    maxLines: 4,
                    style: GoogleFonts.outfit(fontSize: 13.5),
                    decoration: _inputDecoration(),
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: _sending ? null : _send,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _kOrange,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _sending
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.4,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            'Send MOM',
                            style: GoogleFonts.outfit(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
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

  InputDecoration _inputDecoration({String? hint}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: GoogleFonts.outfit(
        fontSize: 13,
        color: const Color(0xFF94A3B8),
      ),
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: _kBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: _kBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: _kBlue, width: 1.4),
      ),
    );
  }
}

class _LabeledField extends StatelessWidget {
  final String label;
  final Widget child;
  const _LabeledField({required this.label, required this.child});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: _kSlate,
          ),
        ),
        const SizedBox(height: 6),
        child,
      ],
    );
  }
}
