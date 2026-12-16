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
}) async {
  var search = '';
  final currentLabel = momDepartmentLabel(current);

  return showDialog<String>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (context, setModalState) {
        final filtered = kMomDepartments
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
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Select Department',
                        style: GoogleFonts.outfit(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: _kDarkText,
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
                      hintText: 'Search name or role...',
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
                                'No departments match',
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

/// Ticket Raise / Ticket column cell (CREATED / FAILED) — no reason text.
class MomTicketRaiseCell extends StatelessWidget {
  final GovernanceTicketModel? ticket;

  const MomTicketRaiseCell({super.key, this.ticket});

  @override
  Widget build(BuildContext context) {
    if (ticket == null) {
      return Text(
        '—',
        style: GoogleFonts.outfit(fontSize: 12.5, color: _kSlate),
      );
    }
    final t = ticket!;
    final failed = t.isFailed;
    final number = (t.ticketNumber ?? '').trim();
    final title = failed
        ? 'Ticket Failed'
        : (number.isNotEmpty ? number : 'Ticket Created');
    final badge = failed ? 'FAILED' : 'CREATED';
    final color = failed ? _kRed : _kGreen;
    final bg = failed ? const Color(0xFFFEF2F2) : const Color(0xFFF0FDF4);
    final border = failed ? const Color(0xFFFECACA) : const Color(0xFFBBF7D0);
    final icon = failed
        ? Icons.error_outline_rounded
        : Icons.check_circle_outline_rounded;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  softWrap: true,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: color,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 2),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    badge,
                    style: GoogleFonts.outfit(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: color,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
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

GovernanceTicketModel? findTicketForPoint(
  List<GovernanceTicketModel> tickets,
  String? pointId, {
  String? issueDescription,
}) {
  final key = normalizeGovernanceTicketKey(pointId);
  if (key.isNotEmpty) {
    for (final t in tickets) {
      final ticketKey = normalizeGovernanceTicketKey(t.id);
      if (ticketKey == key) return t;
      // MOM point ids are often `ticket-<uuid>` while ticket records use bare uuid.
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
