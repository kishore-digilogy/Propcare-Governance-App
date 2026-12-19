import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/errors/error_handler.dart';
import '../../../../core/services/meta_service.dart';
import '../../../../core/services/user_service.dart';
import '../../../../core/storage/hive_storage.dart';
import '../../../../core/utils/safe_nav.dart';
import '../../../../core/widgets/app_shimmer.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../data/datasources/sites_remote_datasource.dart';
import '../../data/models/transition_detail_model.dart';
import '../bloc/transition_detail_bloc.dart';
import '../bloc/transition_detail_event.dart';
import '../bloc/transition_detail_state.dart';
import '../widgets/transition_pending_ticket_panel.dart';
import '../../../mom/data/datasources/governance_tickets_remote_datasource.dart';
import '../../../mom/data/mom_departments.dart';

const Color _kBlue = Color(0xFF1A73E8);
const Color _kDark = Color(0xFF0F172A);
const Color _kSlate = Color(0xFF64748B);
const Color _kBorder = Color(0xFFE2E8F0);
const Color _kBg = Color(0xFFF8FAFC);
const Color _kGreen = Color(0xFF16A34A);
const Color _kAmber = Color(0xFFB45309);
const Color _kAmberBg = Color(0xFFFEF3C7);

/// Transition Site Detail Page matching user designs.
class TransitionSiteDetailPage extends StatelessWidget {
  final String siteId;
  final TransitionDetailBloc? bloc;

  const TransitionSiteDetailPage({
    super.key,
    required this.siteId,
    this.bloc,
  });

  @override
  Widget build(BuildContext context) {
    if (bloc != null) {
      return BlocProvider.value(
        value: bloc!,
        child: _TransitionSiteDetailView(siteId: siteId),
      );
    }

    return BlocProvider(
      create: (_) => TransitionDetailBloc(
        dataSource: SitesRemoteDataSourceImpl(),
      )..add(LoadTransitionDetail(siteId: siteId)),
      child: _TransitionSiteDetailView(siteId: siteId),
    );
  }
}

class _TransitionSiteDetailView extends StatefulWidget {
  final String siteId;

  const _TransitionSiteDetailView({required this.siteId});

  @override
  State<_TransitionSiteDetailView> createState() => _TransitionSiteDetailViewState();
}

class _TransitionSiteDetailViewState extends State<_TransitionSiteDetailView> {
  final Map<String, bool> _openPendingForms = {};
  final Map<String, TextEditingController> _issueControllers = {};
  final Map<String, TextEditingController> _remarksControllers = {};
  final Map<String, String?> _selectedOwnerIds = {};
  final Map<String, String> _ticketDepartments = {};
  final Map<String, String> _ticketTargetDates = {};
  final GovernanceTicketsRemoteDataSource _ticketsDs =
      GovernanceTicketsRemoteDataSourceImpl();
  String? _raisingTicketKey;
  String? _completingMomTicketId;

  bool _hasAttemptedContinue = false;
  TextEditingController? _manpowerDeployedController;
  int? _lastSyncedManpowerDeployed;

  /// L&D checklist list filter: all | open | completed
  String _ldChecklistFilter = 'all';
  final ScrollController _pageScrollController = ScrollController();

  /// Only L&D roles can edit transition fields; everyone else is view-only.
  bool get _canEditTransition => HiveStorage.isLdRole;

