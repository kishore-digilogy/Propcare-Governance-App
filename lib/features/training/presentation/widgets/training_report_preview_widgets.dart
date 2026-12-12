import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/models/training_report_model.dart';
import '../../data/services/pdf_download_service.dart';
import '../../data/services/training_report_pdf_generator.dart';
import 'observation_photo_widgets.dart';

const Color kTrAmber = Color(0xFFF59E0B);
const Color kTrAmberBg = Color(0xFFFEF3C7);
const Color kTrGreen = Color(0xFF15803D);
const Color kTrGreenBg = Color(0xFFDCFCE7);

class TrainingReportStructurePreview extends StatefulWidget {
  final TrainingReportModel report;

  const TrainingReportStructurePreview({
    super.key,
    required this.report,
  });

  @override
  State<TrainingReportStructurePreview> createState() =>
      _TrainingReportStructurePreviewState();
}

class _TrainingReportStructurePreviewState
    extends State<TrainingReportStructurePreview> {
  int _selectedSlideIndex = 0;

  @override
  Widget build(BuildContext context) {
    final titles = TrainingReportPdfGenerator.buildSlideTitles(widget.report);
    final safeIndex = _selectedSlideIndex.clamp(0, titles.length - 1);
    final isWide = MediaQuery.of(context).size.width >= 760;

    final listCard = Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kObsBorder),
      ),
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: List.generate(titles.length, (i) {
          final selected = i == safeIndex;
          return InkWell(
            key: ValueKey('slide_nav_$i'),
            onTap: () => setState(() => _selectedSlideIndex = i),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              decoration: BoxDecoration(
                color: selected ? kTrAmberBg : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                border: Border(
                  bottom: i == titles.length - 1
                      ? BorderSide.none
                      : const BorderSide(color: Color(0xFFF1F5F9)),
                ),
              ),
              child: Text(
                '${i + 1}  ${titles[i]}',
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? kObsDark : const Color(0xFF334155),
                ),
              ),
            ),
          );
        }),
      ),
    );

    final previewPane = Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kObsBorder),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Text(
                'Slide ${safeIndex + 1} Of ${titles.length}',
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: kObsDark,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton(
                    onPressed: safeIndex > 0
                        ? () => setState(() => _selectedSlideIndex = safeIndex - 1)
                        : null,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kObsDark,
                      side: const BorderSide(color: kObsBorder),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 34),
                    ),
                    child: Text(
                      '< Previous',
                      style: GoogleFonts.outfit(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: safeIndex < titles.length - 1
                        ? () => setState(() => _selectedSlideIndex = safeIndex + 1)
                        : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kTrAmber,
                      disabledBackgroundColor: const Color(0xFFE2E8F0),
                      foregroundColor: kObsDark,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 34),
                    ),
                    child: Text(
                      'Next >',
                      style: GoogleFonts.outfit(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          TrainingReportSlideCard(
            report: widget.report,
            slideIndex: safeIndex,
            titles: titles,
          ),
        ],
      ),
    );

    if (isWide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 240, child: listCard),
          const SizedBox(width: 14),
          Expanded(child: previewPane),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        previewPane,
        const SizedBox(height: 12),
        listCard,
      ],
    );
  }
}

class TrainingReportSlideCard extends StatelessWidget {
  final TrainingReportModel report;
  final int slideIndex;
  final List<String> titles;

  const TrainingReportSlideCard({
    super.key,
    required this.report,
    required this.slideIndex,
    required this.titles,
  });

