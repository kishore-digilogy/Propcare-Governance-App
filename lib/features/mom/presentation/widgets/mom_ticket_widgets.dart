import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../data/models/governance_ticket_model.dart';
import '../../data/mom_departments.dart';

const _kBlue = Color(0xFF1A73E8);
const _kSlate = Color(0xFF64748B);
const _kBorder = Color(0xFFE2E8F0);
const _kDarkText = Color(0xFF0F172A);
const _kGreen = Color(0xFF16A34A);
const _kRed = Color(0xFFDC2626);
const _kAmber = Color(0xFFD97706);
const _kOrange = Color(0xFFEA580C);

/// Searchable department picker (MOM + Governance).
Future<String?> showMomDepartmentPicker({
  required BuildContext context,
  String? current,
  bool includeOperations = true,
}) async {
  var search = '';
  final currentLabel = momDepartmentLabel(current);
  final departments =
      momDepartmentPickerOptions(includeOperations: includeOperations);

  return showDialog<String>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (context, setModalState) {
        final filtered = departments
            .where((d) => d.toLowerCase().contains(search.toLowerCase()))
            .toList();

        return Dialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Select Department',
                          style: GoogleFonts.outfit(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: _kDarkText,
                          ),
                        ),
                      ),
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () => Navigator.of(dialogCtx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    onChanged: (v) => setModalState(() => search = v),
                    style: GoogleFonts.outfit(fontSize: 13),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      hintText: 'Search Name Or Role...',
                      filled: true,
                      fillColor: const Color(0xFFF8FAFC),
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: _kBorder),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: _kBorder),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(
                          color: Color(0xFFF97316),
                          width: 1.4,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 280),
                    child: filtered.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            child: Center(
                              child: Text(
                                'No Departments Match',
                                style: GoogleFonts.outfit(
                                  fontSize: 13,
                                  color: _kSlate,
                                ),
                              ),
                            ),
                          )
                        : ListView.separated(
                            shrinkWrap: true,
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const Divider(
                              height: 1,
                              color: Color(0xFFF1F5F9),
                            ),
                            itemBuilder: (context, i) {
                              final dept = filtered[i];
                              final selected = dept == currentLabel;
                              return ListTile(
                                dense: true,
                                title: Text(
                                  dept,
                                  softWrap: true,
                                  maxLines: 3,
                                  overflow: TextOverflow.visible,
                                  style: GoogleFonts.outfit(
                                    fontSize: 13.5,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                    color: selected ? _kBlue : _kDarkText,
                                  ),
                                ),
                                trailing: selected
                                    ? const Icon(
                                        Icons.check_rounded,
                                        size: 18,
                                        color: _kBlue,
                                      )
                                    : null,
                                onTap: () =>
                                    Navigator.of(dialogCtx).pop(dept),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Compact field that opens [showMomDepartmentPicker].
Widget buildMomDepartmentField({
  required BuildContext context,
  required String value,
  required ValueChanged<String> onChanged,
  bool readOnly = false,
  Color accent = const Color(0xFFF97316),
  bool includeOperations = true,
}) {
  final label = momDepartmentLabel(value);
  final has = label.isNotEmpty;
  if (readOnly) {
    return Text(
      has ? label : '—',
      softWrap: true,
      maxLines: 3,
      overflow: TextOverflow.visible,
      style: GoogleFonts.outfit(fontSize: 12.5, color: _kDarkText),
    );
  }
  return InkWell(
    onTap: () async {
      final picked = await showMomDepartmentPicker(
        context: context,
        current: value,
        includeOperations: includeOperations,
      );
      if (picked != null && picked.isNotEmpty) onChanged(picked);
    },
    borderRadius: BorderRadius.circular(8),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: accent, width: 1.2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              has ? label : 'Select Department',
              softWrap: true,
              maxLines: 3,
              overflow: TextOverflow.visible,
              style: GoogleFonts.outfit(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: has ? _kDarkText : _kSlate,
              ),
            ),
          ),
          const SizedBox(width: 4),
          Icon(
            Icons.keyboard_arrow_up_rounded,
            size: 18,
            color: accent,
          ),
        ],
      ),
    ),
  );
}

String formatMomTicketDate(String? iso) {
  if (iso == null || iso.trim().isEmpty) return '';
  try {
    final dt = DateTime.parse(iso).toLocal();
    return DateFormat('d MMM yyyy').format(dt);
  } catch (_) {
    return iso;
  }
}

