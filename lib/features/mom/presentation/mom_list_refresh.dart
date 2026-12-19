import 'dart:async';

import 'package:flutter/foundation.dart';

/// Notifies mounted MOM pages to refetch GET `/activities/mom`.
/// Used after ticket Save / Raise / Complete and when Governance loads.
class MomListRefresh {
  MomListRefresh._();

  static final ValueNotifier<int> notifier = ValueNotifier<int>(0);
  static bool _scheduled = false;

  static void request() {
    if (_scheduled) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      notifier.value++;
    });
  }
}
