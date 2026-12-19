import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../mom/data/models/governance_ticket_model.dart';
import '../../../mom/data/mom_departments.dart';
import '../../../mom/presentation/widgets/mom_ticket_widgets.dart';
import '../../data/models/transition_detail_model.dart';

const _kBlue = Color(0xFF1A73E8);
const _kDark = Color(0xFF0F172A);
const _kSlate = Color(0xFF64748B);
const _kBorder = Color(0xFFE2E8F0);
const _kGreen = Color(0xFF16A34A);
const _kOrange = Color(0xFFEA580C);
const _kRed = Color(0xFFDC2626);

GovernanceTicketModel transitionItemTicket(TransitionChecklistItemModel item) {
  return GovernanceTicketModel.fromJson({
    'id': item.momTicketId,
    'momTicketId': item.momTicketId,
    'pointId': item.key,
    'department': item.department,
    'issue_description': item.issue,
    'issueDescription': item.issue,
    'targetDate': item.ticketTargetDate ?? item.endDate,
    'ticketStatus': item.ticketStatus,
    'ticketApiStatus': item.ticketApiStatus,
    'status': item.ticketApiStatus,
    'ticketNumber': item.ticketNumber,
    'ticketId': item.ticketId,
    'ticketReason': item.ticketReason,
    'reason': item.ticketReason,
    'ticketRaisedAt': item.ticketRaisedAt ?? item.savedAt,
    'savedAt': item.savedAt,
    'raiseTicket': item.raiseTicket,
    'internalSaved': item.internalSaved,
    'internal': item.internalSaved,
  });
}

/// L&D Transition Pending: same Save / Raise Ticket flow as MOM.
class TransitionPendingTicketPanel extends StatelessWidget {
  final TransitionChecklistItemModel item;
  final bool canEdit;
  final bool raising;
  final bool completing;
  final TextEditingController issueController;
  final String department;
  final String ticketTargetDate;
  final ValueChanged<String> onDepartmentChanged;
  final ValueChanged<String> onDateChanged;
  final VoidCallback onSubmit;
  final VoidCallback? onCompleteInternal;

  const TransitionPendingTicketPanel({
    super.key,
    required this.item,
    required this.canEdit,
    required this.raising,
    required this.completing,
    required this.issueController,
    required this.department,
    required this.ticketTargetDate,
    required this.onDepartmentChanged,
    required this.onDateChanged,
    required this.onSubmit,
    this.onCompleteInternal,
  });

