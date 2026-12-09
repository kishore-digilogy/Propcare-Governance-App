import 'package:flutter/foundation.dart';

/// Shared dashboard period (dueFrom / dueTo).
///
/// Dashboard writes; Governance pages read only.
/// Changing filters on Governance must never call [setPeriod].
class DashboardPeriodStore extends ChangeNotifier {
  DashboardPeriodStore._();
  static final DashboardPeriodStore instance = DashboardPeriodStore._();

  String? _dueFrom;
  String? _dueTo;
  bool _isOverall = false;

  String? get dueFrom => _dueFrom;
  String? get dueTo => _dueTo;

  /// When true, dashboard/governance should omit dueFrom/dueTo (no date filter).
  bool get isOverall => _isOverall;

  static String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Default This Month range (same as dashboard).
  static (String from, String to) thisMonthRange() {
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, 1);
    final to = DateTime(now.year, now.month + 1, 0);
    return (_ymd(from), _ymd(to));
  }

  /// Next calendar month range.
  static (String from, String to) nextMonthRange() {
    final now = DateTime.now();
    final from = DateTime(now.year, now.month + 1, 1);
    final to = DateTime(now.year, now.month + 2, 0);
    return (_ymd(from), _ymd(to));
  }

  /// Detect preset: overall | this_month | next_month | custom.
  static String periodKey(String? from, String? to) {
    final hasFrom = from != null && from.isNotEmpty;
    final hasTo = to != null && to.isNotEmpty;
    if (!hasFrom && !hasTo) return 'overall';
    final thisM = thisMonthRange();
    if (from == thisM.$1 && to == thisM.$2) return 'this_month';
    final nextM = nextMonthRange();
    if (from == nextM.$1 && to == nextM.$2) return 'next_month';
    return 'custom';
  }

  void ensureDefaultThisMonth() {
    if (_isOverall) return;
    if ((_dueFrom == null || _dueFrom!.isEmpty) &&
        (_dueTo == null || _dueTo!.isEmpty)) {
      final range = thisMonthRange();
      setPeriod(range.$1, range.$2);
    }
  }

  /// Clear dates — overall / all-time (no dueFrom/dueTo on API).
  void setOverall() {
    if (_isOverall && _dueFrom == null && _dueTo == null) return;
    _isOverall = true;
    _dueFrom = null;
    _dueTo = null;
    notifyListeners();
  }

  void setPeriod(String? from, String? to) {
    final nextFrom = (from != null && from.isNotEmpty) ? from : null;
    final nextTo = (to != null && to.isNotEmpty) ? to : null;
    if (!_isOverall && _dueFrom == nextFrom && _dueTo == nextTo) return;
    _isOverall = false;
    _dueFrom = nextFrom;
    _dueTo = nextTo;
    notifyListeners();
  }
}
