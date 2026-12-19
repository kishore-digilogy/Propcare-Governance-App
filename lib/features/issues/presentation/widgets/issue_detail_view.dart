import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/services/meta_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/custom_dropdown_button2.dart';
import '../../data/models/issue_model.dart';
import '../bloc/issues_bloc.dart';
import '../bloc/issues_event.dart';
import '../bloc/issues_state.dart';

const _kBlue = Color(0xFF1A73E8);
const _kSlate = Color(0xFF64748B);
const _kBorder = Color(0xFFE2E8F0);

/// Detail View for an Issue (Matches Screenshots 1, 2, 3 & 4)
class IssueDetailView extends StatefulWidget {
  final IssuesLoaded state;

  const IssueDetailView({super.key, required this.state});

  @override
  State<IssueDetailView> createState() => _IssueDetailViewState();
}

class _IssueDetailViewState extends State<IssueDetailView> {
  @override
  Widget build(BuildContext context) {
    final detail = widget.state.selectedIssueDetail;
    final meta = MetaService.instance.meta;

    if (widget.state.isDetailLoading || detail == null) {
      return const Center(
        child: CircularProgressIndicator(color: _kBlue),
      );
    }

    final issue = detail.issue;
    final siteName = meta.getSiteName(issue.siteId);
    final ownerName = meta.getUserName(issue.ownerId);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        // ── Top: Back + status, then full-width Update issue ─────────────────
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            InkWell(
              onTap: () {
                context.read<IssuesBloc>().add(const BackToIssuesList());
              },
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.arrow_back_rounded,
                        size: 16, color: _kBlue),
                    const SizedBox(width: 6),
                    Text(
                      'Back',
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
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFDBEAFE)),
              ),
              child: Text(
                issue.formattedStatus,
                style: GoogleFonts.outfit(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: _kBlue,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 44,
          child: ElevatedButton.icon(
            onPressed: () => _showUpdateDialog(context, issue),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: Text(
              'Update issue',
              style: GoogleFonts.outfit(
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: _kBlue,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),

        // ── Title & Subtitle ─────────────────────────────────────────────────
        Text(
          issue.title,
          style: GoogleFonts.outfit(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: AppColors.secondary,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${issue.formattedDepartment} · ${issue.formattedPriority} priority',
          style: GoogleFonts.outfit(
            fontSize: 12.5,
            color: _kSlate,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 18),

        // ── Card 1: Issue Details (Screenshot 4) ─────────────────────────────
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _kBorder),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.02),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Issue Details',
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 14),
              const Divider(height: 1, color: _kBorder),
              const SizedBox(height: 14),

              // Metadata Grid
              LayoutBuilder(
                builder: (context, constraints) {
                  final isNarrow = constraints.maxWidth < 540;
                  if (isNarrow) {
                    return Column(
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: _buildMetaCol(
                                label: 'Site',
                                value: siteName,
                                isLink: true,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _buildMetaCol(
                                label: 'Owner',
                                value: ownerName,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: _buildMetaCol(
                                label: 'Due date',
                                value: issue.formattedDueDate,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _buildMetaCol(
                                label: 'Raised from',
                                value: issue.activityId != null
                                    ? 'Open governance activity'
                                    : (issue.origin ?? 'Manual'),
                                isLink: issue.activityId != null,
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _buildMetaCol(
                          label: 'Site',
                          value: siteName,
                          isLink: true,
                        ),
                      ),
                      Expanded(
                        child: _buildMetaCol(
                          label: 'Owner',
                          value: ownerName,
                        ),
                      ),
                      Expanded(
                        child: _buildMetaCol(
                          label: 'Due date',
                          value: issue.formattedDueDate,
                        ),
                      ),
                      Expanded(
                        child: _buildMetaCol(
                          label: 'Raised from',
                          value: issue.activityId != null
                              ? 'Open governance activity'
                              : (issue.origin ?? 'Manual'),
                          isLink: issue.activityId != null,
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 18),

              // Description Section
              Text(
                'Description',
                style: GoogleFonts.outfit(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: _kSlate,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                issue.description.isNotEmpty ? issue.description : '—',
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  color: const Color(0xFF1E293B),
                  height: 1.4,
                ),
              ),

              // Resolution Section (Rendered when present, matching Screenshot 4)
              if (issue.resolution != null && issue.resolution!.trim().isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Resolution',
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _kSlate,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  issue.resolution!,
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    color: const Color(0xFF1E293B),
                    height: 1.4,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMetaCol({
    required String label,
    required String value,
    bool isLink = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: _kSlate,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: GoogleFonts.outfit(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: isLink ? _kBlue : const Color(0xFF0F172A),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  void _showUpdateDialog(BuildContext context, IssueModel issue) {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (_) => BlocProvider.value(
        value: context.read<IssuesBloc>(),
        child: _UpdateIssueDialog(issue: issue),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Update Issue Dialog (Screenshots 1 & 2)
// ─────────────────────────────────────────────────────────────────────────────

class _UpdateIssueDialog extends StatefulWidget {
  final IssueModel issue;

  const _UpdateIssueDialog({required this.issue});

  @override
  State<_UpdateIssueDialog> createState() => _UpdateIssueDialogState();
}

class _UpdateIssueDialogState extends State<_UpdateIssueDialog> {
  late String _selectedStatus;
  late final TextEditingController _resolutionController;
  String? _errorMessage;

  final List<Map<String, String>> _statusOptions = const [
    {'value': 'OPEN', 'label': 'Open'},
    {'value': 'IN_PROGRESS', 'label': 'In Progress'},
    {'value': 'RESOLVED', 'label': 'Resolved'},
    {'value': 'CLOSED', 'label': 'Closed'},
  ];

  @override
  void initState() {
    super.initState();
    _selectedStatus = widget.issue.status.toUpperCase();
    _resolutionController = TextEditingController(text: widget.issue.resolution ?? '');
  }

  @override
  void dispose() {
    _resolutionController.dispose();
    super.dispose();
  }

  void _onSave() {
    final resolution = _resolutionController.text.trim();
    final isResolvedOrClosed = _selectedStatus == 'RESOLVED' || _selectedStatus == 'CLOSED';

    if (isResolvedOrClosed && resolution.length < 5) {
      setState(() {
        _errorMessage = 'At least 5 characters required for Resolved or Closed.';
      });
      return;
    }

    final payload = <String, dynamic>{
      'status': _selectedStatus,
    };
    if (resolution.isNotEmpty) {
      payload['resolution'] = resolution;
    }

    context.read<IssuesBloc>().add(
          UpdateIssueSubmitted(
            issueId: widget.issue.id,
            payload: payload,
          ),
        );

    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final dialogWidth = (media.size.width - 32).clamp(280.0, 480.0);
    final maxDialogHeight = (media.size.height - media.viewInsets.bottom - 48).clamp(240.0, 680.0);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: dialogWidth,
          maxHeight: maxDialogHeight,
        ),
        child: SizedBox(
          width: dialogWidth,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header with title and close icon (Screenshots 1 & 2)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Update Issue Status',
                      style: GoogleFonts.outfit(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF0F172A),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20, color: _kSlate),
                      onPressed: () => Navigator.of(context).pop(),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // Status label
                Text(
                  'Status',
                  style: GoogleFonts.outfit(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF334155),
                  ),
                ),
                const SizedBox(height: 6),

                // Status Selector Menu
                CustomDropdownButton2<String>(
                  selectedValue: _selectedStatus,
                  options: _statusOptions
                      .map((opt) => DropdownItemOption<String>(
                            value: opt['value'],
                            label: opt['label']!,
                          ))
                      .toList(),
                  buttonHeight: 44,
                  maxHeight: 240,
                  onSelect: (val) {
                    if (val != null) {
                      setState(() {
                        _selectedStatus = val;
                        _errorMessage = null;
                      });
                    }
                  },
                ),
                const SizedBox(height: 16),

                // Resolution / Update label
                Text(
                  'Resolution / Update',
                  style: GoogleFonts.outfit(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF334155),
                  ),
                ),
                const SizedBox(height: 6),

                // Multiline TextField for Resolution
                TextField(
                  controller: _resolutionController,
                  minLines: 4,
                  maxLines: 6,
                  onChanged: (_) {
                    if (_errorMessage != null) {
                      setState(() => _errorMessage = null);
                    }
                  },
                  style: GoogleFonts.outfit(fontSize: 13, color: const Color(0xFF0F172A)),
                  decoration: InputDecoration(
                    contentPadding: const EdgeInsets.all(12),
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
                      borderSide: const BorderSide(color: _kBlue, width: 1.5),
                    ),
                  ),
                ),
                const SizedBox(height: 6),

                // Helper text (Screenshots 1 & 2)
                Text(
                  'At least 5 characters for Resolved or Closed. Finish all outstanding actions first.',
                  style: GoogleFonts.outfit(
                    fontSize: 11.5,
                    color: _errorMessage != null ? Colors.red.shade600 : _kSlate,
                    fontWeight: _errorMessage != null ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
                const SizedBox(height: 22),

                // Action Buttons: Cancel & Save changes
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFFCBD5E1)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      ),
                      child: Text(
                        'Cancel',
                        style: GoogleFonts.outfit(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF334155),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton(
                      onPressed: _onSave,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _kBlue,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                        elevation: 0,
                      ),
                      child: Text(
                        'Save changes',
                        style: GoogleFonts.outfit(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