  @override
  Widget build(BuildContext context) {
    final totalSlides = titles.length;
    final sessionSlideEnd = 3 + report.sessions.length * 2;

    Widget body;
    if (slideIndex == 0) {
      body = _buildCoverSlide();
    } else if (slideIndex == 1) {
      body = _buildIndexSlide();
    } else if (slideIndex == 2) {
      body = _buildObjectiveSlide();
    } else if (slideIndex >= 3 && slideIndex < sessionSlideEnd) {
      final offset = slideIndex - 3;
      final sessionIndex = offset ~/ 2;
      final isOverview = offset.isEven;
      final session = report.sessions[sessionIndex];
      body = isOverview
          ? _buildSessionOverviewSlide(sessionIndex, session)
          : _buildSessionSummarySlide(sessionIndex, session);
    } else if (slideIndex == totalSlides - 3) {
      body = _buildOverallCoverageSlide();
    } else if (slideIndex == totalSlides - 2) {
      body = _buildReachOutMatrixSlide();
    } else {
      body = _buildThankYouSlide();
    }

    final bool isCoverOrThanks =
        slideIndex == 0 || slideIndex == totalSlides - 1;

    if (isCoverOrThanks) {
      return Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: kObsBorder, width: 1.1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: body,
            ),
            Container(
              height: 7,
              color: kTrAmber,
            ),
          ],
        ),
      );
    }

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kObsBorder, width: 1.1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            child: Container(
              width: 8,
              height: 112,
              decoration: const BoxDecoration(
                color: kTrAmber,
                borderRadius: BorderRadius.only(
                  bottomRight: Radius.circular(8),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 0,
            right: 0,
            child: Container(
              width: 110,
              height: 10,
              decoration: const BoxDecoration(
                color: Color(0xFF4B5563),
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(6),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 16, 20),
            child: body,
          ),
        ],
      ),
    );
  }

  Widget _buildPropCareLogoHeader() {
    return Row(
      children: [
        Image.asset(
          'assets/icons/prop_care_logo.png',
          height: 40,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'CASA GRANDE',
                style: GoogleFonts.outfit(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF334155),
                  letterSpacing: 1.1,
                ),
              ),
              Text(
                'PropCare',
                style: GoogleFonts.outfit(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: kTrAmber,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCoverSlide() {
    final siteTitle =
        report.siteName.trim().isNotEmpty ? report.siteName.trim() : 'SITE NAME';
    final zoneCluster = [report.zoneName, report.clusterName]
        .where((s) => s.trim().isNotEmpty)
        .join(' • ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildPropCareLogoHeader(),
        const SizedBox(height: 4),
        Text(
          'Facilities Managed. Peace Delivered.',
          style: GoogleFonts.outfit(
            fontSize: 10.5,
            color: kObsSlate,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'TRAINING REPORT',
          style: GoogleFonts.outfit(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: const Color(0xFFD97706),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          siteTitle,
          style: GoogleFonts.outfit(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: kObsDark,
          ),
        ),
        if (zoneCluster.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            zoneCluster,
            style: GoogleFonts.outfit(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: kObsSlate,
            ),
          ),
        ],
        const SizedBox(height: 10),
        Text(
          'DATE: ${report.trainingDate.isNotEmpty ? report.trainingDate : '—'}',
          style: GoogleFonts.outfit(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF334155),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Report Prepared By : ${report.trainerName.isNotEmpty ? report.trainerName : '—'}'
          '${report.designation.trim().isNotEmpty ? ' - ${report.designation.trim()}' : ''}',
          style: GoogleFonts.outfit(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: kObsDark,
          ),
        ),
      ],
    );
  }

  Widget _buildIndexSlide() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _slideHeader('INDEX', 'Table Of Contents'),
        const SizedBox(height: 10),
        ...List.generate(titles.length, (i) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: kTrAmberBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${i + 1}',
                    style: GoogleFonts.outfit(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF92400E),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    titles[i],
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: kObsDark,
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildObjectiveSlide() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _slideHeader('Training Objective', report.siteName.isNotEmpty ? report.siteName : 'Site Training'),
        const SizedBox(height: 10),
        Text(
          report.effectiveObjective.isNotEmpty
              ? report.effectiveObjective
              : 'Standardize operational governance, workplace safety compliance, and technical readiness across site staff.',
          style: GoogleFonts.outfit(
            fontSize: 12,
            height: 1.45,
            color: const Color(0xFF334155),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _pillStat('Sessions', '${report.totalSessions}'),
            _pillStat('Topics', '${report.totalTopics}'),
            _pillStat('Overall Coverage', '${report.overallCoveragePercent}%'),
            _pillStat('Duration', '${report.totalDurationMinutes} min'),
          ],
        ),
      ],
    );
  }

  Widget _buildSessionOverviewSlide(
    int sessionIndex,
    TrainingSessionModel session,
  ) {
    final allMedia = [
      ...session.trainingPhotos.map((u) => MapEntry('Photo', u)),
      ...session.attendanceSheets.map((u) => MapEntry('Sheet', u)),
    ];
    final topics = session.nonEmptyTopics;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'SESSION ${sessionIndex + 1} – OVERVIEW',
          style: GoogleFonts.outfit(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: kObsDark,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _pillStat('Training Type', session.trainingType),
            _pillStat('Duration', '${session.durationMinutes} Min'),
            _pillStat('Available HC', '${session.availableHc}'),
            _pillStat('Attended HC', '${session.attendedHc}'),
            _pillStat('Coverage', '${session.coveragePercent}%'),
          ],
        ),
        if (topics.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Training Topics',
            style: GoogleFonts.outfit(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: kObsDark,
            ),
          ),
          const SizedBox(height: 6),
          ...topics.map(
            (t) => Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                '• $t',
                style: GoogleFonts.outfit(fontSize: 11.5, color: kObsDark),
              ),
            ),
          ),
        ],
        if (allMedia.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Training Photos (${session.trainingPhotos.length}) · Attendance Sheets (${session.attendanceSheets.length})',
            style: GoogleFonts.outfit(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: kObsSlate,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: allMedia.take(4).map((entry) {
              return SizedBox(
                width: 68,
                height: 68,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: ObservationAuthenticatedImage(
                    source: entry.value,
                    emptyLabel: entry.key,
                    height: 68,
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }

  Widget _buildSessionSummarySlide(
    int sessionIndex,
    TrainingSessionModel session,
  ) {
    final topics = session.nonEmptyTopics;
    final topicPercent = report.sessionTopicPercent(session);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _slideHeader(
          'SESSION ${sessionIndex + 1} – TRAINING SUMMARY',
          'Topic Share: $topicPercent% (${topics.length}/${report.totalTopics} Topics)',
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                'Session Coverage: ${session.coveragePercent}% (${session.attendedHc}/${session.availableHc} HC)',
                style: GoogleFonts.outfit(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: kObsDark,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: kTrAmberBg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Topic %: $topicPercent%',
                style: GoogleFonts.outfit(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF92400E),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: (session.coveragePercent / 100.0).clamp(0.0, 1.0),
            minHeight: 7,
            backgroundColor: const Color(0xFFE2E8F0),
            valueColor: const AlwaysStoppedAnimation<Color>(kTrAmber),
          ),
        ),
        const SizedBox(height: 10),
        if (topics.isEmpty)
          Text(
            'No training topics entered yet.',
            style: GoogleFonts.outfit(fontSize: 11.5, color: kObsSlate),
          )
        else
          ...topics.map((t) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '• $t',
                style: GoogleFonts.outfit(
                  fontSize: 12,
                  color: kObsDark,
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildOverallCoverageSlide() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'OVERALL HEAD COUNT SUMMARY',
          style: GoogleFonts.outfit(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: kObsDark,
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            const spacing = 10.0;
            final cardWidth = (constraints.maxWidth - spacing) / 2;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                _overallGridCard(
                  'Overall Approved Head Count',
                  '${report.overallApprovedHc}',
                  cardWidth,
                ),
                _overallGridCard(
                  'Overall HC Coverage',
                  '${report.overallHcCoverage}',
                  cardWidth,
                ),
                _overallGridCard(
                  'Pending HC',
                  '${report.overallPendingHc}',
                  cardWidth,
                ),
                _overallGridCard(
                  'Percentage',
                  '${report.overallCoveragePercent}%',
                  cardWidth,
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: (report.overallCoveragePercent / 100.0).clamp(0.0, 1.0),
            minHeight: 7,
            backgroundColor: const Color(0xFFE2E8F0),
            valueColor: const AlwaysStoppedAnimation<Color>(kTrAmber),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '${report.totalSessions} Session(S) · ${report.totalTopics} Topic(S) · '
          '${report.totalPhotos} Training Photo(S) · ${report.totalAttendanceSheets} Attendance Sheet(S)',
          style: GoogleFonts.outfit(fontSize: 10.5, color: kObsSlate),
        ),
      ],
    );
  }

  Widget _overallGridCard(String label, String value, double width) {
    return SizedBox(
      width: width,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: kObsBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: GoogleFonts.outfit(
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
                color: kObsSlate,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 6),
            Text(
              value,
              style: GoogleFonts.outfit(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: kObsDark,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReachOutMatrixSlide() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Text(
            'L&D REACH-OUT MATRIX',
            style: GoogleFonts.outfit(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: kTrAmber,
            ),
          ),
        ),
        const SizedBox(height: 18),
        CustomPaint(
          painter: const _DashedRRectPainter(
            color: Color(0xFFCBD5E1),
            radius: 10,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 26),
            child: Text(
              'Reach-Out Matrix Contacts Will Appear Here When Configured For The Trainer.',
              textAlign: TextAlign.center,
              style: GoogleFonts.outfit(fontSize: 11.5, color: kObsSlate),
            ),
          ),
        ),
        const SizedBox(height: 14),
      ],
    );
  }

  Widget _buildThankYouSlide() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildPropCareLogoHeader(),
          const SizedBox(height: 2),
          Text(
            'Facilities Managed. Peace Delivered.',
            style: GoogleFonts.outfit(
              fontSize: 10.5,
              color: kObsSlate,
            ),
          ),
          const SizedBox(height: 18),
          Center(
            child: Column(
              children: [
                Text(
                  'THANK YOU',
                  style: GoogleFonts.outfit(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: kTrAmber,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Facilities Managed. Peace Delivered.',
                  style: GoogleFonts.outfit(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: kObsDark,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  '${report.siteName.isNotEmpty ? report.siteName : 'Site Report'} · ${report.trainingDate}',
                  style: GoogleFonts.outfit(fontSize: 11, color: kObsSlate),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _slideHeader(String title, String subtitle) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: GoogleFonts.outfit(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: kObsDark,
          ),
        ),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: GoogleFonts.outfit(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: const Color(0xFFB45309),
            ),
          ),
        ],
      ],
    );
  }

  Widget _pillStat(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: kObsBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: GoogleFonts.outfit(fontSize: 10, color: kObsSlate),
          ),
          Text(
            value,
            style: GoogleFonts.outfit(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: kObsDark,
            ),
          ),
        ],
      ),
    );
  }

}

