import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/models/meta_model.dart';
import '../../../../core/services/meta_service.dart';
import '../../../../core/widgets/custom_dropdown_button2.dart';

const _kBlue = Color(0xFF1A73E8);
const _kSlate = Color(0xFF64748B);
const _kBorder = Color(0xFFE2E8F0);
const _kInk = Color(0xFF0F172A);

const _kMonths = [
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

const _kWeekdays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

/// Dialog / Modal for "Record A Site Issue"
class RecordIssueDialog extends StatefulWidget {
  final Future<void> Function(Map<String, dynamic> payload) onSave;

  const RecordIssueDialog({
    super.key,
    required this.onSave,
  });

  static Future<void> show(
    BuildContext context, {
    required Future<void> Function(Map<String, dynamic> payload) onSave,
  }) {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => RecordIssueDialog(onSave: onSave),
    );
  }

  @override
  State<RecordIssueDialog> createState() => _RecordIssueDialogState();
}

class _RecordIssueDialogState extends State<RecordIssueDialog> {
  final _formKey = GlobalKey<FormState>();

  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _descController = TextEditingController();

  String? _selectedSiteId;
  String? _selectedOwnerId;
  String _selectedPriority = 'MEDIUM';
  DateTime? _selectedDueDate;
  bool _isSubmitting = false;

  late MetaDataModel _meta;
  bool _isMetaLoaded = false;

  final List<String> _priorities = const ['LOW', 'MEDIUM', 'HIGH', 'CRITICAL'];

  @override
  void initState() {
    super.initState();
    _meta = MetaService.instance.meta;
    _isMetaLoaded = MetaService.instance.isLoaded;
    _selectedDueDate = DateTime.now().add(const Duration(days: 1));

    if (!_isMetaLoaded) {
      MetaService.instance.fetchMetadata().then((fresh) {
        if (mounted) {
          setState(() {
            _meta = fresh;
            _isMetaLoaded = true;
            _setDefaults();
          });
        }
      });
    } else {
      _setDefaults();
    }
  }

  void _setDefaults() {
    final live = _meta.liveSites;
    if (live.isNotEmpty &&
        (_selectedSiteId == null ||
            !live.any((s) => s.id == _selectedSiteId))) {
      _selectedSiteId = live.first.id;
    }
    if (_meta.users.isNotEmpty && _selectedOwnerId == null) {
      final adminUser = _meta.users
          .where((u) =>
              u.name.toLowerCase().contains('admin') ||
              u.role.toUpperCase() == 'CRRM' ||
              u.role.toUpperCase().contains('ADMIN'))
          .firstOrNull;
      _selectedOwnerId = adminUser?.id ?? _meta.users.first.id;
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descController.dispose();
    super.dispose();
  }

  String _formatDueDate(DateTime? dt) {
    if (dt == null) return 'Select date';
    final monthName = _kMonths[dt.month - 1];
    final weekday = _kWeekdays[dt.weekday - 1];
    return '${dt.day} $monthName ${dt.year} · $weekday';
  }

  Color _priorityColor(String priority) {
    switch (priority.toUpperCase()) {
      case 'LOW':
        return const Color(0xFF64748B);
      case 'HIGH':
        return const Color(0xFFEA580C);
      case 'CRITICAL':
        return const Color(0xFFDC2626);
      case 'MEDIUM':
      default:
        return _kBlue;
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate:
          _selectedDueDate ?? DateTime.now().add(const Duration(days: 1)),
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: _kBlue,
              onPrimary: Colors.white,
              onSurface: _kInk,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() => _selectedDueDate = picked);
    }
  }