/// Ticket Raise column — raised status / internal saved / date / reason.
class MomTicketRaiseCell extends StatelessWidget {
  final GovernanceTicketModel? ticket;
  /// Fallback when MOM has `raiseTicket` / `ticketRaisedAt` but tickets API
  /// record is not loaded yet.
  final String? raisedAt;
  final bool raised;

  const MomTicketRaiseCell({
    super.key,
    this.ticket,
    this.raisedAt,
    this.raised = false,
  });

  @override
  Widget build(BuildContext context) {
    final hasTicket = ticket != null;
    final isRaised = hasTicket || raised || (raisedAt ?? '').trim().isNotEmpty;
    if (!isRaised) {
      return Text(
        '—',
        style: GoogleFonts.outfit(fontSize: 12.5, color: _kSlate),
      );
    }

    if (ticket?.isInternal == true) {
      final savedOn = formatMomTicketDate(ticket?.createdAt ?? raisedAt);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Saved',
            style: GoogleFonts.outfit(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: _kGreen,
            ),
          ),
          if (savedOn.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              savedOn,
              style: GoogleFonts.outfit(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: _kSlate,
              ),
            ),
          ],
        ],
      );
    }

    final reason = (ticket?.reason ?? '').trim();
    final ticketStatus = (ticket?.ticketStatus ?? '').trim();
    if (ticket != null &&
        (ticket!.isFailed ||
            ((ticket!.status ?? '').trim().isEmpty && reason.isNotEmpty))) {
      final label = ticketStatus.isNotEmpty
          ? ticketStatus.toUpperCase()
          : (reason.isNotEmpty ? reason.toUpperCase() : 'TICKET FAILED');
      final raisedOn = formatMomTicketDate(ticket?.createdAt ?? raisedAt);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            softWrap: true,
            style: GoogleFonts.outfit(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: _kOrange,
              height: 1.25,
            ),
          ),
          if (raisedOn.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              raisedOn,
              style: GoogleFonts.outfit(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: _kSlate,
              ),
            ),
          ],
          if (reason.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              reason,
              softWrap: true,
              style: GoogleFonts.outfit(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: _kRed,
              ),
            ),
          ],
        ],
      );
    }

    final raisedOn = formatMomTicketDate(
      ticket?.createdAt ?? raisedAt,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Ticket Raised',
          style: GoogleFonts.outfit(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: _kGreen,
          ),
        ),
        if (raisedOn.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            raisedOn,
            style: GoogleFonts.outfit(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: _kSlate,
            ),
          ),
        ],
      ],
    );
  }
}

/// Internal Operations ticket status — Open / Completed. Locked after complete.
class MomInternalStatusToggle extends StatelessWidget {
  final String status;
  final bool busy;
  final VoidCallback? onComplete;

  const MomInternalStatusToggle({
    super.key,
    required this.status,
    this.busy = false,
    this.onComplete,
  });

  bool get _completed {
    final raw = status.trim().toUpperCase();
    return raw == 'COMPLETED' || raw == 'DONE';
  }

  @override
  Widget build(BuildContext context) {
    if (busy) {
      return const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _kBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _pill(
            label: 'Open',
            selected: !_completed,
            selectedColor: _kSlate,
            selectedBg: Colors.white,
          ),
          _pill(
            label: 'Completed',
            selected: _completed,
            selectedColor: Colors.white,
            selectedBg: _kGreen,
            onTap: _completed ? null : onComplete,
          ),
        ],
      ),
    );
  }

  Widget _pill({
    required String label,
    required bool selected,
    required Color selectedColor,
    required Color selectedBg,
    VoidCallback? onTap,
  }) {
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: selected ? selectedBg : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        border: selected && selectedBg == Colors.white
            ? Border.all(color: _kBorder)
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            selected && label == 'Completed'
                ? Icons.check_rounded
                : Icons.schedule_rounded,
            size: 13,
            color: selected ? selectedColor : _kSlate,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: GoogleFonts.outfit(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: selected ? selectedColor : _kSlate,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return child;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: child,
    );
  }
}

/// Status column for Points Discussed.
/// Ticket status is display-only. Mark done / Reopen are not part of this flow.
class MomPointTicketStatusCell extends StatelessWidget {
  final GovernanceTicketModel? ticket;
  /// MOM point status from activity (`OPEN` / `DONE`) — source of truth.
  final String? momStatus;
  final bool pointDone;

  const MomPointTicketStatusCell({
    super.key,
    this.ticket,
    this.momStatus,
    this.pointDone = false,
  });

