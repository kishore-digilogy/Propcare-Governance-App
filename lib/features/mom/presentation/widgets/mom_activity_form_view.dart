import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/storage/hive_storage.dart';
import '../../data/models/mom_activity_model.dart';
import '../../data/models/mom_by_site_model.dart';
import '../bloc/mom_bloc.dart';
import '../bloc/mom_event.dart';
import '../bloc/mom_state.dart';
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

const List<String> _kMomDepartments = [
  'Operations',
  'HR',
  'EHS',
  'L&D',
  'Technical',
  'Sales',
];

class _EditableMomPoint {
  final TextEditingController pointController;
  String department;
  String targetDate;

  _EditableMomPoint({
    required String point,
    required this.department,
    required this.targetDate,
  }) : pointController = TextEditingController(text: point);

  void dispose() => pointController.dispose();
}

/// View displaying the MOM Form & Action Points (Matching Image 10 & Action Points).
class MomActivityFormView extends StatefulWidget {
  final MomSiteItemModel site;
  final List<MomActivityModel> activities;
  final MomActivityModel activity;

  const MomActivityFormView({
    super.key,
    required this.site,
    required this.activities,
    required this.activity,
  });

  @override
  State<MomActivityFormView> createState() => _MomActivityFormViewState();
}

class _MomActivityFormViewState extends State<MomActivityFormView> {
  /// Hidden for now; set true to re-enable Visit Selector, Summary Strip,
  /// Metric Cards, and Status/Role header strip in the future.
  static const bool _showVisitOverviewSection = false;

  int _selectedSubTab = 0; // 0 = MOM, 1 = Action Points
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

  @override
  void initState() {
    super.initState();
    _initFormData();
  }

  @override
  void didUpdateWidget(covariant MomActivityFormView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activity.id != widget.activity.id ||
        oldWidget.activity.mom.sentAt != widget.activity.mom.sentAt) {
      _initFormData();
    }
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
    for (final mp in act.mom.points) {
      _points.add(
        _EditableMomPoint(
          point: mp.point,
          department: mp.department == 'LD' ? 'L&D' : mp.department,
          targetDate: mp.targetDate,
        ),
      );
    }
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