  @override
  Widget build(BuildContext context) {
    if (item.hasTransitionTicket) {
      return _LockedTicketRow(
        item: item,
        canEdit: canEdit,
        completing: completing,
        onCompleteInternal: onCompleteInternal,
      );
    }
    if (!canEdit) return const SizedBox.shrink();

    final operations = isOperationsDepartment(department);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: issueController,
            minLines: 2,
            maxLines: 4,
            style: GoogleFonts.outfit(fontSize: 13, color: _kDark),
            decoration: InputDecoration(
              hintText: 'Observation / Action',
              hintStyle: GoogleFonts.outfit(fontSize: 12.5, color: _kSlate),
              filled: true,
              fillColor: Colors.white,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: _kBorder),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: _kBorder),
              ),
            ),
          ),
          const SizedBox(height: 8),
          buildMomDepartmentField(
            context: context,
            value: department,
            onChanged: onDepartmentChanged,
            includeOperations: false,
          ),
          const SizedBox(height: 8),
          InkWell(
            onTap: () async {
              final initial =
                  DateTime.tryParse(ticketTargetDate) ?? DateTime.now();
              final picked = await showDatePicker(
                context: context,
                initialDate: initial,
                firstDate: DateTime(2020),
                lastDate: DateTime(2035),
              );
              if (picked == null) return;
              final ymd =
                  '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
              onDateChanged(ymd);
            },
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _kBorder),
              ),
              child: Row(
                children: [
                  const Icon(Icons.calendar_today_outlined,
                      size: 14, color: _kBlue),
                  const SizedBox(width: 8),
                  Text(
                    ticketTargetDate.trim().isEmpty
                        ? 'Select Date'
                        : TransitionDateHelper.formatDate(ticketTargetDate),
                    style: GoogleFonts.outfit(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: ticketTargetDate.trim().isEmpty ? _kSlate : _kDark,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: raising ? null : onSubmit,
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    operations ? const Color(0xFFFFF7ED) : const Color(0xFFEFF6FF),
                foregroundColor: operations ? _kOrange : _kBlue,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: operations
                        ? const Color(0xFFFDBA74)
                        : const Color(0xFFDBEAFE),
                  ),
                ),
              ),
              icon: raising
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: operations ? _kOrange : _kBlue,
                      ),
                    )
                  : Icon(
                      operations
                          ? Icons.save_outlined
                          : Icons.confirmation_number_outlined,
                      size: 16,
                    ),
              label: Text(
                raising
                    ? (operations ? 'Saving…' : 'Raising…')
                    : (operations ? 'Save' : 'Raise Ticket'),
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LockedTicketRow extends StatelessWidget {
  final TransitionChecklistItemModel item;
  final bool canEdit;
  final bool completing;
  final VoidCallback? onCompleteInternal;

  const _LockedTicketRow({
    required this.item,
    required this.canEdit,
    required this.completing,
    this.onCompleteInternal,
  });

  @override
  Widget build(BuildContext context) {
    final ticket = transitionItemTicket(item);
    final dept = momDepartmentLabel(item.department);
    final date = TransitionDateHelper.formatDate(
      item.ticketTargetDate ?? item.endDate,
    );

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            (item.issue ?? '').trim().isEmpty ? item.title : item.issue!.trim(),
            style: GoogleFonts.outfit(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: _kDark,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                dept.isEmpty ? '—' : dept,
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: _kDark,
                ),
              ),
              Text(
                date,
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: _kSlate,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (ticket.isInternal)
            MomInternalStatusToggle(
              status: ticket.status ?? 'OPEN',
              busy: completing,
              onComplete: canEdit && !ticket.isCompleted
                  ? onCompleteInternal
                  : null,
            )
          else
            _PropCareTicketCard(ticket: ticket),
        ],
      ),
    );
  }
}

class _PropCareTicketCard extends StatelessWidget {
  final GovernanceTicketModel ticket;

  const _PropCareTicketCard({required this.ticket});

  @override
  Widget build(BuildContext context) {
    final failed = ticket.isFailed;
    final statusLabel = ticket.ticketStatus.trim().isNotEmpty
        ? ticket.ticketStatus.trim().toUpperCase()
        : (failed ? 'TICKET FAILED' : 'TICKET RAISED');
    final ticketId = (ticket.ticketId ?? '').trim();
    final ticketNumber = (ticket.ticketNumber ?? '').trim();
    final reason = (ticket.reason ?? '').trim();
    final raisedOn = formatMomTicketDate(ticket.createdAt);
    final apiStatus = (ticket.status ?? '').trim().toUpperCase();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: failed ? const Color(0xFFFFF7ED) : const Color(0xFFF0FDF4),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: failed ? const Color(0xFFFDBA74) : const Color(0xFFBBF7D0),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  statusLabel,
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: failed ? _kOrange : _kGreen,
                  ),
                ),
                if (ticketNumber.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    ticketNumber,
                    style: GoogleFonts.outfit(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: _kSlate,
                    ),
                  ),
                ] else if (ticketId.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    '#$ticketId',
                    style: GoogleFonts.outfit(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: _kSlate,
                    ),
                  ),
                ],
                if (raisedOn.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    raisedOn,
                    style: GoogleFonts.outfit(fontSize: 11, color: _kSlate),
                  ),
                ],
                if (reason.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    reason,
                    style: GoogleFonts.outfit(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: _kRed,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (apiStatus.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Text(
                apiStatus == 'OPEN' ? 'Open' : apiStatus,
                style: GoogleFonts.outfit(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFFD97706),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
