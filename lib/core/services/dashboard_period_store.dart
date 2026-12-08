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

  String? get dueFrom => _dueFrom;
  String? get dueTo => _dueTo;

  static String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Default This Month range (same as dashboard).
  static (String from, String to) thisMonthRange() {
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, 1);
    final to = DateTime(now.year, now.month + 1, 0);
    return (_ymd(from), _ymd(to));
  }

  void ensureDefaultThisMonth() {
    if ((_dueFrom == null || _dueFrom!.isEmpty) &&
        (_dueTo == null || _dueTo!.isEmpty)) {
      final range = thisMonthRange();
      setPeriod(range.$1, range.$2);
    }
  }

  void setPeriod(String? from, String? to) {
    final nextFrom = (from != null && from.isNotEmpty) ? from : null;
    final nextTo = (to != null && to.isNotEmpty) ? to : null;
    if (_dueFrom == nextFrom && _dueTo == nextTo) return;
    _dueFrom = nextFrom;
    _dueTo = nextTo;
    notifyListeners();
  }
}