  @override
  void initState() {
    super.initState();
    // Pre-cache admin users so kickoff participants' name & department are always resolved
    UserService.instance.getAdminUsers().then((_) {
      if (mounted) setState(() {});
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _pageScrollController.dispose();
    _manpowerDeployedController?.dispose();
    for (final c in _issueControllers.values) {
      c.dispose();
    }
    for (final c in _remarksControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _formatDateWithDay(String? dateStr) {
    if (dateStr == null || dateStr.trim().isEmpty) return 'Select date';
    try {
      final parsed = DateTime.parse(dateStr.trim());
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
      ];
      const days = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
      return '${parsed.day} ${months[parsed.month - 1]} ${parsed.year}  ${days[parsed.weekday - 1]}';
    } catch (_) {
      return dateStr;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      body: SafeArea(
        child: BlocConsumer<TransitionDetailBloc, TransitionDetailState>(
          listener: (context, state) {
            if (state is TransitionDetailLoaded) {
              if (state.actionMessage != null && state.actionMessage!.isNotEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(state.actionMessage!),
                    backgroundColor: const Color(0xFF0F172A),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
              if (state.errorMessage != null && state.errorMessage!.isNotEmpty) {
                AppSnackBar.error(context, message: state.errorMessage!);
              }
            }
          },
          builder: (context, state) {
            if (state is TransitionDetailLoading || state is TransitionDetailInitial) {
              return const ShimmerSiteDetailLoading();
            }

            if (state is TransitionDetailError) {
              return _buildErrorView(context, state.message);
            }

            if (state is TransitionDetailLoaded) {
              if (_manpowerDeployedController == null ||
                  _lastSyncedManpowerDeployed != state.response.site.manpowerDeployed) {
                _lastSyncedManpowerDeployed = state.response.site.manpowerDeployed;
                _manpowerDeployedController?.dispose();
                _manpowerDeployedController = TextEditingController(
                  text: '${state.response.site.manpowerDeployed}',
                );
              }
              return _buildLoadedContent(context, state);
            }

            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }

  Widget _buildErrorView(BuildContext context, String message) {
    return AppErrorView(
      error: message,
      customTitle: 'Failed to Load Transition Site',
      onRetry: () {
        context
            .read<TransitionDetailBloc>()
            .add(LoadTransitionDetail(siteId: widget.siteId, isRefresh: true));
      },
    );
  }

  Widget _buildLoadedContent(BuildContext context, TransitionDetailLoaded state) {
    final site = state.response.site;
    final isLdStep = state.selectedStep == 3;
    final isVerified = state.response.ldPreview.review.status.toUpperCase() ==
            'VERIFIED' ||
        state.response.site.ldTransitionComplete;
    final canEdit = _canEditTransition;
    final showStickyLdActions = isLdStep && !isVerified && canEdit;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 900;
        final hPadding = isDesktop ? 28.0 : 16.0;

        return Column(
          children: [
            Expanded(
              child: RefreshIndicator(
                color: _kBlue,
                onRefresh: () async {
                  context.read<TransitionDetailBloc>().add(
                        LoadTransitionDetail(
                          siteId: widget.siteId,
                          isRefresh: true,
                        ),
                      );
                },
                child: ListView(
                  controller: _pageScrollController,
                  padding: EdgeInsets.fromLTRB(
                    hPadding,
                    16,
                    hPadding,
                    showStickyLdActions ? 24 : 32,
                  ),
                  children: [
                    _buildSiteHeaderCard(context, site, isDesktop),
                    if (!canEdit) ...[
                      const SizedBox(height: 12),
                      _buildLdViewOnlyBanner(),
                    ],
                    const SizedBox(height: 16),
                    _buildStepperCard(context, state, isDesktop),
                    const SizedBox(height: 16),
                    if (state.isSaving) ...[
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: LinearProgressIndicator(color: _kBlue),
                      ),
                    ],
                    AbsorbPointer(
                      absorbing: !canEdit,
                      child: Opacity(
                        opacity: canEdit ? 1 : 0.92,
                        child: _buildStepContent(context, state, isDesktop),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (showStickyLdActions) _buildLdChecklistStickyBar(context, state),
          ],
        );
      },
    );
  }

  Widget _buildLdViewOnlyBanner() {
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
              'View only — transition fields can be edited by L&D roles.',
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

  Widget _buildLdChecklistStickyBar(
    BuildContext context,
    TransitionDetailLoaded state,
  ) {
    final items = state.response.ldPreview.ldTransition;
    final completed =
        items.where((i) => i.displayStatus == 'Completed').length;
    final total = items.length;
    final progress = total == 0 ? 0.0 : completed / total;

    return Material(
      elevation: 12,
      shadowColor: Colors.black.withValues(alpha: 0.12),
      color: Colors.white,
      child: SafeArea(
        top: false,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: _kBorder)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$completed of $total completed',
                          style: GoogleFonts.outfit(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _kDark,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 5,
                            backgroundColor: const Color(0xFFF1F5F9),
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              _kBlue,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  TextButton.icon(
                    onPressed: () {
                      _pageScrollController.animateTo(
                        0,
                        duration: const Duration(milliseconds: 350),
                        curve: Curves.easeOutCubic,
                      );
                    },
                    icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                    label: Text(
                      'Top',
                      style: GoogleFonts.outfit(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: _kSlate,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _kBlue,
                        side: const BorderSide(color: Color(0xFFBFDBFE)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: state.isSaving
                          ? null
                          : () {
                              context.read<TransitionDetailBloc>().add(
                                    SaveTransitionActionEvent(
                                      siteId: widget.siteId,
                                      action: 'save',
                                    ),
                                  );
                            },
                      child: state.isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: _kBlue,
                              ),
                            )
                          : Text(
                              'Work in Progress',
                              style: GoogleFonts.outfit(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _kBlue,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor:
                            _kBlue.withValues(alpha: 0.75),
                        disabledForegroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: state.isSaving
                          ? null
                          : () {
                              context.read<TransitionDetailBloc>().add(
                                    SaveTransitionActionEvent(
                                      siteId: widget.siteId,
                                      action: 'save',
                                    ),
                                  );
                            },
                      child: state.isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'Continue',
                                  style: GoogleFonts.outfit(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 16,
                                ),
                              ],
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
  }

  // ── Site Header Card (compact) ─────────────────────────────────────────────
  Widget _buildSiteHeaderCard(
    BuildContext context,
    TransitionSiteInfoModel site,
    bool isDesktop,
  ) {
    final isLive = site.status.toUpperCase() == 'LIVE';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => SafeNav.popIfCurrent(context),
                  borderRadius: BorderRadius.circular(10),
                  child: Ink(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFBFDBFE)),
                    ),
                    child: const Icon(
                      Icons.arrow_back_rounded,
                      size: 17,
                      color: _kBlue,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      site.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.outfit(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: _kDark,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${site.code} · ${site.status}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.outfit(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: _kSlate,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: isLive
                      ? const Color(0xFFF0FDF4)
                      : const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isLive
                        ? const Color(0xFFBBF7D0)
                        : const Color(0xFFBFDBFE),
                  ),
                ),
                child: Text(
                  isLive ? 'LIVE' : site.status,
                  style: GoogleFonts.outfit(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: isLive
                        ? const Color(0xFF15803D)
                        : const Color(0xFF1D4ED8),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _kBorder),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _buildCompactDate('Award', site.formattedAwardDate),
                ),
                Container(width: 1, height: 22, color: _kBorder),
                Expanded(
                  child: _buildCompactDate('Start', site.formattedStartDate),
                ),
                Container(width: 1, height: 22, color: _kBorder),
                Expanded(
                  child: _buildCompactDate('End', site.formattedEndDate),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactDate(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: GoogleFonts.outfit(
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              color: _kSlate,
            ),
          ),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.outfit(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: _kDark,
            ),
          ),
        ],
      ),
    );
  }

  // ── Interactive 4-Stage Stepper ────────────────────────────────────────────
  Widget _buildStepperCard(
    BuildContext context,
    TransitionDetailLoaded state,
    bool isDesktop,
  ) {
    final preview = state.response.ldPreview;
    final selectedStep = state.selectedStep;

    final isKickoffDone = !preview.kickoff.isWithClientYes ||
        preview.kickoff.date.trim().isNotEmpty;
    final isInternalDone = isKickoffDone &&
        (preview.internal.isEmpty ||
            preview.internal.every(
              (i) => i.done || i.status.toUpperCase() == 'COMPLETED',
            ));
    final isLdDone = preview.ldTransition.isEmpty ||
        preview.ldTransition.every(
          (i) => i.done || i.status.toUpperCase() == 'COMPLETED',
        );
    final isVerified = preview.review.status.toUpperCase() == 'VERIFIED' ||
        state.response.site.ldTransitionComplete;

    final steps = [
      _StepConfig(
        stepIndex: 1,
        title: 'Site Creation',
        subtitle: 'Setup',
        isCompleted: true,
        isSelected: selectedStep == 1,
      ),
      _StepConfig(
        stepIndex: 2,
        title: 'Internal',
        subtitle: 'L&D Team',
        isCompleted: isInternalDone,
        isSelected: selectedStep == 2,
      ),
      _StepConfig(
        stepIndex: 3,
        title: 'L&D Checklist',
        subtitle: 'L&D Team',
        isCompleted: isLdDone,
        isSelected: selectedStep == 3,
      ),
      _StepConfig(
        stepIndex: 4,
        title: 'Stability',
        subtitle: 'L&D Head',
        isCompleted: isVerified,
        isSelected: selectedStep == 4,
        isRestrictedToHead: true,
      ),
    ];

    final completedCount = steps.where((s) => s.isCompleted).length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _kBorder),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Transition steps',
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: _kDark,
                ),
              ),
              const Spacer(),
              Text(
                '$completedCount of ${steps.length} done',
                style: GoogleFonts.outfit(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: _kSlate,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Fixed-size nodes + centered connectors (aligned)
          SizedBox(
            height: 32,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                for (int i = 0; i < steps.length; i++) ...[
                  if (i > 0)
                    Expanded(
                      child: Container(
                        height: 2,
                        color: steps[i - 1].isCompleted || steps[i].isSelected
                            ? _kBlue
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                  _buildStepNode(context, steps[i]),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: isDesktop ? null : 84,
            child: isDesktop
                ? Row(
                    children: [
                      for (final step in steps) ...[
                        Expanded(child: _buildStepCard(context, step)),
                        if (step.stepIndex != 4) const SizedBox(width: 8),
                      ],
                    ],
                  )
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: steps.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, index) => SizedBox(
                      width: 148,
                      child: _buildStepCard(context, steps[index]),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepNode(BuildContext context, _StepConfig cfg) {
    return GestureDetector(
      onTap: () {
        context
            .read<TransitionDetailBloc>()
            .add(SelectTransitionStep(cfg.stepIndex));
      },
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: cfg.isCompleted
              ? _kGreen
              : cfg.isSelected
                  ? _kBlue
                  : Colors.white,
          border: Border.all(
            color: cfg.isCompleted
                ? _kGreen
                : cfg.isSelected
                    ? _kBlue
                    : const Color(0xFFCBD5E1),
            width: 2,
          ),
          boxShadow: cfg.isSelected
              ? [
                  BoxShadow(
                    color: _kBlue.withValues(alpha: 0.25),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: cfg.isCompleted
            ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
            : Center(
                child: Text(
                  '${cfg.stepIndex}',
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: cfg.isSelected ? Colors.white : _kSlate,
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildStepCard(BuildContext context, _StepConfig cfg) {
    final bg = cfg.isSelected
        ? const Color(0xFFEFF6FF)
        : cfg.isCompleted
            ? const Color(0xFFF0FDF4)
            : const Color(0xFFF8FAFC);
    final border = cfg.isSelected
        ? const Color(0xFF93C5FD)
        : cfg.isCompleted
            ? const Color(0xFFBBF7D0)
            : _kBorder;
    final titleColor = cfg.isSelected
        ? const Color(0xFF1D4ED8)
        : cfg.isCompleted
            ? const Color(0xFF15803D)
            : _kDark;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          context
              .read<TransitionDetailBloc>()
              .add(SelectTransitionStep(cfg.stepIndex));
        },
        child: Ink(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border, width: 1.4),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                children: [
                  Icon(
                    cfg.isCompleted
                        ? Icons.check_circle_rounded
                        : cfg.isSelected
                            ? Icons.play_circle_fill_rounded
                            : Icons.radio_button_unchecked_rounded,
                    size: 15,
                    color: titleColor,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      cfg.isCompleted
                          ? 'Done'
                          : cfg.isSelected
                              ? 'Active'
                              : 'Tap',
                      style: GoogleFonts.outfit(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: titleColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                cfg.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: _kDark,
                ),
              ),
              Text(
                cfg.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.outfit(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                  color: _kSlate,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Step Content Routing ───────────────────────────────────────────────────
  Widget _buildStepContent(
    BuildContext context,
    TransitionDetailLoaded state,
    bool isDesktop,
  ) {
    switch (state.selectedStep) {
      case 1:
        return _buildStep1SiteCreation(context, state, isDesktop);
      case 2:
        return _buildStep2InternalChecklist(context, state, isDesktop);
      case 3:
        return _buildStep3LdTransitionChecklist(context, state);
      case 4:
        return _buildStep4StabilityVerify(context, state);
      default:
        return _buildStep2InternalChecklist(context, state, isDesktop);
    }
  }

  // ── Step 1: Site Creation (Completed) ──────────────────────────────────────
  Widget _buildStep1SiteCreation(
    BuildContext context,
    TransitionDetailLoaded state,
    bool isDesktop,
  ) {
    final site = state.response.site;
    final isVerified = state.response.ldPreview.review.status.toUpperCase() == 'VERIFIED' ||
        state.response.site.ldTransitionComplete;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Card 1: Elegant & Professional Site Header ──
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _kBorder),
            boxShadow: const [
              BoxShadow(
                color: Color(0x050F172A),
                blurRadius: 10,
                offset: Offset(0, 4),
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
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF1E3A8A), Color(0xFF2563EB)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF2563EB).withOpacity(0.25),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Text(
                        site.name.isNotEmpty ? site.name.substring(0, 1).toUpperCase() : 'S',
                        style: GoogleFonts.outfit(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          site.name.isEmpty ? 'Site Creation Overview' : site.name,
                          style: GoogleFonts.outfit(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: _kDark,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Text(
                              site.code.isEmpty ? '—' : site.code,
                              style: GoogleFonts.outfit(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: _kSlate,
                              ),
                            ),
                            if (site.clientType.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              Container(
                                width: 3,
                                height: 3,
                                decoration: const BoxDecoration(
                                  color: Color(0xFFCBD5E1),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Client type ${site.clientType}',
                                style: GoogleFonts.outfit(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFFB45309),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: _kGreen,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Created',
                          style: GoogleFonts.outfit(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: _kGreen,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFF1F5F9)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _buildHeaderMetric(
                        label: 'STATUS',
                        value: site.status,
                        valueColor: _kGreen,
                      ),
                    ),
                    Container(width: 1, height: 24, color: const Color(0xFFE2E8F0)),
                    Expanded(
                      child: _buildHeaderMetric(
                        label: 'MODE',
                        value: site.mode,
                        valueColor: const Color(0xFF4F46E5),
                      ),
                    ),
                    Container(width: 1, height: 24, color: const Color(0xFFE2E8F0)),
                    Expanded(
                      child: _buildHeaderMetric(
                        label: 'CLIENT',
                        value: site.clientName.isEmpty ? '—' : site.clientName,
                        valueColor: _kDark,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // ── Card 2: Simpler GridView of Site & Contract Details ──
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _kBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Site Information',
                    style: GoogleFonts.outfit(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: _kDark,
                    ),
                  ),
                  Text(
                    'Contract & Operational Details',
                    style: GoogleFonts.outfit(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: _kSlate,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              GridView.count(
                crossAxisCount: isDesktop ? 4 : 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: isDesktop ? 2.8 : 2.2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  _buildGridTile(
                    label: 'Contract Award Date',
                    value: site.formattedAwardDate,
                    icon: Icons.verified_outlined,
                    iconColor: const Color(0xFF4F46E5),
                  ),
                  _buildGridTile(
                    label: 'Contract Start Date',
                    value: site.formattedStartDate,
                    icon: Icons.play_circle_outline_rounded,
                    iconColor: _kGreen,
                  ),
                  _buildGridTile(
                    label: 'Contract End Date',
                    value: site.formattedEndDate,
                    icon: Icons.event_busy_outlined,
                    iconColor: const Color(0xFFE11D48),
                  ),
                  _buildGridTile(
                    label: 'Site Code',
                    value: site.code,
                    icon: Icons.tag_rounded,
                    iconColor: const Color(0xFF0284C7),
                  ),
                  _buildGridTile(
                    label: 'Zone',
                    value: site.zoneName.isEmpty ? '—' : site.zoneName,
                    icon: Icons.explore_outlined,
                    iconColor: const Color(0xFF0D9488),
                  ),
                  _buildGridTile(
                    label: 'Cluster',
                    value: site.clusterName.isEmpty ? '—' : site.clusterName,
                    icon: Icons.hub_outlined,
                    iconColor: const Color(0xFF7C3AED),
                  ),
                  _buildGridTile(
                    label: 'Location',
                    value: (site.city != 'NA' || site.state != 'NA')
                        ? '${site.city != 'NA' ? site.city : ''}${site.city != 'NA' && site.state != 'NA' ? ', ' : ''}${site.state != 'NA' ? site.state : ''}'
                        : '—',
                    icon: Icons.place_outlined,
                    iconColor: const Color(0xFFEA580C),
                  ),
                  _buildGridTile(
                    label: 'Client Name',
                    value: site.clientName,
                    icon: Icons.business_outlined,
                    iconColor: const Color(0xFF2563EB),
                  ),
                  _buildGridTile(
                    label: 'Manpower Required',
                    value: '${site.manpowerRequired} Staff',
                    icon: Icons.groups_outlined,
                    iconColor: const Color(0xFF334155),
                  ),
                  _buildGridTile(
                    label: 'Manpower Deployed',
                    value: '${site.manpowerDeployed} Staff (${site.computedShortage} Short)',
                    icon: Icons.badge_outlined,
                    iconColor: site.computedShortage > 0 ? const Color(0xFFD97706) : _kGreen,
                  ),
                ],
              ),
            ],
          ),
        ),

        // ── Action Button: Only show if transition is NOT yet completed/verified ──
        if (!isVerified) ...[
          const SizedBox(height: 20),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: _kBlue,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () {
                context.read<TransitionDetailBloc>().add(const SelectTransitionStep(2));
              },
              icon: const Icon(Icons.arrow_forward_rounded, size: 16),
              iconAlignment: IconAlignment.end,
              label: Text(
                'Continue To Internal Checklist',
                style: GoogleFonts.outfit(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildHeaderMetric({
    required String label,
    required String value,
    required Color valueColor,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: _kSlate,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: GoogleFonts.outfit(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: valueColor,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  Widget _buildGridTile({
    required String label,
    required String value,
    required IconData icon,
    required Color iconColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFAFAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _kBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: iconColor.withOpacity(0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 17, color: iconColor),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  style: GoogleFonts.outfit(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: _kSlate,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  value.isEmpty ? '—' : value,
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _kDark,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Step 2: Internal Checklist (Client Kick-Off + Manpower + Internal Items) ───────────
  Widget _buildStep2InternalChecklist(
    BuildContext context,
    TransitionDetailLoaded state,
    bool isDesktop,
  ) {
    final preview = state.response.ldPreview;
    final kickoff = preview.kickoff;
    final zoneUsers = state.response.zoneUsers;
    final items = preview.internal;
    final openCount = items.where((i) => i.displayStatus != 'Completed').length;
    final isVerified = state.response.ldPreview.review.status.toUpperCase() == 'VERIFIED' ||
        state.response.site.ldTransitionComplete;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Card 1: Client Kick-Off (Matching Image 1 & 5) ──
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _kBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      'Client Kick-Off',
                      style: GoogleFonts.outfit(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: _kDark,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEF2FF),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Sales + Ops + CRRM',
                      style: GoogleFonts.outfit(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF4F46E5),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Row 1: Kick-Off With Client & Date Picker
              Wrap(
                spacing: 24,
                runSpacing: 16,
                crossAxisAlignment: WrapCrossAlignment.start,
                children: [
                  _buildInteractiveToggleField(
                    label: 'Kick-Off With Client',
                    isYes: kickoff.isWithClientYes,
                    onChanged: (yes) {
                      if (!yes && _hasAttemptedContinue) {
                        setState(() {
                          _hasAttemptedContinue = false;
                        });
                      }
                      context.read<TransitionDetailBloc>().add(
                            UpdateKickoffField(withClient: yes ? 'YES' : 'NO'),
                          );
                    },
                  ),
                  _buildDatePickerButton(
                    context: context,
                    label: 'Kick-Off Date *',
                    currentDate: kickoff.date,
                    isMandatoryMissing: _hasAttemptedContinue &&
                        kickoff.isWithClientYes &&
                        kickoff.date.trim().isEmpty,
                    subtitle: 'Mandatory when kick-off = Yes',
                    onDateSelected: (newDate) {
                      if (_hasAttemptedContinue) {
                        setState(() {
                          _hasAttemptedContinue = false;
                        });
                      }
                      context.read<TransitionDetailBloc>().add(
                            UpdateKickoffField(date: newDate),
                          );
                    },
                    onClear: () {
                      context.read<TransitionDetailBloc>().add(
                            const UpdateKickoffField(date: ''),
                          );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Row 2: Kick-Off Participants (L&D Department Multi-Select - Image 5)
              _buildParticipantsSelector(context, kickoff, zoneUsers),
              const SizedBox(height: 18),

              // Row 3: Pre-Transition Meeting
              _buildInteractiveToggleField(
                label: 'Pre-Transition Meeting',
                isYes: kickoff.isPreTransitionMeetingYes,
                onChanged: (yes) {
                  context.read<TransitionDetailBloc>().add(
                        UpdateKickoffField(meeting: yes ? 'COMPLETED' : 'PENDING'),
                      );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // ── Card 2: Manpower (Matching Web Images) ──
        _buildManpowerCard(context, state.response.site, isDesktop),
        const SizedBox(height: 16),

        // ── Card 3: Internal Checklist Table (Matching Image 1 & 4) ──
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _kBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      'Internal Checklist',
                      style: GoogleFonts.outfit(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: _kDark,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: items.isEmpty ? const Color(0xFFE8F5E9) : _kAmberBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      items.isEmpty ? 'No Items' : '${items.length} items · $openCount open',
                      style: GoogleFonts.outfit(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: items.isEmpty ? _kGreen : _kAmber,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text(
                      'No Checklist Items With Start And Target Dates From Create Site.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.outfit(
                        fontSize: 13,
                        color: _kSlate,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                )
              else
                ...List.generate(items.length, (index) {
                  return _buildChecklistItemRow(
                    context,
                    items[index],
                    zoneUsers,
                    index: index + 1,
                  );
                }),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // ── Action Button: Continue To L&D Transition Checklist → (Matching Web Image 7) ──
        if (!isVerified && _canEditTransition) ...[
          const SizedBox(height: 20),
          Align(
            alignment: Alignment.centerRight,
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.only(bottom: 8),
              child: SizedBox(
                height: 42,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _kBlue,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: _kBlue.withValues(alpha: 0.75),
                    disabledForegroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                  ),
                  onPressed: state.isSaving
                      ? null
                      : () {
                          if (kickoff.isWithClientYes &&
                              kickoff.date.trim().isEmpty) {
                            setState(() {
                              _hasAttemptedContinue = true;
                            });
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Row(
                                  children: [
                                    const Icon(
                                      Icons.error_outline_rounded,
                                      color: Colors.white,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Kick-Off Date is mandatory when Kick-Off with Client is Yes.',
                                        style: GoogleFonts.outfit(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                backgroundColor: const Color(0xFFDC2626),
                                behavior: SnackBarBehavior.floating,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                duration: const Duration(seconds: 4),
                              ),
                            );
                            return;
                          }
                          context.read<TransitionDetailBloc>().add(
                                SaveTransitionActionEvent(
                                  siteId: widget.siteId,
                                  action: 'save',
                                ),
                              );
                        },
                  child: state.isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Continue To L&D Transition Checklist',
                              style: GoogleFonts.outfit(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(Icons.arrow_forward_rounded, size: 16),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  // ── Card 2: Manpower (Matching Web Images) ───────────────────────────
  Widget _buildManpowerCard(
    BuildContext context,
    TransitionSiteInfoModel site,
    bool isDesktop,
  ) {
    final enteredDeployed = int.tryParse(_manpowerDeployedController?.text.trim() ?? '') ?? site.manpowerDeployed;
    final liveShortage = (site.manpowerRequired - enteredDeployed).clamp(0, site.manpowerRequired);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Manpower',
            style: GoogleFonts.outfit(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: _kDark,
            ),
          ),
          const SizedBox(height: 8),
          const Divider(height: 1, thickness: 1, color: _kBorder),
          const SizedBox(height: 18),

          // 3 Columns: Required, Deployed, Shortage
          if (isDesktop)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _buildManpowerRequiredField(site.manpowerRequired)),
                const SizedBox(width: 16),
                Expanded(
                  child: _buildManpowerDeployedField(site.manpowerRequired),
                ),
                const SizedBox(width: 16),
                Expanded(child: _buildManpowerShortageField(liveShortage)),
              ],
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildManpowerRequiredField(site.manpowerRequired),
                const SizedBox(height: 14),
                _buildManpowerDeployedField(site.manpowerRequired),
                const SizedBox(height: 14),
                _buildManpowerShortageField(liveShortage),
              ],
            ),

          if (_canEditTransition) ...[
          const SizedBox(height: 20),

          // Update Manpower Button
          Align(
            alignment: Alignment.centerRight,
            child: SizedBox(
              height: 40,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _kBlue,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: () {
                  final text = _manpowerDeployedController?.text.trim() ?? '';
                  final deployed = int.tryParse(text) ?? 0;
                  if (deployed < 0) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Manpower Deployed cannot be negative',
                          style: GoogleFonts.outfit(fontWeight: FontWeight.w600),
                        ),
                        backgroundColor: const Color(0xFFDC2626),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                    return;
                  }
                  if (deployed > site.manpowerRequired) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Cannot exceed Manpower Required (${site.manpowerRequired})',
                          style: GoogleFonts.outfit(fontWeight: FontWeight.w600),
                        ),
                        backgroundColor: const Color(0xFFDC2626),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                    return;
                  }
                  context.read<TransitionDetailBloc>().add(
                        UpdateManpowerEvent(
                          siteId: widget.siteId,
                          manpowerRequired: site.manpowerRequired,
                          manpowerDeployed: deployed,
                        ),
                      );
                },
                child: Text(
                  'Update Manpower',
                  style: GoogleFonts.outfit(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
          ],
        ],
      ),
    );
  }

  Widget _buildManpowerRequiredField(int required) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Manpower Required',
          style: GoogleFonts.outfit(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: _kSlate,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          height: 44,
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: _kBorder),
          ),
          child: Text(
            '$required',
            style: GoogleFonts.outfit(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: _kDark,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'From Create Site',
          style: GoogleFonts.outfit(
            fontSize: 11,
            color: _kSlate,
          ),
        ),
      ],
    );
  }

  Widget _buildManpowerDeployedField(int maxRequired) {
    final max = maxRequired < 0 ? 0 : maxRequired;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Manpower Deployed',
          style: GoogleFonts.outfit(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: _kSlate,
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 44,
          child: TextField(
            controller: _manpowerDeployedController,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              _MaxIntInputFormatter(max),
            ],
            onChanged: (value) {
              final parsed = int.tryParse(value.trim());
              if (parsed != null && parsed > max) {
                final clamped = max.toString();
                _manpowerDeployedController?.value = TextEditingValue(
                  text: clamped,
                  selection: TextSelection.collapsed(offset: clamped.length),
                );
              }
              setState(() {});
            },
            style: GoogleFonts.outfit(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: _kDark,
            ),
            decoration: InputDecoration(
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              filled: true,
              fillColor: Colors.white,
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
                borderSide: const BorderSide(color: _kBlue, width: 1.5),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Max $max (Cannot Exceed Manpower Required)',
          style: GoogleFonts.outfit(
            fontSize: 11,
            color: _kSlate,
          ),
        ),
      ],
    );
  }

  Widget _buildManpowerShortageField(int shortage) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Manpower Shortage (Auto)',
          style: GoogleFonts.outfit(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: _kSlate,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          height: 44,
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            color: _kAmberBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFFDE68A)),
          ),
          child: Text(
            '$shortage Members Short',
            style: GoogleFonts.outfit(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFFB45309),
            ),
          ),
        ),
        const SizedBox(height: 4),
        const SizedBox(height: 15),
      ],
    );
  }

  // ── Step 3: L&D Transition Checklist ───────────────────────────────────────
  Widget _buildStep3LdTransitionChecklist(
    BuildContext context,
    TransitionDetailLoaded state,
  ) {
    final items = state.response.ldPreview.ldTransition;
    final zoneUsers = state.response.zoneUsers;
    final openCount =
        items.where((i) => i.displayStatus != 'Completed').length;
    final completedCount = items.length - openCount;

    final filtered = items.where((item) {
      final done = item.displayStatus == 'Completed';
      if (_ldChecklistFilter == 'open') return !done;
      if (_ldChecklistFilter == 'completed') return done;
      return true;
    }).toList();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'L&D Transition Checklist',
                  style: GoogleFonts.outfit(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: _kDark,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: items.isEmpty
                      ? const Color(0xFFE8F5E9)
                      : const Color(0xFFFFF7ED),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: items.isEmpty
                        ? const Color(0xFFBBF7D0)
                        : const Color(0xFFFED7AA),
                  ),
                ),
                child: Text(
                  items.isEmpty
                      ? 'No Items'
                      : '$completedCount/${items.length} done',
                  style: GoogleFonts.outfit(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: items.isEmpty ? _kGreen : const Color(0xFFC2410C),
                  ),
                ),
              ),
            ],
          ),
          if (items.isNotEmpty) ...[
            const SizedBox(height: 12),
            // Quick filters — avoid scrolling 100+ completed items
            Row(
              children: [
                Expanded(
                  child: _buildLdFilterChip(
                    label: 'All',
                    count: items.length,
                    selected: _ldChecklistFilter == 'all',
                    onTap: () => setState(() => _ldChecklistFilter = 'all'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildLdFilterChip(
                    label: 'Done',
                    count: completedCount,
                    selected: _ldChecklistFilter == 'completed',
                    onTap: () =>
                        setState(() => _ldChecklistFilter = 'completed'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildLdFilterChip(
                    label: 'Open',
                    count: openCount,
                    selected: _ldChecklistFilter == 'open',
                    onTap: () => setState(() => _ldChecklistFilter = 'open'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Showing ${filtered.length} of ${items.length} · use sticky bar below to save anytime',
              style: GoogleFonts.outfit(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: _kSlate,
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'No Checklist Items With Start And Target Dates From Create Site.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    color: _kSlate,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            )
          else if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text(
                  _ldChecklistFilter == 'open'
                      ? 'All items completed. Switch to Done or All.'
                      : 'No items in this filter.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    color: _kSlate,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            )
          else
            ...List.generate(filtered.length, (index) {
              final item = filtered[index];
              final originalIndex = items.indexOf(item) + 1;
              return _buildChecklistItemRow(
                context,
                item,
                zoneUsers,
                index: originalIndex,
              );
            }),
        ],
      ),
    );
  }

  Widget _buildLdFilterChip({
    required String label,
    required int count,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Ink(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFEFF6FF) : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? const Color(0xFFBFDBFE) : _kBorder,
            ),
          ),
          child: Column(
            children: [
              Text(
                '$count',
                style: GoogleFonts.outfit(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: selected ? _kBlue : _kDark,
                ),
              ),
              Text(
                label,
                style: GoogleFonts.outfit(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: selected ? _kBlue : _kSlate,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Step 4: Stability Verify (Matching Web Image 3 & Mobile Image 6) ────────
  Widget _buildStep4StabilityVerify(
    BuildContext context,
    TransitionDetailLoaded state,
  ) {
    final preview = state.response.ldPreview;
    final review = preview.review;
    final isVerified = review.status.toUpperCase() == 'VERIFIED' || state.response.site.ldTransitionComplete;
    final isSuperAdmin = HiveStorage.isSuperAdmin;
    final isHead = HiveStorage.isLdHead && !isSuperAdmin;
    final canVerify = (state.response.canVerify || isHead) && !isSuperAdmin;

    final isKickoffDone = !preview.kickoff.isWithClientYes || preview.kickoff.date.trim().isNotEmpty;
    final allInternalDone = isKickoffDone &&
        (preview.internal.isEmpty ||
            preview.internal.every((i) => i.done || i.status.toUpperCase() == 'COMPLETED'));
    final allLdDone = preview.ldTransition.isEmpty ||
        preview.ldTransition.every((i) => i.done || i.status.toUpperCase() == 'COMPLETED');

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.verified_user_outlined, size: 20, color: _kBlue),
              const SizedBox(width: 8),
              Text(
                'Stability Check',
                style: GoogleFonts.outfit(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: _kDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Finish Internal + L&D checklist, then use Stability Check to send this for L&D Head verify.',
            style: GoogleFonts.outfit(fontSize: 13, color: _kSlate),
          ),
          const SizedBox(height: 20),

          if (isVerified) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDF4),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFBBF7D0)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.check_circle_rounded, color: _kGreen, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    'Stability Verified',
                    style: GoogleFonts.outfit(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: _kGreen,
                    ),
                  ),
                  if (review.verifiedAt != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      '· ${TransitionDateHelper.formatDate(review.verifiedAt)}',
                      style: GoogleFonts.outfit(fontSize: 12.5, color: _kSlate),
                    ),
                  ],
                ],
              ),
            ),
          ] else if (_canEditTransition) ...[
            Align(
              alignment: Alignment.centerRight,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: canVerify ? _kBlue : const Color(0xFF93C5FD),
                  disabledBackgroundColor: const Color(0xFF93C5FD),
                  disabledForegroundColor: Colors.white,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: isSuperAdmin
                    ? null
                    : () {
                        if (!isKickoffDone) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Kick-Off Date is mandatory when Kick-Off with Client is Yes.',
                              ),
                              backgroundColor: Colors.redAccent,
                            ),
                          );
                          return;
                        }
                        if (!allInternalDone) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'All Internal Checklist items must be Completed before Stability Check.',
                              ),
                              backgroundColor: Colors.redAccent,
                            ),
                          );
                          return;
                        }
                        if (!allLdDone) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'All L&D Checklist items must be Completed before Stability Check.',
                              ),
                              backgroundColor: Colors.redAccent,
                            ),
                          );
                          return;
                        }
                        if (!canVerify) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Stability Verify is restricted to L&D Head role.',
                              ),
                              backgroundColor: Colors.redAccent,
                            ),
                          );
                          return;
                        }

                        context.read<TransitionDetailBloc>().add(
                              SaveTransitionActionEvent(
                                siteId: widget.siteId,
                                action: 'verify',
                              ),
                            );
                      },
                child: Text(
                  'Stability Check',
                  style: GoogleFonts.outfit(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            if (isSuperAdmin) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'Admin does not have access to Stability Check.',
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFFEF4444),
                  ),
                ),
              ),
            ] else if (!canVerify) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'Stability Verify is restricted to L&D Head role.',
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFFD97706),
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  // ── Checklist Item Row: Title, Dates, Status buttons, Issue Box ────────────
  Widget _buildChecklistItemRow(
    BuildContext context,
    TransitionChecklistItemModel item,
    List<ZoneUserModel> zoneUsers, {
    required int index,
  }) {
    final isPendingFormOpen = _openPendingForms[item.key] == true;
    final status = item.displayStatus.toLowerCase();
    final isDone = status == 'completed';
    final accent = isDone
        ? const Color(0xFF16A34A)
        : status == 'pending'
            ? const Color(0xFFD97706)
            : status == 'in progress'
                ? const Color(0xFF2563EB)
                : _kSlate;
    final cardBusy = _isChecklistCardBusy(item);

    return Stack(
      children: [
        AbsorbPointer(
          absorbing: cardBusy,
          child: Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDone ? const Color(0xFFBBF7D0) : _kBorder,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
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
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: accent.withValues(alpha: 0.35)),
                ),
                child: Text(
                  '$index',
                  style: GoogleFonts.outfit(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  item.title,
                  style: GoogleFonts.outfit(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: _kDark,
                    height: 1.25,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: _buildStatusButtons(context: context, item: item),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildChecklistDateField(
                  context: context,
                  label: 'Start',
                  dateStr: item.startDate,
                  onSelected: (date) {
                    context.read<TransitionDetailBloc>().add(
                          UpdateChecklistItemEvent(
                            phase: item.phase,
                            key: item.key,
                            status: item.status,
                            done: item.done,
                            startDate: date,
                            endDate: item.endDate,
                          ),
                        );
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildChecklistDateField(
                  context: context,
                  label: 'Target',
                  dateStr: item.targetDate ?? item.endDate,
                  onSelected: (date) {
                    context.read<TransitionDetailBloc>().add(
                          UpdateChecklistItemEvent(
                            phase: item.phase,
                            key: item.key,
                            status: item.status,
                            done: item.done,
                            startDate: item.startDate,
                            endDate: date,
                          ),
                        );
                  },
                ),
              ),
            ],
          ),
          if (item.isLdTransitionPhase &&
              (item.displayStatus == 'Pending' || item.hasTransitionTicket)) ...[
            _buildLdPendingTicketPanel(context, item),
          ] else if (isPendingFormOpen && item.canRaiseTicket) ...[
            _buildPendingIssueBox(
              context: context,
              item: item,
              zoneUsers: zoneUsers,
            ),
          ],
        ],
      ),
          ),
        ),
        if (cardBusy)
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: ColoredBox(
                  color: Colors.white.withValues(alpha: 0.72),
                  child: const Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: _kBlue,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ── Status Selection Buttons (Completed / Pending / In progress) ────────────
  Widget _buildStatusButtons({
    required BuildContext context,
    required TransitionChecklistItemModel item,
  }) {
    final current = item.displayStatus.toLowerCase();

    return Row(
      children: [
        Expanded(
          child: _buildSingleStatusBtn(
            label: 'Done',
            isActive: current == 'completed',
            activeColor: const Color(0xFF16A34A),
            activeBg: const Color(0xFFF0FDF4),
            activeBorder: const Color(0xFFBBF7D0),
            onTap: () {
              context.read<TransitionDetailBloc>().add(
                    UpdateChecklistItemEvent(
                      phase: item.phase,
                      key: item.key,
                      status: 'COMPLETED',
                      done: true,
                    ),
                  );
              setState(() {
                _openPendingForms[item.key] = false;
              });
            },
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _buildSingleStatusBtn(
            label: 'Pending',
            isActive: current == 'pending',
            activeColor: const Color(0xFFD97706),
            activeBg: const Color(0xFFFFFBEB),
            activeBorder: const Color(0xFFFDE68A),
            onTap: () {
              context.read<TransitionDetailBloc>().add(
                    UpdateChecklistItemEvent(
                      phase: item.phase,
                      key: item.key,
                      status: 'PENDING',
                      done: false,
                    ),
                  );
              if (item.isLdTransitionPhase) {
                setState(() {
                  _openPendingForms[item.key] = true;
                  _seedTransitionTicketDraft(item);
                });
              } else if (item.canRaiseTicket) {
                setState(() {
                  _openPendingForms[item.key] = true;
                });
              }
            },
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _buildSingleStatusBtn(
            label: 'In progress',
            isActive: current == 'in progress',
            activeColor: const Color(0xFF2563EB),
            activeBg: const Color(0xFFEFF6FF),
            activeBorder: const Color(0xFFBFDBFE),
            onTap: () {
              context.read<TransitionDetailBloc>().add(
                    UpdateChecklistItemEvent(
                      phase: item.phase,
                      key: item.key,
                      status: 'IN_PROGRESS',
                      done: false,
                    ),
                  );
              setState(() {
                _openPendingForms[item.key] = false;
              });
            },
          ),
        ),
      ],
    );
  }

  Widget _buildSingleStatusBtn({
    required String label,
    required bool isActive,
    required Color activeColor,
    required Color activeBg,
    required Color activeBorder,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Ink(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isActive ? activeBg : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isActive ? activeBorder : _kBorder,
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(
              fontSize: 11,
              fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
              color: isActive ? activeColor : const Color(0xFF64748B),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChecklistDateField({
    required BuildContext context,
    required String label,
    required String? dateStr,
    required ValueChanged<String> onSelected,
  }) {
    final hasDate = dateStr != null && dateStr.trim().isNotEmpty;
    final display =
        hasDate ? TransitionDateHelper.formatDate(dateStr) : 'Select date';

    return InkWell(
      onTap: () async {
        final initial = DateTime.tryParse(dateStr ?? '') ?? DateTime.now();
        final picked = await showDatePicker(
          context: context,
          initialDate: initial,
          firstDate: DateTime(2020),
          lastDate: DateTime(2035),
        );
        if (picked != null) {
          final ymd =
              '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
          onSelected(ymd);
        }
      },
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _kBorder),
        ),
        child: Row(
          children: [
            const Icon(Icons.calendar_today_outlined, size: 13, color: _kBlue),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: GoogleFonts.outfit(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: _kSlate,
                    ),
                  ),
                  Text(
                    display,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.outfit(
                      fontSize: 11.5,
                      fontWeight: hasDate ? FontWeight.w600 : FontWeight.w400,
                      color: hasDate ? _kDark : const Color(0xFF94A3B8),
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

  bool _isChecklistCardBusy(TransitionChecklistItemModel item) {
    if (_raisingTicketKey == item.key) return true;
    final momTicketId = (item.momTicketId ?? '').trim();
    return _completingMomTicketId != null &&
        momTicketId.isNotEmpty &&
        _completingMomTicketId == momTicketId;
  }

  Future<void> _refreshTransitionDetailAndWait() async {
    if (!mounted) return;
    final bloc = context.read<TransitionDetailBloc>();
    final startedVersion = bloc.state is TransitionDetailLoaded
        ? (bloc.state as TransitionDetailLoaded).loadVersion
        : -1;
    final next = bloc.stream.firstWhere(
      (s) =>
          s is TransitionDetailError ||
          (s is TransitionDetailLoaded && s.loadVersion != startedVersion),
    );
    bloc.add(LoadTransitionDetail(siteId: widget.siteId, isRefresh: true));
    try {
      await next.timeout(const Duration(seconds: 30));
    } on TimeoutException {
      // Card loader is cleared by the caller if the refresh never returns.
    }
  }

  String _todayYmd() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  void _seedTransitionTicketDraft(TransitionChecklistItemModel item) {
    _issueControllers.putIfAbsent(
      item.key,
      () => TextEditingController(text: item.issue ?? ''),
    );
    _ticketDepartments.putIfAbsent(
      item.key,
      () => momDepartmentLabel(item.department),
    );
    _ticketTargetDates.putIfAbsent(
      item.key,
      () {
        final existing = (item.ticketTargetDate ?? item.endDate ?? '').trim();
        return existing.isNotEmpty ? existing : _todayYmd();
      },
    );
  }

  Widget _buildLdPendingTicketPanel(
    BuildContext context,
    TransitionChecklistItemModel item,
  ) {
    _seedTransitionTicketDraft(item);
    final issueCtrl = _issueControllers[item.key]!;
    return TransitionPendingTicketPanel(
      item: item,
      canEdit: _canEditTransition,
      raising: _raisingTicketKey == item.key,
      completing: _completingMomTicketId != null &&
          _completingMomTicketId == (item.momTicketId ?? ''),
      issueController: issueCtrl,
      department: _ticketDepartments[item.key] ?? '',
      ticketTargetDate: _ticketTargetDates[item.key] ?? '',
      onDepartmentChanged: (dept) {
        setState(() => _ticketDepartments[item.key] = dept);
      },
      onDateChanged: (date) {
        setState(() => _ticketTargetDates[item.key] = date);
      },
      onSubmit: () => _submitTransitionTicket(context, item),
      onCompleteInternal: () => _completeTransitionInternalTicket(context, item),
    );
  }

  Future<void> _submitTransitionTicket(
    BuildContext context,
    TransitionChecklistItemModel item,
  ) async {
    if (_raisingTicketKey != null) return;
    final issue = (_issueControllers[item.key]?.text ?? '').trim();
    final department =
        momDepartmentLabel(_ticketDepartments[item.key] ?? item.department);
    final targetDate = (_ticketTargetDates[item.key] ?? '').trim();
    final operations = isOperationsDepartment(department);
    final actionTitle = operations ? 'Save' : 'Raise Ticket';

    if (issue.length < 2) {
      AppSnackBar.error(
        context,
        title: actionTitle,
        message: 'Enter the observation / action.',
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

    final loaded = context.read<TransitionDetailBloc>().state;
    if (loaded is! TransitionDetailLoaded) return;
    final site = loaded.response.site;
    final company =
        site.name.trim().isNotEmpty ? site.name : site.clientName;
    final zone = site.zoneName.trim().isEmpty ? '-' : site.zoneName;
    final cluster = site.clusterName.trim().isEmpty ? '-' : site.clusterName;

    setState(() => _raisingTicketKey = item.key);
    try {
      final created = operations
          ? await _ticketsDs.saveTransitionInternalTicket(
              siteId: widget.siteId,
              point: issue,
              department: department,
              targetDate: targetDate,
              key: item.key,
              remarks: item.remarks,
            )
          : await _ticketsDs.raiseAndStoreTransitionTicket(
              siteId: widget.siteId,
              company: company,
              zone: zone,
              cluster: cluster,
              department: department,
              issueDescription: issue,
              targetDate: targetDate,
              key: item.key,
              remarks: item.remarks,
            );
      if (!mounted) return;
      if (operations) {
        AppSnackBar.success(
          this.context,
          title: 'Saved',
          message: 'Internal ticket saved.',
        );
      } else if (created.isFailed) {
        AppSnackBar.error(
          this.context,
          title: 'Ticket Failed',
          message: (created.reason ?? '').trim().isNotEmpty
              ? created.reason!
              : (created.ticketStatus.isNotEmpty
                  ? created.ticketStatus
                  : 'Ticket could not be created.'),
        );
      } else {
        AppSnackBar.success(
          this.context,
          title: 'Ticket Created',
          message: (created.ticketNumber ?? '').trim().isNotEmpty
              ? created.ticketNumber!
              : 'Ticket raised successfully.',
        );
      }
      await _refreshTransitionDetailAndWait();
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.error(
        this.context,
        title: operations ? 'Save failed' : 'Raise Ticket failed',
        message: AppErrorHandler.apiErrorMessage(e),
      );
    } finally {
      if (mounted) setState(() => _raisingTicketKey = null);
    }
  }

  Future<void> _completeTransitionInternalTicket(
    BuildContext context,
    TransitionChecklistItemModel item,
  ) async {
    final momTicketId = (item.momTicketId ?? '').trim();
    if (momTicketId.isEmpty) return;
    setState(() => _completingMomTicketId = momTicketId);
    try {
      await _ticketsDs.updateInternalTicketStatus(
        momTicketId: momTicketId,
        status: 'COMPLETED',
      );
      if (!mounted) return;
      await _refreshTransitionDetailAndWait();
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.error(
        this.context,
        title: 'Status update failed',
        message: AppErrorHandler.apiErrorMessage(e),
      );
    } finally {
      if (mounted) setState(() => _completingMomTicketId = null);
    }
  }

  // ── Pending Issue Box (Matching Image 4) ────────────────────────────────────
  Widget _buildPendingIssueBox({
    required BuildContext context,
    required TransitionChecklistItemModel item,
    required List<ZoneUserModel> zoneUsers,
  }) {
    final issueCtrl = _issueControllers.putIfAbsent(
      item.key,
      () => TextEditingController(text: item.issue ?? ''),
    );
    final remarksCtrl = _remarksControllers.putIfAbsent(
      item.key,
      () => TextEditingController(text: item.remarks ?? ''),
    );

    if (_selectedOwnerIds[item.key] == null && zoneUsers.isNotEmpty) {
      _selectedOwnerIds[item.key] = zoneUsers.first.id;
    }

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFDE68A), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 600;
              return isWide
                  ? Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: issueCtrl,
                            style: GoogleFonts.outfit(fontSize: 12.5),
                            decoration: InputDecoration(
                              hintText: 'Pending issue *',
                              hintStyle: GoogleFonts.outfit(fontSize: 12, color: _kSlate),
                              contentPadding:
                                  const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              filled: true,
                              fillColor: Colors.white,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(6),
                                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            menuMaxHeight: 260,
                            initialValue: _selectedOwnerIds[item.key],
                            style: GoogleFonts.outfit(fontSize: 12, color: _kDark),
                            decoration: InputDecoration(
                              hintText: 'Select HR Owner *',
                              contentPadding:
                                  const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              filled: true,
                              fillColor: Colors.white,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(6),
                                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                              ),
                            ),
                            items: zoneUsers.map((u) {
                              return DropdownMenuItem(
                                value: u.id,
                                child: Text(
                                  '${u.name} · ${u.roleDisplay}',
                                  style: GoogleFonts.outfit(fontSize: 12),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }).toList(),
                            onChanged: (val) {
                              setState(() {
                                _selectedOwnerIds[item.key] = val;
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: remarksCtrl,
                            style: GoogleFonts.outfit(fontSize: 12.5),
                            decoration: InputDecoration(
                              hintText: 'Remarks / details',
                              hintStyle: GoogleFonts.outfit(fontSize: 12, color: _kSlate),
                              contentPadding:
                                  const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              filled: true,
                              fillColor: Colors.white,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(6),
                                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Column(
                      children: [
                        TextField(
                          controller: issueCtrl,
                          style: GoogleFonts.outfit(fontSize: 12.5),
                          decoration: InputDecoration(
                            hintText: 'Pending issue *',
                            hintStyle: GoogleFonts.outfit(fontSize: 12, color: _kSlate),
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(6),
                              borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          menuMaxHeight: 260,
                          initialValue: _selectedOwnerIds[item.key],
                          style: GoogleFonts.outfit(fontSize: 12, color: _kDark),
                          decoration: InputDecoration(
                            hintText: 'Select HR Owner *',
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(6),
                              borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                            ),
                          ),
                          items: zoneUsers.map((u) {
                            return DropdownMenuItem(
                              value: u.id,
                              child: Text(
                                '${u.name} · ${u.roleDisplay}',
                                style: GoogleFonts.outfit(fontSize: 12),
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: (val) {
                            setState(() {
                              _selectedOwnerIds[item.key] = val;
                            });
                          },
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: remarksCtrl,
                          style: GoogleFonts.outfit(fontSize: 12.5),
                          decoration: InputDecoration(
                            hintText: 'Remarks / details',
                            hintStyle: GoogleFonts.outfit(fontSize: 12, color: _kSlate),
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(6),
                              borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                            ),
                          ),
                        ),
                      ],
                    );
            },
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Ticket raise is enabled for this line — submit to create an issue.',
                  style: GoogleFonts.outfit(fontSize: 11.5, color: _kSlate),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _openPendingForms[item.key] = false;
                      });
                    },
                    child: Text(
                      'Cancel',
                      style: GoogleFonts.outfit(fontSize: 12, color: _kSlate),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFFF59E0B)),
                      backgroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                    ),
                    onPressed: () {
                      final issueText = issueCtrl.text.trim();
                      if (issueText.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Please enter pending issue description.')),
                        );
                        return;
                      }
                      context.read<TransitionDetailBloc>().add(
                            RaiseTransitionIssueEvent(
                              siteId: widget.siteId,
                              phase: item.phase,
                              key: item.key,
                              issue: issueText,
                              ownerId: _selectedOwnerIds[item.key] ?? '',
                              remarks: remarksCtrl.text.trim(),
                            ),
                          );
                      setState(() {
                        _openPendingForms[item.key] = false;
                      });
                    },
                    icon: const Icon(Icons.warning_amber_rounded,
                        size: 14, color: Color(0xFFF59E0B)),
                    label: Text(
                      'Submit',
                      style: GoogleFonts.outfit(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFD97706),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Resolve Participant Info (Name, Department, Role) ──────────────────────
  ({String name, String department, String roleDisplay}) _resolveParticipant(
    String pId,
    List<ZoneUserModel> zoneUsers,
  ) {
    // 1. Try ZoneUsers from the site response
    final zUser = zoneUsers.where((u) => u.id == pId || u.name.toLowerCase() == pId.toLowerCase()).firstOrNull;
    if (zUser != null) {
      return (
        name: zUser.name,
        department: zUser.department,
        roleDisplay: zUser.roleDisplay,
      );
    }

    // 2. Try UserService (/api/admin/users)
    final adminUser = UserService.instance.getUserById(pId) ??
        UserService.instance.users.where((u) => u.name.toLowerCase() == pId.toLowerCase()).firstOrNull;
    if (adminUser != null) {
      return (
        name: adminUser.name,
        department: adminUser.department,
        roleDisplay: adminUser.roleLabel,
      );
    }

    // 3. Try MetaService (/api/meta)
    final metaUser = MetaService.instance.meta.users
        .where((u) => u.id == pId || u.name.toLowerCase() == pId.toLowerCase())
        .firstOrNull;
    if (metaUser != null) {
      return (
        name: metaUser.name,
        department: metaUser.department,
        roleDisplay: metaUser.displayWithRole.split(' · ').last,
      );
    }

    // Fallback if not matched anywhere
    return (
      name: pId,
      department: 'Participant',
      roleDisplay: '',
    );
  }

  // ── Participants Multi-Select (Matching Image 5) ───────────────────────────
  Widget _buildParticipantsSelector(
    BuildContext context,
    TransitionKickoffModel kickoff,
    List<ZoneUserModel> zoneUsers,
  ) {
    // Combine all available users from zoneUsers, UserService, and MetaService
    final allUsersMap =
        <String, ({String id, String name, String department, String roleDisplay, bool isLd})>{};

    for (final u in zoneUsers) {
      allUsersMap[u.id] = (
        id: u.id,
        name: u.name,
        department: u.department,
        roleDisplay: u.roleDisplay,
        isLd: u.isLdDepartment,
      );
    }

    for (final u in UserService.instance.users) {
      if (!allUsersMap.containsKey(u.id)) {
        allUsersMap[u.id] = (
          id: u.id,
          name: u.name,
          department: u.department,
          roleDisplay: u.roleLabel,
          isLd: u.department == 'L&D',
        );
      }
    }

    for (final u in MetaService.instance.meta.users) {
      if (!allUsersMap.containsKey(u.id)) {
        allUsersMap[u.id] = (
          id: u.id,
          name: u.name,
          department: u.department,
          roleDisplay: u.displayWithRole.split(' · ').last,
          isLd: u.department == 'L&D',
        );
      }
    }

    final availableUsers = allUsersMap.values.toList()
      ..sort((a, b) {
        if (a.isLd && !b.isLd) return -1;
        if (!a.isLd && b.isLd) return 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Kick-Off Participants',
          style: GoogleFonts.outfit(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: _kSlate,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: _kBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (kickoff.participants.isNotEmpty) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: kickoff.participants.map((pId) {
                    final info = _resolveParticipant(pId, zoneUsers);

                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFFBFDBFE)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text.rich(
                              TextSpan(
                                text: info.name,
                                style: GoogleFonts.outfit(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: _kBlue,
                                ),
                                children: [
                                  TextSpan(
                                    text: '  ·  ${info.department}',
                                    style: GoogleFonts.outfit(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF2563EB),
                                    ),
                                  ),
                                ],
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: () {
                              final updated = List<String>.from(kickoff.participants)
                                ..remove(pId);
                              context.read<TransitionDetailBloc>().add(
                                    UpdateKickoffField(participants: updated),
                                  );
                            },
                            child: const Icon(Icons.close, size: 14, color: _kBlue),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 6),
              ],
              PopupMenuButton<String>(
                tooltip: 'Select participant',
                constraints: BoxConstraints(
                  maxHeight: 260,
                  minWidth: MediaQuery.of(context).size.width * 0.78,
                  maxWidth: MediaQuery.of(context).size.width * 0.90,
                ),
                elevation: 4,
                color: Colors.white,
                surfaceTintColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: Color(0xFFDCE3EC)),
                ),
                onSelected: (selectedId) {
                  final updated = List<String>.from(kickoff.participants);
                  if (updated.contains(selectedId)) {
                    updated.remove(selectedId);
                  } else {
                    updated.add(selectedId);
                  }
                  context.read<TransitionDetailBloc>().add(
                        UpdateKickoffField(participants: updated),
                      );
                },
                itemBuilder: (context) {
                  return availableUsers.map((u) {
                    final isAlreadySelected = kickoff.participants.contains(u.id);
                    return PopupMenuItem<String>(
                      value: u.id,
                      height: 38,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          Icon(
                            isAlreadySelected ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                            size: 18,
                            color: isAlreadySelected ? _kBlue : _kSlate,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${u.name} · ${u.department} (${u.roleDisplay})',
                              style: GoogleFonts.outfit(
                                fontSize: 13,
                                fontWeight:
                                    isAlreadySelected ? FontWeight.w600 : FontWeight.w400,
                                color: isAlreadySelected ? _kBlue : _kDark,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList();
                },
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        kickoff.participants.isEmpty
                            ? 'Select participants...'
                            : 'Add participant...',
                        style: GoogleFonts.outfit(
                          fontSize: 13,
                          color: kickoff.participants.isEmpty
                              ? const Color(0xFF94A3B8)
                              : _kBlue,
                        ),
                      ),
                    ),
                    const Icon(Icons.keyboard_arrow_down_rounded,
                        size: 20, color: Color(0xFF94A3B8)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Everyone allocated to this site\'s zone. Select more than one.',
          style: GoogleFonts.outfit(fontSize: 11, color: _kSlate),
        ),
      ],
    );
  }

  // ── Date Picker Button with Day of Week (Image 5) ───────────────────────────
  Widget _buildDatePickerButton({
    required BuildContext context,
    required String label,
    required String currentDate,
    required String subtitle,
    bool isMandatoryMissing = false,
    required ValueChanged<String> onDateSelected,
    required VoidCallback onClear,
  }) {
    final hasDate = currentDate.isNotEmpty;
    final display = hasDate ? _formatDateWithDay(currentDate) : 'Select date';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: GoogleFonts.outfit(
                fontSize: 12,
                fontWeight: isMandatoryMissing ? FontWeight.w600 : FontWeight.w500,
                color: isMandatoryMissing ? const Color(0xFFDC2626) : _kSlate,
              ),
            ),
            if (isMandatoryMissing) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEE2E2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'Required',
                  style: GoogleFonts.outfit(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFDC2626),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        InkWell(
          onTap: () async {
            final initial = DateTime.tryParse(currentDate) ?? DateTime.now();
            final picked = await showDatePicker(
              context: context,
              initialDate: initial,
              firstDate: DateTime(2020),
              lastDate: DateTime(2035),
            );
            if (picked != null) {
              final ymd =
                  '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
              onDateSelected(ymd);
            }
          },
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isMandatoryMissing ? const Color(0xFFEF4444) : _kBorder,
                width: isMandatoryMissing ? 1.5 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.calendar_today_outlined,
                  size: 16,
                  color: isMandatoryMissing ? const Color(0xFFDC2626) : _kBlue,
                ),
                const SizedBox(width: 8),
                Text(
                  display,
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    fontWeight: hasDate ? FontWeight.w600 : FontWeight.w400,
                    color: hasDate
                        ? _kDark
                        : (isMandatoryMissing
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF94A3B8)),
                  ),
                ),
                if (hasDate) ...[
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: onClear,
                    child: const Icon(Icons.close, size: 14, color: _kSlate),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: GoogleFonts.outfit(
            fontSize: 11,
            color: isMandatoryMissing ? const Color(0xFFDC2626) : _kSlate,
            fontWeight: isMandatoryMissing ? FontWeight.w500 : FontWeight.w400,
          ),
        ),
      ],
    );
  }

  // ── Interactive Toggle Field (Yes / No) ────────────────────────────────────
  Widget _buildInteractiveToggleField({
    required String label,
    required bool isYes,
    required ValueChanged<bool> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: _kSlate,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          padding: const EdgeInsets.all(2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildClickableSegmentOption('Yes', isYes, () => onChanged(true)),
              _buildClickableSegmentOption('No', !isYes, () => onChanged(false)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildClickableSegmentOption(String label, bool isSelected, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
          boxShadow: isSelected
              ? const [
                  BoxShadow(
                    color: Color(0x0A000000),
                    blurRadius: 2,
                    offset: Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? const Color(0xFF0F172A) : const Color(0xFF94A3B8),
          ),
        ),
      ),
    );
  }
}

class _StepConfig {
  final int stepIndex;
  final String title;
  final String subtitle;
  final bool isCompleted;
  final bool isSelected;
  final bool isRestrictedToHead;

  const _StepConfig({
    required this.stepIndex,
    required this.title,
    required this.subtitle,
    required this.isCompleted,
    required this.isSelected,
    this.isRestrictedToHead = false,
  });
}

/// Blocks typing a number greater than [max] (e.g. Manpower Required).
class _MaxIntInputFormatter extends TextInputFormatter {
  final int max;

  _MaxIntInputFormatter(this.max);

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text.trim();
    if (text.isEmpty) return newValue;
    final parsed = int.tryParse(text);
    if (parsed == null) return oldValue;
    if (parsed > max) {
      final clamped = max.toString();
      return TextEditingValue(
        text: clamped,
        selection: TextSelection.collapsed(offset: clamped.length),
      );
    }
    return newValue;
  }
}