  @override
  Widget build(BuildContext context) {
    final ticketStatus = (ticket?.status ?? '').trim();
    final reason = (ticket?.reason ?? '').trim();

    // Tickets API status is the source of truth for Completed / Pending.
    if (ticket?.isCompleted == true) {
      return _statusWithAction(
        label: ticketStatus.isNotEmpty ? ticketStatus.toUpperCase() : 'COMPLETED',
        color: _kGreen,
        bg: const Color(0xFFF0FDF4),
        action: null,
        busy: false,
      );
    }
    if (ticket != null && ticketStatus.isNotEmpty) {
      final upper = ticketStatus.toUpperCase();
      final isOpen = upper == 'OPEN';
      final isDone = upper == 'DONE' || upper == 'COMPLETED';
      return _statusWithAction(
        label: upper,
        color: isDone
            ? _kGreen
            : isOpen
                ? _kAmber
                : _kOrange,
        bg: isDone
            ? const Color(0xFFF0FDF4)
            : isOpen
                ? const Color(0xFFFFFBEB)
                : const Color(0xFFFFF7ED),
        action: null,
        busy: false,
      );
    }

    // Failed raise / null ticket status — status column is —.
    if (ticket != null && reason.isNotEmpty) {
      return Text(
        '—',
        style: GoogleFonts.outfit(fontSize: 12.5, color: _kSlate),
      );
    }

    // Default: MOM OPEN (with or without ticket raised).
    return _statusWithAction(
      label: 'OPEN',
      color: _kAmber,
      bg: const Color(0xFFFFFBEB),
      action: null,
      busy: false,
    );
  }

  Widget _statusWithAction({
    required String label,
    required Color color,
    required Color bg,
    required _StatusAction? action,
    required bool busy,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Text(
            label,
            style: GoogleFonts.outfit(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: color,
              letterSpacing: 0.3,
            ),
          ),
        ),
        if (action != null) ...[
          const SizedBox(height: 6),
          busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: action.onTap,
                    borderRadius: BorderRadius.circular(8),
                    child: Ink(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: action.bg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: action.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(action.icon, size: 14, color: action.color),
                          const SizedBox(width: 4),
                          Text(
                            action.label,
                            style: GoogleFonts.outfit(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: action.color,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ],
      ],
    );
  }
}

class _StatusAction {
  final String label;
  final IconData icon;
  final Color color;
  final Color bg;
  final Color border;
  final VoidCallback onTap;

  const _StatusAction({
    required this.label,
    required this.icon,
    required this.color,
    required this.bg,
    required this.border,
    required this.onTap,
  });
}

/// Ticket info for Action Points tab.
/// Shows workflow [status] (null → —) and [reason] — never ticket_status / id.
class MomTicketDetailCell extends StatelessWidget {
  final GovernanceTicketModel? ticket;

  const MomTicketDetailCell({super.key, this.ticket});

