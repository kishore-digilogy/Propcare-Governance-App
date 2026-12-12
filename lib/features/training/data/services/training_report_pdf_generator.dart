import 'dart:convert';
import 'dart:typed_data';

import '../models/training_report_model.dart';

/// Generates a valid, self-contained multi-page landscape PDF (PDF 1.4) for a
/// [TrainingReportModel] using built-in Type1 Helvetica & Helvetica-Bold fonts.
class TrainingReportPdfGenerator {
  static const double _pageWidth = 842; // A4 landscape width in points
  static const double _pageHeight = 595; // A4 landscape height in points

  static String _esc(String input) {
    final ascii = input.replaceAll(RegExp(r'[^\x20-\x7E]'), ' ');
    return ascii
        .replaceAll(r'\', r'\\')
        .replaceAll('(', r'\(')
        .replaceAll(')', r'\)');
  }

  static List<String> _wrapText(String text, {int maxChars = 95}) {
    final clean = text.trim();
    if (clean.isEmpty) return const [];
    final words = clean.split(RegExp(r'\s+'));
    final lines = <String>[];
    final current = StringBuffer();
    for (final w in words) {
      if (current.isEmpty) {
        current.write(w);
      } else if (current.length + 1 + w.length <= maxChars) {
        current.write(' $w');
      } else {
        lines.add(current.toString());
        current.clear();
        current.write(w);
      }
    }
    if (current.isNotEmpty) lines.add(current.toString());
    return lines;
  }

  static String _drawRect({
    required double x,
    required double y,
    required double w,
    required double h,
    required String fillRgb,
    String? strokeRgb,
  }) {
    final b = StringBuffer()
      ..writeln('$fillRgb rg')
      ..writeln('${x.toStringAsFixed(1)} ${y.toStringAsFixed(1)} ${w.toStringAsFixed(1)} ${h.toStringAsFixed(1)} re');
    if (strokeRgb != null) {
      b.writeln('$strokeRgb RG 1 w B');
    } else {
      b.writeln('f');
    }
    return b.toString();
  }

  static String _drawText({
    required String text,
    required double x,
    required double y,
    double size = 12,
    bool bold = false,
    String rgb = '0.06 0.09 0.16',
  }) {
    final font = bold ? '/F2' : '/F1';
    return 'BT $font ${size.toStringAsFixed(1)} Tf $rgb rg '
        '${x.toStringAsFixed(1)} ${y.toStringAsFixed(1)} Td (${_esc(text)}) Tj ET\n';
  }

  static String _slideHeader({
    required String title,
    required String subtitle,
    required int slideNo,
    required int totalSlides,
  }) {
    final b = StringBuffer();
    b.write(_drawRect(
      x: 0,
      y: _pageHeight - 68,
      w: _pageWidth,
      h: 68,
      fillRgb: '0.92 0.35 0.05',
    ));
    b.write(_drawText(
      text: 'CASAGRANDE PROPCARE - L&D TRAINING REPORT',
      x: 36,
      y: _pageHeight - 28,
      size: 10,
      bold: true,
      rgb: '1 0.94 0.85',
    ));
    b.write(_drawText(
      text: title,
      x: 36,
      y: _pageHeight - 52,
      size: 20,
      bold: true,
      rgb: '1 1 1',
    ));
    b.write(_drawText(
      text: 'Slide $slideNo of $totalSlides',
      x: _pageWidth - 120,
      y: _pageHeight - 46,
      size: 11,
      bold: true,
      rgb: '1 1 1',
    ));
    if (subtitle.isNotEmpty) {
      b.write(_drawText(
        text: subtitle,
        x: 36,
        y: _pageHeight - 94,
        size: 11,
        rgb: '0.39 0.45 0.55',
      ));
    }
    // Footer
    b.write(_drawText(
      text: 'Facilities Managed. Peace Delivered.',
      x: 36,
      y: 22,
      size: 9.5,
      rgb: '0.45 0.50 0.58',
    ));
    return b.toString();
  }

  /// Builds slide metadata titles matching Section 4 ("Report Structure Preview").
  static List<String> buildSlideTitles(TrainingReportModel report) {
    final titles = <String>[
      'Training Report',
      'INDEX',
      'Training Objective',
    ];
    final sessions = report.sessions.isNotEmpty
        ? report.sessions
        : const [TrainingSessionModel(id: 'default')];
    for (int i = 0; i < sessions.length; i++) {
      titles.add('Session ${i + 1} - Overview');
      titles.add('Session ${i + 1} - Training Summary');
    }
    titles.add('Overall Head Count Coverage Summary');
    titles.add('L&D Reach-Out Matrix');
    titles.add('Thank You');
    return titles;
  }

  /// Generates binary PDF bytes for [report].
  static Uint8List generatePdfBytes(TrainingReportModel report) {
    final slideTitles = buildSlideTitles(report);
    final totalSlides = slideTitles.length;
    final sessions = report.sessions.isNotEmpty
        ? report.sessions
        : const [TrainingSessionModel(id: 'default')];

    final pageStreams = <String>[];

    // 1. Cover slide
    {
      final s = StringBuffer();
      s.write(_drawRect(
        x: 0,
        y: 0,
        w: _pageWidth,
        h: _pageHeight,
        fillRgb: '1 1 1',
      ));
      s.write(_drawRect(
        x: 0,
        y: 0,
        w: 22,
        h: _pageHeight,
        fillRgb: '0.92 0.35 0.05',
      ));
      s.write(_drawText(
        text: 'CASA GRANDE',
        x: 56,
        y: _pageHeight - 90,
        size: 16,
        bold: true,
        rgb: '0.15 0.17 0.22',
      ));
      s.write(_drawText(
        text: 'PropCare',
        x: 56,
        y: _pageHeight - 134,
        size: 40,
        bold: true,
        rgb: '0.95 0.63 0.09',
      ));
      s.write(_drawText(
        text: 'Facilities Managed. Peace Delivered.',
        x: 56,
        y: _pageHeight - 162,
        size: 14,
        rgb: '0.35 0.40 0.48',
      ));
      s.write(_drawText(
        text: 'TRAINING REPORT',
        x: 56,
        y: _pageHeight - 250,
        size: 24,
        bold: true,
        rgb: '0.92 0.35 0.05',
      ));
      s.write(_drawText(
        text: (report.siteName.isNotEmpty ? report.siteName : 'SITE NAME').toUpperCase(),
        x: 56,
        y: _pageHeight - 288,
        size: 20,
        bold: true,
      ));
      s.write(_drawText(
        text: 'DATE: ${report.trainingDate.isNotEmpty ? report.trainingDate : '-'}',
        x: 56,
        y: _pageHeight - 328,
        size: 13,
        bold: true,
      ));
      s.write(_drawText(
        text:
            'Report Prepared By: ${report.trainerName.isNotEmpty ? report.trainerName : '-'} - ${report.designation}',
        x: 56,
        y: _pageHeight - 356,
        size: 12.5,
      ));
      s.write(_drawText(
        text:
            'Zone: ${report.zoneName.isNotEmpty ? report.zoneName : '-'}   |   Cluster: ${report.clusterName.isNotEmpty ? report.clusterName : '-'}',
        x: 56,
        y: _pageHeight - 384,
        size: 11.5,
        rgb: '0.39 0.45 0.55',
      ));
      pageStreams.add(s.toString());
    }

    // 2. INDEX slide
    {
      final s = StringBuffer();
      s.write(_slideHeader(
        title: 'INDEX',
        subtitle: 'Report Contents & Structure',
        slideNo: 2,
        totalSlides: totalSlides,
      ));
      double y = _pageHeight - 140;
      for (int i = 0; i < slideTitles.length; i++) {
        s.write(_drawRect(
          x: 42,
          y: y - 8,
          w: _pageWidth - 84,
          h: 28,
          fillRgb: i.isEven ? '0.97 0.98 0.99' : '1 1 1',
          strokeRgb: '0.89 0.91 0.94',
        ));
        s.write(_drawText(
          text: '${i + 1}. ${slideTitles[i]}',
          x: 56,
          y: y,
          size: 12.5,
          bold: true,
        ));
        y -= 34;
        if (y < 60) break;
      }
      pageStreams.add(s.toString());
    }

    // 3. Training Objective slide
    {
      final s = StringBuffer();
      s.write(_slideHeader(
        title: 'Training Objective',
        subtitle: '${report.siteName} (${report.trainingDate})',
        slideNo: 3,
        totalSlides: totalSlides,
      ));
      s.write(_drawRect(
        x: 42,
        y: 120,
        w: _pageWidth - 84,
        h: 350,
        fillRgb: '0.98 0.99 1',
        strokeRgb: '0.89 0.91 0.94',
      ));
      s.write(_drawText(
        text: 'Overall Training Context & Focus',
        x: 62,
        y: 438,
        size: 15,
        bold: true,
        rgb: '0.92 0.35 0.05',
      ));
      final notes = report.remarks.trim().isNotEmpty
          ? report.remarks.trim()
          : 'Structured L&D training conducted at ${report.siteName} focusing on safety compliance, operational excellence, and standard procedures.';
      final lines = _wrapText(notes, maxChars: 92);
      double y = 404;
      for (final line in lines.take(10)) {
        s.write(_drawText(text: line, x: 62, y: y, size: 12.5));
        y -= 22;
      }
      s.write(_drawText(
        text:
            'Total Sessions: ${report.totalSessions}   |   Topics: ${report.totalTopics}   |   Total Duration: ${report.totalDurationMinutes} min   |   Overall Coverage: ${report.overallCoveragePercent}%',
        x: 62,
        y: 148,
        size: 11.5,
        bold: true,
        rgb: '0.06 0.45 0.25',
      ));
      pageStreams.add(s.toString());
    }

    // 4.. Per-Session Overview & Training Summary slides
    int slideCounter = 4;
    for (int i = 0; i < sessions.length; i++) {
      final session = sessions[i];
      final topicShare = report.sessionTopicPercent(session);

      // Overview slide
      final ov = StringBuffer();
      ov.write(_slideHeader(
        title: 'Session ${i + 1} - Overview',
        subtitle: 'Type: ${session.trainingType}   |   Duration: ${session.durationMinutes} min',
        slideNo: slideCounter++,
        totalSlides: totalSlides,
      ));
      final metrics = [
        ('Available HC', '${session.availableHc}'),
        ('Attended HC', '${session.attendedHc}'),
        ('Pending HC', '${session.pendingHc}'),
        ('HC Coverage', '${session.coveragePercent}%'),
        ('Topic Share', '$topicShare%'),
      ];
      double mx = 42;
      for (final m in metrics) {
        ov.write(_drawRect(
          x: mx,
          y: 350,
          w: 144,
          h: 92,
          fillRgb: '0.98 0.99 1',
          strokeRgb: '0.89 0.91 0.94',
        ));
        ov.write(_drawText(
          text: m.$1,
          x: mx + 14,
          y: 416,
          size: 11,
          rgb: '0.39 0.45 0.55',
        ));
        ov.write(_drawText(
          text: m.$2,
          x: mx + 14,
          y: 376,
          size: 22,
          bold: true,
          rgb: '0.92 0.35 0.05',
        ));
        mx += 154;
      }
      // Coverage bar
      ov.write(_drawRect(
        x: 42,
        y: 290,
        w: _pageWidth - 84,
        h: 16,
        fillRgb: '0.91 0.93 0.96',
      ));
      final fillW = ((_pageWidth - 84) * (session.coveragePercent / 100.0))
          .clamp(0.0, _pageWidth - 84);
      if (fillW > 0) {
        ov.write(_drawRect(
          x: 42,
          y: 290,
          w: fillW,
          h: 16,
          fillRgb: '0.92 0.35 0.05',
        ));
      }
      ov.write(_drawText(
        text:
            'Training Photos Uploaded: ${session.trainingPhotos.length}     Attendance Sheets Uploaded: ${session.attendanceSheets.length}',
        x: 42,
        y: 240,
        size: 12.5,
        bold: true,
      ));
      pageStreams.add(ov.toString());

      // Training Summary slide
      final ts = StringBuffer();
      ts.write(_slideHeader(
        title: 'Session ${i + 1} - Training Summary',
        subtitle: 'Topics Covered & Evidence (${session.nonEmptyTopics.length} Topics)',
        slideNo: slideCounter++,
        totalSlides: totalSlides,
      ));
      final topics = session.nonEmptyTopics;
      double ty = _pageHeight - 140;
      if (topics.isEmpty) {
        ts.write(_drawText(
          text: 'No topics entered for this session.',
          x: 42,
          y: ty,
          size: 12.5,
          rgb: '0.45 0.50 0.58',
        ));
      } else {
        for (int t = 0; t < topics.length; t++) {
          ts.write(_drawRect(
            x: 42,
            y: ty - 8,
            w: _pageWidth - 84,
            h: 30,
            fillRgb: '0.99 0.99 1',
            strokeRgb: '0.89 0.91 0.94',
          ));
          ts.write(_drawText(
            text: '${t + 1}. ${topics[t]}',
            x: 56,
            y: ty,
            size: 12.5,
          ));
          ty -= 38;
          if (ty < 90) break;
        }
      }
      ts.write(_drawText(
        text:
            'Session Topic Percentage: $topicShare%   |   Session Coverage: ${session.coveragePercent}%',
        x: 42,
        y: 54,
        size: 11.5,
        bold: true,
        rgb: '0.92 0.35 0.05',
      ));
      pageStreams.add(ts.toString());
    }

    // Overall Head Count Coverage Summary
    {
      final s = StringBuffer();
      s.write(_slideHeader(
        title: 'Overall Head Count Coverage Summary',
        subtitle: '${report.siteName} - Consolidated L&D Summary',
        slideNo: slideCounter++,
        totalSlides: totalSlides,
      ));
      final cards = [
        ('Total Sessions', '${report.totalSessions}'),
        ('Approved HC', '${report.overallApprovedHc}'),
        ('HC Coverage', '${report.overallHcCoverage}'),
        ('Pending HC', '${report.overallPendingHc}'),
        ('Coverage %', '${report.overallCoveragePercent}%'),
      ];
      double cx = 42;
      for (final c in cards) {
        s.write(_drawRect(
          x: cx,
          y: 350,
          w: 144,
          h: 92,
          fillRgb: '0.98 0.99 1',
          strokeRgb: '0.89 0.91 0.94',
        ));
        s.write(_drawText(text: c.$1, x: cx + 14, y: 416, size: 11, rgb: '0.39 0.45 0.55'));
        s.write(_drawText(
          text: c.$2,
          x: cx + 14,
          y: 376,
          size: 22,
          bold: true,
          rgb: '0.92 0.35 0.05',
        ));
        cx += 154;
      }
      s.write(_drawRect(
        x: 42,
        y: 290,
        w: _pageWidth - 84,
        h: 16,
        fillRgb: '0.91 0.93 0.96',
      ));
      final fillW =
          ((_pageWidth - 84) * (report.overallCoveragePercent / 100.0))
              .clamp(0.0, _pageWidth - 84);
      if (fillW > 0) {
        s.write(_drawRect(
          x: 42,
          y: 290,
          w: fillW,
          h: 16,
          fillRgb: '0.92 0.35 0.05',
        ));
      }
      s.write(_drawText(
        text:
            '${report.totalTopics} Topic(s) · ${report.totalPhotos} Training Photo(s) · ${report.totalAttendanceSheets} Attendance Sheet(s) · ${report.totalDurationMinutes} Total Minute(s)',
        x: 42,
        y: 242,
        size: 12.5,
        bold: true,
      ));
      pageStreams.add(s.toString());
    }

    // L&D Reach-Out Matrix
    {
      final s = StringBuffer();
      s.write(_slideHeader(
        title: 'L&D REACH-OUT MATRIX',
        subtitle: '',
        slideNo: slideCounter++,
        totalSlides: totalSlides,
      ));
      s.write(_drawRect(
        x: 72,
        y: _pageHeight / 2 - 36,
        w: _pageWidth - 144,
        h: 72,
        fillRgb: '0.99 0.99 1',
        strokeRgb: '0.82 0.85 0.90',
      ));
      s.write(_drawText(
        text:
            'Reach-Out Matrix Contacts Will Appear Here When Configured For The Trainer.',
        x: 120,
        y: _pageHeight / 2 - 4,
        size: 12,
        rgb: '0.42 0.48 0.56',
      ));
      pageStreams.add(s.toString());
    }

    // Thank You
    {
      final s = StringBuffer();
      s.write(_drawRect(
        x: 0,
        y: 0,
        w: _pageWidth,
        h: _pageHeight,
        fillRgb: '1 1 1',
      ));
      s.write(_drawRect(
        x: 0,
        y: 0,
        w: _pageWidth,
        h: 12,
        fillRgb: '0.96 0.62 0.04',
      ));
      s.write(_drawText(
        text: 'CASA GRANDE PropCare',
        x: 56,
        y: _pageHeight - 86,
        size: 18,
        bold: true,
        rgb: '0.96 0.62 0.04',
      ));
      s.write(_drawText(
        text: 'THANK YOU',
        x: 260,
        y: 340,
        size: 46,
        bold: true,
        rgb: '0.96 0.62 0.04',
      ));
      s.write(_drawText(
        text: 'Casa Grande PropCare · Learning & Development',
        x: 245,
        y: 286,
        size: 16,
        bold: true,
        rgb: '0.10 0.14 0.22',
      ));
      s.write(_drawText(
        text: 'Facilities Managed. Peace Delivered.',
        x: 295,
        y: 248,
        size: 13,
        rgb: '0.35 0.40 0.48',
      ));
      pageStreams.add(s.toString());
    }

    return _assemblePdfDocument(pageStreams);
  }

  static Uint8List _assemblePdfDocument(List<String> pageStreams) {
    // Object IDs:
    // 1 = Catalog
    // 2 = Pages
    // 3 = Helvetica
    // 4 = Helvetica-Bold
    // 5.. = pairs of (Page, ContentStream)
    final objects = <int, List<int>>{};
    final pageIds = <int>[];
    int nextId = 5;

    for (final streamContent in pageStreams) {
      final pageId = nextId++;
      final contentId = nextId++;
      pageIds.add(pageId);

      final streamBytes = latin1.encode(streamContent);
      objects[contentId] = latin1.encode(
        '$contentId 0 obj\n<< /Length ${streamBytes.length} >>\nstream\n',
      ) +
          streamBytes +
          latin1.encode('\nendstream\nendobj\n');

      objects[pageId] = latin1.encode(
        '$pageId 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${_pageWidth.toInt()} ${_pageHeight.toInt()}] '
        '/Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents $contentId 0 R >>\nendobj\n',
      );
    }

    objects[1] = latin1.encode('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');
    final kids = pageIds.map((id) => '$id 0 R').join(' ');
    objects[2] = latin1.encode(
      '2 0 obj\n<< /Type /Pages /Kids [$kids] /Count ${pageIds.length} >>\nendobj\n',
    );
    objects[3] = latin1.encode(
      '3 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\nendobj\n',
    );
    objects[4] = latin1.encode(
      '4 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>\nendobj\n',
    );

    final totalObjects = nextId - 1;
    final builder = BytesBuilder();
    builder.add(latin1.encode('%PDF-1.4\n'));

    final offsets = List<int>.filled(totalObjects + 1, 0);
    for (int id = 1; id <= totalObjects; id++) {
      offsets[id] = builder.length;
      builder.add(objects[id]!);
    }

    final xrefOffset = builder.length;
    builder.add(latin1.encode('xref\n0 ${totalObjects + 1}\n'));
    builder.add(latin1.encode('0000000000 65535 f \n'));
    for (int id = 1; id <= totalObjects; id++) {
      builder.add(latin1.encode('${offsets[id].toString().padLeft(10, '0')} 00000 n \n'));
    }
    builder.add(latin1.encode(
      'trailer\n<< /Size ${totalObjects + 1} /Root 1 0 R >>\nstartxref\n$xrefOffset\n%%EOF\n',
    ));

    return builder.toBytes();
  }
}