class _DashedRRectPainter extends CustomPainter {
  final Color color;
  final double radius;

  const _DashedRRectPainter({
    required this.color,
    this.radius = 10,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.1
      ..style = PaintingStyle.stroke;

    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(radius),
        ),
      );

    const dashWidth = 5.0;
    const dashSpace = 4.0;
    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final end = (distance + dashWidth).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += dashWidth + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

Future<void> showTrainingReportPdfModal(
  BuildContext context, {
  required TrainingReportModel report,
  required PdfDownloadService pdfDownloadService,
}) async {
  final Uint8List pdfBytes = TrainingReportPdfGenerator.generatePdfBytes(report);
  final titles = TrainingReportPdfGenerator.buildSlideTitles(report);
  final safeSite = (report.siteName.trim().isNotEmpty
          ? report.siteName.trim()
          : 'site_report')
      .replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_');
  final safeDate = (report.trainingDate.trim().isNotEmpty
          ? report.trainingDate.trim()
          : 'report')
      .replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '-');
  final fileName = 'Training_Report_${safeSite}_$safeDate.pdf';

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) {
      int pageIdx = 0;
      bool downloading = false;
      DownloadedPdfResult? downloaded;

      return StatefulBuilder(
        builder: (ctx, setModalState) {
          return Dialog(
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680, maxHeight: 680),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: kObsOrangeLight,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.picture_as_pdf_rounded,
                            color: kObsOrange,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'PDF Report Preview',
                                style: GoogleFonts.outfit(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: kObsDark,
                                ),
                              ),
                              Text(
                                '$fileName · ${titles.length} Pages · ${(pdfBytes.length / 1024).toStringAsFixed(1)} KB',
                                style: GoogleFonts.outfit(
                                  fontSize: 11.5,
                                  color: kObsSlate,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(dialogCtx).pop(),
                          icon: const Icon(Icons.close_rounded, color: kObsSlate),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'Page ${pageIdx + 1} Of ${titles.length}: ${titles[pageIdx]}',
                            style: GoogleFonts.outfit(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: kObsDark,
                            ),
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              onPressed: pageIdx > 0
                                  ? () => setModalState(() => pageIdx--)
                                  : null,
                              icon: const Icon(Icons.chevron_left_rounded),
                            ),
                            IconButton(
                              onPressed: pageIdx < titles.length - 1
                                  ? () => setModalState(() => pageIdx++)
                                  : null,
                              icon: const Icon(Icons.chevron_right_rounded),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Flexible(
                      child: SingleChildScrollView(
                        child: TrainingReportSlideCard(
                          report: report,
                          slideIndex: pageIdx,
                          titles: titles,
                        ),
                      ),
                    ),
                    if (downloaded != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: kTrGreenBg,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.notifications_active_rounded,
                              color: kTrGreen,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Downloaded & Notification Sent: ${downloaded!.fileName}',
                                style: GoogleFonts.outfit(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: kTrGreen,
                                ),
                              ),
                            ),
                            TextButton(
                              key: const ValueKey('pdf_modal_open_btn'),
                              onPressed: () {
                                pdfDownloadService.openPdf(
                                  filePath: downloaded!.filePath,
                                  contentUri: downloaded!.contentUri,
                                );
                              },
                              child: Text(
                                'Open',
                                style: GoogleFonts.outfit(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: kTrGreen,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(dialogCtx).pop(),
                          child: Text(
                            'Close',
                            style: GoogleFonts.outfit(
                              fontWeight: FontWeight.w600,
                              color: kObsSlate,
                            ),
                          ),
                        ),
                        ElevatedButton.icon(
                          onPressed: downloading
                              ? null
                              : () async {
                                  setModalState(() => downloading = true);
                                  try {
                                    final saved =
                                        await pdfDownloadService.saveAndNotifyPdf(
                                      fileName: fileName,
                                      bytes: pdfBytes,
                                    );
                                    if (!dialogCtx.mounted) return;
                                    setModalState(() {
                                      downloading = false;
                                      downloaded = saved;
                                    });
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'PDF downloaded: ${saved.fileName}',
                                          ),
                                          action: SnackBarAction(
                                            label: 'Open',
                                            onPressed: () {
                                              pdfDownloadService.openPdf(
                                                filePath: saved.filePath,
                                                contentUri: saved.contentUri,
                                              );
                                            },
                                          ),
                                        ),
                                      );
                                    }
                                  } catch (e) {
                                    if (!dialogCtx.mounted) return;
                                    setModalState(() => downloading = false);
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text('PDF download failed: $e'),
                                          backgroundColor: Colors.red.shade700,
                                        ),
                                      );
                                    }
                                  }
                                },
                          icon: downloading
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.download_rounded, size: 18),
                          label: Text(
                            downloading ? 'Downloading...' : 'Download PDF',
                            style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: kObsOrange,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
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
    },
  );
}