    return LayoutBuilder(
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
                  // Activity Header: "EHS Audit Visit" + "Sent" badge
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
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: isSent
                              ? const Color(0xFFDCFCE7)
                              : const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          isSent ? 'Sent' : 'Draft',
                          style: GoogleFonts.outfit(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: isSent ? _kGreen : _kAmber,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Sub-tabs: [ MOM ] and [ Action Points X/Y ]
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildSubTabButton(
                          title: 'MOM',
                          isSelected: _selectedSubTab == 0,
                          onTap: () {
                            _unfocusObservation();
                            setState(() => _selectedSubTab = 0);
                          },
                        ),
                        const SizedBox(width: 4),
                        _buildSubTabButton(
                          title: act.totalPoints > 0
                              ? 'Action Points ${act.completedPoints}/${act.totalPoints}'
                              : 'Action Points',
                          isSelected: _selectedSubTab == 1,
                          onTap: () {
                            _unfocusObservation();
                            setState(() => _selectedSubTab = 1);
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Sub-tab Content
                  if (_selectedSubTab == 0)
                    _buildMomSubTabContent(act, isSent)
                  else
                    _buildActionPointsSubTabContent(act, isWide),
                ],
              ),
            ),
            const SizedBox(height: 36),
          ],
          ),
        );
      },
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

  Widget _buildSubTabButton({
    required String title,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Text(
          title,
          style: GoogleFonts.outfit(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: isSelected ? _kBlue : _kSlate,
          ),
        ),
      ),
    );
  }

  // ── MOM Sub-tab Content (To, Cc, Subject, Body, Attendees) ────────────────
  Widget _buildMomSubTabContent(MomActivityModel act, bool isSent) {
    final isWide = MediaQuery.sizeOf(context).width >= 720;
    final toInput = MultiEmailChipInput(
      key: ValueKey('mom_to_${act.id}'),
      label: 'To *',
      emails: _toList,
      isReadonly: isSent,
      onAdd: (email) => setState(() => _toList.add(email)),
      onRemove: (email) => setState(() => _toList.remove(email)),
    );
    final ccInput = MultiEmailChipInput(
      key: ValueKey('mom_cc_${act.id}'),
      label: 'Cc',
      emails: _ccList,
      isReadonly: isSent,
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
          isReadonly: isSent,
          hint: 'Subject line',
        ),
        const SizedBox(height: 14),

        // Body
        _fieldLabel('Body'),
        _readonlyOrEditableField(
          controller: _bodyController,
          isReadonly: isSent,
          maxLines: 4,
          hint: 'E.G. Dear HR / L&D,',
        ),
        const SizedBox(height: 14),

        // Meeting Attendees
        _fieldLabel('Meeting Attendees'),
        _readonlyOrEditableField(
          controller: _meetingAttendeesController,
          isReadonly: isSent,
          maxLines: 2,
          hint: 'Names Of People Who Attended This Meeting',
        ),
        const SizedBox(height: 14),

        // Client Attendees
        _fieldLabel('Client Attendees'),
        _readonlyOrEditableField(
          controller: _clientAttendeesController,
          isReadonly: isSent,
          maxLines: 2,
          hint: 'Names Of Client Attendees',
        ),
        const SizedBox(height: 18),

        // POINTS DISCUSSED section
        _buildPointsDiscussedHeader(isSent: isSent),
        const SizedBox(height: 10),
        _buildPointsDiscussedSection(isSent: isSent),
        if (!isSent) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                _unfocusObservation();
                setState(() {
                  _points.add(
                    _EditableMomPoint(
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
          isReadonly: isSent,
          maxLines: 3,
          hint: _defaultClosingRemarks(),
        ),
        const SizedBox(height: 22),

        // Actions if pending
        if (!isSent) ...[
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Draft saved locally.')),
                    );
                  },
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFFCBD5E1)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(
                    'Save Draft',
                    style: GoogleFonts.outfit(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: _kDarkText,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: ElevatedButton(
                  onPressed: _sendMomEmail,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _kBlue,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(
                    'Send MOM',
                    style: GoogleFonts.outfit(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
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

  void _showDepartmentPicker(int index) {
    var search = '';
    final currentDept = _points[index].department;

    showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setModalState) {
          final filtered = _kMomDepartments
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
                        hintText: 'Search department...',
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
                      ),
                    ),
                    const SizedBox(height: 10),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 240),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) =>
                            const Divider(height: 1, color: Color(0xFFF1F5F9)),
                        itemBuilder: (context, i) {
                          final dept = filtered[i];
                          final selected = dept == currentDept;
                          return ListTile(
                            dense: true,
                            title: Text(
                              dept,
                              style: GoogleFonts.outfit(
                                fontSize: 13.5,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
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
                            onTap: () {
                              setState(() {
                                _points[index].department = dept;
                              });
                              Navigator.of(dialogCtx).pop();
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
      ),
    );
  }

  void _unfocusObservation() {
    FocusManager.instance.primaryFocus?.unfocus();
  }

  Widget _buildDepartmentSelectorWidget(int idx, bool isSent) {
    final dept = _points[idx].department;
    final hasDept = dept.isNotEmpty;
    if (isSent) {
      return Text(
        hasDept ? dept : '—',
        style: GoogleFonts.outfit(fontSize: 12.5, color: _kDarkText),
      );
    }
    return InkWell(
      onTap: () {
        _unfocusObservation();
        _showDepartmentPicker(idx);
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: _kBorder),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                hasDept ? dept : 'Select Department',
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: hasDept ? _kDarkText : _kSlate,
                ),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.keyboard_arrow_down_rounded,
                size: 16, color: _kSlate),
          ],
        ),
      ),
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
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                hasDate ? _formatTargetDate(point.targetDate) : 'Select Date',
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.outfit(
                  fontSize: 12,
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

  void _showRaiseTicketComingSoon() {
    _unfocusObservation();
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          insetPadding: const EdgeInsets.symmetric(horizontal: 28),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Illustration
                Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFFDBEAFE), Color(0xFFEFF6FF)],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: _kBlue.withValues(alpha: 0.18),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned(
                        top: 22,
                        right: 26,
                        child: Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            shape: BoxShape.circle,
                            border: Border.all(color: const Color(0xFFFDE68A)),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 28,
                        left: 22,
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: const BoxDecoration(
                            color: Color(0xFFBBF7D0),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.confirmation_number_rounded,
                        size: 48,
                        color: _kBlue,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Coming Soon',
                  style: GoogleFonts.outfit(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: _kDarkText,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Raise Ticket will let you create follow-ups from MOM points. We’re polishing this for launch.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: _kSlate,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _kBlue,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      'Got it',
                      style: GoogleFonts.outfit(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPointsDiscussedSection({required bool isSent}) {
    final isWide = MediaQuery.sizeOf(context).width >= 600;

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
              isSent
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
              isSent
                  ? 'This MOM was sent without discussion points.'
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
          return Container(
            margin: EdgeInsets.only(bottom: idx == _points.length - 1 ? 0 : 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.045),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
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
                      child: isSent
                          ? Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: _kBorder),
                              ),
                              child: Text(
                                p.pointController.text,
                                textAlign: TextAlign.center,
                                style: GoogleFonts.outfit(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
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
                    if (!isSent) ...[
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
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: _buildDepartmentSelectorWidget(idx, isSent),
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: _buildTargetDateWidget(idx, isSent)),
                    ],
                  ),
                ),
                if (!isSent) ...[
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: _showRaiseTicketComingSoon,
                      style: TextButton.styleFrom(
                        foregroundColor: _kDarkText,
                        backgroundColor: const Color(0xFFF1F5F9),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                      icon: const Icon(
                        Icons.confirmation_number_outlined,
                        size: 15,
                      ),
                      label: Text(
                        'Raise Ticket',
                        style: GoogleFonts.outfit(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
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
                  flex: 6,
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
                  flex: 4,
                  child: Text(
                    'Target',
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _kSlate,
                    ),
                  ),
                ),
                if (!isSent) const SizedBox(width: 80),
              ],
            ),
          ),
          const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
          ...List.generate(_points.length, (idx) {
            final p = _points[idx];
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
                children: [
                  Expanded(
                    flex: 6,
                    child: isSent
                        ? Text(
                            p.pointController.text,
                            style: GoogleFonts.outfit(
                              fontSize: 13,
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
                    child: _buildDepartmentSelectorWidget(idx, isSent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 4,
                    child: _buildTargetDateWidget(idx, isSent),
                  ),
                  if (!isSent) ...[
                    IconButton(
                      tooltip: 'Raise Ticket',
                      icon: const Icon(
                        Icons.confirmation_number_outlined,
                        size: 18,
                        color: _kDarkText,
                      ),
                      onPressed: _showRaiseTicketComingSoon,
                    ),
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
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  // ── Action Points Sub-tab (Metric Cards + Status Toggle Table) ────────────
  Widget _buildActionPointsSubTabContent(MomActivityModel act, bool isWide) {
    final points = act.mom.points;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 3 Inner Metric Cards (All, Pending, Completed)
        Row(
          children: [
            // All
            Expanded(
              child: _ActionPointMiniCard(
                title: 'All',
                count: act.totalPoints,
                activeColor: _kDarkText,
                bgColor: Colors.white,
                borderColor: const Color(0xFFE2E8F0),
              ),
            ),
            const SizedBox(width: 10),

            // Pending
            Expanded(
              child: _ActionPointMiniCard(
                title: 'Pending',
                count: act.pendingPoints,
                activeColor: _kAmber,
                bgColor: const Color(0xFFFFFBEB),
                borderColor: const Color(0xFFFDE68A),
                icon: Icons.access_time_rounded,
              ),
            ),
            const SizedBox(width: 10),

            // Completed
            Expanded(
              child: _ActionPointMiniCard(
                title: 'Completed',
                count: act.completedPoints,
                activeColor: _kGreen,
                bgColor: const Color(0xFFF0FDF4),
                borderColor: const Color(0xFFBBF7D0),
                icon: Icons.check_circle_outline_rounded,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),

        // Action Points List / Table
        if (points.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 28),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Text(
              'No Action Points recorded for this visit.',
              style: GoogleFonts.outfit(
                fontSize: 13,
                color: _kSlate,
              ),
            ),
          )
        else if (isWide)
          _buildActionPointsTable(act, points)
        else
          _buildActionPointsMobileCards(act, points),
      ],
    );
  }

  Widget _buildActionPointsTable(
    MomActivityModel act,
    List<MomPointModel> points,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: 890,
            child: Column(
              children: [
            // Header Row
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              decoration: const BoxDecoration(
                color: Color(0xFFF8FAFC),
                border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 50,
                    child: Text(
                      'S.No',
                      style: GoogleFonts.outfit(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _kSlate,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 300,
                    child: Text(
                      'Action Point',
                      style: GoogleFonts.outfit(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _kSlate,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 130,
                    child: Text(
                      'Department',
                      style: GoogleFonts.outfit(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _kSlate,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 120,
                    child: Text(
                      'Target',
                      style: GoogleFonts.outfit(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _kSlate,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 250,
                    child: Text(
                      'Status',
                      style: GoogleFonts.outfit(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _kSlate,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Rows
            for (final entry in points.asMap().entries) ...[
              if (entry.key > 0)
                const Divider(
                  height: 1,
                  thickness: 1,
                  color: Color(0xFFF1F5F9),
                ),
              Builder(
                builder: (context) {
                  final idx = entry.key;
                  final p = entry.value;
                  final isDone = p.isDone;

                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        // S.No
                        SizedBox(
                          width: 50,
                          child: Text(
                            '${idx + 1}',
                            style: GoogleFonts.outfit(
                              fontSize: 13,
                              color: _kSlate,
                            ),
                          ),
                        ),

                        // Action Point
                        SizedBox(
                          width: 300,
                          child: Text(
                            p.point.isNotEmpty ? p.point : '—',
                            style: GoogleFonts.outfit(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: _kDarkText,
                            ),
                          ),
                        ),

                        // Department
                        SizedBox(
                          width: 130,
                          child: Text(
                            p.department.isNotEmpty ? p.department : 'Operations',
                            style: GoogleFonts.outfit(
                              fontSize: 12.5,
                              color: _kDarkText,
                            ),
                          ),
                        ),

                        // Target
                        SizedBox(
                          width: 120,
                          child: Text(
                            p.targetDate.isNotEmpty ? p.targetDate : '—',
                            style: GoogleFonts.outfit(
                              fontSize: 12.5,
                              color: _kSlate,
                            ),
                          ),
                        ),

                        // Status Toggle Buttons: [ Pending ] [ Completed ]
                        SizedBox(
                          width: 250,
                          child: Builder(
                            builder: (context) {
                              final updatingId = _momUpdatingPointId(context);
                              final isUpdating =
                                  updatingId != null && updatingId == p.id;
                              if (isUpdating) {
                                return Align(
                                  alignment: Alignment.centerLeft,
                                  child: _momPointStatusLoader(),
                                );
                              }
                              return Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _statusToggleButton(
                                    label: 'Pending',
                                    isActive: !isDone,
                                    activeColor: _kAmber,
                                    onTap: isDone
                                        ? () => _requestMomPointStatusUpdate(
                                              activityId: act.id,
                                              pointId: p.id,
                                              status: 'OPEN',
                                            )
                                        : null,
                                  ),
                                  const SizedBox(width: 6),
                                  _statusToggleButton(
                                    label: 'Completed',
                                    isActive: isDone,
                                    activeColor: _kGreen,
                                    onTap: !isDone
                                        ? () => _requestMomPointStatusUpdate(
                                              activityId: act.id,
                                              pointId: p.id,
                                              status: 'DONE',
                                            )
                                        : null,
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    ),
  ),
);
  }

  String? _momUpdatingPointId(BuildContext context) {
    final state = context.watch<MomBloc>().state;
    if (state is! MomLoaded) return null;
    final id = state.updatingMomPointId;
    if (id == null || id.isEmpty) return null;
    return id;
  }

  void _requestMomPointStatusUpdate({
    required String activityId,
    required String pointId,
    required String status,
  }) {
    final state = context.read<MomBloc>().state;
    if (state is MomLoaded &&
        state.updatingMomPointId != null &&
        state.updatingMomPointId!.isNotEmpty) {
      return;
    }
    context.read<MomBloc>().add(
          UpdateMomPointStatusAction(
            activityId: activityId,
            pointId: pointId,
            status: status,
          ),
        );
  }

  Widget _momPointStatusLoader() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: _kBlue,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          'Updating...',
          style: GoogleFonts.outfit(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: _kBlue,
          ),
        ),
      ],
    );
  }

  // ── Mobile Responsive Action Point Cards ──────────────────────────────────
  Widget _buildActionPointsMobileCards(
    MomActivityModel act,
    List<MomPointModel> points,
  ) {
    final updatingId = _momUpdatingPointId(context);

    return Column(
      children: List.generate(points.length, (idx) {
        final p = points[idx];
        final isDone = p.isDone;
        final isUpdating = updatingId != null && updatingId == p.id;

        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDone ? const Color(0xFFBBF7D0) : const Color(0xFFE2E8F0),
              width: isDone ? 1.5 : 1,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x06000000),
                blurRadius: 6,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header row: #Index + Department + Target
              Row(
                children: [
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
                      '#${idx + 1}',
                      style: GoogleFonts.outfit(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: _kSlate,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (p.department.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEEF2FF),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        p.department,
                        style: GoogleFonts.outfit(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF4F46E5),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  const Spacer(),
                  if (p.targetDate.isNotEmpty) ...[
                    const Icon(
                      Icons.event_outlined,
                      size: 13,
                      color: _kSlate,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      p.targetDate,
                      style: GoogleFonts.outfit(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: _kSlate,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),

              // Action Point Text
              Text(
                p.point.isNotEmpty ? p.point : 'Action point observation',
                style: GoogleFonts.outfit(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: _kDarkText,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 12),
              const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
              const SizedBox(height: 10),

              // Status Toggle Buttons Row
              Row(
                children: [
                  Text(
                    'Status:',
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _kSlate,
                    ),
                  ),
                  const Spacer(),
                  if (isUpdating)
                    _momPointStatusLoader()
                  else ...[
                    _statusToggleButton(
                      label: 'Pending',
                      isActive: !isDone,
                      activeColor: _kAmber,
                      onTap: isDone
                          ? () => _requestMomPointStatusUpdate(
                                activityId: act.id,
                                pointId: p.id,
                                status: 'OPEN',
                              )
                          : null,
                    ),
                    const SizedBox(width: 8),
                    _statusToggleButton(
                      label: 'Completed',
                      isActive: isDone,
                      activeColor: _kGreen,
                      onTap: !isDone
                          ? () => _requestMomPointStatusUpdate(
                                activityId: act.id,
                                pointId: p.id,
                                status: 'DONE',
                              )
                          : null,
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
      }),
    );
  }

  Widget _statusToggleButton({
    required String label,
    required bool isActive,
    required Color activeColor,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isActive ? activeColor : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isActive ? activeColor : const Color(0xFFCBD5E1),
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 11.5,
            fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
            color: isActive ? Colors.white : _kSlate,
          ),
        ),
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

// ── Action Point Mini Card ───────────────────────────────────────────────────
class _ActionPointMiniCard extends StatelessWidget {
  final String title;
  final int count;
  final Color activeColor;
  final Color bgColor;
  final Color borderColor;
  final IconData? icon;

  const _ActionPointMiniCard({
    required this.title,
    required this.count,
    required this.activeColor,
    required this.bgColor,
    required this.borderColor,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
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
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: activeColor,
                ),
              ),
              if (icon != null)
                Icon(
                  icon,
                  size: 14,
                  color: activeColor,
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '$count',
            style: GoogleFonts.outfit(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: activeColor,
            ),
          ),
        ],
      ),
    );
  }
}