  Future<void> _handleSubmit() async {
    if (_isSubmitting) return;
    if (!_formKey.currentState!.validate()) return;
    if (_selectedSiteId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a site.')),
      );
      return;
    }
    if (_selectedOwnerId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select an owner.')),
      );
      return;
    }

    final dueDateStr = _selectedDueDate != null
        ? _selectedDueDate!.toIso8601String().split('T').first
        : DateTime.now().toIso8601String().split('T').first;

    final payload = {
      'siteId': _selectedSiteId,
      'ownerId': _selectedOwnerId,
      'priority': _selectedPriority,
      'dueDate': dueDateStr,
      'title': _titleController.text.trim(),
      'description': _descController.text.trim(),
    };

    setState(() => _isSubmitting = true);
    try {
      await widget.onSave(payload);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sites = _meta.liveSites;
    final users = _meta.users;

    final media = MediaQuery.of(context);
    final availableHeight = media.size.height - media.viewInsets.bottom - 40;
    final dialogHeight = availableHeight.clamp(360.0, 740.0);
    final dialogWidth = (media.size.width - 28).clamp(300.0, 560.0);
    final isNarrow = dialogWidth < 420;

    return PopScope(
      canPop: !_isSubmitting,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
        child: Container(
          width: dialogWidth,
          height: dialogHeight,
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.14),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  _buildHeader(),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildSectionCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (isNarrow) ...[
                                  _buildLabel('Site'),
                                  const SizedBox(height: 8),
                                  _buildSiteSelector(sites),
                                  const SizedBox(height: 14),
                                  _buildLabel('Issue Title'),
                                  const SizedBox(height: 8),
                                  TextFormField(
                                    controller: _titleController,
                                    style: GoogleFonts.outfit(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w500,
                                      color: _kInk,
                                    ),
                                    decoration: _inputDecoration(
                                      hint: 'Short title for this issue',
                                    ),
                                    validator: (val) {
                                      if (val == null || val.trim().isEmpty) {
                                        return 'Title is required';
                                      }
                                      return null;
                                    },
                                  ),
                                ] else
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            _buildLabel('Site'),
                                            const SizedBox(height: 8),
                                            _buildSiteSelector(sites),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            _buildLabel('Issue Title'),
                                            const SizedBox(height: 8),
                                            TextFormField(
                                              controller: _titleController,
                                              style: GoogleFonts.outfit(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w500,
                                                color: _kInk,
                                              ),
                                              decoration: _inputDecoration(
                                                hint: 'Short title',
                                              ),
                                              validator: (val) {
                                                if (val == null ||
                                                    val.trim().isEmpty) {
                                                  return 'Title is required';
                                                }
                                                return null;
                                              },
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                const SizedBox(height: 14),
                                _buildLabel('Description'),
                                const SizedBox(height: 8),
                                TextFormField(
                                  controller: _descController,
                                  maxLines: 4,
                                  style: GoogleFonts.outfit(
                                    fontSize: 13.5,
                                    height: 1.45,
                                    color: _kInk,
                                  ),
                                  decoration: _inputDecoration(
                                    hint: 'Describe what needs attention…',
                                  ),
                                  validator: (val) {
                                    if (val == null || val.trim().isEmpty) {
                                      return 'Description is required';
                                    }
                                    return null;
                                  },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          _buildSectionCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildLabel('Priority'),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final p in _priorities)
                                      _buildPriorityChip(p),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                if (isNarrow) ...[
                                  _buildLabel('Owner'),
                                  const SizedBox(height: 8),
                                  CustomDropdownButton2<String>(
                                    selectedValue: _selectedOwnerId,
                                    placeholder: 'Select owner',
                                    buttonHeight: 46,
                                    maxHeight: 260,
                                    enableSearch: true,
                                    searchHint: 'Search user…',
                                    options: users
                                        .map(
                                          (u) => DropdownItemOption<String>(
                                            value: u.id,
                                            label: u.displayWithRole,
                                          ),
                                        )
                                        .toList(),
                                    onSelect: (val) {
                                      if (val != null) {
                                        setState(() => _selectedOwnerId = val);
                                      }
                                    },
                                  ),
                                  const SizedBox(height: 14),
                                  _buildLabel('TAT Due Date'),
                                  const SizedBox(height: 8),
                                  _buildDueDateField(),
                                ] else
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            _buildLabel('Owner'),
                                            const SizedBox(height: 8),
                                            CustomDropdownButton2<String>(
                                              selectedValue: _selectedOwnerId,
                                              placeholder: 'Select owner',
                                              buttonHeight: 46,
                                              maxHeight: 260,
                                              enableSearch: true,
                                              searchHint: 'Search user…',
                                              options: users
                                                  .map(
                                                    (u) => DropdownItemOption<
                                                        String>(
                                                      value: u.id,
                                                      label: u.displayWithRole,
                                                    ),
                                                  )
                                                  .toList(),
                                              onSelect: (val) {
                                                if (val != null) {
                                                  setState(() =>
                                                      _selectedOwnerId = val);
                                                }
                                              },
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            _buildLabel('TAT Due Date'),
                                            const SizedBox(height: 8),
                                            _buildDueDateField(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  _buildFooter(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 10, 16),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFEAF2FE),
            Color(0xFFF8FAFC),
          ],
        ),
        border: Border(
          bottom: BorderSide(color: Color(0xFFE2E8F0)),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFDBEAFE)),
              boxShadow: [
                BoxShadow(
                  color: _kBlue.withValues(alpha: 0.08),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: const Icon(
              Icons.report_problem_outlined,
              color: _kBlue,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Record A Site Issue',
                  style: GoogleFonts.outfit(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w800,
                    color: _kInk,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Capture details so the owner can act quickly.',
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: _kSlate,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, color: _kSlate, size: 22),
            onPressed:
                _isSubmitting ? null : () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(
          top: BorderSide(color: _kBorder),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed:
                  _isSubmitting ? null : () => Navigator.of(context).pop(),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Color(0xFFCBD5E1)),
                foregroundColor: const Color(0xFF334155),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                minimumSize: const Size(0, 46),
              ),
              child: Text(
                'Cancel',
                style: GoogleFonts.outfit(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: ElevatedButton(
              onPressed: _isSubmitting ? null : _handleSubmit,
              style: ElevatedButton.styleFrom(
                backgroundColor: _kBlue,
                foregroundColor: Colors.white,
                disabledBackgroundColor: _kBlue,
                disabledForegroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                minimumSize: const Size(0, 46),
              ),
              child: _isSubmitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.check_rounded, size: 18),
                        const SizedBox(width: 6),
                        Text(
                          'Record issue',
                          style: GoogleFonts.outfit(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionCard({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kBorder),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _buildPriorityChip(String priority) {
    final selected = _selectedPriority == priority;
    final color = _priorityColor(priority);
    final label =
        '${priority[0].toUpperCase()}${priority.substring(1).toLowerCase()}';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _selectedPriority = priority),
        borderRadius: BorderRadius.circular(20),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? color.withValues(alpha: 0.12) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? color : _kBorder,
              width: selected ? 1.4 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? color : const Color(0xFF334155),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDueDateField() {
    return InkWell(
      onTap: _pickDate,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _kBorder),
        ),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.calendar_today_rounded,
                size: 14,
                color: _kBlue,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _formatDueDate(_selectedDueDate),
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: _kInk,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (_selectedDueDate != null)
              GestureDetector(
                onTap: () => setState(() => _selectedDueDate = null),
                child: const Icon(Icons.close_rounded, size: 16, color: _kSlate),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSiteSelector(List<MetaSiteModel> sites) {
    final selectedSite =
        sites.where((s) => s.id == _selectedSiteId).firstOrNull;

    return InkWell(
      onTap: () => _openSearchableSitePicker(sites),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFBFDBFE)),
        ),
        child: Row(
          children: [
            const Icon(Icons.apartment_rounded, size: 16, color: _kBlue),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                selectedSite?.name ?? 'Select site…',
                style: GoogleFonts.outfit(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: _kInk,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Icon(Icons.keyboard_arrow_down_rounded, color: _kBlue),
          ],
        ),
      ),
    );
  }

  void _openSearchableSitePicker(List<MetaSiteModel> sites) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        String query = '';
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final filtered = query.trim().isEmpty
                ? sites
                : sites
                    .where((s) =>
                        s.name.toLowerCase().contains(query.toLowerCase()) ||
                        (s.code
                                ?.toLowerCase()
                                .contains(query.toLowerCase()) ??
                            false))
                    .toList();

            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  12,
                  16,
                  MediaQuery.of(ctx).viewInsets.bottom + 16,
                ),
                child: SizedBox(
                  height: 400,
                  child: Column(
                    children: [
                      Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE2E8F0),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Select site',
                          style: GoogleFonts.outfit(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: _kInk,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: _kBorder),
                        ),
                        child: TextField(
                          autofocus: true,
                          style: GoogleFonts.outfit(fontSize: 13),
                          onChanged: (val) {
                            setSheetState(() => query = val);
                          },
                          decoration: InputDecoration(
                            hintText: 'Search site name…',
                            hintStyle:
                                GoogleFonts.outfit(fontSize: 13, color: _kSlate),
                            prefixIcon: const Icon(
                              Icons.search_rounded,
                              size: 18,
                              color: _kSlate,
                            ),
                            prefixIconConstraints:
                                const BoxConstraints(minWidth: 28),
                            border: InputBorder.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: ListView.builder(
                          itemCount: filtered.length,
                          itemBuilder: (ctx, idx) {
                            final site = filtered[idx];
                            final isChosen = site.id == _selectedSiteId;
                            return ListTile(
                              dense: true,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              tileColor: isChosen
                                  ? const Color(0xFFEFF6FF)
                                  : null,
                              title: Text(
                                site.name,
                                style: GoogleFonts.outfit(
                                  fontSize: 13.5,
                                  fontWeight: isChosen
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: isChosen
                                      ? _kBlue
                                      : const Color(0xFF1E293B),
                                ),
                              ),
                              trailing: isChosen
                                  ? const Icon(
                                      Icons.check_circle_rounded,
                                      color: _kBlue,
                                      size: 18,
                                    )
                                  : null,
                              onTap: () {
                                setState(() => _selectedSiteId = site.id);
                                Navigator.of(ctx).pop();
                              },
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
        );
      },
    );
  }

  Widget _buildLabel(String text) {
    return Text(
      text,
      style: GoogleFonts.outfit(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: const Color(0xFF475569),
        letterSpacing: 0.1,
      ),
    );
  }

  InputDecoration _inputDecoration({required String hint}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: GoogleFonts.outfit(
        fontSize: 13,
        color: _kSlate.withValues(alpha: 0.75),
      ),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      fillColor: const Color(0xFFF8FAFC),
      filled: true,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _kBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _kBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _kBlue, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFFECACA)),
      ),
    );
  }
}
