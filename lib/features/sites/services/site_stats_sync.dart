import 'package:flutter/foundation.dart';

/// Optional local patch applied to All Sites cards before / with API refresh.
class SiteStatsPatch {
  final String siteId;
  final int? manpowerRequired;
  final int? manpowerDeployed;
  final bool? specialAttention;

  const SiteStatsPatch({
    required this.siteId,
    this.manpowerRequired,
    this.manpowerDeployed,
    this.specialAttention,
  });
}

/// Bumped when site list / dashboard site counts may be stale
/// (e.g. special attention or manpower changed on site detail).
class SiteStatsSync {
  SiteStatsSync._();

  static final ValueNotifier<int> tick = ValueNotifier<int>(0);

  /// Latest patch for listeners (All Sites applies to cards immediately).
  static SiteStatsPatch? lastPatch;

  static void notifyChanged({SiteStatsPatch? patch}) {
    lastPatch = patch;
    tick.value++;
  }

  static void notifyManpower({
    required String siteId,
    required int manpowerRequired,
    required int manpowerDeployed,
  }) {
    notifyChanged(
      patch: SiteStatsPatch(
        siteId: siteId,
        manpowerRequired: manpowerRequired,
        manpowerDeployed: manpowerDeployed,
      ),
    );
  }

  static void notifySpecialAttention({
    required String siteId,
    required bool enabled,
  }) {
    notifyChanged(
      patch: SiteStatsPatch(
        siteId: siteId,
        specialAttention: enabled,
      ),
    );
  }
}
