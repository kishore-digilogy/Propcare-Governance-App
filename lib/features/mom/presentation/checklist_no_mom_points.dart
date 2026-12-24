/// Builds MOM "Points Discussed" rows from checklist items marked No.
class ChecklistNoMomPoint {
  final String key;
  final String text;

  const ChecklistNoMomPoint({required this.key, required this.text});
}

/// `Ride On Scrubber · Unit 1 · Drain Hose Condition` → `Ride On Scrubber · Drain Hose Condition`
String checklistMomPointLabel(String title) {
  return title
      .trim()
      .replaceAll(RegExp(r'\s*·\s*Unit\s+\d+\s*·\s*', caseSensitive: false), ' · ');
}

/// Point text shown in MOM, e.g. `Ride On Scrubber · Drain Hose Condition - 9808934`.
String checklistNoMomPointText({
  required String title,
  required String remarks,
}) {
  final label = checklistMomPointLabel(title);
  final note = remarks.trim();
  if (label.isEmpty) return note;
  if (note.isEmpty) return label;
  return '$label - $note';
}

bool isChecklistNoStatus(String? status) {
  final value = (status ?? '').trim().toUpperCase();
  return value == 'ISSUE' || value == 'NO';
}

List<ChecklistNoMomPoint> checklistNoMomPointsFromAnswers(
  Iterable<dynamic> answers, {
  String Function(String key)? titleForKey,
}) {
  final points = <ChecklistNoMomPoint>[];
  final seen = <String>{};

  for (final raw in answers) {
    if (raw is! Map) continue;
    final map = Map<String, dynamic>.from(raw);
    if (!isChecklistNoStatus(map['status']?.toString())) continue;

    final key = map['key']?.toString() ?? '';
    var title = map['title']?.toString().trim() ?? '';
    if (title.isEmpty && key.isNotEmpty && titleForKey != null) {
      title = titleForKey(key).trim();
    }
    final text = checklistNoMomPointText(
      title: title.isNotEmpty ? title : key,
      remarks: map['remarks']?.toString() ?? '',
    );
    if (text.isEmpty) continue;
    final dedupe = text.toLowerCase();
    if (!seen.add(dedupe)) continue;
    points.add(ChecklistNoMomPoint(key: key, text: text));
  }

  return points;
}