  @override
  Widget build(BuildContext context) {
    if (ticket == null) {
      return Text(
        '—',
        style: GoogleFonts.outfit(fontSize: 12.5, color: _kSlate),
      );
    }
    final t = ticket!;
    final statusRaw = (t.status ?? '').trim();
    final statusLabel = statusRaw.isEmpty ? '—' : statusRaw.toUpperCase();
    final reason = (t.reason ?? '').trim();
    final ticketNumber = (t.ticketNumber ?? '').trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (ticketNumber.isNotEmpty) ...[
          Text(
            ticketNumber,
            softWrap: true,
            style: GoogleFonts.outfit(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: _kDarkText,
            ),
          ),
          const SizedBox(height: 4),
        ],
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: 'Status: ',
                style: GoogleFonts.outfit(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: _kSlate,
                ),
              ),
              TextSpan(
                text: statusLabel,
                style: GoogleFonts.outfit(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: _kDarkText,
                ),
              ),
            ],
          ),
        ),
        if (reason.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: 'Reason: ',
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _kSlate,
                  ),
                ),
                TextSpan(
                  text: reason,
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _kRed,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Workflow status text (null / empty → —). Never shows ticket_status.
class MomTicketWorkflowStatusChip extends StatelessWidget {
  final GovernanceTicketModel? ticket;

  const MomTicketWorkflowStatusChip({super.key, this.ticket});

  @override
  Widget build(BuildContext context) {
    final raw = (ticket?.status ?? '').trim().toUpperCase();
    final label = raw.isEmpty ? '—' : raw;
    if (raw.isEmpty) {
      return Text(
        label,
        style: GoogleFonts.outfit(fontSize: 12.5, color: _kSlate),
      );
    }
    final isPending = raw == 'PENDING';
    final color = isPending ? _kAmber : _kOrange;
    final bg =
        isPending ? const Color(0xFFFFFBEB) : const Color(0xFFFFF7ED);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: GoogleFonts.outfit(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: color,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

/// Match governance tickets by [issueId] (preferred), then ticket/[point] id,
/// then issue description. MOM point ids (`p-…`) are not ticket ids.
GovernanceTicketModel? findTicketForPoint(
  List<GovernanceTicketModel> tickets,
  String? pointId, {
  String? issueId,
  String? issueDescription,
}) {
  final pointKey = (pointId ?? '').trim();
  if (pointKey.isNotEmpty) {
    for (final t in tickets) {
      if ((t.pointId ?? '').trim() == pointKey) return t;
    }
  }
  final issueKey = normalizeGovernanceTicketKey(issueId);
  if (issueKey.isNotEmpty) {
    for (final t in tickets) {
      if (normalizeGovernanceTicketKey(t.id) == issueKey) return t;
      if (normalizeGovernanceTicketKey(t.momTicketId) == issueKey) return t;
      if (normalizeGovernanceTicketKey(t.ticketId) == issueKey) return t;
    }
  }
  final key = normalizeGovernanceTicketKey(pointId);
  // Skip MOM point ids like `p-1797505041044` — those are not ticket UUIDs.
  if (key.isNotEmpty &&
      !key.toLowerCase().startsWith('p-') &&
      !key.toLowerCase().startsWith('draft-')) {
    for (final t in tickets) {
      final ticketKey = normalizeGovernanceTicketKey(t.id);
      if (ticketKey == key) return t;
      if (ticketKey.isNotEmpty &&
          (key.endsWith(ticketKey) || ticketKey.endsWith(key))) {
        return t;
      }
    }
  }
  final desc = (issueDescription ?? '').trim().toLowerCase();
  if (desc.isEmpty) return null;
  for (final t in tickets) {
    if (t.issueDescription.trim().toLowerCase() == desc) return t;
  }
  return null;
}

/// True when [id] is a MOM action-point id (`p-…`), safe for mark-done PATCH.
bool isMomPointId(String? id) {
  final v = (id ?? '').trim().toLowerCase();
  return v.startsWith('p-');
}

/// Build a display ticket from MOM point payload when GET tickets is empty.
GovernanceTicketModel? ticketFromMomPointFields({
  required String pointId,
  required String point,
  required String department,
  required String targetDate,
  String activityId = '',
  String? issueId,
  String? momTicketId,
  bool raiseTicket = false,
  bool internalSaved = false,
  String? ticketStatus,
  String? ticketApiStatus,
  String? ticketRaisedAt,
  String? ticketNumber,
  String? reason,
}) {
  String? nonEmpty(String? value) {
    final raw = (value ?? '').trim();
    if (raw.isEmpty || raw.toLowerCase() == 'null') return null;
    return raw;
  }

  final resolvedId = nonEmpty(momTicketId) ?? nonEmpty(issueId);
  final statusRaw = (ticketStatus ?? '').trim();
  final hasTicket = raiseTicket ||
      internalSaved ||
      resolvedId != null ||
      (ticketRaisedAt ?? '').trim().isNotEmpty ||
      statusRaw.isNotEmpty;
  if (!hasTicket) return null;

  final internal = internalSaved || statusRaw.toUpperCase() == 'INTERNAL';
  return GovernanceTicketModel(
    id: resolvedId ?? pointId,
    activityId: activityId,
    company: '',
    zone: '',
    cluster: '',
    department: department,
    issueDescription: point,
    targetDate: targetDate,
    ticketStatus: statusRaw.isNotEmpty
        ? statusRaw.toUpperCase()
        : (internal ? 'INTERNAL' : (raiseTicket ? 'CREATED' : '')),
    status: nonEmpty(ticketApiStatus),
    ticketNumber: nonEmpty(ticketNumber),
    reason: nonEmpty(reason),
    createdAt: nonEmpty(ticketRaisedAt),
    pointId: pointId,
    momTicketId: resolvedId,
    internal: internal,
    raiseTicket: raiseTicket || internal,
    internalSaved: internalSaved || internal,
  );
}

/// Section heading for raised tickets vs internally saved points.
class MomTicketGroupHeading extends StatelessWidget {
  final bool raised;

  const MomTicketGroupHeading({super.key, required this.raised});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            raised ? 'Raised Tickets' : 'Saved Internally',
            style: GoogleFonts.outfit(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF0F172A),
              height: 1.2,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            raised
                ? 'Tickets Raised From Discussion Points'
                : 'Points Saved Without Raising A Ticket',
            style: GoogleFonts.outfit(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF64748B),
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}
